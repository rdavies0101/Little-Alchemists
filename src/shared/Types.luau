--!strict
-- Shared type definitions. Types that cross the client/server boundary
-- (remote payloads, profile schema) live here so both sides agree.

-- One dose of a finished potion. Quality 25-100 (see Config.Brewing.MinQuality).
export type PotionItem = { recipeId: string, quality: number }

-- Saved player data (DataService). JSON-safe only: strings, numbers, arrays
-- and string-keyed tables. Bump version and add a migration when it changes.
-- One sub-district's saved request state (see RequestRules.Saved).
export type SavedRequest = {
	request: {
		effect: string,
		tier: number,
		count: number,
		minQuality: number,
		seed: number,
		customer: string?,
		role: string?,
		home: string?,
		message: number,
		gold: number,
		xp: number,
		ingredient: string?,
		ingredientCount: number,
		recipe: string?,
	}?,
	rerolls: number?,
	readyAt: number, -- os.time() when the next request may be made
}

-- Premium shop item (Config.PremiumShop.Items). Cosmetics only.
export type PremiumItem = {
	id: string,
	kind: string, -- "robe" | "campTrim"
	name: string,
	hex: string,
	robux: number,
	productId: number,
}

export type PlayerProfile = {
	learnedRecipes: { [string]: boolean },
	version: number,
	coins: number,
	firstOrder: number,
	robeColour: string?,
	-- Premium cosmetics owned: itemId -> true (Config.PremiumShop).
	premiumOwned: { [string]: boolean },
	potions: {
		-- recipeId -> qualities, oldest first (taken from the front).
		stock: { [string]: { number } },
		-- carried potions, oldest pickup first.
		satchel: { PotionItem },
	},
	stats: {
		xp: number,
		skillGold: number,
		brewed: number, -- doses collected from the cauldron, all time
		bestQuality: { [string]: number }, -- recipeId -> best quality brewed
	},
	-- Cupboard ingredients: ingredientId -> count (0..Config.Inventory.CupboardCapacity).
	ingredients: { [string]: number },
	-- Per-economy-day counters (reset when the day number changes).
	economy: EconomyDay,
	-- upgradeId -> level bought with gold (Config.Upgrades). Missing = level 0.
	upgrades: { [string]: number },
	-- True once the player has finished or skipped the intro tour.
	introDone: boolean,
	-- District delivery requests by sub-district slug (shared/Delivery/RequestRules).
	requests: { [string]: SavedRequest },
}

-- Upgrades (Config.Upgrades, shared/Upgrades/UpgradeRules) -----------------

-- How several upgrades feeding one effect combine.
export type EffectSpec = { base: number, combine: string } -- "add" | "multiply"

export type UpgradeRequirement = { id: string, level: number }

