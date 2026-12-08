--!strict
-- Recipe catalog: 1-, 2- and 3-ingredient practice brews that step up in
-- difficulty (more steps, a prep method, then narrower / shifted ranges).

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
		steps = { step("sunbloom", nil, { 42, 78 }, { 28, 76 }, 5) },
	},
	{
		id = "moonberry_brew",
		name = "Moonberry Brew",
		batch = 3,
		steps = {
			step("sunbloom", nil, { 42, 78 }, { 28, 76 }, 5),
			step("moonberry", "chop", { 48, 82 }, { 25, 72 }, 5),
		},
	},
	{
		id = "glowcap_elixir",
		name = "Glowcap Elixir",
		batch = 3,
		steps = {
			step("sunbloom", nil, { 42, 78 }, { 28, 76 }, 5),
			step("moonberry", "chop", { 48, 82 }, { 25, 72 }, 6),
			step("glowcap", "grind", { 32, 66 }, { 40, 85 }, 7),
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
