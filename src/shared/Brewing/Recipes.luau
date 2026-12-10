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

-- Heat windows tighten and drop down the list: the first recipe is forgiving
-- (a big log sits comfortably inside it), later ones overshoot a big or split
-- log left burning, so you manage kindling and split logs instead.
local rawList: { { id: string, name: string, batch: number, steps: { Types.RecipeStep } } } = {
	{
		id = "sunbloom_tonic",
		name = "Sunbloom Tonic",
		batch = 3,
		steps = { step("sunbloom", nil, { 42, 78 }, { 0.6, 1.6 }, 5) },
	},
	{
		id = "moonberry_brew",
		name = "Moonberry Brew",
		batch = 3,
		steps = {
			step("sunbloom", nil, { 40, 70 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 38, 62 }, { 0.8, 1.8 }, 5, nil, "steady"),
		},
	},
	{
		id = "glowcap_elixir",
		name = "Glowcap Elixir",
		batch = 3,
		steps = {
			step("sunbloom", nil, { 38, 64 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 34, 58 }, { 0.8, 1.8 }, 6, nil, "swing"),
			-- Figure of 8 is harder than circling, so the speed band is wider.
			step("glowcap", "grind", { 30, 50 }, { 0.8, 1.8 }, 7, "figure8", "spiral"),
		},
	},
	-- Practice brew for infusing: start the frostmint steeping while the
	-- sunbloom brews, then pull it at the right moment.
	{
		id = "frostmint_cordial",
		name = "Frostmint Cordial",
		batch = 3,
		steps = {
			step("sunbloom", nil, { 40, 68 }, { 0.6, 1.6 }, 6),
			step("frostmint", "infuse", { 36, 60 }, { 0.7, 1.7 }, 5),
			step("glowcap", "grind", { 34, 56 }, { 0.7, 1.7 }, 5, nil, "zigzag"),
		},
	},
}

local list: { Types.Recipe } = {}
for _, raw in rawList do
	table.insert(list, {
		id = raw.id,
		name = raw.name,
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
