--!strict
-- Client side of personal brewing: renders server snapshots (HUD, camera,
-- movement lock) and turns input into requests. It never decides outcomes.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local StirSpeed = require(ReplicatedStorage.Shared.Brewing.StirSpeed)
local Types = require(ReplicatedStorage.Shared.Types)

local BrewHUD = require(script.Parent.Parent.Brewing.BrewHUD)
local CameraRig = require(script.Parent.Parent.Brewing.CameraRig)
local _CrushPad = require(script.Parent.Parent.Brewing.CrushPad)
local DebugState = require(script.Parent.Parent.Brewing.DebugState)
local StationMotion = require(script.Parent.Parent.Brewing.StationMotion)
local StirMethods = require(script.Parent.Parent.Brewing.StirMethods)
local Feedback = require(script.Parent.Parent.Ui.Feedback)
local CampEffectsController = require(script.Parent.CampEffectsController)

local player = Players.LocalPlayer

local BrewingController = {}

local actionRemote: RemoteEvent
local hud: BrewHUD.BrewHUD

local last: Types.BrewSnapshot? = nil
local activeCamp: Model? = nil
local viewKey = "" -- mode + station currently framed by the camera
local stopKnife: (() -> ())? = nil
local stirMethodIndex = 1
local stopGesture: (() -> ())? = nil
local gestureKey = ""
local controlsLocked = false
local viewIndex = 1

-- Stir speed: the server measures it and decides the brew, but the gauge shows
-- the same measurement made locally so it reacts the instant the finger moves.
local localSpeed = StirSpeed.new(Config.Brewing.StirSpeedWindow, Config.Brewing.StrokesPerTurn)

-- Strokes are batched and flushed a few times a second instead of one remote
-- call per stroke.
local pendingStrokes = { stir = 0 }
local lastFlush = 0

local function fire(verb: Types.BrewVerb, arg: any?)
	if verb == "stir" and typeof(arg) == "number" then
		DebugState.recordStrokes(arg)
	elseif verb == "chop" then
		DebugState.chopsSent += 1
	end
	actionRemote:FireServer(verb, arg)
end

-- A chop tap: stamped with the synced server time the finger landed, so the
-- server can grade it without network lag; the lane grades it locally at once.
local function chop()
	local snap = last
	if not snap or snap.mode ~= "prep" or snap.station ~= "grind" then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if now < (snap.prepGo or 0) then
		return
	end
	local grade = hud:chopTap(now)
	if activeCamp and grade then
		StationMotion.crushTap(activeCamp, grade)
	end
	fire("crush", now)
end

-- Movement lock while stirring/preparing (PlayerModule controls).
local function setControlsLocked(locked: boolean)
	if controlsLocked == locked then
		return
	end
	controlsLocked = locked
	local playerScripts = player:FindFirstChild("PlayerScripts")
	local module = playerScripts and playerScripts:FindFirstChild("PlayerModule")
	if not module or not module:IsA("ModuleScript") then
		return
	end
	local ok, controls = pcall(function()
		return (require :: any)(module):GetControls()
	end)
	if ok and controls then
		if locked then
			controls:Disable()
		else
			controls:Enable()
		end
	end
end

local function currentMethodId(): string
	return Config.Input.StirMethods[stirMethodIndex] or Config.Input.DefaultStirMethod
end

local function stopCurrentGesture()
	if stopGesture then
		stopGesture()
		stopGesture = nil
	end
	gestureKey = ""
	DebugState.gesture = "-"
end

-- Start the chosen stir method for stirring, or the crush pad at the mortar.
local function syncGesture(snap: Types.BrewSnapshot?)
	local camp = activeCamp
	local verb: Types.BrewVerb? = nil
	if snap and camp and snap.active then
		if snap.mode == "stir" then
			verb = "stir"
		end
	end
	local pattern: Types.StirPattern = if snap
			and snap.recipe
			and verb == "stir"
		then snap.recipe.stirPattern
		else "circle"
	local method = StirMethods.forPattern(currentMethodId(), pattern)
	local key = if verb and method then `{verb}:{method.id}:{pattern}` else ""
	if key == gestureKey then
		return
	end
	stopCurrentGesture()
	if not verb or not camp or not snap then
		return
	end
	local focus = CameraRig.focusFor(camp, snap.mode, snap.station)
	if not focus or not method then
		return
	end
	local strokeVerb: Types.BrewVerb = verb
	stopGesture = method.start({
		focus = focus,
		layer = hud.gestureLayer,
		pattern = pattern,
		onStrokes = function(count: number)
			if strokeVerb == "stir" then
				pendingStrokes.stir += count
				localSpeed:add(os.clock(), count)
			end
		end,
		onSpin = function(delta: number)
			if strokeVerb == "stir" then
				CampEffectsController.nudge(camp, delta)
			end
		end,
	})
	gestureKey = key
	DebugState.gesture = key
