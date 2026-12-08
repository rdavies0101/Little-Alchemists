--!strict
-- Client side of personal brewing: renders server snapshots (HUD, camera,
-- movement lock) and turns input into requests. It never decides outcomes.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Types = require(ReplicatedStorage.Shared.Types)

local BrewHUD = require(script.Parent.Parent.Brewing.BrewHUD)
local CameraRig = require(script.Parent.Parent.Brewing.CameraRig)
local DebugState = require(script.Parent.Parent.Brewing.DebugState)
local StirMethods = require(script.Parent.Parent.Brewing.StirMethods)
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

local function fire(verb: Types.BrewVerb, arg: any?)
	if (verb == "stir" or verb == "grind") and typeof(arg) == "number" then
		DebugState.recordStrokes(arg)
	elseif verb == "chop" then
		DebugState.chopsSent += 1
	end
	actionRemote:FireServer(verb, arg)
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

-- Start the chosen stir method for stirring, or for grinding at the mortar.
local function syncGesture(snap: Types.BrewSnapshot?)
	local camp = activeCamp
	local verb: Types.BrewVerb? = nil
	if snap and camp and snap.active then
		if snap.mode == "stir" then
			verb = "stir"
		elseif snap.mode == "prep" and snap.station == "grind" then
			verb = "grind"
		end
	end
	local key = if verb then `{verb}:{currentMethodId()}` else ""
	if key == gestureKey then
		return
	end
	stopCurrentGesture()
	if not verb or not camp or not snap then
		return
	end
	local focus = CameraRig.focusFor(camp, snap.mode, snap.station)
	local method = StirMethods.get(currentMethodId())
	if not focus or not method then
		return
	end
	local strokeVerb: Types.BrewVerb = verb
	stopGesture = method.start({
		focus = focus,
		layer = hud.gestureLayer,
		onStrokes = function(count: number)
			fire(strokeVerb, math.clamp(math.floor(count), 1, Config.Network.MaxStrokesPerMessage))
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

local function leaveCamp()
	stopCurrentGesture()
	setControlsLocked(false)
	ProximityPromptService.Enabled = true
	local character = player.Character
	CameraRig.exit(character and character:FindFirstChildOfClass("Humanoid"))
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

	hud:render(snap)
	syncGesture(snap)
end

function BrewingController.init()
	for i, id in Config.Input.StirMethods do
		if id == Config.Input.DefaultStirMethod then
			stirMethodIndex = i
		end
	end
end

function BrewingController.start()
	actionRemote = Net.waitFor("BrewAction")

	local choices: { BrewHUD.RecipeChoice } = {}
	for _, recipe in Recipes.list do
		table.insert(choices, { id = recipe.id, name = recipe.name, steps = #recipe.steps })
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
		onReturnItem = function()
			fire("returnItem")
		end,
		onBack = function()
			fire("back")
		end,
		onChop = function()
			fire("chop")
		end,
		onCycleStir = function()
			stirMethodIndex = stirMethodIndex % #Config.Input.StirMethods + 1
			local method = StirMethods.get(currentMethodId())
			hud:setStirMethodLabel(if method then method.label else currentMethodId())
			syncGesture(last)
		end,
	}, choices)
	local method = StirMethods.get(currentMethodId())
	hud:setStirMethodLabel(if method then method.label else currentMethodId())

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
			fire("chop")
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
