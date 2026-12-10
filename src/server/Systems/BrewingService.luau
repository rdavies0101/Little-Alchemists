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
local PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)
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
type StationKey =
	"cauldron"
	| "wood"
	| "sand"
	| "exit"
	| "cupboard"
	| "chop"
	| "grind"
	| "infuse"
	| "bin"

type Carry = {
	kind: "wood" | "sand" | "ingredient",
	ingredientId: string?,
	fuelId: string?,
	prepared: boolean,
	prepScore: number?, -- 0-1 grade of the preparation, once prepared
	prepGrade: Types.PrepGrade?,
}

-- What is steeping in the infusing jar.
type Infusion = { ingredientId: string, start: number }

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
	-- Chopping rhythm lane (PrepRules): note i reaches the blade at
	-- chopStart + chopTimes[i]; chopResults[i] is its grade, "" until played.
	chopStart: number, -- server time
	chopPattern: string,
	chopTimes: { number },
	chopResults: { string },
	-- Crushing: progress along the path, accuracy-weighted progress.
	crushPattern: string,
	crushStart: number, -- os.clock()
	crushDone: number,
	crushWeighted: number,
	infusion: Infusion?, -- what is in the steeping jar
	lastPrepGrade: Types.PrepGrade?, -- shown in the snapshot after a prep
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
	chop = { rate = 8, burst = 8 },
	stir = { rate = 15, burst = 15 },
	crush = { rate = 15, burst = 15 },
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
	if kind == "infuse" then
		return
	end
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

local function stationLabel(kind: Types.PrepKind): string
	return if kind == "chop"
		then "chopping board"
		elseif kind == "grind" then "mortar"
		else "steeping jar"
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
		return if session.station == "chop"
			then "Tap as each note crosses the blade"
			else "Hold and drag the pestle along the line"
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
		local held = ingredientName(carry.ingredientId)
		if carry.ingredientId ~= step.ingredientId then
			-- Steeped early for the next card: hold it until this one is done.
			return if carry.prepared
				then `Finish this card, then add the {held}`
				else `Take {held} to the steeping jar`
		end
		if step.prep and not carry.prepared then
			return `Take {name} to the {stationLabel(step.prep)}`
		end
		return `Take {name} to the cauldron`
	end
	local infusion = session.infusion
	if infusion and not brew.added and infusion.ingredientId == step.ingredientId then
		return `{name} is steeping: pull it from the jar at the gold mark`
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

-- The card after the current one, if it is steeped: its ingredient may be
-- fetched early and left in the jar while the current card brews.
local function earlyInfuseStep(brew: Types.BrewState?): Types.RecipeStep?
	if not brew or brew.complete then
		return nil
	end
	local nextStep = brew.recipe.steps[brew.stepIndex + 1]
	if nextStep and nextStep.prep == "infuse" then
		return nextStep
	end
	return nil
end