end

-- Only show the cauldron before choosing a potion and while one awaits collection.
local ownBrewPrompts: { [ProximityPrompt]: boolean } = {}
local function updateBrewPrompts(snap: Types.BrewSnapshot?)
	local brewing = snap ~= nil and snap.active and snap.recipe ~= nil and not snap.recipe.complete
	for prompt in ownBrewPrompts do
		if prompt.Parent then
			prompt.Enabled = if snap and snap.guide
				then prompt.Name == "Brew_" .. (snap.guideStation or "")
				else prompt.Name == "Brew_cauldron" or brewing
		else
			ownBrewPrompts[prompt] = nil
		end
	end
end

local function filterPrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local owner = prompt:GetAttribute("OwnerUserId")
	if owner ~= nil and owner ~= player.UserId then
		prompt.Enabled = false
	elseif owner == player.UserId and string.sub(prompt.Name, 1, 5) == "Brew_" then
		ownBrewPrompts[prompt] = true
		updateBrewPrompts(last)
	end
end

-- Station glow: a pulsing highlight on the station the player needs next.
local STATION_MODELS: { [string]: string } = {
	cauldron = "Cauldron",
	cupboard = "HerbCupboard",
	chop = "ChoppingStation",
	grind = "GrindingStation",
	infuse = "SteepingJar",
	bin = "Bin",
}
local glow: Highlight? = nil
local glowTween: Tween? = nil
local glowTarget: Instance? = nil

local function setGlow(camp: Model?, key: string?)
	local target: Instance? = nil
	local equipment = camp and camp:FindFirstChild("Equipment")
	local modelName = key and STATION_MODELS[key]
	if equipment and modelName then
		target = equipment:FindFirstChild(modelName)
	end
	if target == glowTarget then
		return
	end
	glowTarget = target
	if glowTween then
		glowTween:Cancel()
		glowTween = nil
	end
	if not target then
		if glow then
			glow.Enabled = false
		end
		return
	end
	local highlight: Highlight = glow or Instance.new("Highlight")
	highlight.Name = "StationGlow"
	highlight.FillColor = Color3.fromRGB(255, 226, 140)
	highlight.OutlineColor = Color3.fromRGB(255, 244, 205)
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	glow = highlight
	highlight.Adornee = target
	highlight.Parent = target
	highlight.Enabled = true
	highlight.FillTransparency = 0.8
	highlight.OutlineTransparency = 0.1
	local tween = TweenService:Create(
		highlight,
		TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ FillTransparency = 0.35 }
	)
	glowTween = tween
	tween:Play()
end

-- Keep ownership of the stir touch across gesture cleanup. Only the touch
-- which began the stroke can delay the handoff to Roblox's camera.
local stirFinger: InputObject? = nil
local readySeen = false
local revealUntil = 0
local waitingForRelease = false

local function resetShot()
	stirFinger = nil
	readySeen = false
	revealUntil = 0
	waitingForRelease = false
end

local function frameBrew(camp: Model, snap: Types.BrewSnapshot)
	local key = `{snap.mode}:{snap.station or ""}`
	local ready = snap.potionReady == true
	local completed = ready and not readySeen
	readySeen = ready
	if not ready or snap.mode ~= "arena" then
		revealUntil = 0
	end
	if completed and snap.mode == "arena" and CameraRig.reveal(camp) then
		revealUntil = os.clock() + 2.8
		viewKey = "potion"
	end
	if revealUntil > os.clock() then
		return
	end
	revealUntil = 0
	waitingForRelease = snap.mode == "arena" and stirFinger ~= nil
	if waitingForRelease then
		if not ready and viewKey == "potion" then
			CameraRig.aim(camp, "stir", nil)
			viewKey = "held"
		end
		return
	end
	if key ~= viewKey then
		viewKey = key
		CameraRig.aim(camp, snap.mode, snap.station)
	end
