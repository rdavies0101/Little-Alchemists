--!strict
-- Recipe catalog: 1-, 2- and 3-ingredient practice brews that step up in
-- difficulty (more steps, a prep method, then narrower / shifted ranges).
-- step(ingredient, prep, heat range 0-100, stir speed range in turns/second,
-- seconds of good brewing). A step may also set stirPattern later.

local Types = require(script.Parent.Parent.Types)

local function step(
	ingredientId: string,
	prep: Types.PrepKind?,
	heat: Types.Range,
	stir: Types.Range,
	duration: number
): Types.RecipeStep
	return {
		ingredientId = ingredientId,
		prep = prep,
		heat = heat,
		stir = stir,
		duration = duration,
	}
end

local list: { Types.Recipe } = {
	{
		id = "sunbloom_tonic",
		name = "Sunbloom Tonic",
		batch = 3,
		parSeconds = 40,
		steps = { step("sunbloom", nil, { 42, 78 }, { 0.6, 1.6 }, 5) },
	},
	{
		id = "moonberry_brew",
		name = "Moonberry Brew",
		batch = 3,
		parSeconds = 80,
		steps = {
			step("sunbloom", nil, { 42, 78 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 48, 82 }, { 0.8, 1.8 }, 5),
		},
	},
	{
		id = "glowcap_elixir",
		name = "Glowcap Elixir",
		batch = 3,
		parSeconds = 125,
		steps = {
			step("sunbloom", nil, { 42, 78 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 48, 82 }, { 0.8, 1.8 }, 6),
			step("glowcap", "grind", { 32, 66 }, { 1.2, 2.2 }, 7),
		},
	},
}

local byId: { [string]: Types.Recipe } = {}
for _, recipe in list do
	byId[recipe.id] = recipe
end

return table.freeze({
	list = table.freeze(list),
	byId = table.freeze(byId),
})
