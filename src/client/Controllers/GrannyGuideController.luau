--!nonstrict
-- Granny's delivery, the part of the first order after brewing. The server says
-- which step the player is on (GrannyState): "board" (go and take her order at
-- the notice board), "deliver" (carry the potion to her) or "done". This shows
-- Granny's chat bubble at the top of the screen, a glowing icon and a light trail
-- to wherever the player should go next, glows the district on the town map, and
-- stands a client-only Granny at her door. Nothing here decides anything: the
-- order, the hand-in and the rewards are all server-side.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local GrannyPortrait = require(script.Parent.Parent.Ui.GrannyPortrait)
local LightTrail = require(script.Parent.Parent.Ui.LightTrail)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)

local player = Players.LocalPlayer
local GRANNY = Config.FirstOrder

local GrannyGuideController = {}

local COLORS = {
	paper = Color3.fromRGB(255, 241, 203),
	ink = Color3.fromRGB(51, 31, 71),
	gold = Color3.fromRGB(255, 211, 106),
	sage = Color3.fromRGB(120, 136, 93),
	cream = Color3.fromRGB(255, 240, 211),
}

local state = nil -- the server's last GrannyState payload (nil = no guide)
local gui: ScreenGui
local panel: Frame
local textLabel: TextLabel
local okButton: TextButton
local arrow: TextLabel
local trail
local marker: BillboardGui
local markerHalo: Frame
local markerIcon: TextLabel
local markerName: TextLabel
local showChip: TextButton
local panelHidden = false
local markerAnchor: Part
local grannyModel: Model? = nil
local grannyFor: Vector3? = nil
local glowStroke: UIStroke? = nil
local finishing = false
local lastPortraitAsk = -10
local remote: RemoteEvent

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(className)
	for key, value in props do
		inst[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function rootPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root then root.Position else nil
end

local function clear()
	state = nil
	finishing = false
	if trail then
		trail:setTarget(nil)
	end
	gui.Enabled = false
	marker.Enabled = false
	arrow.Visible = false
	panelHidden = false
	panel.Visible = true
	showChip.Visible = false
	if grannyModel then
		grannyModel:Destroy()
		grannyModel = nil
		grannyFor = nil
	end
	if glowStroke then
		glowStroke:Destroy()
		glowStroke = nil
	end
end

-- Granny, standing at her door: a client-only copy of the model the server built
-- for this player, put on the ground at `spot`, facing the player.
local function placeGranny(spot: Vector3)
	if grannyModel and grannyFor == spot then
		return
	end
	if grannyModel then
		grannyModel:Destroy()
		grannyModel = nil
	end
	local portraits = player:WaitForChild("PlayerGui"):FindFirstChild("RequestPortraits")
	local source = portraits and portraits:FindFirstChild(tostring(GRANNY.GrannySeed))
	if not source or not source:IsA("Model") then
		-- Her model is missing: ask the server to build it again (at most every 3s).
		if os.clock() - lastPortraitAsk > 3 then
			lastPortraitAsk = os.clock()
			warn("[Granny] her model is missing from RequestPortraits; asking the server")
			remote:FireServer("portrait")
		end
		return
	end
	local clone = source:Clone()
	clone.Name = "GrannyAtDoor"
	for _, v in clone:GetDescendants() do
		if v:IsA("BasePart") then
			v.Anchored = true
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character, clone }
	local hit = Workspace:Raycast(spot + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), params)
	local groundY = if hit then hit.Position.Y else spot.Y
	local here = rootPosition() or spot + Vector3.new(0, 0, 10)
	local lookTo = Vector3.new(here.X, groundY, here.Z)
	local at = Vector3.new(spot.X, groundY, spot.Z)
	clone:PivotTo(CFrame.lookAt(at, lookTo))
	local box, size = clone:GetBoundingBox()
	clone:PivotTo(clone:GetPivot() + Vector3.new(0, groundY - (box.Y - size.Y / 2), 0))
	local topBox, topSize = clone:GetBoundingBox()
	-- A name tag so she stands out from the townsfolk (and shows through walls).
	local tagAnchor = make("Part", {
		Name = "TagAnchor",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.one,
		Position = Vector3.new(
			topBox.Position.X,
			topBox.Position.Y + topSize.Y / 2 + 1.5,
			topBox.Position.Z
		),
	}, clone)
	local tag = make("BillboardGui", {
		Size = UDim2.fromOffset(110, 30),
		AlwaysOnTop = true,
		MaxDistance = 400,
		Adornee = tagAnchor,
	}, tagAnchor)
	make("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.paper,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = COLORS.ink,
		Text = "👵 Granny",
	}, tag)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, tag:FindFirstChildOfClass("TextLabel"))
	clone.Parent = Workspace
	grannyModel = clone
	grannyFor = spot
	print(`[Granny] stands at {at}`)
