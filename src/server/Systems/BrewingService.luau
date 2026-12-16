--!strict
-- Server-authoritative personal brewing. Owns each player's brew, held item,
-- station mode and preparation progress. Clients only send requests (verbs) and
-- render the snapshots this module sends back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local ArenaStationAppearance = require(script.Parent.ArenaStationAppearance)
local PluckRules = require(ReplicatedStorage.Shared.Brewing.PluckRules)
local PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)
local CutTrace = require(ReplicatedStorage.Shared.Brewing.CutTrace)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local StirSpeed = require(ReplicatedStorage.Shared.Brewing.StirSpeed)
local Types = require(ReplicatedStorage.Shared.Types)

local CampService = require(script.Parent.CampService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local UpgradeService = require(script.Parent.UpgradeService)
local SkillRules = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)
local skillRandom = Random.new()

type Camp = CampService.Camp
type StationKey = "cauldron" | "fire" | "exit" | "cupboard" | "chop" | "grind" | "infuse" | "bin"

type Carry = {
	kind: "ingredient",
	ingredientId: string?,
	prepared: boolean,
	prepScore: number?, -- 0-1 grade of the preparation, once prepared
	prepGrade: Types.PrepGrade?,
}

-- What is steeping in the infusing jar.
type Infusion = {
	ingredientId: string,
	start: number,
	seconds: number,
	goldStart: number,
	goldEnd: number,
}
type ReadyInfusion = { ingredientId: string, score: number, grade: Types.PrepGrade }

type Session = {
	player: Player,
	camp: Camp,
	active: boolean,
	mode: Types.Mode,
	station: Types.PrepKind?,
	prepProgress: number,
	prepGo: number,
	pluckRound: PluckRules.Round?,
	lastMasks: { [string]: string },
	cupboardOpen: boolean,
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
	guest: Model?,
	arrival: number?,
	dirty: boolean,
	lastSent: number,
	stirSpeed: StirSpeed.StirSpeed,
	-- Chopping rhythm lane (PrepRules): note i reaches the blade at
	-- chopStart + chopTimes[i]; chopResults[i] is its grade, "" until played.
	chopStart: number, -- server time
	chopPattern: string,
	chopTimeScale: number,
	chopTimes: { number },
	chopResults: { string },
	-- Crushing: progress along the path, accuracy-weighted progress.
	crushPattern: string,
	crushControlScale: number,
	crushStart: number, -- os.clock()
	crushDone: number,
	crushWeighted: number,
	infusion: Infusion?,
	readyInfusion: ReadyInfusion?,
	infusionTint: Tween?, -- what is in the steeping jar
	lastPrepGrade: Types.PrepGrade?, -- shown in the snapshot after a prep
	recipeMenuOpen: boolean,
	lastInside: Vector3?, -- last position seen inside the camp
	testing: boolean, -- a minigame test (Config.Testing.MinigameTest) is running
}

local BrewingService = {}

local TUNING: Types.BrewTuning = Config.Brewing
local MAX_VERTICAL_REACH = 6
local PROMPT_DEBOUNCE = 0.15

-- Per-verb rate limits (per second, burst). Stroke verbs also pay per stroke.
local VERB_LIMITS: { [string]: { rate: number, burst: number } } = {
	skipIntro = { rate = 1, burst = 1 },
	hello = { rate = 1, burst = 3 },
	selectRecipe = { rate = 2, burst = 3 },
	pick = { rate = 4, burst = 4 },
	closeCupboard = { rate = 4, burst = 4 },
	fire = { rate = 3, burst = 3 },
	dial = { rate = 12, burst = 12 },
	back = { rate = 4, burst = 4 },
	chop = { rate = 8, burst = 8 },
	pluck = { rate = 7, burst = 7 },
	stir = { rate = 15, burst = 15 },
	crush = { rate = 15, burst = 15 },
	closeRecipeMenu = { rate = 3, burst = 3 },
}

local nextPluckId = 0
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

-- Ends a minigame test without paying out anything (defined with the test API).
local endTest: (Session, string?) -> ()

local function near(session: Session, key: StationKey): boolean
	if session.testing then
		return true -- test minigames run from anywhere in the camp
	end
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

	local templateName = if carry.prepared then "IngredientBowl" else "HerbBundle"
	local source = carryTemplate(templateName)
	if not source then
		return
	end
	local model = source:Clone()
	model.Name = "CarriedItem"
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

local function prepArtwork(name: string): Model?
	local assets = ServerStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("PrepArtwork")
	local model = folder and folder:FindFirstChild(name)
	return if model and model:IsA("Model") then model else nil
end

local function artworkPieceVisible(piece: Model, visible: boolean)
	for _, part in piece:GetDescendants() do
		if part:IsA("BasePart") then
			part.Transparency = if visible then 0 else 1
		end
	end
end

