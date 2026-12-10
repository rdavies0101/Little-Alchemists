--!strict
-- Shared type definitions. Types that cross the client/server boundary
-- (remote payloads, profile schema) live here so both sides agree.

-- One dose of a finished potion. Quality 25-100 (see Config.Brewing.MinQuality).
export type PotionItem = { recipeId: string, quality: number }

-- Saved player data (DataService). JSON-safe only: strings, numbers, arrays
-- and string-keyed tables. Bump version and add a migration when it changes.
export type PlayerProfile = {
	version: number,
	coins: number,
	potions: {
		-- recipeId -> qualities, oldest first (taken from the front).
		stock: { [string]: { number } },
		-- carried potions, oldest pickup first.
		satchel: { PotionItem },
	},
	stats: {
		brewed: number, -- doses collected from the cauldron, all time
		bestQuality: { [string]: number }, -- recipeId -> best quality brewed
	},
}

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
export type PrepKind = "chop" | "grind" | "infuse"
-- Grades from the prep activities (see shared/Brewing/PrepRules).
export type PrepGrade = "perfect" | "great" | "good" | "miss" | "weak" | "bitter"
-- How a step must be stirred. Only "circle" exists today; patterns such as
-- "figure8" can be added later as new gesture recognisers (see StirMethods).
export type StirPattern = "circle" | "figure8"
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
	HeatCoolPerSecond: number,
	MaxBurningLogs: number,
	StirIdleSpeed: number,
	PartialProgressRate: number,
	MinQuality: number,
	SandCoolTotal: number,
	SandCoolPerSecond: number,
	MaxSandCharge: number,
	OverheatLookahead: number,
	PrepQualityWeight: number,
}

-- Fuel (logs) -------------------------------------------------------------

export type Fuel = {
	id: string,
	name: string,
	blurb: string, -- one-line description for the woodpile tile
	power: number, -- heat added per second while burning at full strength
	burnTime: number, -- seconds the log burns
	ramp: number, -- seconds to reach full power (big logs warm up slowly)
	scale: number, -- size of the carried log
	color: Color3,
}

export type BurningLog = { fuelId: string, age: number }

-- Brewing state, server-owned ---------------------------------------------

export type BrewState = {
	recipe: Recipe,
	stepIndex: number,
	elapsed: number, -- progress seconds in current step
	added: boolean, -- current step's ingredient is in the pot
	heat: number,
	lit: boolean, -- the fire has been lit with a first log
	logs: { BurningLog }, -- logs currently in the hearth
	stirSpeed: number, -- turns per second, measured by the server
	complete: boolean,
	totalTime: number, -- seconds since the recipe was chosen
	sand: number, -- cooling still to be applied from shovelled sand
	prepScores: { number }, -- 0-1 score of each prepared ingredient added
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
	progress: number, -- 0-1 over the whole recipe
	heat: number,
	lit: boolean,
	logsBurning: number,
	stirSpeed: number, -- turns per second
	heatRange: Range,
	stirRange: Range, -- turns per second
	stirPattern: StirPattern,
	warning: Warning,
	heatForecast: number, -- highest heat expected in the next few seconds
	sand: number, -- cooling from sand still to come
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
	camp: Model?,
	active: boolean, -- inside own camp: overhead camera + HUD
	mode: Mode,
	station: PrepKind?,
	prepProgress: number,
	cupboardOpen: boolean,
	woodOpen: boolean, -- woodpile panel (choose a log)
	potionReady: boolean, -- finished potion waits at the cauldron to be collected
	carrying: string?, -- display name of held item
	hint: string,
	recipe: RecipeView?,
	canChooseRecipe: boolean,
	stock: { StockView },
	totalDoses: number, -- all-time doses brewed (saved)
	lastResult: BrewResult?,
	nextStation: string?, -- station key to highlight for new players
	-- Chopping rhythm lane: notes reach the blade at chopStart + note times of
	-- chopPattern (PrepRules.chopNoteTimes); chopResults has one grade per note
	-- ("" = not played yet).
	chopStart: number, -- server time
	chopPattern: string,
	chopResults: { string },
	crushPattern: string, -- path drawn in the mortar while crushing
	-- Steeping jar: what is in it and since when (server time). The gauge is
	-- (now - infuseStart) / Config.Prep.InfuseSeconds.
	infusing: string?, -- ingredient name, nil = jar empty
	infuseStart: number,
	infuseColor: Color3?,
	prepGrade: PrepGrade?, -- grade of the ingredient in hand / last finished prep
	confirmLeave: boolean, -- asking whether to leave the camp and abandon the brew
}

-- Client -> server actions (all arguments re-validated on the server) ------

export type BrewVerb =
	"hello"
	| "selectRecipe"
	| "pick"
	| "closeCupboard"
	| "pickLog"
	| "closeWood"
	| "back"
	| "chop"
	| "stir"
	| "crush"
	| "leaveCamp"
	| "stayCamp"

return nil