local function recipeView(brew: Types.BrewState): Types.RecipeView
	local steps: { Types.StepView } = {}
	for _, step in brew.recipe.steps do
		local ingredient = Ingredients.byId[step.ingredientId]
		table.insert(steps, {
			name = ingredient.name,
			action = if step.prep == "chop"
				then "Chop & add"
				elseif step.prep == "grind" then "Crush & add"
				elseif step.prep == "infuse" then "Steep & add"
				else "Add",
			color = ingredient.color,
			ingredient = ingredient.id,
			prep = step.prep,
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
		if carry.kind == "ingredient" and not carry.prepared then
			if carry.ingredientId ~= step.ingredientId then
				return "infuse" -- fetched early for the steeping jar
			end
			if step.prep ~= nil then
				return step.prep
			end
		end
		return "cauldron"
	end
	local infusion = session.infusion
	if infusion and not brew.added and infusion.ingredientId == step.ingredientId then
		return "infuse"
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
			)}{if carry.prepGrade then ` ({PrepRules.GRADE_LABEL[carry.prepGrade]})` else ""}`
	end
	local infusion = session.infusion
	local infusing = infusion and Ingredients.byId[infusion.ingredientId]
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
		chopPattern = session.chopPattern,
		chopResults = session.chopResults,
		crushPattern = session.crushPattern,
		infusing = if infusing then infusing.name else nil,
		infuseStart = if infusion then infusion.start else 0,
		infuseColor = if infusing then infusing.color else nil,
		prepGrade = session.lastPrepGrade,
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

	-- The steeping jar prompt: pull when something is in it.
	local jarPrompt = session.prompts.infuse
	if jarPrompt then
		local text = if session.infusion then "Pull" else "Steep"
		if jarPrompt.ActionText ~= text then
			jarPrompt.ActionText = text
		end
	end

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
	if id and BrewRules.add(brew, id, carry.prepared, carry.prepScore) then
		session.carry = nil
		clearCarryVisual(session)
		cue(session, "Add")
		say(session, "Added! Stir at the right pace to brew")
	elseif not brew.lit then
		say(session, "Light the fire first: fetch a log from the woodpile")
	elseif id and id ~= (BrewRules.current(brew) :: Types.RecipeStep).ingredientId then
		say(session, "Finish this recipe card first")
	else
		say(session, "That isn't ready for this recipe card")
	end
end

-- Finish a preparation: the ingredient in hand becomes prepared with a score.
local function finishPrep(session: Session, score: number)
	local grade: Types.PrepGrade = PrepRules.scoreGrade(score)
	local carry = session.carry
	if carry then
		carry.prepared = true
		carry.prepScore = score
		carry.prepGrade = grade
	end
	session.lastPrepGrade = grade
	toArena(session)
	refreshCarryVisual(session)
	cue(session, "Prepared")
	say(session, `{PrepRules.GRADE_LABEL[grade]} Take it to the cauldron`)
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
	session.lastPrepGrade = nil
	if kind == "chop" then
		-- Notes start sliding now; the first reaches the blade after the lead-in.
		session.chopStart = Workspace:GetServerTimeNow()
		session.chopPattern = PrepRules.chopPattern(step.chopPattern)
		session.chopTimes = PrepRules.chopNoteTimes(session.chopPattern)
		session.chopResults = table.create(#session.chopTimes, "")
	else
		session.crushPattern = PrepRules.crushPattern(step.crushPattern)
		session.crushStart = os.clock()
		session.crushDone = 0
		session.crushWeighted = 0
	end
	session.cupboardOpen = false
	session.woodOpen = false
	clearCarryVisual(session)
	showPrepVisual(session, kind, step.ingredientId)
	session.dirty = true
end

-- Chopping ---------------------------------------------------------------------

local function chopProgress(session: Session): number
	local played = 0
	for _, result in session.chopResults do
		if result ~= "" then
			played += 1
		end
	end
	return if #session.chopResults > 0 then played / #session.chopResults else 0
end

-- After a note is graded: update progress and finish once every note is played.
local function afterChopNote(session: Session)
	session.prepProgress = chopProgress(session)
	updatePrepVisual(session)
	session.dirty = true
	if session.prepProgress >= 1 - 1e-6 then
		local scores = {}
		for i, result in session.chopResults do
			scores[i] = PrepRules.GRADE_SCORE[result] or 0
		end
		finishPrep(session, PrepRules.average(scores))
	end
end

-- A chop tap. The client sends the synced server time it saw the tap at, so
-- network lag doesn't spoil the timing; the server only accepts a time from
-- the recent past (ChopMaxTapLag) and grades it against the nearest note.
local function chopTap(session: Session, claimed: unknown)
	local now = Workspace:GetServerTimeNow()
	local tapTime = now
	if typeof(claimed) == "number" and claimed == claimed then
		tapTime = math.clamp(claimed, now - Config.Prep.ChopMaxTapLag, now)
	end
	local t = tapTime - session.chopStart
	local index = PrepRules.chopTarget(session.chopTimes, session.chopResults, t)
	if not index then
		return -- a stray tap between notes
	end
	local grade: Types.PrepGrade = PrepRules.gradeChop(t - session.chopTimes[index]) or "miss"
	session.chopResults[index] = grade
	cue(session, if grade == "miss" then "Miss" else "Chop")
	afterChopNote(session)
end

-- Notes that slid past the blade without a tap are misses.
local function expireChopNotes(session: Session)
	local t = Workspace:GetServerTimeNow() - session.chopStart
	local changed = false
	for i, noteTime in session.chopTimes do
		if session.chopResults[i] == "" and t > noteTime + Config.Prep.ChopWindows.miss then
			session.chopResults[i] = "miss"
			changed = true
		end
	end
	if changed then
		afterChopNote(session)
	end
end

-- Crushing ---------------------------------------------------------------------

-- A crush report: `done` = fraction of the path covered since the last report,
-- `accuracy` = how close to the line that stretch was (0-1). Progress is capped
-- at the fastest allowed pace, so the reported numbers can't skip the work.
local function crushReport(session: Session, report: unknown)
	if typeof(report) ~= "table" then
		return
	end
	local r = report :: { [string]: unknown }
	local d, a = r.d, r.a
	if typeof(d) ~= "number" or typeof(a) ~= "number" or d ~= d or a ~= a then
		return
	end
	if d <= 0 or d > 0.5 then
		return
	end
	local allowed = (os.clock() - session.crushStart) / Config.Prep.CrushMinSeconds + 0.05
	local applied = math.min(d, allowed - session.crushDone, 1 - session.crushDone)
	if applied <= 0 then
		return
	end
	session.crushDone += applied
	session.crushWeighted += applied * math.clamp(a, 0, 1)
	session.prepProgress = session.crushDone
	updatePrepVisual(session)
	cue(session, "Grind")
	session.dirty = true
	if session.crushDone >= 1 - 1e-4 then
		finishPrep(session, session.crushWeighted / math.max(session.crushDone, 1e-6))
	end
end

-- Infusing ---------------------------------------------------------------------

local function steepFraction(infusion: Infusion): number
	return (Workspace:GetServerTimeNow() - infusion.start) / Config.Prep.InfuseSeconds
end

local function jarLiquid(session: Session): BasePart?
	local marker = session.camp.markers.infuse
	local jar = marker.Parent
	local liquid = jar and jar:FindFirstChild("Liquid")
	return if liquid and liquid:IsA("BasePart") then liquid else nil
end

local function setJarColor(session: Session, color: Color3?)
	local liquid = jarLiquid(session)
	if liquid then
		liquid.Color = color or Color3.fromRGB(196, 224, 232)
		liquid.Transparency = if color then 0.15 else 0.55
	end
end

-- Empty the jar, giving the raw ingredient back (brew abandoned or restarted).
local function clearInfusion(session: Session)
	local infusion = session.infusion
	if infusion then
		InventoryService.give(session.player, infusion.ingredientId, 1)
		session.infusion = nil
		setJarColor(session, nil)
		session.dirty = true
	end
end

-- The steeping jar: drop a raw ingredient in (it steeps on its own), or pull
-- the steeping one out. Pulling grades it by how far it steeped.
local function interactInfuse(session: Session)
	local brew = session.brew
	local step = BrewRules.current(brew)
	if session.mode ~= "arena" or not brew or not step then
		return
	end
	local infusion = session.infusion
	local carry = session.carry
	if infusion then
		if carry then
			say(session, "Hands full: something is already steeping")
			return
		end
		local grade: Types.PrepGrade = PrepRules.gradeInfuse(steepFraction(infusion))
		local score = PrepRules.GRADE_SCORE[grade] or 0
		session.infusion = nil
		setJarColor(session, nil)
		session.carry = {
			kind = "ingredient",
			ingredientId = infusion.ingredientId,
			fuelId = nil,
			prepared = true,
			prepScore = score,
			prepGrade = grade,
		}
		session.lastPrepGrade = grade
		refreshCarryVisual(session)
		cue(session, if grade == "bitter" or grade == "weak" then "Miss" else "Prepared")
		say(
			session,
			`{PrepRules.GRADE_LABEL[grade]} Steeped {ingredientName(infusion.ingredientId)}`
		)
		session.dirty = true
		return
	end
	local id: string? = nil
	if carry and carry.kind == "ingredient" and not carry.prepared then
		id = carry.ingredientId
	end
	local early = earlyInfuseStep(brew)
	local fits = id ~= nil
		and (
			(step.prep == "infuse" and id == step.ingredientId and not brew.added)
			or (early ~= nil and id == early.ingredientId)
		)
	if not id or not fits then
		say(session, "Bring a raw ingredient the recipe says to steep")
		return
	end
	session.infusion = { ingredientId = id, start = Workspace:GetServerTimeNow() }
	session.carry = nil
	session.lastPrepGrade = nil
	clearCarryVisual(session)
	local ingredient = Ingredients.byId[id]
	setJarColor(session, if ingredient then ingredient.color else nil)
	cue(session, "Add")
	say(session, "Steeping! Come back and pull it at the gold mark")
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

-- Leaving the camp. The camp keeps players inside (see step) unless they go out
-- through the entrance; abandoning a brew in progress asks first.
local function beginLeave(session: Session)
	local brew = session.brew
	if (brew and not brew.complete) or session.potionReady then
		session.brew = nil
		session.potionReady = false
		session.finished = nil
		session.stirSpeed:clear()
		clearInfusion(session)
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
	{ key = "grind", object = "Mortar", action = "Crush" },
	{ key = "infuse", object = "Steeping jar", action = "Steep / Pull" },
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
	elseif key == "infuse" then
		interactInfuse(session)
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
		clearInfusion(session)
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
		local early = earlyInfuseStep(brew)
		local earlyOk = early ~= nil
			and arg == early.ingredientId
			and session.infusion == nil
			and not (step.prep == "infuse" and not brew.added)
		if (arg ~= step.ingredientId or brew.added) and not earlyOk then
			say(session, "Follow the unlocked recipe card")
			return
		end
		if session.infusion and session.infusion.ingredientId == arg then
			say(session, `{ingredientName(arg)} is already steeping in the jar`)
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
			chopTap(session, arg)
		end
	elseif verb == "crush" then
		if session.mode == "prep" and session.station == "grind" and near(session, "grind") then
			crushReport(session, arg)
		end
	elseif verb == "stir" then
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
		local brew = session.brew
		if session.mode == "stir" and brew and near(session, "cauldron") then
			session.stirSpeed:add(os.clock(), strokes)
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
		chopPattern = "steady",
		chopTimes = {},
		chopResults = {},
		crushPattern = "spiral",
		crushStart = 0,
		crushDone = 0,
		crushWeighted = 0,
		infusion = nil,
		lastPrepGrade = nil,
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
		if session.mode == "prep" and session.station == "chop" then
			expireChopNotes(session)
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
				prepGrade = if #brew.prepScores > 0
					then PrepRules.scoreGrade(BrewRules.prepScore(brew))
					else nil,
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