local function showPrepVisual(session: Session, kind: Types.PrepKind, ingredientId: string)
	clearPrepVisual(session)
	if kind == "infuse" then
		return
	end
	local stationName = if kind == "chop" or kind == "pluck"
		then "ChoppingStation"
		else "GrindingStation"
	local equipment = session.camp.model:FindFirstChild("Equipment")
	local station = equipment and equipment:FindFirstChild(stationName)
	local socket = station and station:FindFirstChild("IngredientSocket")
	local shared = ReplicatedStorage.Shared.Brewing
	if kind == "chop" and station and socket and socket:IsA("BasePart") then
		local set = require(shared.ExtraCuts)[session.chopPattern]
		if set then
			local board = socket.CFrame
				* CFrame.new(0, 0.05, 0)
				* CFrame.Angles(0, math.rad(set.poses.main.yaw), 0)
			local model = Instance.new("Model")
			model.Name = "PreparingIngredient"
			model:SetAttribute("BoardSet", session.chopPattern)
			model.WorldPivot = board
			for _, piece in set.pieces do
				local fragment = shared.CutMeshes[session.chopPattern][piece.name]:Clone()
				fragment:PivotTo(board * CFrame.new(unpack(piece.position)))
				fragment.Parent = model
			end
			model:ScaleTo(0.58)
			model.Parent = station
			session.prepVisual = model
			return
		end
	end
	if
		kind == "pluck"
		and session.pluckRound
		and station
		and socket
		and socket:IsA("BasePart")
		and shared:FindFirstChild("SprigModels")
	then
		local model = require(shared.SprigAssembly).assemble(
			session.pluckRound,
			station,
			socket.CFrame * CFrame.new(0, 0.1, 0),
			0.58
		)
		model.Name = "PreparingIngredient"
		session.prepVisual = model
		return
	end
	local plantAssets = ReplicatedStorage.Shared.Brewing:FindFirstChild("PluckPlantAssets")
	local plant = if kind == "pluck" and plantAssets
		then plantAssets:FindFirstChild(ingredientId) or plantAssets:FindFirstChild("sunbloom")
		else nil
	local sprig = plant and plant:FindFirstChild("Sprig")
	local staged = if kind == "chop" and ingredientId == "moonberry"
		then prepArtwork("MoonberryChop")
		elseif kind == "grind" and ingredientId == "emberroot" then prepArtwork(
			"EmberrootGrind"
		)
		else nil
	local source = if sprig and sprig:IsA("Model")
		then sprig
		else staged or carryTemplate("HerbBundle")
	if not station or not socket or not socket:IsA("BasePart") or not source then
		return
	end
	local model = source:Clone()
	model.Name = "PreparingIngredient"
	local round = session.pluckRound
	if plant and round and source == sprig then
		for _, child in model:GetChildren() do
			if child:IsA("Model") and child.Name:match("^Leaf_%d+$") then
				child:Destroy()
			end
		end
		local pairs = math.ceil(#round.leaves / 2)
		for index, condition in round.leaves do
			local sourceLeaf = plant:FindFirstChild(condition)
			if sourceLeaf and sourceLeaf:IsA("Model") then
				local leaf = sourceLeaf:Clone()
				leaf.Name = "Leaf_" .. index
				local side = if index % 2 == 0 then 1 else -1
				local height = 1.55 - math.floor((index - 1) / 2) * (2.75 / math.max(1, pairs - 1))
				local scale = if pairs >= 5 then 0.46 else 0.63
				leaf:ScaleTo(scale)
				leaf:PivotTo(
					CFrame.new(0, 0.04, height)
						* CFrame.Angles(0, 1.02 * side, 0)
						* CFrame.new(0, 0, -scale * 0.9)
				)
				leaf.Parent = model
			end
		end
		model:ScaleTo(0.58)
	end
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
	if staged then
		for _, stage in model:GetChildren() do
			if stage:IsA("Model") then
				artworkPieceVisible(
					stage,
					stage.Name:match("^Raw_") ~= nil or stage.Name == "Stage_0"
				)
			end
		end
	end
	if kind == "pluck" and station:FindFirstChild("ArenaChoppingBoard") then
		local planter = ArenaStationAppearance.addPlanter(model, CFrame.new(destination.Position))
		if planter then
			local planterRest = planter:GetPivot()
			model:PivotTo(model:GetPivot() + Vector3.yAxis * (0.71 * 0.72))
			planter:PivotTo(planterRest)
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
	local boardSet = model:GetAttribute("BoardSet")
	if boardSet then
		local set = require(ReplicatedStorage.Shared.Brewing.ExtraCuts)[boardSet]
		local completed = math.round(session.prepProgress * #set.steps)
		for _, piece in set.pieces do
			local pos = Vector3.new(unpack(piece.position))
			for i = 1, completed do
				local delta = set.steps[i].offsets[piece.name]
				if delta then
					pos += Vector3.new(unpack(delta))
				end
			end
			local fragment = model:FindFirstChild(piece.name)
			if fragment and fragment:IsA("Model") then
				fragment:PivotTo(model:GetPivot() * CFrame.new(pos * model:GetScale()))
			end
		end
		return
	end
	if model:FindFirstChild("Raw_1") then
		local cutCount = math.floor(session.prepProgress * 8 + 0.25)
		for index = 1, 8 do
			local raw = model:FindFirstChild("Raw_" .. index)
			local cut = model:FindFirstChild("Cut_" .. index)
			if raw and raw:IsA("Model") and cut and cut:IsA("Model") then
				artworkPieceVisible(raw, index > cutCount)
				artworkPieceVisible(cut, index <= cutCount)
			end
		end
		return
	end
	if model:FindFirstChild("Stage_0") then
		local stage = if session.prepProgress >= 0.75
			then 2
			elseif session.prepProgress >= 0.33 then 1
			else 0
		if model:GetAttribute("GrindArtStage") ~= stage then
			model:SetAttribute("GrindArtStage", stage)
			for index = 0, 2 do
				local group = model:FindFirstChild("Stage_" .. index)
				if group and group:IsA("Model") then
					artworkPieceVisible(group, stage == index)
				end
			end
		end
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
	session.prepGo = 0
	session.pluckRound = nil
	session.prepProgress = 0
	session.cupboardOpen = false
	session.dirty = true
end

-- Put the held item back. Ingredients return to stock.
local function returnCarry(session: Session)
	local carry = session.carry
	if carry and carry.kind == "ingredient" and carry.ingredientId and not session.testing then
		InventoryService.refund(session.player, carry.ingredientId)
	end
	session.carry = nil
	clearCarryVisual(session)
	session.dirty = true
end

local function deactivate(session: Session)
	if session.testing then
		endTest(session, nil)
	end
	if session.mode == "prep" and session.carry then
		-- Leaving mid-prep keeps the raw ingredient in hand; returnCarry restocks it.
		session.carry.prepared = false
	end
	toArena(session)
	returnCarry(session)
	session.active = false
	session.recipeMenuOpen = false
	session.message = nil
	session.dirty = true
end

-- Snapshot ------------------------------------------------------------------------

local function stationLabel(kind: Types.PrepKind): string
	return if kind == "chop" or kind == "pluck"
		then "chopping board"
		elseif kind == "grind" then "mortar"
		else "steeping jar"
end

local function pendingInfuseStep(brew: Types.BrewState?): Types.RecipeStep?
	if not brew or brew.complete then
		return nil
	end
	local first = brew.stepIndex + (if brew.added then 1 else 0)
	for index = first, #brew.recipe.steps do
		local step = brew.recipe.steps[index]
		if step.prep == "infuse" then
			return step
		end
	end
	return nil
end

local function brewLocked(session: Session): boolean
	local brew = session.brew
	return session.potionReady or (brew ~= nil and not brew.complete)
end

local function hint(session: Session): string
	if session.message and os.clock() < session.messageUntil then
		return session.message
	end
	local brew = session.brew
	if session.potionReady then
		return "Your potion is ready: collect it at the cauldron"
	end
	if session.brew and session.brew.brewing then
		return "Your potion is brewing..."
	end
	if not brew or brew.complete then
		return "Interact with the cauldron to choose a potion"
	end
	local step = BrewRules.current(brew)
	if not step then
		return ""
	end
	local name = ingredientName(step.ingredientId)
	if session.mode == "prep" then
		return if session.station == "chop"
			then "Swipe along the gold line to cut"
			elseif
				session.station == "pluck"
			then "Pick healthy pieces and leave damaged ones on the plant."
			else "Tap as each note crosses the mortar marker"
	end
	local carry = session.carry
	if carry and carry.kind == "ingredient" and not carry.prepared then
		local plannedSteep = pendingInfuseStep(brew)
		if plannedSteep and carry.ingredientId == plannedSteep.ingredientId then
			return `Take {ingredientName(carry.ingredientId)} to the steeping jar`
		end
	end
	if
		not carry
		and not session.infusion
		and not session.readyInfusion
		and brew.stepIndex == 1
		and not brew.added
	then
		local plannedSteep = pendingInfuseStep(brew)
		if plannedSteep then
			return `Start steeping {ingredientName(plannedSteep.ingredientId)} from the cupboard`
		end
	end
	if not brew.lit then
		return "Flip the fire switch at the base of the cauldron"
	end
	if carry then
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
		return `{name} is steeping: pull it from the jar while the marker is in gold`
	end
	if
		session.readyInfusion
		and not brew.added
		and session.readyInfusion.ingredientId == step.ingredientId
	then
		return `Collect the steeped {name} at the jar`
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
		return "Too cold: turn the heat dial up"
	elseif warning == "hot" then
		return "Too hot: turn the heat dial down"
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
				elseif step.prep == "grind" then "Crush & add"
				elseif step.prep == "pluck" then "Pluck & add"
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
		added = brew.added,
		progress = BrewRules.progress(brew),
		heat = brew.heat,
		lit = brew.lit,
		dial = brew.dial,
		stirSpeed = brew.stirSpeed,
		heatRange = BrewRules.heatBand(brew, current, TUNING),
		stirRange = BrewRules.stirRange(brew, current),
		stirPattern = BrewRules.stirPattern(brew),
		warning = BrewRules.warning(brew, TUNING),
		brewing = brew.brewing,
		brewLeft = brew.brewLeft,
		brewTotal = TUNING.BrewStageSeconds,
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
	if not brew or brew.complete or brew.brewing or session.mode ~= "arena" then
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
				return if step.prep == "pluck" then "chop" else step.prep
			end
		end
		return "cauldron"
	end
	local jarIngredient = session.infusion or session.readyInfusion
	if jarIngredient and not brew.added and jarIngredient.ingredientId == step.ingredientId then
		return "infuse"
	end
	if
		not session.infusion
		and not session.readyInfusion
		and brew.stepIndex == 1
		and not brew.added
		and pendingInfuseStep(brew)
	then
		return "cupboard"
	end
	if not brew.lit then
		return "fire"
	end
	if not brew.added then
		return "cupboard"
	end
	return "cauldron"
end

local DataService = require(script.Parent.DataService)
local Looks = require(script.Parent.Parent.Lib.CustomerLooks)
-- After the first order is served the guide points out of the camp to the
-- market square in front of it for a while. Weak-keyed so leavers are forgotten.
local MARKET_HINT_SECONDS = 90
local marketUntil: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

local intro = Config.FirstOrder
local function order(player: Player): number
	local profile = DataService.get(player)
	return if profile then profile.firstOrder else -1
end

local function serveFirst(session: Session, who: Player, marker: BasePart)
	if who ~= session.player or sessions[who] ~= session or marker.Parent ~= session.guest then
		return
	end
	local root = rootOf(who)
	local p = DataService.get(who)
	if
		not root
		or (root.Position - marker.Position).Magnitude > 9
		or not p
		or p.firstOrder <= 0
	then
		return
	end
	local quality = p.firstOrder
	p.firstOrder = -1
	marketUntil[who] = os.clock() + MARKET_HINT_SECONDS
	session.message = nil
	local prompt = marker:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = false
	end
	session.dirty = true
	local xp = Config.Upgrades.XP
	DataService.addCoins(who, intro.Gold)
	UpgradeService.award(
		who,
		math.max(xp.First, xp.Batch + xp.Sale) + (if quality == 100 then xp.Perfect else 0)
	)
	InventoryService.toast(
		who,
		"Thank you!   +" .. intro.Gold .. " gold  ·  First order served!",
		"good"
	)
	cue(session, "Collect")
end

local function updateGuest(session: Session, dt: number)
	local who = session.player
	local status = order(who)
	local guest = session.guest
	if status < 0 and not guest then
		return
	end
	local origin = session.camp.cframe * CFrame.new(4, 0, 20)
	if not guest then
		if not session.active or not rootOf(who) then
			return
		end
		guest = Instance.new("Model")
		guest.Name = "FirstCustomer"
		local start = origin * CFrame.new(0, 0, 16)
		guest.WorldPivot = start
		local marker = Instance.new("Part")
		marker.Name = "Handoff"
		marker.Size = Vector3.one
		marker.Anchored = true
		marker.CanTouch, marker.CanQuery, marker.CanCollide = false, false, false
		marker.Transparency = 1
		marker.CFrame = start * CFrame.new(0, 1.6, 0)
		marker.Parent = guest
		if not Looks.mount(guest, start, who.UserId) then
			marker.Transparency = 0
			marker.Shape = Enum.PartType.Ball
			marker.Material = Enum.Material.Neon
			marker.Color = Color3.fromRGB(255, 190, 73)
		end
		guest.Parent = session.camp.model
		session.guest, session.arrival, session.dirty = guest, 0, true
	end
	local t = session.arrival or 0
	if status < 0 then
		if t < 1 then
			t = 1
		end
		t += dt / 1.5
		if t >= 2 then
			guest:Destroy()
			session.guest = nil
			return
		end
	elseif t < 1 then
		t = math.min(1, t + dt / 1.65)
	else
		local marker = guest:FindFirstChild("Handoff") :: BasePart
		if status > 0 and not marker:FindFirstChild("FirstSale") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "FirstSale"
			prompt.ActionText = "Serve"
			prompt.ObjectText = "Healing I"
			prompt.RequiresLineOfSight = false
			prompt.MaxActivationDistance = 8
			prompt:SetAttribute("OwnerUserId", who.UserId)
			table.insert(
				session.connections,
				prompt.Triggered:Connect(function(p)
					serveFirst(session, p, marker)
				end)
			)
			prompt.Parent = marker
		end
		return
	end
	session.arrival = t
	local phase = t * math.pi * 8
	local walk = math.abs(1 - t)
	guest:PivotTo(
		origin
			* CFrame.new(0, 0.23 * math.abs(math.sin(phase)), 16 * walk)
			* CFrame.Angles(0, if t > 1 then math.pi else math.clamp((t - 0.8) * 5, 0, 1) * 1.22, 0)
			* CFrame.Angles(0, 0, 0.09 * math.sin(phase))
	)
end

local function guidance(session: Session): (string?, Vector3?, string?)
	local n = order(session.player)
	if n < 0 then
		local until_ = marketUntil[session.player]
		if until_ and session.active and os.clock() < until_ then
			-- The market ring: open ground between the camp backs and the town
			-- wall (Config.Map.Hub.OuterWalkInnerRadius out to the plaza edge).
			-- Aim at the lane beside this camp so the arrow leads out of the
			-- entrance and round, not through the camp's back wall.
			local hub = Config.Camps.HubCenter
			local out = session.camp.cframe.Position - hub
			local flat = Vector3.new(out.X, 0, out.Z).Unit
			local lane = CFrame.Angles(0, math.rad(30), 0) * flat
			local square = hub + lane * Config.Map.Hub.MarketRadius + Vector3.new(0, 1, 0)
			return "market", square, "exit"
		end
		marketUntil[session.player] = nil
		return nil, nil, nil
	end
	if n > 0 then
		return "serve", session.camp.cframe:PointToWorldSpace(Vector3.new(4, 2, 20)), nil
	end
	if session.recipeMenuOpen then
		return "choose", nil, nil
	end
	if session.cupboardOpen then
		return "pick", nil, nil
	end
	if session.mode == "prep" then
		return "chopping", nil, nil
	end
	if session.mode == "stir" then
		return "stirring", nil, nil
	end
	local key = (nextStation(session) or "cauldron") :: StationKey
	local stage: string = key
	if key == "cauldron" then
		stage = if session.potionReady
			then "collect"
			elseif not brewLocked(session) then "start"
			elseif session.carry then "add"
			else "stir"
	end
	return stage, session.camp.markers[key].Position, key
end

local function unlockedRecipes(player: Player): { [string]: boolean }
	local profile = DataService.get(player)
	return Recipes.ownership(if profile then profile.learnedRecipes else nil)
end

local function send(session: Session)
	local brew = session.brew
	local carry = session.carry
	local carrying: string? = nil
	if carry then
		carrying =
			`{if carry.prepared then "Prepared " else ""}{ingredientName(carry.ingredientId)}{if carry.prepGrade
				then ` ({PrepRules.GRADE_LABEL[carry.prepGrade]})`
				else ""}`
	end
	local infusion = session.infusion
	local infusing = infusion and Ingredients.byId[infusion.ingredientId]
	local guide, guideAt, guideStation = guidance(session)
	local snapshot: Types.BrewSnapshot = {
		guide = guide,
		guideAt = guideAt,
		guideStation = guideStation,
		camp = session.camp.model,
		active = session.active,
		mode = session.mode,
		station = session.station,
		prepProgress = session.prepProgress,
		prepGo = session.prepGo,
		unlocked = if session.recipeMenuOpen
			then (if guide == "choose"
				then { [intro.Recipe] = true }
				else unlockedRecipes(session.player))
			else nil,
		jarId = if infusion
			then infusion.ingredientId
			elseif session.readyInfusion then session.readyInfusion.ingredientId
			else nil,
		pluckRound = session.pluckRound,
		cupboardOpen = session.cupboardOpen,
		potionReady = session.potionReady,
		carrying = carrying,
		hint = hint(session),
		recipe = if brew then recipeView(brew) else nil,
		nextStation = if Config.Brewing.StationGlow
			then (guideStation or nextStation(session))
			else nil,
		chopStart = session.chopStart,
		chopPattern = session.chopPattern,
		chopTimeScale = session.chopTimeScale,
		chopResults = session.chopResults,
		crushPattern = session.crushPattern,
		crushControlScale = session.crushControlScale,
		infusing = if infusing then infusing.name else nil,
		infuseStart = if infusion then infusion.start else 0,
		infuseSeconds = if infusion then infusion.seconds else Config.Prep.InfuseSeconds,
		infuseGoldStart = if infusion then infusion.goldStart else nil,
		infuseGoldEnd = if infusion then infusion.goldEnd else nil,
		infuseColor = if infusing then infusing.color else nil,
		prepGrade = session.lastPrepGrade,
		recipeMenuOpen = session.recipeMenuOpen,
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
	model:SetAttribute(
		"Brewing",
		brew ~= nil and not brew.complete and (brew.added or brew.brewing)
	)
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
			elseif not brewLocked(session) then "Start brewing"
			elseif brew and brew.brewing then "Brewing..."
			elseif carry then "Add"
			else "Stir"
		if prompt.ActionText ~= text then
			prompt.ActionText = text
		end
	end

	-- The fire switch prompt says which way it will flip.
	local firePrompt = session.prompts.fire
	if firePrompt then
		local text = if brew and brew.lit then "Fire off" else "Fire on"
		if firePrompt.ActionText ~= text then
			firePrompt.ActionText = text
		end
	end
	CampService.setFireSwitch(session.camp, brew ~= nil and brew.lit)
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
	session.dirty = true
end

-- The fire switch at the base of the cauldron: on or off. The heat dial on the
-- cauldron screen then sets the temperature while the fire is on.
local function interactFire(session: Session)
	local brew = session.brew
	if session.mode ~= "arena" or not brew or not BrewRules.current(brew) then
		return
	end
	if BrewRules.setFire(brew, not brew.lit) then
		cue(session, if brew.lit then "Ignite" else "Drop")
		say(session, if brew.lit then "The fire is on: set the heat dial" else "The fire is off")
		session.dirty = true
	end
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
	local profile = DataService.get(session.player)
	local first = profile ~= nil and profile.firstOrder == 0 and brew.recipe.id == intro.Recipe
	local stored = result.doses - (if first then 1 else 0)
	if PotionService.stockRoom(session.player, brew.recipe.id) < stored then
		say(session, `Your {brew.recipe.name} stock is full: take some from its dispenser`)
		return
	end
	local added = PotionService.addToStock(session.player, brew.recipe.id, stored, result.quality)
	if first and profile then
		profile.firstOrder = math.max(1, result.quality)
		profile.stats.brewed += 1
	end
	session.lastResult = result
	session.finished = nil
	session.potionReady = false
	if added > 0 and not first then
		local xp = Config.Upgrades.XP
		UpgradeService.award(
			session.player,
			xp.Batch + (if result.quality == 100 then xp.Perfect else 0)
		)
		if added > brew.recipe.batch then
			InventoryService.toast(session.player, "Master’s Touch  ·  +1 dose!", "good")
		end
		if skillRandom:NextNumber() < (brew.saveChance or 0) and #brew.recipe.steps > 0 then
			local id =
				brew.recipe.steps[skillRandom:NextInteger(1, #brew.recipe.steps)].ingredientId
			if id and InventoryService.add(session.player, id, 1) > 0 then
				InventoryService.toast(
					session.player,
					"Recovered 1 " .. InventoryService.name(id),
					"good"
				)
			end
		end
	end
	cue(session, "Collect")
	local tier = CampService.refreshLayout(session.player)
	if tier and tier ~= "Starter" then
		InventoryService.toast(session.player, `Your camp is now {tier}!`, "good")
	end
	if first then
		say(session, "One bottle for your customer!")
		return
	end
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
	if not brewLocked(session) then
		if
			order(session.player) == 0
			and InventoryService.count(session.player, "coppercarrot") < 1
		then
			InventoryService.add(session.player, "coppercarrot", 1)
		elseif InventoryService.tryRescue(session.player) then
			InventoryService.toast(
				session.player,
				"The guild left starter ingredients in your cupboard.",
				"good"
			)
		end
		session.recipeMenuOpen = true
		session.cupboardOpen = false
		session.dirty = true
		return
	end
	if not brew or not BrewRules.current(brew) then
		return
	end
	session.cupboardOpen = false
	local carry = session.carry
	if not carry then
		session.mode = "stir"
		session.dirty = true
		return
	end
	local id = carry.ingredientId
	if id and BrewRules.add(brew, id, carry.prepared, carry.prepScore) then
		session.carry = nil
		clearCarryVisual(session)
		cue(session, "Add")
		say(session, "Added! Stir at the right pace to brew")
	elseif not brew.lit then
		say(session, "Switch the fire on first: the switch is at the base of the cauldron")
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
	if session.testing then
		cue(session, "Prepared")
		endTest(
			session,
			`Test done: {PrepRules.GRADE_LABEL[grade]} ({math.floor(score * 100 + 0.5)}%)`
		)
		return
	end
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
	session.prepGo = Workspace:GetServerTimeNow() + 1.2
	session.station = kind
	session.prepProgress = 0
	session.lastPrepGrade = nil
	if kind == "chop" or kind == "grind" then
		session.chopStart = session.prepGo
		local rarity = Ingredients.rarityById[step.ingredientId]
		session.chopTimeScale =
			PrepRules.timedScale(rarity, session.brew and session.brew.prepTempo)
		if kind == "chop" then
			session.chopPattern = assert(
				CutTrace.names[(step.ingredientId:gsub("_", "")):lower()],
				"No cut set for " .. step.ingredientId
			)
			session.chopTimes = {}
			session.chopResults = table.create(#CutTrace.paths[session.chopPattern], "")
		else
			session.chopPattern = PrepRules.mortarPattern(rarity, step.ingredientId)
			session.chopTimes = PrepRules.chopNoteTimes(session.chopPattern, session.chopTimeScale)
			session.chopResults = table.create(#session.chopTimes, "")
		end
	elseif kind == "pluck" then
		nextPluckId += 1
		local round = PluckRules.new(
			nextPluckId,
			Ingredients.rarityById[step.ingredientId],
			Random.new(),
			step.ingredientId,
			if session.brew then session.brew.recipe.tier else 1,
			session.lastMasks[step.ingredientId]
		)
		local mask = {}
		for i, state in round.leaves do
			mask[i] = if state == "healthy" then "1" else "0"
		end
		session.lastMasks[step.ingredientId] = table.concat(mask)
		session.pluckRound = round
	end
	session.cupboardOpen = false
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
	local index = PrepRules.chopTarget(
		session.chopTimes,
		session.chopResults,
		t,
		session.chopTimeScale,
		session.chopPattern
	)
	if not index then
		return -- a stray tap between notes
	end
	local grade: Types.PrepGrade = PrepRules.gradeChop(
		t - session.chopTimes[index],
		session.chopTimeScale,
		session.chopPattern
	) or "miss"
	session.chopResults[index] = grade
	cue(session, if grade == "miss" then "Miss" else "Grind")
	afterChopNote(session)
end

-- Notes that slid past the blade without a tap are misses.
local function expireChopNotes(session: Session)
	local t = Workspace:GetServerTimeNow() - session.chopStart
	local changed = false
	local expireAfter = PrepRules.chopMissSeconds(session.chopPattern, session.chopTimeScale)
		+ Config.Prep.ChopMaxTapLag
	for i, noteTime in session.chopTimes do
		if session.chopResults[i] == "" and t > noteTime + expireAfter then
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
local function _crushReport(session: Session, report: unknown)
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
	return (Workspace:GetServerTimeNow() - infusion.start) / infusion.seconds
end

local function jarLiquid(session: Session): BasePart?
	local marker = session.camp.markers.infuse
	local jar = marker.Parent
	local liquid = jar and jar:FindFirstChild("Liquid")
	return if liquid and liquid:IsA("BasePart") then liquid else nil
end

local function setJarColor(session: Session, color: Color3?)
	if session.infusionTint then
		session.infusionTint:Cancel()
		session.infusionTint = nil
	end
	local liquid = jarLiquid(session)
	if not liquid then
		return
	end
	local jar = liquid.Parent
	local previous = jar and jar:FindFirstChild("InfusionArtwork")
	if previous then
		previous:Destroy()
	end
	local water = Color3.fromRGB(196, 224, 232)
	liquid.Color = water
	liquid.Transparency = 0.55
	if not color then
		return
	end
	local tween = TweenService:Create(
		liquid,
		TweenInfo.new(
			if session.infusion then session.infusion.seconds else Config.Prep.InfuseSeconds,
			Enum.EasingStyle.Linear
		),
		{
			Color = color,
			Transparency = 0.33,
		}
	)
	session.infusionTint = tween
	tween:Play()
	if jar and session.infusion and session.infusion.ingredientId == "frostmint" then
		local source = prepArtwork("FrostmintInfusion")
		if source then
			local leaves = source:Clone()
			leaves.Name = "InfusionArtwork"
			leaves:PivotTo(CFrame.new(liquid.Position + Vector3.yAxis * (liquid.Size.X * 0.5)))
			leaves.Parent = jar
		end
	end
end

-- Empty the jar, giving the raw ingredient back (brew abandoned or restarted).
local function clearInfusion(session: Session)
	local infusion = session.infusion or session.readyInfusion
	if not infusion then
		return
	end
	if not session.testing then
		InventoryService.refund(session.player, infusion.ingredientId)
	end
	session.infusion = nil
	session.readyInfusion = nil
	setJarColor(session, nil)
	session.dirty = true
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
	local ready = session.readyInfusion
	if infusion then
		local grade =
			PrepRules.gradeInfuse(steepFraction(infusion), infusion.goldStart, infusion.goldEnd)
		ready = {
			ingredientId = infusion.ingredientId,
			score = PrepRules.GRADE_SCORE[grade],
			grade = grade,
		}
		session.infusion = nil
		session.readyInfusion = ready
		setJarColor(session, nil)
		cue(session, if grade == "weak" or grade == "bitter" then "Miss" else "Prepared")
		session.dirty = true
	end
	if ready then
		if
			session.carry
			or brew.added
			or step.prep ~= "infuse"
			or step.ingredientId ~= ready.ingredientId
		then
			say(
				session,
				`{PrepRules.GRADE_LABEL[ready.grade]} {ingredientName(ready.ingredientId)} is ready at the jar`
			)
			return
		end
		local grade = ready.grade
		session.readyInfusion = nil
		session.carry = {
			kind = "ingredient",
			ingredientId = ready.ingredientId,
			prepared = true,
			prepScore = ready.score,
			prepGrade = grade,
		}
		session.lastPrepGrade = grade
		refreshCarryVisual(session)
		say(session, `{PrepRules.GRADE_LABEL[grade]} Steeped {ingredientName(ready.ingredientId)}`)
		session.dirty = true
		return
	end
	local carry = session.carry
	local id = if carry
			and carry.kind == "ingredient"
			and not carry.prepared
		then carry.ingredientId
		else nil
	local planned = pendingInfuseStep(brew)
	if not id or not planned or planned.ingredientId ~= id then
		say(session, "Bring the ingredient marked Steep on your recipe")
		return
	end
	local seconds, goldStart, goldEnd =
		PrepRules.infuseWindow(id, Ingredients.rarityById[id], brew.recipe.tier, brew.prepTempo)
	session.infusion = {
		ingredientId = id,
		start = Workspace:GetServerTimeNow(),
		seconds = seconds,
		goldStart = goldStart,
		goldEnd = goldEnd,
	}
	session.carry = nil
	session.lastPrepGrade = nil
	clearCarryVisual(session)
	local ingredient = Ingredients.byId[id]
	setJarColor(session, if ingredient then ingredient.color else nil)
	cue(session, "Add")
	say(session, "Steeping! One pull. Aim for the gold")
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

local STATION_PROMPTS: { { key: StationKey, object: string, action: string } } = {
	{ key = "cauldron", object = "Cauldron", action = "Start brewing" },
	{ key = "fire", object = "Fire switch", action = "Fire on" },
	{ key = "cupboard", object = "Cupboard", action = "Open" },
	{ key = "chop", object = "Chopping board", action = "Prepare" },
	{ key = "grind", object = "Mortar", action = "Crush" },
	{ key = "infuse", object = "Steeping jar", action = "Steep / Pull" },
	{ key = "bin", object = "Bin", action = "Drop item" },
}

local function onStation(session: Session, key: StationKey)
	if not DataService.get(session.player) then
		say(session, "Loading your ingredients…")
		return
	end
	local n = order(session.player)
	if n > 0 or (n == 0 and key ~= (nextStation(session) or "cauldron")) then
		return
	end
	if not session.active or (not brewLocked(session) and key ~= "cauldron") then
		return
	end
	if key == "cauldron" then
		interactCauldron(session)
	elseif key == "fire" then
		interactFire(session)
	elseif key == "cupboard" then
		interactCupboard(session)
	elseif key == "chop" then
		local step = BrewRules.current(session.brew)
		interactPrep(session, if step and step.prep == "pluck" then "pluck" else "chop")
	elseif key == "grind" then
		interactPrep(session, "grind")
	elseif key == "infuse" then
		interactInfuse(session)
	elseif key == "bin" then
		interactBin(session)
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

	if verb == "skipIntro" then
		local p = DataService.get(player)
		if p and p.firstOrder == 0 and not brewLocked(session) then
			p.firstOrder = -1
			session.recipeMenuOpen = false
			session.dirty = true
		end
		return
	end
	if
		(verb == "chop" or verb == "crush" or verb == "pluck")
		and Workspace:GetServerTimeNow() < session.prepGo
	then
		return
	end
	if verb == "back" then
		if session.testing then
			endTest(session, "Test stopped")
			return
		end
		if session.mode == "prep" and session.carry then
			session.carry.prepared = false
			refreshCarryVisual(session)
		end
		toArena(session)
	elseif verb == "closeRecipeMenu" then
		session.recipeMenuOpen = false
		session.dirty = true
	elseif verb == "closeCupboard" then
		session.cupboardOpen = false
		session.dirty = true
	elseif verb == "fire" then
		-- Flip the fire switch from the cauldron screen (same as the base switch).
		if session.mode == "stir" and near(session, "cauldron") then
			interactFire(session)
		end
	elseif verb == "dial" then
		local brew = session.brew
		if
			typeof(arg) == "number"
			and arg == arg
			and brew
			and BrewRules.current(brew)
			and session.mode == "stir"
			and near(session, "cauldron")
		then
			BrewRules.setDial(brew, arg)
			session.dirty = true
		end
	elseif verb == "selectRecipe" then
		if
			typeof(arg) ~= "string"
			or session.mode ~= "arena"
			or not session.recipeMenuOpen
			or not near(session, "cauldron")
			or brewLocked(session)
		then
			return
		end
		if order(player) > 0 or (order(player) == 0 and arg ~= intro.Recipe) then
			return
		end
		local recipe = Recipes.byId[arg]
		if not recipe then
			return
		end
		if not PotionService.isReady(player) then
			say(session, "Your potion stock is loading. Try again in a moment.")
			return
		end
		if not unlockedRecipes(player)[recipe.id] then
			say(session, "That potion is locked")
			return
		end
		if PotionService.stockRoom(player, recipe.id) < recipe.batch then
			say(session, `Make room at the dispenser for {recipe.batch} more {recipe.name}.`)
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
		-- Copy heat ranges so only this batch benefits and gauges agree.
		local tuned = table.clone(recipe)
		local margin = UpgradeService.getEffect(player, "heatMargin")
		tuned.steps = table.clone(recipe.steps)
		for i, step in recipe.steps do
			local copy = table.clone(step)
			copy.heat = { math.max(0, step.heat[1] - margin), math.min(100, step.heat[2] + margin) }
			tuned.steps[i] = copy
		end
		local newBrew = BrewRules.new(tuned, TUNING)
		newBrew.masterChance = UpgradeService.getEffect(player, "masterChance")
		newBrew.saveChance = UpgradeService.getEffect(player, "saveChance")
		-- Upgrade effects are fixed for the whole brew when it starts.
		newBrew.progressRate = UpgradeService.getEffect(player, "brewSpeed")
		newBrew.stirLeeway = UpgradeService.getEffect(player, "stirLeeway")
		newBrew.prepTempo = UpgradeService.getEffect(player, "prepTempo")
		session.brew = newBrew
		if order(player) == 0 then
			newBrew.lit = true
			local band = tuned.steps[1].heat
			newBrew.heat = (band[1] + band[2]) / 2
			newBrew.dial = newBrew.heat
			cue(session, "Ignite")
		end
		session.recipeMenuOpen = false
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
		local plannedSteep = pendingInfuseStep(brew)
		local canStartSteep = plannedSteep ~= nil and plannedSteep.ingredientId == arg
		if (arg ~= step.ingredientId or brew.added) and not canStartSteep then
			say(session, "Follow the unlocked recipe card or start the steeping ingredient")
			return
		end
		local jarIngredient = session.infusion or session.readyInfusion
		if jarIngredient and jarIngredient.ingredientId == arg then
			say(session, `{ingredientName(arg)} is already at the steeping jar`)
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
			if typeof(arg) ~= "table" or arg.start ~= session.chopStart then
				return
			end
			local i = table.find(session.chopResults, "")
			if not i or arg.index ~= i then
				return
			end
			local grade = CutTrace.grade(session.chopPattern, i, arg.points)
			if not grade then
				return
			end
			session.chopResults[i] = grade
			cue(session, if grade == "miss" then "Miss" else "Chop")
			afterChopNote(session)
		end
	elseif verb == "pluck" then
		local round = session.pluckRound
		if
			session.mode == "prep"
			and session.station == "pluck"
			and round
			and near(session, "chop")
			and typeof(arg) == "table"
			and arg.roundId == round.id
			and PluckRules.pick(round, arg.index)
		then
			session.prepProgress = round.collected / round.goal
			local model = session.prepVisual
			local leaf = model and model:FindFirstChild("Leaf_" .. tostring(arg.index))
			if leaf then
				leaf:Destroy()
			end
			session.dirty = true
			if round.collected == round.goal then
				finishPrep(session, PluckRules.score(round))
			end
		end
	elseif verb == "crush" then
		if session.mode == "prep" and session.station == "grind" and near(session, "grind") then
			if typeof(arg) == "number" then
				chopTap(session, arg)
			end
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
		prompt.HoldDuration = 0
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
		prepGo = 0,
		cupboardOpen = false,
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
		lastMasks = {},
		chopStart = 0,
		chopPattern = "steady",
		chopTimeScale = 1,
		chopTimes = {},
		chopResults = {},
		crushPattern = "spiral",
		crushControlScale = 1,
		crushStart = 0,
		crushDone = 0,
		crushWeighted = 0,
		infusion = nil,
		lastPrepGrade = nil,
		recipeMenuOpen = false,
		lastInside = nil,
		testing = false,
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
	if session.guest then
		session.guest:Destroy()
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
	elseif root and session.lastInside and brewLocked(session) then
		local character = session.player.Character
		if character then
			character:PivotTo(CFrame.new(session.lastInside) * root.CFrame.Rotation)
			root.AssemblyLinearVelocity = Vector3.zero
			inside = true
		end
	else
		session.lastInside = nil
	end
	if session.recipeMenuOpen and (not inside or not near(session, "cauldron")) then
		session.recipeMenuOpen = false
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

	updateGuest(session, dt)
	if session.active then
		if session.mode == "stir" and not near(session, "cauldron") then
			toArena(session)
		elseif
			session.mode == "prep"
			and session.station
			and not near(session, if session.station == "pluck" then "chop" else session.station)
		then
			local carry = session.carry
			if carry then
				carry.prepared = false
			end
			toArena(session)
			refreshCarryVisual(session)
		end
		if session.mode == "prep" and session.station == "grind" then
			expireChopNotes(session)
		end
		if session.cupboardOpen and not near(session, "cupboard") then
			session.cupboardOpen = false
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
		if order(session.player) == 0 then
			-- The guided first brew keeps the heat in the band for you.
			local current = BrewRules.current(brew)
			if current then
				local band = BrewRules.heatBand(brew, current, TUNING)
				brew.heat = (band[1] + band[2]) / 2
			end
		end
		local result = BrewRules.tick(brew, dt, TUNING)
		if result == "completed" then
			local quality = BrewRules.quality(brew, TUNING)
			local label, stars = qualityBand(quality)
			if session.testing then
				cue(session, "Complete")
				endTest(session, `Test done: {label} ({quality}%)`)
				publishEffects(session)
				send(session)
				return
			end
			-- The potion waits at the cauldron until the owner collects it.
			session.finished = {
				recipeId = brew.recipe.id,
				name = brew.recipe.name,
				doses = brew.recipe.batch + SkillRules.extraDose(
					quality,
					brew.masterChance or 0,
					skillRandom:NextNumber(),
					PotionService.stockRoom(session.player, brew.recipe.id),
					brew.recipe.batch
				),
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
		elseif result == "brewingStarted" then
			-- Last stir done: the potion brews by itself for a moment.
			session.stirSpeed:clear()
			toArena(session)
			say(session, "Stirring done: the potion is brewing...")
			cue(session, "Step")
		elseif result == "stepAdvanced" then
			toArena(session)
			say(session, "Next recipe card unlocked!")
			cue(session, "Step")
		end
	end

	publishEffects(session)

	local live = brew ~= nil and not brew.complete
	local interval = 1 / Config.Network.StateHz
	if
		session.dirty
		or (session.recipeMenuOpen and session.active and os.clock() - session.lastSent >= 0.6)
		or (live and session.active and os.clock() - session.lastSent >= interval)
	then
		send(session)
	end
end

-- Station games lock movement. Between stations, a live brew keeps the player in camp.
function BrewingService.canRide(player: Player): boolean
	local session = sessions[player]
	return not session or (session.mode == "arena" and not brewLocked(session))
end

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
		and brewLocked(session)
		and not CampService.contains(session.camp, destination)
	then
		return false
	end
	return true
end

-- Minigame tests (Config.Testing.MinigameTest) ---------------------------------
-- The test menu launches one minigame straight away with a throwaway one-step
-- brew. While `session.testing` is set, station distance is ignored, no
-- ingredient is taken from stock and no potion, XP or gold is paid out.

type TestKind = "chop" | "grind" | "pluck" | "infuse" | "stir"

local TEST_KINDS: { [string]: boolean } = {
	chop = true,
	grind = true,
	pluck = true,
	infuse = true,
	stir = true,
}

function endTest(session: Session, message: string?)
	if not session.testing then
		return
	end
	session.testing = false
	session.infusion = nil
	session.readyInfusion = nil
	setJarColor(session, nil)
	session.brew = nil
	session.carry = nil
	clearCarryVisual(session)
	toArena(session)
	if message then
		say(session, message)
	end
	session.dirty = true
end

-- A one-step recipe using the first catalog step of the wanted kind.
local function testRecipe(kind: TestKind): Types.Recipe?
	for _, recipe in Recipes.list do
		for _, s in recipe.steps do
			if (s.prep == nil and kind == "stir") or (s.prep == kind) then
				local test = table.clone(recipe)
				test.id = "test_" .. kind
				test.name = "Test"
				test.batch = 1
				test.steps = { table.clone(s) }
				return test
			end
		end
	end
	return nil
end

-- Returns ok, message for the test menu.
function BrewingService.startTest(player: Player, kind: unknown): (boolean, string)
	local session = sessions[player]
	if typeof(kind) ~= "string" or not TEST_KINDS[kind] then
		return false, "Unknown minigame"
	end
	if not session or not session.active or not rootOf(player) then
		return false, "Stand in your own camp first"
	end
	if order(player) >= 0 then
		return false, "Finish or skip the intro tour first"
	end
	if session.testing then
		endTest(session, nil)
	end
	if brewLocked(session) or session.mode ~= "arena" then
		return false, "Finish your current brew first"
	end
	local recipe = testRecipe(kind :: TestKind)
	if not recipe then
		return false, "No recipe step uses that minigame"
	end
	local testStep = recipe.steps[1]
	local brew = BrewRules.new(recipe, TUNING)
	brew.lit = true
	brew.heat = (testStep.heat[1] + testStep.heat[2]) / 2
	brew.dial = brew.heat
	session.testing = true
	session.brew = brew
	session.recipeMenuOpen = false
	session.cupboardOpen = false
	session.lastResult = nil
	session.message = nil
	session.carry = { kind = "ingredient", ingredientId = testStep.ingredientId, prepared = false }
	refreshCarryVisual(session)
	if kind == "stir" then
		-- Skip prep and go straight to the cauldron with the ingredient in.
		session.carry = nil
		clearCarryVisual(session)
		BrewRules.add(brew, testStep.ingredientId :: string, true, 1)
		session.mode = "stir"
	elseif kind == "infuse" then
		interactInfuse(session)
	else
		interactPrep(session, kind :: Types.PrepKind)
	end
	session.dirty = true
	return true, "Test started"
end

-- Infuse tests: pull the jar (the same as the Steeping jar prompt).
function BrewingService.pullTest(player: Player): (boolean, string)
	local session = sessions[player]
	if not session or not session.testing or not (session.infusion or session.readyInfusion) then
		return false, "No steeping test running"
	end
	interactInfuse(session)
	local carry = session.carry
	if carry and carry.prepared then
		local grade: Types.PrepGrade = carry.prepGrade or PrepRules.scoreGrade(carry.prepScore or 0)
		endTest(session, `Test done: {PrepRules.GRADE_LABEL[grade]}`)
	end
	return true, "Pulled"
end

function BrewingService.stopTest(player: Player)
	local session = sessions[player]
	if session then
		endTest(session, "Test stopped")
	end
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
