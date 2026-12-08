--!strict
-- Shared type definitions. Types that cross the client/server boundary
-- (remote payloads, profile schema) live here so both sides agree.

export type PlayerProfile = {
	version: number,
	coins: number,
}

-- Brewing catalog ---------------------------------------------------------

export type PrepKind = "chop" | "grind"
-- How a step must be stirred. Only "circle" exists today; patterns such as
-- "figure8" can be added later as new gesture recognisers (see StirMethods).
export type StirPattern = "circle"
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
	duration: number, -- seconds fully in range to finish the step
}

export type Recipe = {
	id: string,
	name: string,
	batch: number, -- doses produced
	steps: { RecipeStep },
}

-- Brewing tuning (subset of Config.Brewing the pure rules need) -----------

export type BrewTuning = {
	StartHeat: number,
	HeatPerLog: number,
	HeatDecayPerSecond: number,
	StirIdleSpeed: number,
	PartialProgressRate: number,
	QualityGraceSeconds: number,
}

-- Brewing state, server-owned ---------------------------------------------

export type BrewState = {
	recipe: Recipe,
	stepIndex: number,
	elapsed: number, -- progress seconds in current step
	added: boolean, -- current step's ingredient is in the pot
	heat: number,
	stirSpeed: number, -- turns per second, measured by the server
	complete: boolean,
	goodTime: number, -- seconds with both meters in range
	activeTime: number, -- seconds counted towards quality
	stepTime: number, -- seconds since the current ingredient was added
}

export type Mode = "arena" | "stir" | "prep"
export type Warning = "" | "still" | "cold" | "hot" | "slow" | "fast"

-- Server -> owning client snapshot ----------------------------------------

export type StepView = {
	name: string,
	action: string,
	color: Color3,
}

export type RecipeView = {
	id: string,
	name: string,
	batch: number,
	steps: { StepView },
	activeStep: number,
	progress: number, -- 0-1 over the whole recipe
	heat: number,
	stirSpeed: number, -- turns per second
	heatRange: Range,
	stirRange: Range, -- turns per second
	stirPattern: StirPattern,
	warning: Warning,
	complete: boolean,
	quality: number,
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
}

export type BrewSnapshot = {
	camp: Model?,
	active: boolean, -- inside own camp: overhead camera + HUD
	mode: Mode,
	station: PrepKind?,
	prepProgress: number,
	cupboardOpen: boolean,
	carrying: string?, -- display name of held item
	hint: string,
	recipe: RecipeView?,
	canChooseRecipe: boolean,
	stock: { StockView },
	totalDoses: number,
	lastResult: BrewResult?,
}

-- Client -> server actions (all arguments re-validated on the server) ------

export type BrewVerb =
	"hello"
	| "selectRecipe"
	| "pick"
	| "closeCupboard"
	| "returnItem"
	| "back"
	| "chop"
	| "stir"
	| "grind"

return nil
