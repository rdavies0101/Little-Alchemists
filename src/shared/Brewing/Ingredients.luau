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
	{
		id = "coppercarrot",
		name = "Coppercarrot",
		category = "Herbs",
		color = Color3.fromRGB(210, 116, 54),
	},
	{
		id = "lantern_squash",
		name = "Lantern Squash",
		category = "Herbs",
		color = Color3.fromRGB(238, 151, 50),
	},
	{
		id = "rainwillow_bark",
		name = "Rainwillow Bark",
		category = "Herbs",
		color = Color3.fromRGB(115, 151, 166),
	},
	{
		id = "honeysap",
		name = "Honeysap",
		category = "Herbs",
		color = Color3.fromRGB(222, 159, 46),
	},
	{
		id = "swiftreed",
		name = "Swiftreed",
		category = "Herbs",
		color = Color3.fromRGB(114, 191, 105),
	},
	{
		id = "riverlily",
		name = "Riverlily",
		category = "Herbs",
		color = Color3.fromRGB(95, 191, 182),
	},
	{
		id = "puffball",
		name = "Puffball",
		category = "Fungi",
		color = Color3.fromRGB(228, 199, 162),
	},
	{
		id = "quartz",
		name = "Quartz",
		category = "Minerals",
		color = Color3.fromRGB(220, 222, 236),
	},
	{
		id = "mendleaf",
		name = "Mendleaf",
		category = "Herbs",
		color = Color3.fromRGB(104, 178, 100),
	},
	{
		id = "fourleaf_clover",
		name = "Fourleaf Clover",
		category = "Herbs",
		color = Color3.fromRGB(100, 194, 106),
	},
	{
		id = "windseed",
		name = "Windseed",
		category = "Herbs",
		color = Color3.fromRGB(184, 219, 151),
	},
	{
		id = "stonecap",
		name = "Stonecap",
		category = "Fungi",
		color = Color3.fromRGB(143, 143, 162),
	},
	{
		id = "hearth_truffle",
		name = "Hearth Truffle",
		category = "Fungi",
		color = Color3.fromRGB(176, 114, 80),
	},
	{
		id = "amberstone",
		name = "Amberstone",
		category = "Minerals",
		color = Color3.fromRGB(218, 157, 73),
	},
	{
		id = "dreaming_morel",
		name = "Dreaming Morel",
		category = "Fungi",
		color = Color3.fromRGB(162, 120, 212),
	},
	{
		id = "hushpetal",
		name = "Hushpetal",
		category = "Herbs",
		color = Color3.fromRGB(155, 112, 193),
	},
	{
		id = "honeybell",
		name = "Honeybell",
		category = "Herbs",
		color = Color3.fromRGB(240, 180, 82),
	},
	{
		id = "dragon_pepper",
		name = "Dragon Pepper",
		category = "Herbs",
		color = Color3.fromRGB(217, 81, 67),
	},
	{
		id = "rime_crystal",
		name = "Rime Crystal",
		category = "Minerals",
		color = Color3.fromRGB(129, 210, 238),
	},
	{
		id = "moonstone",
		name = "Moonstone",
		category = "Minerals",
		color = Color3.fromRGB(166, 177, 226),
	},
}

local byId: { [string]: Types.Ingredient } = {}
for _, ingredient in list do
	byId[ingredient.id] = ingredient
end

local rarityById: { [string]: string } = {
	sunbloom = "common",
	moonberry = "common",
	coppercarrot = "common",
	lantern_squash = "common",
	swiftreed = "common",
	riverlily = "common",
	rainwillow_bark = "common",
	puffball = "common",
	quartz = "common",
	frostmint = "uncommon",
	emberroot = "uncommon",
	mendleaf = "uncommon",
	fourleaf_clover = "uncommon",
	windseed = "uncommon",
	stonecap = "uncommon",
	hearth_truffle = "uncommon",
	amberstone = "uncommon",
	honeysap = "uncommon",
	glowcap = "rare",
	dreaming_morel = "rare",
	hushpetal = "rare",
	honeybell = "rare",
	dragon_pepper = "rare",
	rime_crystal = "rare",
	moonstone = "rare",
	moonlotus = "legendary",
	starglass = "legendary",
	phoenix_ember = "legendary",
}

return table.freeze({
	rarityById = table.freeze(rarityById),
	list = table.freeze(list),
	byId = table.freeze(byId),
})
