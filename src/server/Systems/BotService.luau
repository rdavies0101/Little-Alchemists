--!strict
-- Automated alchemists for load testing six busy camps (charter: one human plus
-- five bots). Each bot claims a free camp, spawns a humanoid, and brews the
-- practice recipes in turn by physically walking between the real stations:
-- woodpile -> cauldron to light the fire, cupboard -> chopping board / mortar ->
-- cauldron for each ingredient, stirring at the cauldron, sand or more logs when
-- the heat drifts. The brew itself runs on the same BrewRules as players and
-- drives the same camp attributes, so every client sees fire, spoon and colour.
--
-- Not the same as a player: bots skip the HUD, remotes and prompts (BrewingService
-- ignores bot camps), never collect potions into an inventory, and stir at a
-- steady speed. Treat their results as server/network load, not as proof that
-- brewing is fun. Stalls (stuck walking, batches far over par) are counted and
-- logged so they can be diagnosed.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Types = require(ReplicatedStorage.Shared.Types)
local CampService = require(script.Parent.CampService)
local Network = require(script.Parent.Network)

type Camp = CampService.Camp
type StationKey =
	"cauldron"
	| "wood"
	| "sand"
	| "cupboard"
	| "chop"
	| "grind"
	| "infuse"
	| "bin"
	| "exit"

type Bot = {
	index: number,
	name: string,
	camp: Camp,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	hold: BasePart,
	brew: Types.BrewState?,
	mode: "arena" | "stir" | "prep",
	potionReady: boolean,
	alive: boolean,
	recipeIndex: number,
}

local BotService = {}

local CFG = Config.Bots
local TUNING: Types.BrewTuning = Config.Brewing
local BOT_COLORS = {
	Color3.fromRGB(214, 120, 96),
	Color3.fromRGB(110, 160, 214),
	Color3.fromRGB(150, 200, 110),
	Color3.fromRGB(220, 190, 96),
	Color3.fromRGB(180, 130, 210),
	Color3.fromRGB(120, 200, 190),
}

local bots: { Bot } = {}
local botsFolder: Folder
local cueRemote: RemoteEvent
local rng = Random.new()

local stats = {
	batches = 0,
	totalSeconds = 0,
	totalQuality = 0,
	moveStalls = 0,
	slowBatches = 0,
	abandoned = 0,
}

-- Body -----------------------------------------------------------------------