end

local function releaseStir()
	stirFinger = nil
	-- Let the touch-end event reach the default camera before returning control.
	task.defer(function()
		local camp, snap = activeCamp, last
		if waitingForRelease and camp and snap and snap.active and snap.camp == camp then
			frameBrew(camp, snap)
		end
	end)
end

local function leaveCamp()
	resetShot()
	StationMotion.clearSteep()
	if stopKnife then
		stopKnife()
		stopKnife = nil
	end
	setGlow(nil, nil)
	stopCurrentGesture()
	setControlsLocked(false)
	ProximityPromptService.Enabled = true
	CameraRig.exit()
	local camp = activeCamp
	if camp then
		local roof = camp:FindFirstChild("Pack01_Arena")
		roof = roof and roof:FindFirstChild("Awning")
		roof = roof and roof:FindFirstChild("RoofFade")
		if roof then
			for _, p in roof:GetDescendants() do
				if p:IsA("BasePart") then
					p.LocalTransparencyModifier = 0
				end
			end
		end
	end
	activeCamp = nil
	viewKey = ""
	hud:setVisible(false)
end

local function enterCamp(camp: Model)
	activeCamp = camp
	CameraRig.enter()
	hud:setVisible(true)
	-- Fade the canopy so the overhead camera can see the stations.
	local roof = camp:FindFirstChild("Pack01_Arena")
	roof = roof and roof:FindFirstChild("Awning")
	roof = roof and roof:FindFirstChild("RoofFade")
	if roof then
		for _, p in roof:GetDescendants() do
			if p:IsA("BasePart") then
				p.LocalTransparencyModifier = 1
			end
		end
	end
end

