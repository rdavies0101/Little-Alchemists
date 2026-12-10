--!strict
-- Server-authoritative personal brewing. Owns each player's brew, held item,
-- station mode and preparation progress. Clients only send requests (verbs) and
-- render the snapshots this module sends back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Fuels = require(ReplicatedStorage.Shared.Brewing.Fuels)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local StirSpeed = require(ReplicatedStorage.Shared.Brewing.StirSpeed)
local Types = require(ReplicatedStorage.Shared.Types)

local CampService = require(script.Parent.CampService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local UpgradeService = require(script.Parent.UpgradeService)

type Camp = CampService.Camp
type StationKey = "cauldron" | "wood" | "sand" | "exit" | "cupboard" | "chop" | "grind" | "bin"

type Carry = {
	kind: "wood" | "sand" | "ingredient",
	ingredientId: string?,
	fuelId: string?,
	prepared: boolean,
}

type Session = {
	player: Player,
	camp: Camp,
	active: boolean,
	mode: Types.Mode,
	station: Types.PrepKind?,
	prepProgress: number,
	cupboardOpen: boolean,
	woodOpen: boolean,
	potionReady: boolean, -- brew finished; potion waits at the cauldron
	finished: Types.BrewResult?,
	prompts: { [string]: ProximityPrompt },
	carry: Carry?,
	brew: Types.BrewState?,
	lastResult: Types.BrewResult?,
	message: string?,
	messageUntil: number,
	carryVisual: Model?,
	prepVisual: Model?,
	connections: { RBXScriptConnection },
	dirty: boolean,
	lastSent: number,
	stirSpeed: StirSpeed.StirSpeed,
	chopStart: number, -- server time the chop timing bar started
	chopLockUntil: number, -- server time chopping unlocks after a mistimed tap
	chopCycle: number, -- last sweep that already scored
	confirmLeave: boolean, -- waiting for the player to confirm leaving
	leaveUntil: number, -- os.clock() until which walking out of the camp is allowed
	lastInside: Vector3?, -- last position seen inside the camp
}

local BrewingService = {}

local TUNING: Types.BrewTuning = Config.Brewing
local SAND_COLOR = Color3.fromRGB(222, 196, 140)
local MAX_VERTICAL_REACH = 6
local PROMPT_DEBOUNCE = 0.15

-- Per-verb rate limits (per second, burst). Stroke verbs also pay per stroke.
local VERB_LIMITS: { [string]: { rate: number, burst: number } } = {
	hello = { rate = 1, burst = 3 },
	selectRecipe = { rate = 2, burst = 3 },
	pick = { rate = 4, burst = 4 },
	closeCupboard = { rate = 4, burst = 4 },
	pickLog = { rate = 4, burst = 4 },
	closeWood = { rate = 4, burst = 4 },
	back = { rate = 4, burst = 4 },
	chop = { rate = 7, burst = 7 },
	stir = { rate = 15, burst = 15 },
	grind = { rate = 15, burst = 15 },
	leaveCamp = { rate = 1, burst = 2 },
	stayCamp = { rate = 2, burst = 2 },
}

local sessions: { [Player]: Session } = {}
local stateRemote: RemoteEvent
local cueRemote: RemoteEvent

-- Helpers -------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function near(session: Session, key: StationKey): boolean
	local root = rootOf(session.player)
	if not root then
		return false
	end
	local delta = root.Position - session.camp.markers[key].Position
	return Vector2.new(delta.X, delta.Z).Magnitude <= Config.Brewing.InteractRange
		and math.abs(delta.Y) <= MAX_VERTICAL_REACH
end

local function ingredientName(id: string?): string
	local ingredient = id and Ingredients.byId[id]
	return if ingredient then ingredient.name else "?"
end

local function cue(session: Session, name: string)
	cueRemote:FireAllClients(session.camp.model, name)
end

local function say(session: Session, message: string)
	session.message = message
	session.messageUntil = os.clock() + 2.5
	session.dirty = true
end

local function qualityBand(quality: number): (string, number)
	for _, band in Config.Brewing.QualityBands do
		if quality >= band.min then
			return band.label, band.stars
		end
	end
	return "", 1
end

local function setNoCollide(model: Model)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
		end
	end
end

local function carryTemplate(name: string): Model?
	local assets = ServerStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("CarryTemplates")
	local model = folder and folder:FindFirstChild(name)
	if model and model:IsA("Model") then
		return model
	end
	return nil
end

-- Held-item visual -------------------------------------------------------------

local function clearCarryVisual(session: Session)
	if session.carryVisual then
		session.carryVisual:Destroy()
		session.carryVisual = nil
	end
end

local function refreshCarryVisual(session: Session)
	clearCarryVisual(session)
	local carry = session.carry
	local character = session.player.Character
	local root = rootOf(session.player)
	if not carry or not character or not root then
		return
	end

	local templateName = if carry.kind == "wood"
		then "FirewoodLog"
		elseif carry.kind == "sand" or carry.prepared then "IngredientBowl"
		else "HerbBundle"
	local source = carryTemplate(templateName)
	if not source then
		return
	end
	local model = source:Clone()
	model.Name = "CarriedItem"
	local fuel = carry.fuelId and Fuels.byId[carry.fuelId]
	if fuel then
		model:ScaleTo(fuel.scale)
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and string.sub(part.Name, 1, 3) == "Log" then
				part.Color = fuel.color
			end
		end
	end

	local ingredient = carry.ingredientId and Ingredients.byId[carry.ingredientId]
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	local anchor: BasePart = if hand and hand:IsA("BasePart") then hand else root
	local destination = anchor.CFrame * CFrame.new(0, -0.5, -0.65)
	local origin = model:FindFirstChild("MountOrigin")
	if origin and origin:IsA("BasePart") then
		model:PivotTo(destination * origin.CFrame:Inverse() * model:GetPivot())
		origin:Destroy()
	else
		model:PivotTo(destination)
	end

	setNoCollide(model)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			if ingredient and (part.Name == "Leaf" or part.Name == "Contents") then
				part.Color = ingredient.color
			elseif carry.kind == "sand" and (part.Name == "Leaf" or part.Name == "Contents") then
				part.Color = SAND_COLOR
			end
			part.Anchored = false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = anchor
			weld.Part1 = part
			weld.Parent = part
		end
	end
	model.Parent = character
	session.carryVisual = model
end

-- Prep-station visual (ingredient shrinking on the board / in the mortar) -----

local function clearPrepVisual(session: Session)
	if session.prepVisual then
		session.prepVisual:Destroy()
		session.prepVisual = nil
	end
end

local function showPrepVisual(session: Session, kind: Types.PrepKind, ingredientId: string)
	clearPrepVisual(session)
	local stationName = if kind == "chop" then "ChoppingStation" else "GrindingStation"
	local equipment = session.camp.model:FindFirstChild("Equipment")
	local station = equipment and equipment:FindFirstChild(stationName)
	local socket = station and station:FindFirstChild("IngredientSocket")
	local source = carryTemplate("HerbBundle")
	if not station or not socket or not socket:IsA("BasePart") or not source then
		return
	end
	local model = source:Clone()
	model.Name = "PreparingIngredient"
	local origin = model:FindFirstChild("MountOrigin")
	local destination = socket.CFrame * CFrame.new(0, 0.15, 0)
	if origin and origin:IsA("BasePart") then
		model:PivotTo(destination * origin.CFrame:Inverse() * model:GetPivot())
		origin:Destroy()
	else
		model:PivotTo(destination)
	end
	setNoCollide(model)
	local ingredient = Ingredients.byId[ingredientId]
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			if ingredient and part.Name == "Leaf" then
				part.Color = ingredient.color
				part:SetAttribute("RawSize", part.Size)
			end
		end
	end
	model.Parent = station
	session.prepVisual = model
end

local function updatePrepVisual(session: Session)
	local model = session.prepVisual
	if not model then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name == "Leaf" then
			local raw = part:GetAttribute("RawSize")
			if typeof(raw) == "Vector3" then
				part.Size = raw * (1 - 0.65 * session.prepProgress)
				part.Transparency = session.prepProgress * 0.3
			end
		end
	end
end

-- State transitions --------------------------------------------------------------

local function toArena(session: Session)
	clearPrepVisual(session)
	session.mode = "arena"
	session.station = nil
	session.prepProgress = 0
	session.cupboardOpen = false
	session.woodOpen = false
	session.dirty = true
end

-- Put the held item back. Ingredients return to stock; wood goes back on the rack.
local function returnCarry(session: Session)
	local carry = session.carry
	if carry and carry.kind == "ingredient" and carry.ingredientId then
		InventoryService.refund(session.player, carry.ingredientId)
	end
	session.carry = nil
	clearCarryVisual(session)
	session.dirty = true
end

local function deactivate(session: Session)
	if session.mode == "prep" and session.carry then
		-- Leaving mid-prep keeps the raw ingredient in hand; returnCarry restocks it.
		session.carry.prepared = false
	end
	toArena(session)
	returnCarry(session)
	session.active = false
	session.message = nil
	session.dirty = true
end

-- Snapshot ------------------------------------------------------------------------

-- Will heat climb past this step's band soon, from where it is now?
local function willOverheat(brew: Types.BrewState, step: Types.RecipeStep): boolean
	return brew.heat <= step.heat[2]
		and BrewRules.forecastHeat(brew, TUNING, Config.Brewing.OverheatLookahead)
			> step.heat[2]
end

local function hint(session: Session): string
	if session.message and os.clock() < session.messageUntil then
		return session.message
	end
	local brew = session.brew
	if session.potionReady then
		return "Your potion is ready: collect it at the cauldron"
	end
	if not brew or brew.complete then
		return "Choose a recipe to brew"
	end
	local step = BrewRules.current(brew)
	if not step then
		return ""
	end
	local name = ingredientName(step.ingredientId)
	if session.mode == "prep" then
		return if session.station == "chop" then "Tap Chop!" else "Scrub side to side"
	end
	local carry = session.carry
	if carry and carry.kind == "sand" then
		return if brew.lit
			then "Pour the sand on the fire at the cauldron"
			else "Light the fire first"
	end
	if not brew.lit then
		if carry and carry.kind == "wood" then
			return "Take the log to the cauldron to light the fire"
		end
		return "Light the fire: fetch a log from the woodpile"
	end
	if carry then
		if carry.kind == "wood" then
			return "Take the log to the cauldron"
		end
		if step.prep and not carry.prepared then
			return `Take {name} to the {if step.prep == "chop" then "chopping board" else "mortar"}`
		end
		return `Take {name} to the cauldron`
	end
	if not brew.added then
		return `Collect {name} from the cupboard`
	end
	local warning = BrewRules.warning(brew, TUNING)
	if warning == "still" then
		return if session.mode == "stir" then "Stir to brew!" else "Stir the cauldron to brew"
	elseif warning == "slow" then
		return "Too slow: stir faster"
	elseif warning == "fast" then
		return "Too fast: slow down"
	elseif warning == "cold" then
		return "Heat is low: add a log"
	elseif warning == "hot" then
		return "Too hot: shovel sand to cool it, or let it burn down"
	elseif brew.lit and willOverheat(brew, step) then
		return "Fire is heading too hot: fetch sand from the sand pile"
	end
	return "Perfect! Keep that pace"
end

local function recipeView(brew: Types.BrewState): Types.RecipeView
	local steps: { Types.StepView } = {}
	for _, step in brew.recipe.steps do
		local ingredient = Ingredients.byId[step.ingredientId]
		table.insert(steps, {
			name = ingredient.name,
			action = if step.prep == "chop"
				then "Chop & add"
				elseif step.prep == "grind" then "Grind & add"
				else "Add",
			color = ingredient.color,
		})
	end
	local current = brew.recipe.steps[brew.stepIndex]
	return {
		id = brew.recipe.id,
		name = brew.recipe.name,
		batch = brew.recipe.batch,
		steps = steps,
		activeStep = brew.stepIndex,
		progress = BrewRules.progress(brew),
		heat = brew.heat,
		lit = brew.lit,
		logsBurning = #brew.logs,
		stirSpeed = brew.stirSpeed,
		heatRange = current.heat,
		heatForecast = BrewRules.forecastHeat(brew, TUNING, Config.Brewing.OverheatLookahead),
		sand = brew.sand,
		stirRange = BrewRules.stirRange(brew, current),
		stirPattern = BrewRules.stirPattern(brew),
		warning = BrewRules.warning(brew, TUNING),
		complete = brew.complete,
		elapsed = brew.totalTime,
		par = brew.recipe.parSeconds,
	}
end

-- Which station a new player should go to next (highlighted with a glow).
local function nextStation(session: Session): string?
	local brew = session.brew
	if session.potionReady then
		return "cauldron"
	end
	if not brew or brew.complete or session.mode ~= "arena" then
		return nil
	end
	local step = BrewRules.current(brew)
	if not step then
		return nil
	end
	local carry = session.carry
	if carry then
		if carry.kind == "ingredient" and step.prep ~= nil and not carry.prepared then
			return step.prep
		end
		return "cauldron"
	end
	if not brew.lit then
		return "wood"
	end
	if not brew.added then
		return "cupboard"
	end
	local warning = BrewRules.warning(brew, TUNING)
	if warning == "cold" then
		return "wood"
	elseif warning == "hot" then
		return "sand"
	end
	return "cauldron"
end

local function send(session: Session)
	local brew = session.brew
	local carry = session.carry
	local carrying: string? = nil
	if carry then
		local fuel = carry.fuelId and Fuels.byId[carry.fuelId]
		carrying = if carry.kind == "wood"
			then (if fuel then fuel.name else "Log")
			elseif carry.kind == "sand" then "Sand"
			else `{if carry.prepared then "Prepared " else ""}{ingredientName(
				carry.ingredientId
			)}`
	end
	local snapshot: Types.BrewSnapshot = {
		camp = session.camp.model,
		active = session.active,
		mode = session.mode,
		station = session.station,
		prepProgress = session.prepProgress,
		cupboardOpen = session.cupboardOpen,
		woodOpen = session.woodOpen,
		potionReady = session.potionReady,
		carrying = carrying,
		hint = hint(session),
		recipe = if brew then recipeView(brew) else nil,
		nextStation = if Config.Brewing.StationGlow then nextStation(session) else nil,
		chopStart = session.chopStart,
		chopLockUntil = session.chopLockUntil,
		confirmLeave = session.confirmLeave,
		canChooseRecipe = brew == nil or (brew.complete and not session.potionReady),
		stock = InventoryService.stockView(session.player),
		totalDoses = PotionService.brewedCount(session.player),
		lastResult = session.lastResult,
	}
	stateRemote:FireClient(session.player, snapshot)
	session.dirty = false
	session.lastSent = os.clock()
end

-- Camp attributes drive the cosmetic effects every nearby client renders.
local function publishEffects(session: Session)
	local model = session.camp.model
	local brew = session.brew
	model:SetAttribute("Brewing", brew ~= nil and not brew.complete and brew.added)
	model:SetAttribute("Heat", if brew then math.floor(brew.heat + 0.5) else 0)
	model:SetAttribute(
		"Flame",
		if brew then math.floor(BrewRules.flame(brew) * 100 + 0.5) / 100 else 0
	)
	model:SetAttribute("FireLit", brew ~= nil and brew.lit)
	-- Turns per second, to 2 decimals: other players' spoons turn at this speed.
	model:SetAttribute(
		"StirSpeed",
		if brew then math.floor(brew.stirSpeed * 100 + 0.5) / 100 else 0
	)
	model:SetAttribute("Warning", if brew then BrewRules.warning(brew, TUNING) else "")
	model:SetAttribute("Mode", session.mode)
	model:SetAttribute("PotionReady", session.potionReady)
	-- The potion shifts colour as it brews; an emptied cauldron goes back to base.
	local color = BrewRules.BASE_COLOR
	if brew and (not brew.complete or session.potionReady) then
		color = BrewRules.potionColor(brew)
	end
	model:SetAttribute("LiquidColor", color)

	-- The cauldron prompt says what tapping it will do right now.
	local prompt = session.prompts.cauldron
	if prompt then
		local carry = session.carry
		local text = if session.potionReady
			then "Collect potion"
			elseif carry and carry.kind == "wood" then "Add log"
			elseif carry and carry.kind == "sand" then "Shovel sand"
			elseif carry then "Add"
			else "Stir"
		if prompt.ActionText ~= text then
			prompt.ActionText = text
		end
		-- Pouring sand is a slow action: hold the prompt.
		local hold = if carry
				and carry.kind == "sand"
				and not session.potionReady
			then Config.Brewing.SandPourSeconds
			else 0
		if prompt.HoldDuration ~= hold then
			prompt.HoldDuration = hold
		end
	end
end

-- Station interactions (from ProximityPrompts; owner + proximity checked first) --

local function interactCupboard(session: Session)
	if session.mode ~= "arena" or not BrewRules.current(session.brew) then
		return
	end
	if session.carry then
		say(session, "Hands full: use or return your item first")
		return
	end
	session.cupboardOpen = true
	session.woodOpen = false
	session.dirty = true
end

local function interactWood(session: Session)
	if session.mode ~= "arena" or not BrewRules.current(session.brew) then
		return
	end
	if session.carry then
		say(session, "Hands full")
		return
	end
	session.cupboardOpen = false
	session.woodOpen = true
	session.dirty = true
end

-- Scoop a shovel of sand (the prompt is a hold, so this is a slow action).
local function interactSand(session: Session)
	if session.mode ~= "arena" or not BrewRules.current(session.brew) then
		return
	end
	if session.carry then
		say(session, "Hands full")
		return
	end
	session.cupboardOpen = false
	session.woodOpen = false
	session.carry = { kind = "sand", ingredientId = nil, fuelId = nil, prepared = false }
	refreshCarryVisual(session)
	cue(session, "Pickup")
	say(session, "Sand scooped: pour it on the fire at the cauldron")
	session.dirty = true
end

-- Hand over a finished potion. Only now does it enter the player's inventory,
-- and only now can the next recipe be chosen.
local function collectPotion(session: Session)
	local brew = session.brew
	local result = session.finished
	if not session.potionReady or not brew or not result then
		return
	end
	-- Into the player's saved stock (shown at the hub dispensers). Refuse rather
	-- than lose doses if their data has not loaded or that stock is full.
	if not PotionService.isReady(session.player) then
		say(session, "Still loading your saved potions: try again in a moment")
		return
	end
	if PotionService.stockRoom(session.player, brew.recipe.id) < result.doses then
		say(session, `Your {brew.recipe.name} stock is full: take some from its dispenser`)
		return
	end
	PotionService.addToStock(session.player, brew.recipe.id, result.doses, result.quality)
	session.lastResult = result
	session.finished = nil
	session.potionReady = false
	cue(session, "Collect")
	say(session, "Potion collected! It is waiting at the dispenser in the hub")
	session.dirty = true
end

local function interactCauldron(session: Session)
	local brew = session.brew
	if session.mode ~= "arena" then
		return
	end
	if session.potionReady then
		collectPotion(session)
		return
	end
	if not brew or not BrewRules.current(brew) then
		return
	end
	session.cupboardOpen = false
	session.woodOpen = false
	local carry = session.carry
	if not carry then
		session.mode = "stir"
		session.dirty = true
		return
	end
	if carry.kind == "sand" then
		if BrewRules.addSand(brew, TUNING) then
			session.carry = nil
			clearCarryVisual(session)
			cue(session, "Sand")
			say(session, "Sand on the fire: it will cool slowly")
		elseif not brew.lit then
			say(session, "The fire isn't lit")
		else
			say(session, "Plenty of sand on already: let it work")
		end
		return
	end
	if carry.kind == "wood" then
		local fuelId = carry.fuelId
		local fuel = fuelId and Fuels.byId[fuelId]
		if not fuelId or not fuel then
			return
		end
		local wasLit = brew.lit
		if BrewRules.addLog(brew, fuelId, TUNING) then
			session.carry = nil
			clearCarryVisual(session)
			cue(session, if wasLit then "Fuel" else "Ignite")
			local step = BrewRules.current(brew)
			if wasLit and step and willOverheat(brew, step) then
				say(session, `{fuel.name} will push the fire too hot: sand cools it`)
			else
				say(session, if wasLit then `{fuel.name} on the fire` else "The fire is lit!")
			end
		else
			say(session, "The hearth is full: let it burn down")
		end
		return
	end
	local id = carry.ingredientId
	if id and BrewRules.add(brew, id, carry.prepared) then
		session.carry = nil
		clearCarryVisual(session)
		cue(session, "Add")
		say(session, "Added! Stir at the right pace to brew")
	elseif not brew.lit then
		say(session, "Light the fire first: fetch a log from the woodpile")
	else
		say(session, "That isn't ready for this recipe card")
	end
end

local function interactPrep(session: Session, kind: Types.PrepKind)
	local step = BrewRules.current(session.brew)
	if session.mode ~= "arena" or not step then
		return
	end
	local carry = session.carry
	if
		not carry
		or carry.kind ~= "ingredient"
		or carry.prepared
		or step.prep ~= kind
		or carry.ingredientId ~= step.ingredientId
	then
		say(session, "Bring the right raw ingredient first")
		return
	end
	session.mode = "prep"
	session.station = kind
	session.prepProgress = 0
	session.chopStart = Workspace:GetServerTimeNow()
	session.chopLockUntil = 0
	session.chopCycle = -1
	session.cupboardOpen = false
	session.woodOpen = false
	clearCarryVisual(session)
	showPrepVisual(session, kind, step.ingredientId)
	session.dirty = true
end

local function addPrepWork(session: Session, kind: Types.PrepKind, amount: number)
	local needed = if kind == "chop"
		then Config.Brewing.ChopActions
		else Config.Brewing.GrindStrokes
	-- Swift Spoon upgrade: each chop / grind stroke counts for more.
	local brew = session.brew
	local rate = if brew and brew.progressRate then brew.progressRate else 1
	session.prepProgress = math.min(1, session.prepProgress + amount * rate / needed)
	updatePrepVisual(session)
	cue(session, if kind == "chop" then "Chop" else "Grind")
	if session.prepProgress >= 1 - 1e-6 then
		local carry = session.carry
		if carry then
			carry.prepared = true
		end
		toArena(session)
		refreshCarryVisual(session)
		cue(session, "Prepared")
		say(session, "Prepared! Take it to the cauldron")
	end
	session.dirty = true
end

-- The bin: dropping a wrongly held item. It sits away from the other stations,
-- so fixing a mistake costs a walk instead of a mis-tap.
local function interactBin(session: Session)
	if session.mode ~= "arena" then
		return
	end
	local carry = session.carry
	if not carry then
		say(session, "Nothing to drop")
		return
	end
	session.cupboardOpen = false
	if carry.kind == "ingredient" and not Config.Brewing.BinRefundsIngredient then
		session.carry = nil
		clearCarryVisual(session)
		session.dirty = true
	else
		returnCarry(session)
	end
	cue(session, "Drop")
	say(session, "Dropped in the bin")
end

-- A chop tap. The marker sweeps the bar every ChopCycleSeconds from chopStart;
-- a tap inside the green zone counts once per sweep, any other tap locks
-- chopping for ChopMissDelay.
local function chopTap(session: Session)
	local now = Workspace:GetServerTimeNow()
	if now < session.chopLockUntil then
		return
	end
	local tune = Config.Brewing
	local t = (now - session.chopStart) / tune.ChopCycleSeconds
	local sweep = math.floor(t)
	local phase = t - sweep
	local forgive = tune.ChopForgiveSeconds / tune.ChopCycleSeconds
	if phase >= tune.ChopGreen[1] - forgive and phase <= tune.ChopGreen[2] + forgive then
		if sweep ~= session.chopCycle then
			session.chopCycle = sweep
			addPrepWork(session, "chop", 1)
		end
	else
		session.chopLockUntil = now + tune.ChopMissDelay
		cue(session, "Miss")
		session.dirty = true
	end
end

-- Leaving the camp. The camp keeps players inside (see step) unless they go out
-- through the entrance; abandoning a brew in progress asks first.
local function beginLeave(session: Session)
	local brew = session.brew
	if (brew and not brew.complete) or session.potionReady then
		session.brew = nil
		session.potionReady = false
		session.finished = nil
		session.stirSpeed:clear()
	end
	toArena(session)
	returnCarry(session)
	session.confirmLeave = false
	session.leaveUntil = os.clock() + Config.Camps.LeaveGraceSeconds
	session.dirty = true
end

local function interactExit(session: Session)
	local brew = session.brew
	if session.mode ~= "arena" then
		return
	end
	if (brew and not brew.complete) or session.potionReady then
		session.confirmLeave = true
		session.dirty = true
	else
		beginLeave(session)
	end
end

local STATION_PROMPTS: { { key: StationKey, object: string, action: string } } = {
	{ key = "cauldron", object = "Cauldron", action = "Add / Stir" },
	{ key = "wood", object = "Woodpile", action = "Choose logs" },
	{ key = "sand", object = "Sand pile", action = "Scoop sand" },
	{ key = "cupboard", object = "Cupboard", action = "Open" },
	{ key = "chop", object = "Chopping board", action = "Chop" },
	{ key = "grind", object = "Mortar", action = "Grind" },
	{ key = "bin", object = "Bin", action = "Drop item" },
	{ key = "exit", object = "Camp entrance", action = "Leave camp" },
}

local function onStation(session: Session, key: StationKey)
	if not session.active then
		return
	end
	if key == "cauldron" then
		interactCauldron(session)
	elseif key == "wood" then
		interactWood(session)
	elseif key == "sand" then
		interactSand(session)
	elseif key == "cupboard" then
		interactCupboard(session)
	elseif key == "chop" then
		interactPrep(session, "chop")
	elseif key == "grind" then
		interactPrep(session, "grind")
	elseif key == "bin" then
		interactBin(session)
	elseif key == "exit" then
		interactExit(session)
	end
end

-- Remote actions ------------------------------------------------------------------

local function isStrokeCount(value: unknown): boolean
	return typeof(value) == "number"
		and value == value
		and value == math.floor(value)
		and value >= 1
		and value <= Config.Network.MaxStrokesPerMessage
end

local function onAction(player: Player, verb: unknown, arg: unknown)
	if typeof(verb) ~= "string" then
		return
	end
	local limit = VERB_LIMITS[verb]
	if not limit or not RateLimiter.allow(player, verb, limit.rate, limit.burst) then
		return
	end
	local session = sessions[player]
	if not session then
		return
	end
	if verb == "hello" then
		send(session)
		return
	end
	if not session.active or not rootOf(player) then
		return
	end

	if verb == "back" then
		if session.mode == "prep" and session.carry then
			session.carry.prepared = false
			refreshCarryVisual(session)
		end
		toArena(session)
	elseif verb == "leaveCamp" then
		if session.confirmLeave and near(session, "exit") then
			beginLeave(session)
		end
	elseif verb == "stayCamp" then
		if session.confirmLeave then
			session.confirmLeave = false
			session.dirty = true
		end
	elseif verb == "closeCupboard" then
		session.cupboardOpen = false
		session.dirty = true
	elseif verb == "closeWood" then
		session.woodOpen = false
		session.dirty = true
	elseif verb == "pickLog" then
		if typeof(arg) ~= "string" or not Fuels.byId[arg] then
			return
		end
		if
			not BrewRules.current(session.brew)
			or session.mode ~= "arena"
			or not session.woodOpen
			or session.carry
			or not near(session, "wood")
		then
			return
		end
		session.carry = { kind = "wood", ingredientId = nil, fuelId = arg, prepared = false }
		session.woodOpen = false
		refreshCarryVisual(session)
		cue(session, "Pickup")
		session.dirty = true
	elseif verb == "selectRecipe" then
		if typeof(arg) ~= "string" or session.mode ~= "arena" then
			return
		end
		local recipe = Recipes.byId[arg]
		local brew = session.brew
		if not recipe or (brew and (not brew.complete or session.potionReady)) then
			return
		end
		returnCarry(session)
		-- Ingredients are real stock now: the whole recipe must be in the
		-- cupboard before starting (only this brew takes from it, so it cannot
		-- run short halfway). The safety net helps a player who is stuck.
		local missing = InventoryService.missingFor(player, recipe)
		local rescued = #missing > 0 and InventoryService.tryRescue(player)
		if rescued then
			missing = InventoryService.missingFor(player, recipe)
			InventoryService.toast(
				player,
				"The guild left a few starter ingredients in your cupboard. Gather more in town!",
				"good"
			)
		end
		if #missing > 0 then
			local names: { string } = {}
			for _, id in missing do
				table.insert(names, ingredientName(id))
			end
			if not rescued then
				InventoryService.toast(
					player,
					`Not enough {table.concat(names, " and ")}. Gather in town or visit the wholesaler.`,
					"bad"
				)
			end
			say(session, `Need {table.concat(names, " and ")}`)
			return
		end
		local newBrew = BrewRules.new(recipe, TUNING)
		-- Upgrade effects are fixed for the whole brew when it starts.
		newBrew.progressRate = UpgradeService.getEffect(player, "brewSpeed")
		newBrew.stirLeeway = UpgradeService.getEffect(player, "stirLeeway")
		session.brew = newBrew
		session.lastResult = nil
		session.message = nil
		session.dirty = true
	elseif verb == "pick" then
		local brew = session.brew
		local step = BrewRules.current(brew)
		if typeof(arg) ~= "string" or not brew or not step then
			return
		end
		if
			session.mode ~= "arena"
			or not session.cupboardOpen
			or session.carry
			or not near(session, "cupboard")
		then
			return
		end
		if not Ingredients.byId[arg] then
			return
		end
		if arg ~= step.ingredientId or brew.added then
			say(session, "Follow the unlocked recipe card")
			return
		end
		if not InventoryService.take(player, arg) then
			say(session, `Out of {ingredientName(arg)}`)
			return
		end
		session.carry = { kind = "ingredient", ingredientId = arg, prepared = false }
		session.cupboardOpen = false
		refreshCarryVisual(session)
		cue(session, "Pickup")
		session.dirty = true
	elseif verb == "chop" then
		if session.mode == "prep" and session.station == "chop" and near(session, "chop") then
			chopTap(session)
		end
	elseif verb == "stir" or verb == "grind" then
		if not isStrokeCount(arg) then
			return
		end
		local strokes = arg :: number
		if
			not RateLimiter.allow(
				player,
				"strokes",
				Config.Network.MaxStrokesPerSecond,
				Config.Network.StrokeBurst,
				strokes
			)
		then
			return
		end
		if verb == "stir" then
			local brew = session.brew
			if session.mode == "stir" and brew and near(session, "cauldron") then
				session.stirSpeed:add(os.clock(), strokes)
			end
		elseif session.mode == "prep" and session.station == "grind" and near(session, "grind") then
			addPrepWork(session, "grind", strokes)
		end
	end
end

-- Lifecycle -------------------------------------------------------------------------

local function createPrompts(session: Session)
	local lastTrigger = 0
	for _, def in STATION_PROMPTS do
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = `Brew_{def.key}`
		prompt.ObjectText = def.object
		prompt.ActionText = def.action
		prompt.MaxActivationDistance = Config.Brewing.InteractRange
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = if def.key == "sand" then Config.Brewing.SandScoopSeconds else 0
		prompt:SetAttribute("OwnerUserId", session.player.UserId)
		prompt.Parent = session.camp.markers[def.key]
		session.prompts[def.key] = prompt
		table.insert(
			session.connections,
			prompt.Triggered:Connect(function(who: Player)
				if who ~= session.player or sessions[who] ~= session then
					return
				end
				if os.clock() - lastTrigger < PROMPT_DEBOUNCE or not near(session, def.key) then
					return
				end
				lastTrigger = os.clock()
				onStation(session, def.key)
			end)
		)
	end
end

local function onCampClaimed(camp: Camp)
	local player = camp.owner
	if not player or sessions[player] then -- bot camps are run by BotService
		return
	end
	local session: Session = {
		player = player,
		camp = camp,
		active = false,
		mode = "arena",
		station = nil,
		prepProgress = 0,
		cupboardOpen = false,
		woodOpen = false,
		potionReady = false,
		finished = nil,
		prompts = {},
		carry = nil,
		brew = nil,
		lastResult = nil,
		message = nil,
		messageUntil = 0,
		carryVisual = nil,
		prepVisual = nil,
		connections = {},
		dirty = true,
		lastSent = 0,
		stirSpeed = StirSpeed.new(Config.Brewing.StirSpeedWindow, Config.Brewing.StrokesPerTurn),
		chopStart = 0,
		chopLockUntil = 0,
		chopCycle = -1,
		confirmLeave = false,
		leaveUntil = 0,
		lastInside = nil,
	}
	sessions[player] = session
	camp.model:SetAttribute("LiquidColor", BrewRules.BASE_COLOR)
	createPrompts(session)
	table.insert(
		session.connections,
		player.CharacterRemoving:Connect(function()
			session.lastInside = nil
			deactivate(session)
		end)
	)
	publishEffects(session)
end

local function onCampReleased(camp: Camp)
	local player = camp.owner
	local session = player and sessions[player]
	if not player or not session or session.camp ~= camp then
		return
	end
	sessions[player] = nil
	for _, connection in session.connections do
		connection:Disconnect()
	end
	clearCarryVisual(session)
	clearPrepVisual(session)
end

local function step(session: Session, dt: number)
	local root = rootOf(session.player)
	local inside = root ~= nil and CampService.contains(session.camp, root.Position)
	if root and inside then
		session.lastInside = root.Position
	elseif root and session.lastInside then
		if os.clock() < session.leaveUntil then
			-- Walking out through the entrance after confirming: no longer ours.
			session.lastInside = nil
		else
			-- Keep players inside the arena: put them back where they were.
			local character = session.player.Character
			if character then
				character:PivotTo(CFrame.new(session.lastInside) * root.CFrame.Rotation)
				root.AssemblyLinearVelocity = Vector3.zero
				inside = true
			end
		end
	end
	if session.confirmLeave and not near(session, "exit") then
		session.confirmLeave = false
		session.dirty = true
	end
	if inside ~= session.active then
		if inside then
			session.active = true
			session.dirty = true
		else
			deactivate(session)
		end
	end

	if session.active then
		if session.mode == "stir" and not near(session, "cauldron") then
			toArena(session)
		elseif
			session.mode == "prep"
			and session.station
			and not near(session, session.station)
		then
			local carry = session.carry
			if carry then
				carry.prepared = false
			end
			toArena(session)
			refreshCarryVisual(session)
		end
		if session.cupboardOpen and not near(session, "cupboard") then
			session.cupboardOpen = false
			session.dirty = true
		end
		if session.woodOpen and not near(session, "wood") then
			session.woodOpen = false
			session.dirty = true
		end
	end

	local brew = session.brew
	if brew and not brew.complete then
		-- Stirring only counts while at the cauldron in stir mode.
		if session.mode ~= "stir" then
			session.stirSpeed:clear()
		end
		BrewRules.setStirSpeed(brew, session.stirSpeed:measure(os.clock()))
		local result = BrewRules.tick(brew, dt, TUNING)
		if result == "completed" then
			local quality = BrewRules.quality(brew, TUNING)
			local label, stars = qualityBand(quality)
			-- The potion waits at the cauldron until the owner collects it.
			session.finished = {
				name = brew.recipe.name,
				doses = brew.recipe.batch,
				quality = quality,
				label = label,
				stars = stars,
				seconds = math.floor(brew.totalTime + 0.5),
				parSeconds = brew.recipe.parSeconds,
			}
			session.potionReady = true
			toArena(session)
			cue(session, "Complete")
		elseif result == "stepAdvanced" then
			toArena(session)
			say(session, "Next recipe card unlocked!")
			cue(session, "Step")
		end
	end

	publishEffects(session)

	local live = brew ~= nil and not brew.complete
	local interval = 1 / Config.Network.StateHz
	if session.dirty or (live and session.active and os.clock() - session.lastSent >= interval) then
		send(session)
	end
end

-- May this player move freely (sprint, blink)? False during a station
-- minigame. With a destination, also false if it would leave the camp while
-- the camp is holding the player in (see step()).
function BrewingService.allowsMove(player: Player, destination: Vector3?): boolean
	local session = sessions[player]
	if not session then
		return true
	end
	if session.mode ~= "arena" then
		return false
	end
	if
		destination
		and session.lastInside ~= nil
		and os.clock() >= session.leaveUntil
		and not CampService.contains(session.camp, destination)
	then
		return false
	end
	return true
end

function BrewingService.init()
	stateRemote = Network.get("BrewState")
	cueRemote = Network.get("BrewCue")
	Network.get("BrewAction").OnServerEvent:Connect(onAction)
	CampService.onClaimed(onCampClaimed)
	CampService.onReleased(onCampReleased)
	-- Cupboard counts change from gathering, the wholesaler and rewards too.
	InventoryService.onChanged(function(player: Player)
		local session = sessions[player]
		if session then
			session.dirty = true
		end
	end)
end

function BrewingService.start()
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < Config.Brewing.TickInterval then
			return
		end
		local delta = math.min(accumulator, Config.Brewing.MaxTickDelta)
		accumulator = 0
		for _, session in sessions do
			step(session, delta)
		end
	end)
end

return BrewingService