end

local function setMarker(position: Vector3?, icon: string, lift: number, name: string?)
	if not position then
		marker.Enabled = false
		return
	end
	markerAnchor.Position = position
	marker.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	markerIcon.Text = icon
	markerName.Text = name or ""
	markerName.Visible = name ~= nil
	marker.Enabled = true
end

-- Hide or show the guide's text bubble. The light trail, arrow, glowing marker and
-- Granny's name tag never depend on it: they stay on whether it is open or not.
local function setPanelHidden(hidden: boolean)
	panelHidden = hidden
	panel.Visible = not hidden
	showChip.Visible = hidden
end

local function setText(text: string)
	textLabel.Text = string.gsub(text, "{name}", player.DisplayName)
end

-- The notice board's town map: is it open, and has a request card been opened on it?
local function mapState(): (boolean, boolean, GuiObject?)
	local playerGui = player:FindFirstChild("PlayerGui")
	local requestMap = playerGui and playerGui:FindFirstChild("RequestMap")
	local overlay = requestMap and requestMap:FindFirstChild("Overlay")
	if not overlay or not overlay.Visible then
		return false, false, nil
	end
	local plate = nil
	local mapFrame = overlay:FindFirstChild("MapFrame")
	local map = mapFrame and mapFrame:FindFirstChild("Map")
	if map and state and state.districtId then
		plate = map:FindFirstChild(state.districtId)
	end
	return true, overlay:FindFirstChild("DeliveryRequestOverlay") ~= nil, plate
end

