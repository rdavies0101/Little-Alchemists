--!strict
-- Recipe catalog: 1-, 2- and 3-ingredient practice brews that step up in
-- difficulty (more steps, a prep method, then narrower / shifted ranges).
-- step(ingredient, prep, heat range 0-100, stir speed range in turns/second,
-- seconds of good brewing, optional stir pattern, optional prep pattern: the
-- chop rhythm or crush path from PrepRules).

local Effects = require(script.Parent.Effects)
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
-- Heat windows tighten down the list: the first recipe is forgiving, later ones
-- ask for a narrower band that also slides as the step progresses (see
-- Config.Brewing.HeatDriftSpan), so you keep turning the heat dial to follow it.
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
			step("sunbloom", "pluck", { 40, 70 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 38, 62 }, { 0.8, 1.8 }, 5, nil, "swing"),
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
			step("glowcap", "infuse", { 38, 64 }, { 0.6, 1.6 }, 5),
			step("moonberry", "chop", { 34, 58 }, { 0.8, 1.8 }, 6, nil, "gallop"),
			-- Crushed emberroot is a slow burn. Figure of 8 is harder than
			-- circling, so the speed band is wider.
			step("emberroot", "grind", { 30, 50 }, { 0.8, 1.8 }, 7, "figure8", "spiral"),
		},
	},
	-- Start Frostmint steeping while the Moonberry brew is underway.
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

local function addRecipe(id: string, effectId: string, tier: number, steps: { Types.RecipeStep })
	local effect = Effects.byId[effectId]
	local color = if tier == 1
		then effect.color:Lerp(Color3.fromRGB(255, 248, 214), 0.28)
		elseif tier == 3 then effect.color:Lerp(Color3.fromRGB(44, 38, 78), 0.22)
		else effect.color
	table.insert(rawList, {
		id = id,
		name = `{effect.name} {Effects.tierName(tier)}`,
		effect = effectId,
		tier = tier,
		color = color,
		batch = 3,
		steps = steps,
	})
end