-- A simple block character: enough for a Humanoid to walk and path-find.
-- (Avatar rigs would need asset loads; blocks keep the test predictable.)
local function buildRig(name: string, color: Color3): (Model, Humanoid, BasePart, BasePart)
	local model = Instance.new("Model")
	model.Name = name

	local function block(partName: string, size: Vector3, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = partName
		p.Size = size
		if shape then
			p.Shape = shape
		end
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.CanTouch = false
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end

	local root = block("HumanoidRootPart", Vector3.new(2, 2, 1))
	root.Transparency = 1
	root.CanCollide = true
	root.Massless = false
	local body = block("Body", Vector3.new(2, 2.6, 1.2))
	local head = block("Head", Vector3.new(1.6, 1.6, 1.6), Enum.PartType.Ball)
	head.Color = Color3.fromRGB(240, 214, 186)
	local hat = block("Hat", Vector3.new(1.4, 1.8, 1.4), Enum.PartType.Block)
	local hold = block("Held", Vector3.new(1, 1, 1))
	hold.Transparency = 1

	local function weld(part: BasePart, offset: CFrame)
		part.CFrame = root.CFrame * offset
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = part
		w.Parent = part
	end
	weld(body, CFrame.new(0, 0.3, 0))
	weld(head, CFrame.new(0, 2.4, 0))
	weld(hat, CFrame.new(0, 3.6, 0))
	weld(hold, CFrame.new(0, 0.6, -1.3))

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = 2
	humanoid.WalkSpeed = CFG.WalkSpeed
	humanoid.DisplayName = name
	humanoid.NameDisplayDistance = 60
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	model.PrimaryPart = root
	return model, humanoid, root, hold
end

local function setHeld(bot: Bot, color: Color3?)
	if color then
		bot.hold.Color = color
		bot.hold.Transparency = 0
	else
		bot.hold.Transparency = 1
	end
end

-- Camp effects (the same attributes BrewingService.publishEffects sets) -------

local function publish(bot: Bot)
	local model = bot.camp.model
	local brew = bot.brew
	model:SetAttribute("Brewing", brew ~= nil and not brew.complete and brew.added)
	model:SetAttribute("Heat", if brew then math.floor(brew.heat + 0.5) else 0)
	model:SetAttribute(
		"Flame",
		if brew then math.floor(BrewRules.flame(brew) * 100 + 0.5) / 100 else 0
	)
	model:SetAttribute("FireLit", brew ~= nil and brew.lit)
	model:SetAttribute(
		"StirSpeed",
		if brew then math.floor(brew.stirSpeed * 100 + 0.5) / 100 else 0
	)
	model:SetAttribute("Warning", if brew then BrewRules.warning(brew, TUNING) else "")
	model:SetAttribute("Mode", bot.mode)
	model:SetAttribute("PotionReady", bot.potionReady)
	local color = BrewRules.BASE_COLOR
	if brew and (not brew.complete or bot.potionReady) then
		color = BrewRules.potionColor(brew)
	end
	model:SetAttribute("LiquidColor", color)
end

local function cue(bot: Bot, name: string)
	cueRemote:FireAllClients(bot.camp.model, name)
end

-- Movement -------------------------------------------------------------------

local function flat(v: Vector3): Vector2
	return Vector2.new(v.X, v.Z)
end

local function pause(seconds: number?): boolean
	local range = CFG.PauseSeconds
	task.wait(seconds or rng:NextNumber(range[1], range[2]))
	return true
end

-- Walk to one point. True if reached; false if it timed out (or bot stopped).
local function walkTo(bot: Bot, point: Vector3, within: number): boolean
	local deadline = os.clock() + CFG.MoveTimeoutSeconds
	local lastIssue = 0
	while bot.alive and os.clock() < deadline do
		if (flat(bot.root.Position) - flat(point)).Magnitude <= within then
			return true
		end
		if os.clock() - lastIssue > 2.5 then
			bot.humanoid:MoveTo(point)
			lastIssue = os.clock()
		end
		task.wait(0.1)
	end
	return false
end

-- Where to stand for a station: a little in from its marker, towards the
-- middle of the camp, so the bot is not walking into the furniture.
local function standPoint(bot: Bot, key: StationKey): Vector3
	local marker = bot.camp.markers[key].Position
	local middle =
		bot.camp.cframe:PointToWorldSpace(Vector3.new(0, 0, 18 * Config.Camps.ArenaScale))
	local toward = flat(middle) - flat(marker)
	local step = if toward.Magnitude > 0.1 then toward.Unit * 2.5 else Vector2.zero
	return Vector3.new(marker.X + step.X, bot.root.Position.Y, marker.Z + step.Y)
end

local function goTo(bot: Bot, key: StationKey): boolean
	if not bot.alive then
		return false
	end
	local target = standPoint(bot, key)
	local path = PathfindingService:CreatePath({
		AgentRadius = 1.5,
		AgentHeight = 5,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(bot.root.Position, target)
	end)
	local reached = true
	if ok and path.Status == Enum.PathStatus.Success then
		for _, waypoint in path:GetWaypoints() do
			if not walkTo(bot, waypoint.Position, 2) then
				reached = false
				break
			end
		end
	else
		reached = walkTo(bot, target, CFG.ArriveDistance)
	end
	if not bot.alive then
		return false
	end
	if not reached or (flat(bot.root.Position) - flat(target)).Magnitude > CFG.ArriveDistance then
		-- Stuck: count it and nudge the bot to the station so the test goes on.
		stats.moveStalls += 1
		warn(`[BotService] {bot.name} stuck walking to {key}; nudged`)
		bot.character:PivotTo(CFrame.new(target + Vector3.new(0, 3, 0)) * bot.root.CFrame.Rotation)
	end
	-- Face the station.
	local marker = bot.camp.markers[key].Position
	local here = bot.root.Position
	local look = Vector3.new(marker.X, here.Y, marker.Z)
	if (look - here).Magnitude > 0.1 then
		bot.root.CFrame = CFrame.lookAt(here, look)
	end
	return true
end

-- Brewing behaviour -----------------------------------------------------------

local function stirTarget(step: Types.RecipeStep): number
	return step.stir[1] + (step.stir[2] - step.stir[1]) * CFG.StirBandPosition
end

local function fetchLog(bot: Bot, fuelId: string): boolean
	setHeld(bot, nil)
	if not goTo(bot, "wood") or not pause() then
		return false
	end
	setHeld(bot, Color3.fromRGB(150, 104, 62))
	if not goTo(bot, "cauldron") then
		return false
	end
	local brew = bot.brew
	setHeld(bot, nil)
	if brew then
		local wasLit = brew.lit
		if BrewRules.addLog(brew, fuelId, TUNING) then
			cue(bot, if wasLit then "Fuel" else "Ignite")
		end
	end
	return true
end

local function fetchSand(bot: Bot): boolean
	if not goTo(bot, "sand") then
		return false
	end
	task.wait(CFG.ScoopSeconds)
	setHeld(bot, Color3.fromRGB(222, 196, 140))
	if not goTo(bot, "cauldron") then
		return false
	end
	task.wait(Config.Brewing.SandPourSeconds)
	setHeld(bot, nil)
	local brew = bot.brew
	if brew and BrewRules.addSand(brew, TUNING) then
		cue(bot, "Sand")
	end
	return true
end

-- Keep the heat inside the step's window: more fuel when it will run cold,
-- sand when it is heading over the top. Returns after one errand (or none).
local function tendFire(bot: Bot, brew: Types.BrewState, step: Types.RecipeStep)
	local low, high = step.heat[1], step.heat[2]
	local forecast = BrewRules.forecastHeat(brew, TUNING, 12)
	if forecast > high - 1 and brew.sand < 1 then
		bot.mode = "arena"
		fetchSand(bot)
	elseif brew.heat < low + 3 and forecast < low + 5 and #brew.logs < TUNING.MaxBurningLogs then
		bot.mode = "arena"
		local gap = (low + high) / 2 - brew.heat
		fetchLog(bot, if gap > 12 then "split" else "kindling")
	end
end

local function brewOnce(bot: Bot, recipe: Types.Recipe): boolean
	local brew = BrewRules.new(recipe, TUNING)
	bot.brew = brew
	bot.potionReady = false
	local started = os.clock()
	local limit = recipe.parSeconds * CFG.StallParFactor

	if not fetchLog(bot, "split") then
		return false
	end
	while bot.alive and not brew.complete do
		local step = BrewRules.current(brew)
		if not step then
			break
		end
		-- Fetch the ingredient and prepare it if the card says so.
		if not goTo(bot, "cupboard") or not pause() then
			return false
		end
		local ingredient = Ingredients.byId[step.ingredientId]
		setHeld(bot, if ingredient then ingredient.color else nil)
		if step.prep then
			if not goTo(bot, if step.prep == "pluck" then "chop" else step.prep) then
				return false
			end
			bot.mode = "prep"
			-- Bots steep in place (they don't juggle the jar like players can).
			task.wait(
				if step.prep == "chop" or step.prep == "pluck"
					then CFG.ChopSeconds
					elseif step.prep == "grind" then CFG.GrindSeconds
					else Config.Prep.InfuseSeconds * 0.85
			)
			bot.mode = "arena"
			cue(bot, "Prepared")
		end
		if not goTo(bot, "cauldron") then
			return false
		end
		if not brew.lit then
			fetchLog(bot, "split")
		end
		setHeld(bot, nil)
		if BrewRules.add(brew, step.ingredientId, true, Config.Prep.BotScore) then
			cue(bot, "Add")
		end
		-- Stir until this card is done, tending the fire between turns.
		local stepIndex = brew.stepIndex
		while bot.alive and not brew.complete and brew.stepIndex == stepIndex do
			bot.mode = "stir"
			task.wait(0.5)
			if os.clock() - started > limit then
				stats.abandoned += 1
				warn(`[BotService] {bot.name} gave up on {recipe.name} after {math.floor(limit)} s`)
				bot.mode = "arena"
				bot.brew = nil
				return true
			end
			if not brew.complete and brew.stepIndex == stepIndex then
				tendFire(bot, brew, step)
				if bot.mode ~= "stir" and bot.alive then
					goTo(bot, "cauldron")
				end
			end
		end
		bot.mode = "arena"
	end
	if not bot.alive or not brew.complete then
		return false
	end

	local seconds = os.clock() - started
	local quality = BrewRules.quality(brew, TUNING)
	stats.batches += 1
	stats.totalSeconds += seconds
	stats.totalQuality += quality
	if seconds > recipe.parSeconds * 2 then
		stats.slowBatches += 1
	end
	bot.camp.model:SetAttribute(
		"BotBatches",
		(bot.camp.model:GetAttribute("BotBatches") or 0) :: number + 1
	)
	-- The potion floats over the cauldron for a moment, then is "collected".
	bot.potionReady = true
	cue(bot, "Complete")
	task.wait(2)
	bot.potionReady = false
	cue(bot, "Collect")
	bot.brew = nil
	return true
end

local function despawn(bot: Bot)
	bot.alive = false
	bot.brew = nil
	bot.character:Destroy()
	local i = table.find(bots, bot)
	if i then
		table.remove(bots, i)
	end
end

local function run(bot: Bot)
	while bot.alive and CampService.isActive(bot.camp) do
		local recipe = Recipes.list[(bot.recipeIndex - 1) % #Recipes.list + 1]
		bot.recipeIndex += 1
		brewOnce(bot, recipe)
		if bot.alive then
			task.wait(CFG.RestSeconds)
		end
	end
	if bot.alive then
		despawn(bot)
	end
end

local function spawnBot(index: number): Bot?
	local name = `Bot Alchemist {index}`
	local camp = CampService.claimForBot(name)
	if not camp then
		return nil
	end
	local color = BOT_COLORS[(index - 1) % #BOT_COLORS + 1]
	local character, humanoid, root, hold = buildRig(name, color)
	local s = Config.Camps.ArenaScale
	local offset = Config.Camps.SpawnOffset
	local position =
		camp.cframe:PointToWorldSpace(Vector3.new(offset.X * s, offset.Y, offset.Z * s))
	character:PivotTo(CFrame.new(position))
	character.Parent = botsFolder
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	local bot: Bot = {
		index = index,
		name = name,
		camp = camp,
		character = character,
		humanoid = humanoid,
		root = root,
		hold = hold,
		brew = nil,
		mode = "arena",
		potionReady = false,
		alive = true,
		recipeIndex = index, -- stagger which recipe each bot starts on
	}
	table.insert(bots, bot)
	task.spawn(run, bot)
	return bot
end

-- Keep CFG.Count bots running while there are free camps.
local function topUp()
	local used: { [number]: boolean } = {}
	for _, bot in bots do
		used[bot.index] = true
	end
	for index = 1, CFG.Count do
		if #bots >= CFG.Count then
			return
		end
		if not used[index] then
			if not spawnBot(index) then
				return
			end
		end
	end
end

local function report()
	local n = stats.batches
	local avgSeconds = if n > 0 then stats.totalSeconds / n else 0
	local avgQuality = if n > 0 then stats.totalQuality / n else 0
	print(
		string.format(
			"[BotService] bots %d, batches %d, avg %.0f s, avg quality %.0f, slow %d, abandoned %d, walk stalls %d, players %d",
			#bots,
			n,
			avgSeconds,
			avgQuality,
			stats.slowBatches,
			stats.abandoned,
			stats.moveStalls,
			#Players:GetPlayers()
		)
	)
	Workspace:SetAttribute("BotBatches", n)
	Workspace:SetAttribute("BotStalls", stats.moveStalls + stats.abandoned)
end

function BotService.init()
	if not CFG.Enabled then
		return
	end
	botsFolder = Instance.new("Folder")
	botsFolder.Name = "Bots"
	botsFolder.Parent = Workspace
	cueRemote = Network.get("BrewCue")
	CampService.onReleased(function(camp: Camp)
		if not camp.isBot then
			return
		end
		for _, bot in bots do
			if bot.camp == camp then
				despawn(bot)
				break
			end
		end
	end)
end

function BotService.start()
	if not CFG.Enabled then
		return
	end
	task.wait(CFG.StartDelaySeconds)
	topUp()

	-- Brew simulation for bot camps, on the same tick as BrewingService.
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < Config.Brewing.TickInterval then
			return
		end
		local delta = math.min(accumulator, Config.Brewing.MaxTickDelta)
		accumulator = 0
		for _, bot in bots do
			local brew = bot.brew
			if brew and not brew.complete then
				local step = BrewRules.current(brew)
				BrewRules.setStirSpeed(
					brew,
					if bot.mode == "stir" and step then stirTarget(step) else 0
				)
				local result = BrewRules.tick(brew, delta, TUNING)
				if result == "stepAdvanced" then
					cue(bot, "Step")
				end
			end
			publish(bot)
		end
	end)

	-- Refill camps freed by leaving players, and log a summary now and then.
	local lastReport = os.clock()
	while true do
		task.wait(10)
		topUp()
		if os.clock() - lastReport >= CFG.ReportIntervalSeconds then
			lastReport = os.clock()
			report()
		end
	end
end

return BotService