export type UpgradeDef = {
	branch: string,
	id: string,
	name: string,
	blurb: string, -- one line for the upgrade menu
	-- Only "gameplay" (bought with gold) exists. Cosmetics are meant to be a
	-- separate catalog with no effect, so paid items never change play.
	category: string,
	effect: string, -- key in Config.Upgrades.Effects
	values: { number }, -- effect at level 0, 1, 2, ... (one more than costs)
	costs: { number }, -- gold for level 1, 2, ... (max level = #costs)
	requires: { UpgradeRequirement }?, -- hook for skill trees / guild unlocks
}

-- Server -> owning client: one row of the upgrade menu.
export type UpgradeView = {
	id: string,
	name: string,
	blurb: string,
	level: number,
	maxLevel: number,
	cost: number?, -- gold for the next level, nil at max
	now: string, -- what the current level gives
	nextText: string?, -- what the next level gives
	locked: string?, -- unmet requirement, if any
}

export type UpgradeSnapshot = {
	testTools: boolean,
	level: number,
	xp: number,
	progress: number,
	needed: number,
	points: number,
	ready: boolean, -- saved data has loaded
	open: boolean, -- show the menu (the player used the station)
	coins: number,
	upgrades: { UpgradeView },
	message: string?, -- feedback for the last purchase attempt
}

-- Daily limits, saved so rejoining does not reset them. day = economy day
-- number (os.time() / Config.Day.LengthSeconds, shared by all servers).
export type EconomyDay = {
	day: number,
	gathered: number, -- ingredients gathered in town
	rewards: number, -- ingredient rewards from customers
	rescues: number, -- free safety-net grants
	bought: { [string]: number }, -- ingredientId -> bought from the wholesaler
}

-- Economy remote (server -> owning client). The payload kind is the first arg.
export type IngredientStockView = {
	id: string,
	name: string,
	color: Color3,
	count: number,
}

export type EconomyStock = {
	ready: boolean,
	capacity: number,
	ingredients: { IngredientStockView },
	gatheredToday: number,
	gatherPerDay: number,
}

export type ShopItemView = {
	id: string,
	name: string,
	color: Color3,
	price: number,
	boughtToday: number,
	dailyLimit: number,
}

export type ShopView = {
	items: { ShopItemView },
}

export type EconomyTone = "good" | "bad" | "info"

-- Server -> owning client: the player's own potions only.
export type PotionStockView = {
	recipeId: string,
	name: string,
	color: Color3,
	count: number,
	nextQuality: number?, -- quality of the dose a tap would take
	bestQuality: number?,
}

export type PotionSnapshot = {
	ready: boolean, -- saved data has loaded
	saving: boolean, -- false when this session cannot save (Studio without API access)
	stock: { PotionStockView },
	satchel: { PotionItem },
	capacity: number,
	brewed: number,
	message: string?, -- short feedback for the last action
}

-- Brewing catalog ---------------------------------------------------------

-- chop = rhythm lane, grind = crushing along a pattern, infuse = steeping jar.
export type PrepKind = "chop" | "grind" | "infuse" | "pluck"
-- Grades from the prep activities (see shared/Brewing/PrepRules).
export type PrepGrade = "perfect" | "great" | "good" | "miss" | "weak" | "bitter"
-- How a step must be stirred. Only "circle" exists today; patterns such as
-- Stir patterns are continuous motions measured in turns per second.
export type StirPattern =
	"circle"
	| "figure8"
	| "oval"
	| "reverse"
	| "stir_zigzag"
	| "stir_spiral"
	| "stir_half"
	| "stir_across"
export type Range = { number } -- { low, high }, 0-100

export type Ingredient = {
	id: string,
	name: string,
	category: string,
	color: Color3,
}

export type RecipeStep = {
	ingredientId: string,
	prep: PrepKind?,
	heat: Range,
	stir: Range, -- target stirring speed, turns per second
	stirPattern: StirPattern?, -- nil = "circle"
	chopPattern: string?, -- rhythm for "chop" steps (PrepRules), nil = "steady"
	crushPattern: string?, -- path for "grind" steps (PrepRules), nil = "spiral"
	duration: number, -- seconds fully in range to finish the step
}

export type Recipe = {
	id: string,
	name: string,
	effect: string, -- Brewing/Effects id; customers ask for this
	tier: number, -- 1-3; higher tiers sell for more
	color: Color3?, -- finished bottle colour (a shade of the effect's colour)
	batch: number, -- doses produced
	parSeconds: number, -- finish time that earns full quality
	steps: { RecipeStep },
}

-- Brewing tuning (subset of Config.Brewing the pure rules need) -----------

export type BrewTuning = {
	AmbientHeat: number,
	HeatFollowPerSecond: number,
	DialStart: number,
	HeatDriftSpan: number,
	BrewStageSeconds: number,
	StirIdleSpeed: number,
	PartialProgressRate: number,
	MinQuality: number,
	PrepQualityWeight: number,
}

-- Brewing state, server-owned ---------------------------------------------

export type BrewState = {
	recipe: Recipe,
	stepIndex: number,
	elapsed: number, -- progress seconds in current step
	added: boolean, -- current step's ingredient is in the pot
	heat: number,
	lit: boolean, -- the fire switch at the cauldron base is on
	dial: number, -- heat dial setpoint 0-100; the pot warms towards it while lit
	stirSpeed: number, -- turns per second, measured by the server
	-- After the last stir the potion brews by itself for a moment (the brew
	-- stage). An auto cauldron can skip stirring and start straight here.
	brewing: boolean,
	brewLeft: number, -- seconds of the brew stage still to run
	complete: boolean, -- potion finished (after the brew stage)
	totalTime: number, -- stirring seconds since the recipe was chosen (the brew stage does not count)
	prepScores: { number }, -- 0-1 score of each prepared ingredient added
	-- Upgrade effects fixed when the recipe is chosen (nil = none):
	masterChance: number?,
	saveChance: number?,
	progressRate: number?, -- multiplies brewing and prep progress
	prepTempo: number?, -- stretches timed preparation without changing the brew speed
	stirLeeway: number?, -- widens the stir speed band by this fraction each side
}

export type Mode = "arena" | "stir" | "prep"
export type Warning = "" | "still" | "cold" | "hot" | "slow" | "fast"

-- Server -> owning client snapshot ----------------------------------------

export type StepView = {
	name: string,
	action: string,
	color: Color3,
	ingredient: string, -- ingredient id (for its icon)
	prep: PrepKind?, -- nil = added whole
}

export type RecipeView = {
	id: string,
	name: string,
	batch: number,
	steps: { StepView },
	activeStep: number,
	added: boolean,
	progress: number, -- 0-1 over the whole recipe
	heat: number,
	lit: boolean, -- fire switch on
	dial: number, -- heat dial setpoint
	stirSpeed: number, -- turns per second
	heatRange: Range, -- this moment's target band (it drifts as the step progresses)
	stirRange: Range, -- turns per second
	stirPattern: StirPattern,
	warning: Warning,
	brewing: boolean, -- brew stage running
	brewLeft: number, -- seconds left of the brew stage
	brewTotal: number, -- length of the brew stage
	complete: boolean,
	elapsed: number, -- seconds since the recipe was chosen
	par: number, -- par finish time in seconds
}

export type StockView = {
	id: string,
	name: string,
	category: string,
	color: Color3,
	count: number,
}

export type BrewResult = {
	recipeId: string?,
	name: string,
	doses: number,
	quality: number,
	label: string,
	stars: number,
	seconds: number,
	parSeconds: number,
	prepGrade: PrepGrade?, -- overall prep grade (nil = no prep steps)
}

export type BrewSnapshot = {
	guide: string?,
	guideAt: Vector3?,
	guideStation: string?,
	camp: Model?,
	active: boolean, -- inside own camp: overhead camera + HUD
	mode: Mode,
	station: PrepKind?,
	prepProgress: number,
	prepGo: number?,
	unlocked: { [string]: boolean }?,
	jarId: string?,
	pluckRound: {
		id: number,
		ingredientId: string?,
		leaves: { string },
		picked: { [number]: boolean },
		goal: number,
		collected: number,
		mistakes: number,
		attempts: number,
	}?,
	cupboardOpen: boolean,
	potionReady: boolean, -- finished potion waits at the cauldron to be collected
	carrying: string?, -- display name of held item
	hint: string,
	recipe: RecipeView?,
	recipeMenuOpen: boolean,
	stock: { StockView },
	totalDoses: number, -- all-time doses brewed (saved)
	lastResult: BrewResult?,
	nextStation: string?, -- station key to highlight for new players
	-- Chopping rhythm lane: notes reach the blade at chopStart + note times of
	-- chopPattern (PrepRules.chopNoteTimes); chopResults has one grade per note
	-- ("" = not played yet).
	chopStart: number, -- server time
	chopPattern: string,
	chopTimeScale: number,
	chopResults: { string },
	crushPattern: string, -- path drawn in the mortar while crushing
	crushControlScale: number,
	-- Steeping jar: what is in it and since when (server time). The gauge is
	-- (now - infuseStart) / infuseSeconds.
	infusing: string?, -- ingredient name, nil = jar empty
	infuseStart: number,
	infuseSeconds: number,
	infuseGoldStart: number?,
	infuseGoldEnd: number?,
	infuseColor: Color3?,
	prepGrade: PrepGrade?, -- grade of the ingredient in hand / last finished prep
}

-- Client -> server actions (all arguments re-validated on the server) ------

export type BrewVerb =
	"hello"
	| "skipIntro"
	| "selectRecipe"
	| "pick"
	| "closeCupboard"
	| "fire"
	| "dial"
	| "back"
	| "chop"
	| "pluck"
	| "stir"
	| "crush"
	| "closeRecipeMenu"

return nil
