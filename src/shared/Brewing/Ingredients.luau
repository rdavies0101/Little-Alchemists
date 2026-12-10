--!strict
-- Ingredient catalog. Server and client both read it; the server's copy is the
-- one that decides anything.

local Types = require(script.Parent.Parent.Types)

local list: { Types.Ingredient } = {
	{
		id = "sunbloom",
		name = "Sunbloom",
		category = "Herbs",
		color = Color3.fromRGB(241, 183, 63),
	},
	{
		id = "moonberry",
		name = "Moonberry",
		category = "Herbs",
		color = Color3.fromRGB(132, 81, 179),
	},
	{ id = "glowcap", name = "Glowcap", category = "Fungi", color = Color3.fromRGB(103, 176, 219) },
	-- Dual-use root (design note): chopped gives Warmth, crushed gives Stamina.
	{
		id = "emberroot",
		name = "Emberroot",
		category = "Herbs",
		color = Color3.fromRGB(196, 112, 62),
	},
	-- Steeped in the infusing jar (set and collect).
	{
		id = "frostmint",
		name = "Frostmint",
		category = "Herbs",
		color = Color3.fromRGB(126, 214, 178),
	},
}

local byId: { [string]: Types.Ingredient } = {}
for _, ingredient in list do
	byId[ingredient.id] = ingredient
end

return table.freeze({
	list = table.freeze(list),
	byId = table.freeze(byId),
})