addRecipe("frostmint_draught", "cooling", 2, {
	step("riverlily", "infuse", { 39, 65 }, { 0.6, 1.65 }, 5),
	step("frostmint", "pluck", { 38, 63 }, { 0.6, 1.65 }, 5, "oval"),
})
addRecipe("rimecrystal_elixir", "cooling", 3, {
	step("riverlily", "infuse", { 35, 59 }, { 0.72, 1.75 }, 6, "stir_spiral"),
	step("frostmint", "pluck", { 34, 57 }, { 0.72, 1.75 }, 6),
	step("rime_crystal", "grind", { 33, 55 }, { 0.72, 1.75 }, 6, "figure8", "spiral"),
})
addRecipe("coppercarrot_tonic", "healing", 1, {
	step("coppercarrot", "chop", { 40, 73 }, { 0.6, 1.65 }, 5, nil, "steady"),
})
addRecipe("mendleaf_draught", "healing", 2, {
	step("coppercarrot", "chop", { 39, 65 }, { 0.6, 1.65 }, 5, "stir_zigzag", "swing"),
	step("mendleaf", "pluck", { 38, 63 }, { 0.6, 1.65 }, 5),
})
addRecipe("honeybell_elixir", "healing", 3, {
	step("mendleaf", "pluck", { 35, 59 }, { 0.72, 1.75 }, 6),
	step("honeysap", "grind", { 34, 57 }, { 0.72, 1.75 }, 6, "stir_across"),
	step("honeybell", "infuse", { 33, 55 }, { 0.72, 1.75 }, 6),
})
addRecipe("emberroot_tonic", "warmth", 1, {
	step("emberroot", "chop", { 40, 73 }, { 0.6, 1.65 }, 5, nil, "steady"),
})
addRecipe("lantern_squash_draught", "warmth", 2, {
	step("lantern_squash", "chop", { 39, 65 }, { 0.6, 1.65 }, 5, "stir_half", "swing"),
	step("hearth_truffle", "grind", { 38, 63 }, { 0.6, 1.65 }, 5, nil, "zigzag"),
})
addRecipe("dragon_pepper_elixir", "warmth", 3, {
	step("lantern_squash", "chop", { 35, 59 }, { 0.72, 1.75 }, 6, "stir_zigzag", "gallop"),
	step("emberroot", "grind", { 34, 57 }, { 0.72, 1.75 }, 6),
	step("dragon_pepper", "infuse", { 33, 55 }, { 0.72, 1.75 }, 6, "reverse"),
})
addRecipe("rainwillow_tea", "calm", 1, {
	step("rainwillow_bark", "infuse", { 40, 73 }, { 0.6, 1.65 }, 5),
})
addRecipe("honeysap_draught", "calm", 2, {
	step("rainwillow_bark", "infuse", { 39, 65 }, { 0.6, 1.65 }, 5),
	step("honeysap", "grind", { 38, 63 }, { 0.6, 1.65 }, 5, "oval", "zigzag"),
})
addRecipe("hushpetal_elixir", "calm", 3, {
	step("rainwillow_bark", "chop", { 35, 59 }, { 0.72, 1.75 }, 6, nil, "gallop"),
	step("honeysap", "infuse", { 34, 57 }, { 0.72, 1.75 }, 6),
	step("hushpetal", "pluck", { 33, 55 }, { 0.72, 1.75 }, 6, "reverse"),
})
addRecipe("puffball_tonic", "nightsight", 1, {
	step("puffball", "grind", { 40, 73 }, { 0.6, 1.65 }, 5, nil, "spiral"),
})
addRecipe("stonecap_draught", "nightsight", 2, {
	step("puffball", "infuse", { 39, 65 }, { 0.6, 1.65 }, 5, "stir_half"),
	step("stonecap", "grind", { 38, 63 }, { 0.6, 1.65 }, 5, nil, "zigzag"),
})
addRecipe("dreaming_morel_elixir", "nightsight", 3, {
	step("stonecap", "grind", { 35, 59 }, { 0.72, 1.75 }, 6, "stir_spiral", "zigzag"),
	step("moonberry", "chop", { 34, 57 }, { 0.72, 1.75 }, 6, nil, "gallop"),
	step("dreaming_morel", "infuse", { 33, 55 }, { 0.72, 1.75 }, 6, "reverse"),
})
addRecipe("swiftreed_tonic", "swiftness", 1, {
	step("swiftreed", "chop", { 40, 73 }, { 0.6, 1.65 }, 5, nil, "steady"),
})
addRecipe("windseed_draught", "swiftness", 2, {
	step("swiftreed", "chop", { 39, 65 }, { 0.6, 1.65 }, 5, nil, "swing"),
	step("windseed", "infuse", { 38, 63 }, { 0.6, 1.65 }, 5, "oval"),
})
addRecipe("gale_elixir", "swiftness", 3, {
	step("swiftreed", "chop", { 35, 59 }, { 0.72, 1.75 }, 6, nil, "gallop"),
	step("windseed", "infuse", { 34, 57 }, { 0.72, 1.75 }, 6),
	step("dragon_pepper", "grind", { 33, 55 }, { 0.72, 1.75 }, 6, "figure8", "spiral"),
})
addRecipe("quartz_tonic", "protection", 1, {
	step("quartz", "grind", { 40, 73 }, { 0.6, 1.65 }, 5, nil, "spiral"),
})
addRecipe("amberstone_draught", "protection", 2, {
	step("quartz", "grind", { 39, 65 }, { 0.6, 1.65 }, 5, nil, "zigzag"),
	step("amberstone", "infuse", { 38, 63 }, { 0.6, 1.65 }, 5, "oval"),
})
addRecipe("moonstone_elixir", "protection", 3, {
	step("stonecap", "chop", { 35, 59 }, { 0.72, 1.75 }, 6, nil, "gallop"),
	step("amberstone", "infuse", { 34, 57 }, { 0.72, 1.75 }, 6),
	step("moonstone", "grind", { 33, 55 }, { 0.72, 1.75 }, 6, "figure8", "spiral"),
})
addRecipe("sunleaf_tonic", "luck", 1, {
	step("sunbloom", "pluck", { 40, 73 }, { 0.6, 1.65 }, 5),
})
addRecipe("fourleaf_draught", "luck", 2, {
	step("sunbloom", "infuse", { 39, 65 }, { 0.6, 1.65 }, 5),
	step("fourleaf_clover", "pluck", { 38, 63 }, { 0.6, 1.65 }, 5),
})
addRecipe("honeyclover_elixir", "luck", 3, {
	step("fourleaf_clover", "pluck", { 35, 59 }, { 0.72, 1.75 }, 6),
	step("honeybell", "infuse", { 34, 57 }, { 0.72, 1.75 }, 6, "stir_across"),
	step("moonstone", "grind", { 33, 55 }, { 0.72, 1.75 }, 6, "figure8", "spiral"),
})

local list: { Types.Recipe } = {}
for _, raw in rawList do
	local used: { [string]: boolean } = {}
	for _, ingredientStep in raw.steps do
		local activity = ingredientStep.prep or "whole"
		assert(not used[activity], `{raw.id} repeats {activity} prep`)
		used[activity] = true
	end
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

-- Fixed, editable gold prices. The only prerequisite is the previous family tier.
local shop = Config.RecipeShop
local previous: { [string]: string } = {}
local costs: { [string]: number } = {}
for _, recipe in list do
	local amount = shop.Prices[recipe.tier]
	assert(amount and amount > 0 and amount % 1 == 0, recipe.id)
	costs[recipe.id] = if shop.Starters[recipe.id] then 0 else amount
	if recipe.tier > 1 then
		for _, other in list do
			if other.effect == recipe.effect and other.tier == recipe.tier - 1 then
				previous[recipe.id] = other.id
				break
			end
		end
		assert(previous[recipe.id], recipe.id)
	end
end
local function ownership(saved: { [string]: boolean }?): { [string]: boolean }
	local result: { [string]: boolean } = {}
	for _, r in list do
		if costs[r.id] == 0 or (saved and saved[r.id] == true) then
			result[r.id] = true
		end
	end
	return result
end
local function quote(saved: { [string]: boolean }, id: string, coins: number): (string, number)
	local cost = costs[id]
	if not cost then
		return "unknown", 0
	end
	local owned = ownership(saved)
	if owned[id] then
		return "owned", 0
	end
	local need = previous[id]
	if need and not owned[need] then
		return "locked", cost
	end
	if coins < cost then
		return "poor", cost
	end
	return "available", cost
end
return table.freeze({
	ownership = ownership,
	quote = quote,
	previous = table.freeze(previous),
	prices = table.freeze(costs),
	list = table.freeze(list),
	byId = table.freeze(byId),
})
