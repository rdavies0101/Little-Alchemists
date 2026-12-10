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
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local StirSpeed = require(ReplicatedStorage.Shared.Brewing.StirSpeed)
local Types = require(ReplicatedStorage.Shared.Types)

local BrewHUD = require(script.Parent.Parent.Brewing.BrewHUD)
local CameraRig = require(script.Parent.Parent.Brewing.CameraRig)
local CrushPad = require(script.Parent.Parent.Brewing.CrushPad)
local DebugState = require(script.Parent.Parent.Brewing.DebugState)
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
	if not snap or snap.mode ~= "prep" or snap.station ~= "chop" then
		return
	end
	local now = Workspace:GetServerTimeNow()
	hud:chopTap(now)
	fire("chop", now)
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
		elseif snap.mode == "prep" and snap.station == "grind" then
			verb = "crush"
		end
	end
	if verb == "crush" and snap then
		local key = `crush:{snap.crushPattern}`
		if key == gestureKey then
			return
		end
		stopCurrentGesture()
		stopGesture = CrushPad.start(
			hud.gestureLayer,
			hud.scales,
			snap.crushPattern,
			function(report: CrushPad.Report)
				fire("crush", report)
			end
		)
		gestureKey = key
		DebugState.gesture = key
		return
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

-- Only show prompts on the local player's own camp.
local function filterPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		local owner = prompt:GetAttribute("OwnerUserId")
		if owner ~= nil and owner ~= player.UserId then
			prompt.Enabled = false
		end
	end
end

-- Station glow: a pulsing highlight on the station the player needs next.
local STATION_MODELS: { [string]: string } = {
	cauldron = "Cauldron",
	wood = "WoodRack",
	sand = "SandPile",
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

local function leaveCamp()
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

local function onState(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local snap = payload :: Types.BrewSnapshot
	last = snap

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
	local key = `{snap.mode}:{snap.station or ""}`
	if key ~= viewKey then
		viewKey = key
		CameraRig.aim(camp, snap.mode, snap.station)
		setControlsLocked(snap.mode ~= "arena")
		-- Station prompts only make sense while walking around the camp.
		ProximityPromptService.Enabled = snap.mode == "arena"
	end

	if snap.recipe then
		DebugState.serverStir = snap.recipe.stirSpeed
	end

	setGlow(camp, snap.nextStation)
	hud:render(snap)
	syncGesture(snap)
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

	local choices: { BrewHUD.RecipeChoice } = {}
	for _, recipe in Recipes.list do
		local needs: { [string]: number } = {}
		for _, step in recipe.steps do
			needs[step.ingredientId] = (needs[step.ingredientId] or 0) + 1
		end
		table.insert(
			choices,
			{ id = recipe.id, name = recipe.name, steps = #recipe.steps, needs = needs }
		)
	end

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
		onPickLog = function(fuelId: string)
			fire("pickLog", fuelId)
		end,
		onCloseWood = function()
			fire("closeWood")
		end,
		onBack = function()
			fire("back")
		end,
		onChop = chop,
		onLeave = function()
			fire("leaveCamp")
		end,
		onStay = function()
			fire("stayCamp")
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
	}, choices)
	Feedback.changed:Connect(function()
		hud:setFeedbackLabels(Feedback.soundEnabled(), Feedback.vibrationEnabled())
	end)
	local method = StirMethods.get(currentMethodId())
	hud:setStirMethodLabel(if method then method.label else currentMethodId())
	hud:setViewLabel(CameraRig.view())

	-- Every frame: flush batched strokes, and while stirring redraw the speed
	-- gauge from the local measurement.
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
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local snap = last
		if processed or not snap then
			return
		end
		if
			input.KeyCode == Enum.KeyCode.Space
			and snap.mode == "prep"
			and snap.station == "chop"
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