-- The guided first order (Granny's potion): one entry per stage. `step` counts
-- from 1 of STEP_COUNT; `explain` says what is about to happen so the player is
-- never surprised by the next screen. `icon` sits in the glow over the target.
-- Stages missing here show only the arrow (the minigames explain themselves).
local STEP_COUNT = 6
local directions: { [string]: { step: number, title: string, explain: string, icon: string } } = {
	start = {
		step = 1,
		title = "Brew Granny's potion",
		explain = "Tap the glowing cauldron and choose Healing I.",
		icon = "🧪",
	},
	choose = {
		step = 1,
		title = "Choose Healing I",
		explain = "Tap it. This potion needs just one ingredient.",
		icon = "🧪",
	},
	cupboard = {
		step = 2,
		title = "Fetch an ingredient",
		explain = "Open the glowing cupboard and take a Coppercarrot.",
		icon = "🥕",
	},
	pick = {
		step = 2,
		title = "Take a Coppercarrot",
		explain = "Tap it. You carry it to the chopping board next.",
		icon = "🥕",
	},
	chop = {
		step = 3,
		title = "Prepare it",
		explain = "Take it to the glowing chopping board. Cut in time with the beat: neat cuts make a better potion.",
		icon = "🔪",
	},
	add = {
		step = 4,
		title = "Into the cauldron",
		explain = "Drop the prepared Coppercarrot into the glowing cauldron.",
		icon = "🥘",
	},
	stir = {
		step = 5,
		title = "Stir and watch the heat",
		explain = "Use the cauldron, then stir steadily. Set the heat dial into the gold zone and keep it there.",
		icon = "🥄",
	},
	collect = {
		step = 6,
		title = "Bottle it up",
		explain = "It's ready! Tap the glowing cauldron to collect your potion. More stars, more gold.",
		icon = "🍶",
	},
}
local function guideUI(parent: PlayerGui)
	local layer = Instance.new("ScreenGui")
	layer.Name = "FirstOrder"
	layer.ResetOnSpawn = false
	layer.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	layer.DisplayOrder = 26
	layer.Enabled = false
	layer.Parent = parent
	local gold = Color3.fromRGB(255, 211, 106)
	local plum = Color3.fromRGB(51, 31, 71)
	local label = Instance.new("TextLabel")
	label.Name = "Request"
	label.BackgroundColor3 = plum
	label.TextColor3 = Color3.fromRGB(255, 244, 213)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.TextWrapped = true
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.fromScale(0.5, 0.88)
	label.Parent = layer
	Instance.new("UICorner", label).CornerRadius = UDim.new(0, 14)
	local rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = gold
	rim.Thickness = 2
	rim.Parent = label
	local skip = Instance.new("TextButton")
	skip.Name = "Skip"
	skip.Size = UDim2.fromOffset(86, 44)
	skip.Position = UDim2.new(0.5, 0, 1, 2)
	skip.AnchorPoint = Vector2.new(0.5, 0)
	skip.Font = Enum.Font.GothamBold
	skip.TextSize = 15
	skip.Text = "Skip intro"
	skip.TextColor3 = Color3.new(1, 1, 1)
	skip.TextStrokeTransparency = 0.18
	skip.BackgroundTransparency = 1
	skip.Parent = label
	skip.Activated:Connect(function()
		fire("skipIntro")
	end)
	local arrow = Instance.new("Frame")
	arrow.Name = "Pointer"
	arrow.BackgroundTransparency = 1
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(38, 38)
	arrow.Parent = layer
	for _, v in { { 18, 19, 32, 0 }, { 27, 13, 21, 45 }, { 27, 25, 21, -45 } } do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromOffset(v[1], v[2])
		line.Size = UDim2.fromOffset(v[3], 8)
		line.Rotation = v[4]
		line.BackgroundColor3 = gold
		line.Parent = arrow
		Instance.new("UICorner", line).CornerRadius = UDim.new(1, 0)
		local border = Instance.new("UIStroke")
		border.Parent = line
		border.Color = plum
		border.Thickness = 1.7
	end
	-- A glowing icon over the station to use next, with a chat bubble from Granny.
	-- Client-only: an invisible anchor part carries both billboards.
	local anchor = Instance.new("Part")
	anchor.Name = "GuideAnchor"
	anchor.Anchored = true
	anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = false, false, false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Parent = workspace
	local glowGui = Instance.new("BillboardGui")
	glowGui.Name = "GuideGlow"
	-- One billboard holds the bubble (top), its tail and the glow (centre), so the
	-- bubble always sits above the glow and never covers it. The lower half is empty.
	glowGui.Size = UDim2.fromOffset(250, 348)
	glowGui.AlwaysOnTop = true
	glowGui.MaxDistance = 400
	glowGui.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	glowGui.Adornee = anchor
	glowGui.Enabled = false
	glowGui.Parent = parent
	local halo = Instance.new("Frame")
	halo.AnchorPoint = Vector2.new(0.5, 0.5)
	halo.Position = UDim2.fromScale(0.5, 0.5)
	halo.Size = UDim2.fromOffset(96, 96)
	halo.BackgroundColor3 = gold
	halo.BackgroundTransparency = 0.55
	halo.Parent = glowGui
	Instance.new("UICorner", halo).CornerRadius = UDim.new(1, 0)
	local core = Instance.new("TextLabel")
	core.AnchorPoint = Vector2.new(0.5, 0.5)
	core.Position = UDim2.fromScale(0.5, 0.5)
	core.Size = UDim2.fromOffset(65, 65)
	core.BackgroundColor3 = Color3.fromRGB(255, 241, 203)
	core.TextSize = 32
	core.Text = ""
	core.Parent = glowGui
	Instance.new("UICorner", core).CornerRadius = UDim.new(1, 0)
	local coreRim = Instance.new("UIStroke")
	coreRim.Color = gold
	coreRim.Thickness = 3
	coreRim.Parent = core
	local bubble = glowGui
	local speech = Instance.new("TextLabel")
	speech.AnchorPoint = Vector2.new(0.5, 0)
	speech.Position = UDim2.fromOffset(125, 0)
	speech.Size = UDim2.fromOffset(250, 108)
	speech.BackgroundColor3 = Color3.fromRGB(255, 241, 203)
	speech.TextColor3 = plum
	speech.Font = Enum.Font.GothamBold
	speech.TextSize = 15
	speech.TextWrapped = true
	speech.RichText = true
	speech.Parent = glowGui
	local speechPad = Instance.new("UIPadding")
	speechPad.PaddingLeft, speechPad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
	speechPad.Parent = speech
	rim:Clone().Parent = speech
	Instance.new("UICorner", speech).CornerRadius = UDim.new(0, 13)
	local tail = Instance.new("TextLabel")
	tail.AnchorPoint = Vector2.new(0.5, 0)
	tail.Position = UDim2.fromOffset(125, 106)
	tail.Size = UDim2.fromOffset(24, 18)
	tail.BackgroundTransparency = 1
	tail.Text = "▼"
	tail.TextSize = 20
	tail.TextColor3 = Color3.fromRGB(255, 241, 203)
	tail.Parent = glowGui
	return function()
		local snap = last
		local stage = snap and snap.guide
		local camera = workspace.CurrentCamera
		if not snap or not stage or not camera then
			if layer.Enabled then
				layer.Enabled = false
			end
			glowGui.Enabled = false
			bubble.Enabled = false
			return
		end
		local size = layer.AbsoluteSize
		if size.X < 80 or size.Y < 80 then
			return
		end
		-- One tip at a time: stay quiet while Granny's opening message is up.
		local intro = parent:FindFirstChild("IntroGui")
		if intro and intro:IsA("ScreenGui") and intro.Enabled then
			layer.Enabled = false
			glowGui.Enabled = false
			bubble.Enabled = false
			return
		end
		layer.Enabled = true
		local message = directions[stage]
		-- The glow and Granny's chat bubble stand over a station in the camp; the
		-- bottom label covers screens with no station (the recipe list, the cupboard)
		-- and stations that are off screen.
		local worldShown = false
		if message and snap.guideAt and stage ~= "choose" and stage ~= "pick" and snap.active then
			local _, inView = camera:WorldToViewportPoint(snap.guideAt)
			worldShown = inView
		end
		glowGui.Enabled = worldShown
		bubble.Enabled = worldShown
		if worldShown and message and snap.guideAt then
			anchor.Position = snap.guideAt
			core.Text = message.icon
			speech.Text = string.format(
				'<font color="#9a6a10">Step %d of %d</font>\n%s\n%s',
				message.step,
				STEP_COUNT,
				message.title,
				message.explain
			)
			local beat = math.sin(os.clock() * 4)
			halo.Size = UDim2.fromOffset(83 + 13 * beat, 83 + 13 * beat)
			halo.BackgroundTransparency = 0.55 + 0.15 * beat
		end
		-- The cupboard lists its own hint ("Collect ... from the cupboard") and the
		-- arrow points at the ingredient, so no second tip there. At the start only
		-- the Skip button stays under the bubble. The recipe list's tip goes to the
		-- top of the screen so it never covers the list.
		local compact = worldShown and stage == "start"
		label.Visible = message ~= nil and stage ~= "pick" and (not worldShown or compact)
		label.BackgroundTransparency = if compact then 1 else 0
		rim.Enabled = not compact
		if message then
			label.RichText = true
			label.Text = string.format(
				'<font color="#ffd36a">Step %d of %d · %s</font>\n%s',
				message.step,
				STEP_COUNT,
				message.title,
				message.explain
			)
			label.Size = UDim2.fromOffset(math.min(400, size.X * 0.6), 58)
			label.Position = if stage == "choose"
				then UDim2.new(0.5, 0, 0, 100)
				else UDim2.new(0.5, 0, 1, if stage == "start" then -48 else -66)
			if compact then
				label.Text = ""
				label.Size = UDim2.fromOffset(86, 0)
			end
			skip.Visible = stage == "start" and snap.active
		end
		local pulse = 4 * math.sin(os.clock() * 5)
		local pos: Vector2
		local angle = 0
		arrow.Visible = false
		if stage == "choose" or stage == "pick" then
			local row: GuiObject? = if stage == "pick"
				then hud.cupboardTiles:FindFirstChild("coppercarrot") :: GuiObject?
				else hud.recipePicker.list:FindFirstChildWhichIsA("TextButton")
			if not row or not row.Visible then
				return
			end
			pos = row.AbsolutePosition + Vector2.new(row.AbsoluteSize.X * 0.5, -25 - pulse)
			angle = 90
			if stage == "choose" then
				pos = row.AbsolutePosition
					+ Vector2.new(row.AbsoluteSize.X - 36 + pulse, row.AbsoluteSize.Y * 0.5)
				angle = 180
			end
		elseif worldShown then
			return -- the glow over the station already points at it
		elseif snap.guideAt then
			local target = camera:WorldToScreenPoint(snap.guideAt + Vector3.new(0, 2, 0))
			local center = size * 0.5
			pos = Vector2.new(target.X, target.Y)
			local d = pos - center
			if
				target.Z <= 0
				or pos.X < 30
				or pos.X > size.X - 30
				or pos.Y < 54
				or pos.Y > size.Y - 30
			then
				if target.Z <= 0 then
					d = Vector2.new(-d.X, math.abs(d.Y) + 1)
				end
				local dir = if d.Magnitude > 0.01 then d.Unit else Vector2.yAxis
				pos = center
					+ dir
						* (math.min(
							(center.X - 30) / math.max(0.001, math.abs(dir.X)),
							(center.Y - 30) / math.max(0.001, math.abs(dir.Y))
						) + pulse)
				angle = math.deg(math.atan2(dir.Y, dir.X))
			else
				pos -= Vector2.new(0, 30 + pulse)
				angle = 90
			end
		else
			return
		end
		arrow.Position =
			UDim2.fromOffset(math.clamp(pos.X, 22, size.X - 22), math.clamp(pos.Y, 22, size.Y - 22))
		arrow.Rotation = angle
		arrow.Visible = true
	end
end

local function onState(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local snap = payload :: Types.BrewSnapshot
	last = snap
	updateBrewPrompts(snap)

	local camp = snap.camp
	if not snap.active or not camp or not camp.Parent then
		if activeCamp then
			leaveCamp()
		end
		return
	end
	if activeCamp ~= camp then
		if activeCamp then
			leaveCamp()
		end
		enterCamp(camp)
	end

	DebugState.mode = if snap.active
		then `{snap.mode}{if snap.station then ":" .. snap.station else ""}`
		else "outside"
	frameBrew(camp, snap)
	setControlsLocked(snap.mode ~= "arena" or snap.recipeMenuOpen)
	ProximityPromptService.Enabled = snap.mode == "arena" and not snap.recipeMenuOpen

	if snap.recipe then
		DebugState.serverStir = snap.recipe.stirSpeed
	end

	setGlow(camp, snap.nextStation)
	hud:render(snap)
	StationMotion.syncSteep(camp, snap)
	syncGesture(snap)
end

local readyLabel: TextLabel? = nil
local lastCue = ""
local goTime = 0
local function countdown(snap: Types.BrewSnapshot?)
	local cue = ""
	if snap and snap.active and snap.mode == "prep" and snap.prepGo and snap.prepGo > 0 then
		local left = snap.prepGo - Workspace:GetServerTimeNow()
		cue = if left > 0.6
			then "Ready"
			elseif left > 0 then "Set"
			elseif left > -0.36 then "Go!"
			else ""
		if left <= 0 and goTime ~= snap.prepGo then
			goTime = snap.prepGo
			hud:render(snap)
			syncGesture(snap)
		end
	end
	if lastCue == cue then
		return
	end
	lastCue = cue
	local badge = readyLabel
	if not badge then
		badge = Instance.new("TextLabel")
		badge.Name = "ReadySetGo"
		badge.AnchorPoint = Vector2.new(0.5, 0.5)
		badge.Position = UDim2.fromScale(0.5, 0.39)
		badge.BackgroundColor3 = Color3.fromRGB(58, 34, 78)
		badge.BackgroundTransparency = 0.08
		badge.TextSize = 29
		badge.Font = Enum.Font.FredokaOne
		badge.ZIndex = 45
		Instance.new("UICorner", badge).CornerRadius = UDim.new(0.5, 0)
		local border = Instance.new("UIStroke")
		border.Parent = badge
		border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		border.Color = Color3.fromRGB(240, 191, 102)
		border.Thickness = 2
		badge.Parent = hud.topGui
		readyLabel = badge
	end
	badge.Visible = cue ~= ""
	if badge.Visible then
		badge.Text = cue
		badge.TextColor3 = if cue == "Go!"
			then Color3.fromRGB(151, 255, 180)
			else Color3.fromRGB(255, 232, 175)
		badge.Size = UDim2.fromOffset(126, 43)
		TweenService:Create(
			badge,
			TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Size = UDim2.fromOffset(148, 50) }
		):Play()
	end
end

function BrewingController.init()
	for i, id in Config.Input.StirMethods do
		if id == Config.Input.DefaultStirMethod then
			stirMethodIndex = i
		end
	end
	for i, view in Config.Camera.Views do
		if view == Config.Camera.DefaultView then
			viewIndex = i
		end
	end
end

function BrewingController.start()
	actionRemote = Net.waitFor("BrewAction")

	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	hud = BrewHUD.new(playerGui, {
		onSelectRecipe = function(recipeId: string)
			fire("selectRecipe", recipeId)
		end,
		onPick = function(ingredientId: string)
			fire("pick", ingredientId)
		end,
		onCloseCupboard = function()
			fire("closeCupboard")
		end,
		onDial = function(value: number)
			fire("dial", value)
		end,
		onBack = function()
			fire("back")
		end,
		onChop = chop,
		onTrace = function(packet, grade)
			if activeCamp then
				if stopKnife then
					stopKnife()
				end
				stopKnife = StationMotion.chop(activeCamp, grade)
			end
			fire("chop", packet)
		end,
		onPluck = function(roundId: number, index: number)
			fire("pluck", { roundId = roundId, index = index })
		end,
		onCloseRecipeMenu = function()
			fire("closeRecipeMenu")
		end,
		onToggleSound = function()
			Feedback.setSound(not Feedback.soundEnabled())
		end,
		onToggleVibration = function()
			Feedback.setVibration(not Feedback.vibrationEnabled())
			Feedback.haptic("tick") -- feel it when switching on
		end,
		onCycleView = function()
			viewIndex = viewIndex % #Config.Camera.Views + 1
			local view = Config.Camera.Views[viewIndex]
			CameraRig.setView(view)
			hud:setViewLabel(view)
			local snap = last
			local camp = activeCamp
			if snap and camp then
				CameraRig.aim(camp, snap.mode, snap.station)
			end
		end,
		onCycleStir = function()
			stirMethodIndex = stirMethodIndex % #Config.Input.StirMethods + 1
			local method = StirMethods.get(currentMethodId())
			hud:setStirMethodLabel(if method then method.label else currentMethodId())
			syncGesture(last)
		end,
	})
	Feedback.changed:Connect(function()
		hud:setFeedbackLabels(Feedback.soundEnabled(), Feedback.vibrationEnabled())
	end)
	local method = StirMethods.get(currentMethodId())
	hud:setStirMethodLabel(if method then method.label else currentMethodId())
	hud:setViewLabel(CameraRig.view())

	-- Every frame: flush batched strokes, and while stirring redraw the speed
	-- gauge from the local measurement.
	local guideFrame = guideUI(playerGui)
	RunService.Heartbeat:Connect(function()
		countdown(last)
		guideFrame()
		local camp, snap = activeCamp, last
		if
			revealUntil > 0
			and os.clock() >= revealUntil
			and camp
			and snap
			and snap.camp == camp
			and snap.active
		then
			frameBrew(camp, snap)
		end
		if
			stirFinger
			and (
				stirFinger.UserInputState == Enum.UserInputState.End
				or stirFinger.UserInputState == Enum.UserInputState.Cancel
			)
		then
			releaseStir()
		end
	end)
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if now - lastFlush >= Config.Network.StrokeFlushInterval then
			lastFlush = now
			local function flush(verb: Types.BrewVerb, count: number)
				local remaining = count
				while remaining > 0 do
					local batch = math.min(remaining, Config.Network.MaxStrokesPerMessage)
					fire(verb, batch)
					remaining -= batch
				end
			end
			flush("stir", pendingStrokes.stir)
			pendingStrokes.stir = 0
		end
		local snap = last
		if not snap or not snap.active or not snap.recipe then
			return
		end
		local speed = localSpeed:measure(now)
		DebugState.predictedStir = speed
		if snap.mode == "stir" then
			hud:showStir(speed)
		end
	end)

	-- Keyboard shortcut for chopping on desktop.
	UserInputService.InputEnded:Connect(function(input)
		if input == stirFinger then
			releaseStir()
		end
	end)
	UserInputService.WindowFocusReleased:Connect(releaseStir)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local snap = last
		if processed or not snap then
			return
		end
		if
			not stirFinger
			and activeCamp
			and snap.mode == "stir"
			and input.UserInputType == Enum.UserInputType.Touch
		then
			stirFinger = input
		end
		if
			input.KeyCode == Enum.KeyCode.Space
			and snap.mode == "prep"
			and snap.station == "grind"
		then
			chop()
		end
	end)

	local camps = Workspace:WaitForChild("Camps")
	for _, d in camps:GetDescendants() do
		filterPrompt(d)
	end
	camps.DescendantAdded:Connect(filterPrompt)

	player.CharacterRemoving:Connect(function()
		if activeCamp then
			leaveCamp()
		end
	end)

	Net.waitFor("BrewState").OnClientEvent:Connect(onState)
	fire("hello")
end

return BrewingController
