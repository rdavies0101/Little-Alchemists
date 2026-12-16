--!strict
-- Bottom-right action buttons, mobile first:
--   * one big context button where the jump button used to be. It shows the
--     nearest thing you can use (station, dispenser, customer...) and uses it;
--     with nothing nearby it jumps.
--   * Jump during interactions, Sprint and a separate broom toggle.
-- ProximityPrompts keep doing the work (the server validates every trigger);
-- this only replaces their default pop-ups with the one button. Keyboard keys
-- still work: E / R for prompts, Space jump, Shift sprint, Q broom.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local art: any = require(ReplicatedStorage.Shared.Ui.EnchantedImageIds)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local _ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)

local player = Players.LocalPlayer

local ActionButtonsController = {}

local COLORS = {
	cream = Color3.fromRGB(251, 231, 192),
	ink = Color3.fromRGB(65, 39, 35),
	plum = Color3.fromRGB(60, 43, 58),
	gold = Color3.fromRGB(200, 155, 83),
	purple = Color3.fromRGB(169, 116, 214),
	green = Color3.fromRGB(143, 196, 94),
	white = Color3.fromRGB(255, 248, 232),
}
local PRESS = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SETTLE = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- Icon per prompt (prompt name, or Brew_<station>).
local ICONS: { [string]: string } = {
	Brew_cauldron = "🧪",
	Brew_fire = "🔥",
	Brew_cupboard = "🌿",
	Brew_chop = "🔪",
	Brew_grind = "🥣",
	Brew_infuse = "🫙",
	Brew_bin = "🗑️",
	Brew_exit = "🚪",
	Take = "🧴",
	Dispenser = "🧴",
	PutBack = "↩️",
	Sell = "💰",
	Deliver = "📦",
	DeliveryBoard = "📋",
	LandmarkBoard = "📋",
	VipServe = "👑",
	Gather = "🌿",
	Wholesaler = "🛒",
	Upgrades = "⚒️",
	PremiumShop = "💎",
}
-- Prompts that only ever appear on the small pill above the main button, so
-- tapping the main button repeatedly keeps doing the main action (Take).
local SECONDARY_ONLY: { [string]: boolean } = {
	PutBack = true,
}
local JUMP_ICON = "⤴️"
local DEFAULT_ICON = "✋"

type RoundButton = {
	button: TextButton,
	icon: TextLabel,
	caption: TextLabel,
	fill: Frame, -- hold progress / cooldown overlay
}

local gui: ScreenGui
local main: RoundButton
local secondary: TextButton
local extraJump: TextButton
local sprintButton: RoundButton
local broomButton: RoundButton
local moveRemote: RemoteEvent