local function glowPlate(plate: GuiObject?)
	if glowStroke and glowStroke.Parent ~= plate then
		glowStroke:Destroy()
		glowStroke = nil
	end
	if plate and not glowStroke then
		glowStroke = make("UIStroke", {
			Name = "GrannyGlow",
			Color = COLORS.gold,
			Thickness = 4,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, plate)
	end
	if glowStroke then
		glowStroke.Transparency = 0.5 + 0.4 * math.sin(os.clock() * 6)
	end
end

-- Turn the arrow towards the next stretch of trail, relative to the camera.
local function pointArrow(here: Vector3?, active: boolean)
	local camera = Workspace.CurrentCamera
	local ahead = if active then trail:ahead(18) else nil
	if not here or not ahead or not camera then
		arrow.Visible = false
		return
	end
	local look = camera.CFrame.LookVector
	local forward = Vector2.new(look.X, look.Z)
	local wanted = Vector2.new(ahead.X - here.X, ahead.Z - here.Z)
	if forward.Magnitude < 0.01 or wanted.Magnitude < 1 then
		arrow.Visible = false
		return
	end
	forward, wanted = forward.Unit, wanted.Unit
	-- Screen up = camera forward; screen right = camera right (right = forward rotated -90).
	local right = Vector2.new(-forward.Y, forward.X)
	local angle = math.deg(math.atan2(wanted:Dot(right), wanted:Dot(forward)))
	arrow.Position = UDim2.new(0.5, 0, 0, if panelHidden then 104 else 112)
	arrow.Rotation = angle - 90 -- the glyph points right at 0; screen-up is -90
	arrow.Visible = true
end

local lastNote = ""
local function note(...)
	local text = table.concat({ ... }, " ")
	if text ~= lastNote then
		lastNote = text
		print("[Granny]", text)
	end
end

local function stepInner()
	if not state then
		return
	end
	local beat = math.sin(os.clock() * 4)
	markerHalo.Size = UDim2.fromOffset(76 + 12 * beat, 76 + 12 * beat)
	markerHalo.BackgroundTransparency = 0.55 + 0.15 * beat
	local here = rootPosition()
	local stage = state.stage
	if stage == "done" then
		trail:setTarget(nil)
		setMarker(nil, "", 0)
		arrow.Visible = false
		return
	end
	local arrowOn = false
	local mapOpen, cardOpen, plate = mapState()
	glowPlate(if mapOpen and stage == "board" and not cardOpen then plate else nil)
	if stage == "board" then
		if mapOpen then
			setText(
				if cardOpen
					then "That's Granny's order! Tap Accept Order."
					else "Tap the glowing name on the map to read Granny's order."
			)
			trail:setTarget(nil)
			setMarker(nil, "", 0)
		else
			setText(
				"Granny's order is on the notice board. Follow the light there, then use the board."
			)
			trail:setTarget(state.board)
			setMarker(state.board, "📜", 9, "Notice board")
			arrowOn = true
		end
	elseif stage == "deliver" then
		placeGranny(state.spot)
		local near = here ~= nil
			and (Vector3.new(here.X, 0, here.Z) - Vector3.new(state.spot.X, 0, state.spot.Z)).Magnitude
				<= GRANNY.TrailRange
		if near then
			setText("There she is! Use Deliver request to hand Granny her potion.")
			trail:setTarget(nil)
		else
			setText(`Follow the light to Granny in {state.districtName}. Take her your potion.`)
			trail:setTarget(state.spot)
			arrowOn = true
		end
		if mapOpen then
			trail:setTarget(nil)
			arrowOn = false
		end
		setMarker(state.spot, "👵", 11, "Granny")
	end
	note(`stage={stage} map={mapOpen} trail={arrowOn} granny={grannyModel ~= nil}`)
	pointArrow(here, arrowOn)
end

local function step()
	local ok, err = pcall(stepInner)
	if not ok then
		warn("[Granny] guide error: " .. tostring(err))
	end
end

local function showDone(payload)
	state = payload
	trail:setTarget(nil)
	setMarker(nil, "", 0)
	if grannyModel then
		grannyModel:Destroy()
		grannyModel = nil
		grannyFor = nil
	end
	glowPlate(nil)
	finishing = true
	setPanelHidden(false)
	setText(
		"Thank you, {name}! That potion is just what I needed. I've put "
			.. payload.ingredientCount
			.. " "
			.. payload.ingredient
			.. " in your cupboard for your next brew. There are more orders on the notice boards: take a few and keep brewing!"
	)
	okButton.Visible = true
	gui.Enabled = true
end

local function onState(payload)
	if typeof(payload) ~= "table" then
		return
	end
	if payload.stage == "path" then
		-- The server's walkable route for the light trail (empty = none found).
		if typeof(payload.points) == "table" and typeof(payload.to) == "Vector3" then
			trail:setPath(payload.points, payload.to)
			if #payload.points < 2 then
				warn("[Granny] no walkable route found; showing a straight hint")
			end
		end
		return
	end
	print("[Granny] step:", payload.stage)
	if payload.stage == "done" then
		showDone(payload)
		return
	end
	if payload.stage == "none" then
		clear()
		return
	end
	finishing = false
	okButton.Visible = false
	if not state or state.stage ~= payload.stage then
		setPanelHidden(false) -- a new step shows its bubble again
	end
	state = payload
	gui.Enabled = true
end

local function build()
	local playerGui = player:WaitForChild("PlayerGui")
	gui = make("ScreenGui", {
		Name = "GrannyGuide",
		ResetOnSpawn = false,
		DisplayOrder = 55,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Enabled = false,
	}, playerGui)
	local scale = make("UIScale", {}, gui)
	ScreenScale.bind({ scale })

	panel = make("Frame", {
		Name = "Bubble",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromOffset(440, 96),
		BackgroundColor3 = COLORS.paper,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 14) }, panel)
	make(
		"UIStroke",
		{ Color = COLORS.gold, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border },
		panel
	)
	make("UISizeConstraint", { MaxSize = Vector2.new(520, 140) }, panel)

	local face = make("Frame", {
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(64, 80),
		BackgroundColor3 = COLORS.cream,
	}, panel)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, face)
	GrannyPortrait.attach(face, function()
		make("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			TextSize = 40,
			Text = "👵",
		}, face)
	end)

	-- A direction arrow under the bubble: points the way along the trail, which
	-- helps in a maze when the light beads are hidden behind walls.
	arrow = make("TextLabel", {
		Name = "Way",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 112),
		Size = UDim2.fromOffset(46, 46),
		BackgroundColor3 = COLORS.paper,
		Font = Enum.Font.GothamBold,
		TextSize = 30,
		TextColor3 = COLORS.ink,
		Text = "➤",
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, arrow)
	make("UIStroke", { Color = COLORS.gold, Thickness = 3 }, arrow)

	textLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(82, 6),
		Size = UDim2.new(1, -92, 1, -12),
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextWrapped = true,
		TextColor3 = COLORS.ink,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	}, panel)
	-- The bubble grows with a long thank-you; short steps stay compact.
	textLabel:GetPropertyChangedSignal("Text"):Connect(function()
		panel.Size = UDim2.fromOffset(440, if finishing then 136 else 96)
	end)

	okButton = make("TextButton", {
		Name = "Ok",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -8, 1, -6),
		Size = UDim2.fromOffset(96, 38),
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		Text = "Got it!",
		TextColor3 = COLORS.cream,
		BackgroundColor3 = COLORS.sage,
		Visible = false,
	}, panel)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, okButton)
	okButton.Activated:Connect(clear)

	local skip = make("TextButton", {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(110, 44),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.2,
		Text = "Hide guide",
	}, panel)
	skip.Activated:Connect(function()
		if not finishing then
			setPanelHidden(true)
		end
	end)
	showChip = make("TextButton", {
		Name = "ShowGuide",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 62),
		Size = UDim2.fromOffset(120, 36),
		BackgroundColor3 = COLORS.paper,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextColor3 = COLORS.ink,
		Text = "Show guide",
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, showChip)
	make("UIStroke", { Color = COLORS.gold, Thickness = 2 }, showChip)
	showChip.Activated:Connect(function()
		setPanelHidden(false)
	end)

	-- The glowing icon over the notice board / Granny's door.
	markerAnchor = make("Part", {
		Name = "GrannyGuideAnchor",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.one,
	}, Workspace)
	marker = make("BillboardGui", {
		Name = "GrannyMarker",
		Size = UDim2.fromOffset(130, 124),
		AlwaysOnTop = true,
		MaxDistance = 1200,
		Adornee = markerAnchor,
		Enabled = false,
	}, playerGui)
	markerHalo = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 44),
		Size = UDim2.fromOffset(88, 88),
		BackgroundColor3 = COLORS.gold,
		BackgroundTransparency = 0.55,
	}, marker)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, markerHalo)
	markerIcon = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 44),
		Size = UDim2.fromOffset(60, 60),
		BackgroundColor3 = COLORS.paper,
		TextSize = 30,
		Text = "",
	}, marker)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, markerIcon)
	make("UIStroke", { Color = COLORS.gold, Thickness = 3 }, markerIcon)
	-- The name plate under the icon ("Granny", "Notice board"): shows through walls.
	markerName = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 92),
		Size = UDim2.fromOffset(120, 26),
		BackgroundColor3 = COLORS.paper,
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextColor3 = COLORS.ink,
		Text = "",
		Visible = false,
	}, marker)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, markerName)
	make("UIStroke", { Color = COLORS.gold, Thickness = 2 }, markerName)
end

function GrannyGuideController.init()
	build()
	trail = LightTrail.new()
end

function GrannyGuideController.start()
	remote = Net.waitFor("GrannyState")
	remote.OnClientEvent:Connect(onState)
	RunService.Heartbeat:Connect(step)
	remote:FireServer() -- ask where we stand (a respawned client resumes the guide)
end

return GrannyGuideController
