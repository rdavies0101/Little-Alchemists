--!strict
-- Potion effects. Every recipe makes one effect at one tier (I-III); customers
-- ask for an effect and take any tier of it (see Selling/SaleRules). The colour
-- is the effect's family colour (request cards); each tier's bottle has its own
-- shade of it (Recipes.luau `color`).
-- Potion rarity follows its recipe tier, independent of the brew quality grade.

export type Effect = { id: string, name: string, color: Color3 }

local list: { Effect } = {
	{ id = "stamina", name = "Stamina", color = Color3.fromRGB(235, 160, 50) },
	{ id = "cooling", name = "Cooling", color = Color3.fromRGB(110, 205, 200) },
	{ id = "healing", name = "Healing", color = Color3.fromRGB(220, 90, 110) },
	{ id = "warmth", name = "Warmth", color = Color3.fromRGB(230, 100, 50) },
	{ id = "calm", name = "Calm", color = Color3.fromRGB(160, 130, 220) },
	{ id = "nightsight", name = "Night-sight", color = Color3.fromRGB(90, 170, 230) },
	{ id = "swiftness", name = "Swiftness", color = Color3.fromRGB(150, 220, 110) },
	{ id = "protection", name = "Protection", color = Color3.fromRGB(170, 150, 120) },
	{ id = "luck", name = "Luck", color = Color3.fromRGB(110, 200, 120) },
}

local byId: { [string]: Effect } = {}
for _, effect in list do
	byId[effect.id] = effect
end

local TIER_NAMES = { "I", "II", "III" }

local Effects = {}
Effects.list = table.freeze(list)
Effects.byId = table.freeze(byId)

function Effects.tierName(tier: number): string
	return TIER_NAMES[tier] or tostring(tier)
end

function Effects.rarityName(tier: number): string
	return if tier == 3 then "Rare" elseif tier == 2 then "Uncommon" else "Common"
end

function Effects.name(id: string): string
	local effect = byId[id]
	return if effect then effect.name else id
end

return table.freeze(Effects)
