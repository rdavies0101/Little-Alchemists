--!strict
-- Recipe catalog: 1-, 2- and 3-ingredient practice brews that step up in
-- difficulty (more steps, a prep method, then narrower / shifted ranges).
-- step(ingredient, prep, heat range 0-100, stir speed range in turns/second,
-- seconds of good brewing, optional stir pattern, optional prep pattern: the
-- chop rhythm or crush path from PrepRules).

local Types = require(script.Parent.Parent.Types)
local Config = require(script.Parent.Parent.Config)

local TUNE = Config.Brewing

local function step(
	ingredientId: string,
	prep: Types.PrepKind?,
	heat: Types.Range,
	stir: Types.Range,
	duration: number,
	stirPattern: Types.StirPattern?,
	prepPattern: string?
): Types.RecipeStep
	return {
		ingredientId = ingredientId,
		prep = prep,
		heat = heat,
		stir = stir,
		duration = duration * TUNE.BrewTimeScale,
		stirPattern = stirPattern,
		chopPattern = if prep == "chop" then prepPattern else nil,
		crushPattern = if prep == "grind" then prepPattern else nil,
	}
end

-- Par finish time from the steps' brewing seconds (see Config.Brewing).
local function parFor(steps: { Types.RecipeStep }): number
	local brewSeconds, prepSteps = 0, 0
	for _, s in steps do
		brewSeconds += s.duration
		if s.prep ~= nil then
			prepSteps += 1
		end
	end
	return math.floor(
		TUNE.ParOverheadSeconds
			+ brewSeconds * TUNE.ParSlack
			+ prepSteps * TUNE.ParPerPrepSeconds
			+ 0.5
	)
end

-- Each recipe makes one effect at one tier (Brewing/Effects). Ids stay as they
-- were so saved stock keeps working; names show the effect and tier.
-- Heat windows tighten and drop down the list: the first recipe is forgiving
-- (a big log sits comfortably inside it), later ones overshoot a big or split
-- log left burning, so you manage kindling and split logs instead.
type RawRecipe = {
	id: string,
	name: string,
	effect: string,
	tier: number,
	color: Color3,
	batch: number,
	steps: { Types.RecipeStep },
}
local rawList: { RawRecipe } = {
	{
		id = "sunbloom_tonic",
		name = "Stamina I",
		effect = "stamina",
		tier = 1,
		color = Color3.fromRGB(245, 205, 95),
		batch = 3,
		steps = { step("sunbloom", nil, { 42, 78 }, { 0.6, 1.6 }, 5) },
	},
	{
		id = "moonberry_brew",
		name = "Stamina II",
		effect = "stamina",
		tier = 2,
		color = Color3.fromRGB(235, 160, 50),
		batch = 3,
		steps = {
			step("sunbloom", nil, { 40, 70 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 38, 62 }, { 0.8, 1.8 }, 5, nil, "steady"),
		},
	},
	{
		id = "glowcap_elixir",
		name = "Stamina III",
		effect = "stamina",
		tier = 3,
		color = Color3.fromRGB(214, 108, 38),
		batch = 3,
		steps = {
			step("sunbloom", nil, { 38, 64 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 34, 58 }, { 0.8, 1.8 }, 6, nil, "swing"),
			-- Crushed emberroot is a slow burn. Figure of 8 is harder than
			-- circling, so the speed band is wider.
			step("emberroot", "grind", { 30, 50 }, { 0.8, 1.8 }, 7, "figure8", "spiral"),
		},
	},
	-- Practice brew for infusing: start the frostmint steeping while the
	-- moonberry brews, then pull it at the right moment. Not sold yet (no
	-- dispenser or price).
	{
		id = "frostmint_cordial",
		name = "Cooling I",
		effect = "cooling",
		tier = 1,
		color = Color3.fromRGB(140, 220, 205),
		batch = 3,
		steps = {
			step("moonberry", "chop", { 40, 68 }, { 0.6, 1.6 }, 6, nil, "steady"),
			step("frostmint", "infuse", { 36, 60 }, { 0.7, 1.7 }, 5),
		},
	},
}

local list: { Types.Recipe } = {}
for _, raw in rawList do
	table.insert(list, {
		id = raw.id,
		name = raw.name,
		effect = raw.effect,
		tier = raw.tier,
		color = raw.color,
		batch = raw.batch,
		parSeconds = parFor(raw.steps),
		steps = raw.steps,
	})
end

local byId: { [string]: Types.Recipe } = {}
for _, recipe in list do
	byId[recipe.id] = recipe
end

return table.freeze({
	list = table.freeze(list),
	byId = table.freeze(byId),
})