local shown: { [ProximityPrompt]: boolean } = {}
local primary: ProximityPrompt? = nil
local alternate: ProximityPrompt? = nil
local holding: ProximityPrompt? = nil
local sprinting = false
local shiftHeld = false
local function round(
	parent: Instance,
	name: string,
	size: number,
	center: Vector2,
	captionText: string
): RoundButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = ""
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.new(1, center.X, 1, center.Y)
	b.Size = UDim2.fromOffset(size, size)
	b.BackgroundColor3 = COLORS.plum
	b.BackgroundTransparency = 0.15
	b.AutoButtonColor = false
	b.BorderSizePixel = 0
	b.Parent = parent
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = b
	local s = Instance.new("UIStroke")
	s.Color = COLORS.gold
	s.Thickness = 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = b

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.fromScale(1, 0)
	fill.BackgroundColor3 = COLORS.white
	fill.BackgroundTransparency = 0.6
	fill.BorderSizePixel = 0
	fill.Parent = b
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(1, 0)
	fc.Parent = fill

	local icon = Instance.new("TextLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.Size = UDim2.fromScale(1, 0.62)
	icon.Position = UDim2.fromScale(0, 0.06)
	icon.TextScaled = true
	icon.Font = Enum.Font.FredokaOne
	icon.TextColor3 = COLORS.white
	icon.Text = ""
	icon.Parent = b

	local caption = Instance.new("TextLabel")
	caption.Name = "Caption"
	caption.BackgroundTransparency = 1
	caption.AnchorPoint = Vector2.new(0.5, 0)
	caption.Position = UDim2.fromScale(0.5, 0.64)
	caption.Size = UDim2.fromScale(0.9, 0.26)
	caption.TextScaled = true
	caption.Font = Enum.Font.FredokaOne
	caption.TextColor3 = COLORS.cream
	caption.Text = captionText
	caption.Parent = b

	local glyph = Instance.new("ImageLabel")
	glyph.Name = "ActionGlyph"
	glyph.Size = icon.Size
	glyph.Position = icon.Position
	glyph.ScaleType = Enum.ScaleType.Fit
	glyph.BackgroundTransparency = 1
	glyph.Parent = b
	local function chooseImage()
		local k = if name == "Broom"
			then "GlyphBroom"
			elseif icon.Text == ICONS.Brew_cauldron then "GlyphBrew"
			elseif icon.Text == DEFAULT_ICON then "GlyphInteract"
			else ""
		local id = art[k]
		glyph.Visible = id ~= nil and id ~= ""
		icon.Visible = not glyph.Visible
		glyph.Image = id or ""
	end
	icon:GetPropertyChangedSignal("Text"):Connect(chooseImage)
	chooseImage()
	local scale = Instance.new("UIScale")
	scale.Parent = b
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, PRESS, { Scale = 0.9 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, SETTLE, { Scale = 1 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, SETTLE, { Scale = 1 }):Play()
	end)
	return { button = b, icon = icon, caption = caption, fill = fill }
end

-- Character helpers -------------------------------------------------------------

local function humanoid(): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function rootPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local function jump()
	local h = humanoid()
	if h and h.Health > 0 then
		h.Jump = true
	end
end

local function applySpeed()
	local h = humanoid()
	if h then
		local fast = sprinting or shiftHeld
		h.WalkSpeed = if player:GetAttribute("RidingBroom")
			then Config.Movement.BroomSpeed
			elseif fast then Config.Movement.SprintSpeed
			else Config.Movement.WalkSpeed
	end
	sprintButton.button.BackgroundColor3 = if sprinting then COLORS.green else COLORS.plum
end

local function toggleRide()
	moveRemote:FireServer("broom")
end

-- Prompts --------------------------------------------------------------------

local function promptPosition(prompt: ProximityPrompt): Vector3?
	local parent = prompt.Parent
	if parent and parent:IsA("BasePart") then
		return parent.Position
	elseif parent and parent:IsA("Attachment") then
		return parent.WorldPosition
	elseif parent and parent:IsA("Model") then
		return parent:GetPivot().Position
	end
	return nil
end

local function usePromptStyle(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Style = Enum.ProximityPromptStyle.Custom
	end
end

local function iconFor(prompt: ProximityPrompt): string
	return ICONS[prompt.Name] or DEFAULT_ICON
end

local function endHold()
	local prompt = holding
	holding = nil
	if prompt and prompt.Parent then
		prompt:InputHoldEnd()
	end
	main.fill.Size = UDim2.fromScale(1, 0)
end

local function beginHold(prompt: ProximityPrompt)
	endHold()
	holding = prompt
	prompt:InputHoldBegin()
	if prompt.HoldDuration > 0 then
		main.fill.Size = UDim2.fromScale(1, 0)
		TweenService:Create(
			main.fill,
			TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear),
			{ Size = UDim2.fromScale(1, 1) }
		):Play()
	end
end

-- Nearest shown main prompt, and another shown on the same object (e.g. Put
-- back), which only ever goes on the small pill.
local function choosePrompts()
	local here = rootPosition()
	local best: ProximityPrompt? = nil
	local bestDistance = math.huge
	for prompt in shown do
		if prompt.Parent == nil or not prompt.Enabled then
			shown[prompt] = nil
			continue
		end
		if SECONDARY_ONLY[prompt.Name] then
			continue
		end
		local at = promptPosition(prompt)
		local d = if here and at then (at - here).Magnitude else 0
		if d < bestDistance then
			best, bestDistance = prompt, d
		end
	end
	local other: ProximityPrompt? = nil
	if best then
		for prompt in shown do
			if prompt ~= best and prompt.Parent == best.Parent then
				other = prompt
				break
			end
		end
	end
	primary, alternate = best, other
end

local function render()
	choosePrompts()
	local prompt = primary
	if prompt then
		main.icon.Text = iconFor(prompt)
		main.caption.Text = prompt.ActionText
		main.button.BackgroundColor3 = COLORS.purple
	else
		main.icon.Text = JUMP_ICON
		main.caption.Text = "Jump"
		main.button.BackgroundColor3 = COLORS.plum
	end
	extraJump.Visible = prompt ~= nil
	local other = alternate
	secondary.Visible = other ~= nil
	if other then
		secondary.Text = `{iconFor(other)} {other.ActionText}`
	end
end

-- Hide Roblox's own touch jump button: our cluster replaces it.
local function hideTouchJump()
	local pg = player:WaitForChild("PlayerGui")
	local function watch(o: Instance)
		if
			o.Name ~= "JumpButton"
			or not o:IsA("GuiObject")
			or not o:FindFirstAncestor("TouchGui")
		then
			return
		end
		local function update()
			if o.Visible then
				o.Visible = false
			end
		end
		o:GetPropertyChangedSignal("Visible"):Connect(update)
		update()
	end
	pg.DescendantAdded:Connect(watch)
	for _, o in pg:GetDescendants() do
		watch(o)
	end
end

function ActionButtonsController.start()
	moveRemote = Net.waitFor("MoveAction")

	gui = Instance.new("ScreenGui")
	gui.Name = "ActionButtons"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.DisplayOrder = 12

	-- Everything sits in one corner group so a single UIScale sizes it.
	local cluster = Instance.new("Frame")
	cluster.Name = "Cluster"
	cluster.AnchorPoint = Vector2.new(0, 1)
	cluster.Position = UDim2.fromScale(1, 1)
	cluster.Size = UDim2.fromOffset(216, 158)
	cluster.BackgroundTransparency = 1
	cluster.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = cluster

	main = round(cluster, "Interact", 86, Vector2.new(-49, -49), "Jump")
	main.caption.TextColor3 = COLORS.white
	local jumpButton = round(cluster, "Jump", 54, Vector2.new(-133, -34), "Jump")
	extraJump = jumpButton.button
	extraJump.Visible = false
	jumpButton.icon.Text = JUMP_ICON
	sprintButton = round(cluster, "Sprint", 58, Vector2.new(-135, -102), "Sprint")
	sprintButton.icon.Text = "👟"
	broomButton = round(cluster, "Broom", 58, Vector2.zero, "Broom")
	broomButton.button.Position = UDim2.new(0, 40, 1, -130)
	broomButton.icon.Text = "🧹"
	local function syncRide()
		local mounted = player:GetAttribute("RidingBroom")
		broomButton.caption.Text = if mounted then "Land" else "Broom"
		broomButton.button.BackgroundColor3 = if mounted then COLORS.green else COLORS.plum
		sprintButton.button.Visible = not mounted
		applySpeed()
	end
	-- While on the broom the legs are posed by IK, so the default Animate script
	-- (run, jump, fall) must not play. Pause it and stop its tracks; restore on land.
	local pausedAnimate: LocalScript? = nil
	local function setBroomAnimations(mounted: boolean)
		local character = player.Character
		if not character then
			return
		end
		local animate = character:FindFirstChild("Animate")
		if mounted then
			if animate and animate:IsA("LocalScript") and not animate.Disabled then
				animate.Disabled = true
				pausedAnimate = animate
			end
		elseif pausedAnimate then
			pausedAnimate.Disabled = false
			pausedAnimate = nil
		end
	end
	local function stopLocomotionTracks()
		local h = humanoid()
		local animator = h and h:FindFirstChildOfClass("Animator")
		if not animator then
			return
		end
		for _, track in animator:GetPlayingAnimationTracks() do
			if
				track.Priority ~= Enum.AnimationPriority.Action
				and track.Priority ~= Enum.AnimationPriority.Action2
				and track.Priority ~= Enum.AnimationPriority.Action3
				and track.Priority ~= Enum.AnimationPriority.Action4
			then
				track:Stop(0.1)
			end
		end
	end
	player:GetAttributeChangedSignal("RidingBroom"):Connect(function()
		setBroomAnimations(player:GetAttribute("RidingBroom") == true)
		syncRide()
	end)
	player.CharacterAdded:Connect(function()
		pausedAnimate = nil
	end)
	setBroomAnimations(player:GetAttribute("RidingBroom") == true)
	syncRide()
	local motion = require(game.ReplicatedStorage.Shared.BroomRideMotion)
	local states = setmetatable({}, { __mode = "k" })
	game:GetService("RunService").PreSimulation:Connect(function(dt)
		if player:GetAttribute("RidingBroom") then
			stopLocomotionTracks()
		end
		for _, rider in game.Players:GetPlayers() do
			-- Mute the default walking footsteps while on the broom (restored on land).
			local rootPart = rider.Character and rider.Character:FindFirstChild("HumanoidRootPart")
			local steps = rootPart and rootPart:FindFirstChild("Running")
			if steps and steps:IsA("Sound") then
				if rider:GetAttribute("RidingBroom") then
					if steps:GetAttribute("BaseVolume") == nil then
						steps:SetAttribute("BaseVolume", steps.Volume)
					end
					steps.Volume = 0
				elseif steps:GetAttribute("BaseVolume") ~= nil then
					steps.Volume = steps:GetAttribute("BaseVolume") :: number
					steps:SetAttribute("BaseVolume", nil)
				end
			end
			if not rider:GetAttribute("RidingBroom") then
				continue
			end
			local character = rider.Character
			local broom = character and character:FindFirstChild("TravelBroom")
			local root = broom and broom:FindFirstChild("BroomMountRoot")
			local weld = root and root:FindFirstChild("Saddle")
			if not weld or not weld:IsA("Weld") or not weld.Part0 then
				continue
			end
			local body = weld.Part0
			local speed = body.AssemblyLinearVelocity:Dot(body.CFrame.LookVector)
			local state = states[weld]
				or motion.new({ ReferenceSpeed = Config.Movement.BroomSpeed })
			states[weld] = state
			local tilt = motion.step(state, dt, body.CFrame, speed)
			weld.C0 = CFrame.new(0, -0.93 + 0.05 * math.sin(os.clock() * 3), 0) * tilt
			local trail = root and root:FindFirstChild("BroomCosmeticTrail")
			if trail and trail:IsA("Trail") then
				trail.Enabled = speed > 6
			end
		end
	end)

	secondary = Instance.new("TextButton")
	secondary.Name = "Secondary"
	secondary.AnchorPoint = Vector2.new(0.5, 0.5)
	secondary.Position = UDim2.new(1, -89, 1, -167)
	secondary.Size = UDim2.fromOffset(150, 54)
	secondary.BackgroundColor3 = COLORS.cream
	secondary.TextColor3 = COLORS.ink
	secondary.Font = Enum.Font.FredokaOne
	secondary.TextSize = 17
	secondary.BorderSizePixel = 0
	secondary.Visible = false
	secondary.Parent = cluster
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0, 12)
	sc.Parent = secondary
	local ss = Instance.new("UIStroke")
	ss.Color = COLORS.gold
	ss.Thickness = 2
	ss.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ss.Parent = secondary

	gui.Parent = player:WaitForChild("PlayerGui")

	local function fitActions()
		local w, h = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
		local portrait = w < h
		local compact = math.min(w, h) < 500
		local unit = math.clamp(math.min(w, h) / 535, 0.8, 1.05)
		scale.Scale = unit
		-- Action buttons live bottom-right (brew / interact is the big one under
		-- the thumb); the XP / skills badge sits bottom-left beside the stick.
		local rightPad = if UserInputService.TouchEnabled then 12 else 8
		cluster.Position = UDim2.new(
			1,
			-(216 * unit + rightPad),
			1,
			if portrait and UserInputService.TouchEnabled then -126 else -8
		)
		broomButton.button.Position = UDim2.new(0, 31, 1, -33)
		sprintButton.button.Position = UDim2.new(0, 96, 1, -33)
		main.button.Position = UDim2.new(0, 176, 1, -46)
		extraJump.Position = UDim2.new(0, 96, 1, -98)
		secondary.Position = UDim2.new(0, 88, 1, -151)
		if compact then
			secondary.TextSize = 16
		else
			secondary.TextSize = 17
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitActions)
	fitActions()

	-- Buttons.
	main.button.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.Touch
			and input.UserInputType ~= Enum.UserInputType.MouseButton1
		then
			return
		end
		local prompt = primary
		if prompt then
			beginHold(prompt)
		else
			jump()
		end
	end)
	main.button.InputEnded:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			endHold()
		end
	end)
	secondary.Activated:Connect(function()
		local prompt = alternate
		if prompt then
			prompt:InputHoldBegin()
			prompt:InputHoldEnd()
		end
	end)
	jumpButton.button.Activated:Connect(jump)
	sprintButton.button.Activated:Connect(function()
		sprinting = not sprinting
		applySpeed()
	end)
	broomButton.button.Activated:Connect(toggleRide)

	-- Keyboard: hold Shift to sprint, Q to ride.
	ContextActionService:BindAction("Sprint", function(_, state: Enum.UserInputState)
		shiftHeld = state == Enum.UserInputState.Begin
		applySpeed()
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
	ContextActionService:BindAction("Broom", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			toggleRide()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Q, Enum.KeyCode.ButtonY)

	-- Prompts use our button instead of their own pop-ups.
	for _, descendant in Workspace:GetDescendants() do
		usePromptStyle(descendant)
	end
	Workspace.DescendantAdded:Connect(usePromptStyle)
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		shown[prompt] = true
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		shown[prompt] = nil
		if holding == prompt then
			endHold()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if holding == prompt then
			main.fill.Size = UDim2.fromScale(1, 0)
		end
	end)

	-- The brewing minigames switch prompts off and lock movement: hide the
	-- whole cluster then.
	local function syncEnabled()
		gui.Enabled = ProximityPromptService.Enabled
		if not ProximityPromptService.Enabled then
			endHold()
			table.clear(shown)
		end
	end
	ProximityPromptService:GetPropertyChangedSignal("Enabled"):Connect(syncEnabled)
	syncEnabled()

	player.CharacterAdded:Connect(function()
		task.defer(applySpeed)
	end)
	applySpeed()
	hideTouchJump()

	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < 0.1 then
			return
		end
		accumulator = 0
		render()
	end)
end

return ActionButtonsController
