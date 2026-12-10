--!strict
-- Pure selling rules: what a customer asks for, whether they accept the potion
-- at the front of the satchel, and what it pays. No Instances and no randomness
-- inside: callers pass rolls in [0, 1) so every rule can be tested directly.

local SellTypes = require(script.Parent.SellTypes)
local Types = require(script.Parent.Parent.Types)

type CustomerType = SellTypes.CustomerType
type PotionItem = SellTypes.PotionItem
type Request = SellTypes.Request
type PriceRules = SellTypes.PriceRules
type SaleOutcome = SellTypes.SaleOutcome

local SaleRules = {}

local function pickIndex(count: number, roll: number): number
	return math.clamp(math.floor(roll * count) + 1, 1, count)
end

local function finite(x: number): boolean
	return x == x and x > -math.huge and x < math.huge
end

-- Weighted choice of a customer type.
function SaleRules.pickType(types: { CustomerType }, roll: number): CustomerType
	local total = 0
	for _, t in types do
		total += math.max(t.weight, 0)
	end
	local target = roll * total
	for _, t in types do
		target -= math.max(t.weight, 0)
		if target < 0 then
			return t
		end
	end
	return types[#types]
end

-- A request: any effect that has a sellable potion, and one of the type's
-- quality wishes.
function SaleRules.makeRequest(
	customerType: CustomerType,
	effects: { string },
	effectRoll: number,
	wishRoll: number
): Request
	local wishes = customerType.qualityWishes
	local minQuality = if #wishes > 0 then wishes[pickIndex(#wishes, wishRoll)] else 0
	return {
		effect = effects[pickIndex(#effects, effectRoll)],
		minQuality = minQuality,
	}
end

-- Combo bonus (fraction of gold) for a streak of `points` (see Config.Selling.Combo).
function SaleRules.comboBonus(points: number, step: number, max: number): number
	if points <= 1 then
		return 0
	end
	return math.clamp((points - 1) * step, 0, max)
end

-- Decide a sale of `potion` (the satchel's front potion) to this customer.
-- Any tier of the asked-for effect sells, at that potion's own base price.
-- rewardRoll decides whether an ingredient is given, pickRoll which one;
-- comboBonus (0-1, from SaleRules.comboBonus) adds to the gold.
function SaleRules.evaluate(
	customerType: CustomerType,
	request: Request,
	potion: PotionItem,
	rules: PriceRules,
	rewardRoll: number,
	pickRoll: number,
	comboBonus: number?
): SaleOutcome
	local base = rules.BasePrice[potion.recipeId]
	if base == nil then
		return { accepted = false, refusal = "unknownPotion", gold = 0 }
	end
	-- Only a potion of the effect asked for ever sells.
	if rules.RecipeEffect[potion.recipeId] ~= request.effect then
		return { accepted = false, refusal = "wrongPotion", gold = 0 }
	end

	-- Quality adds a bonus above base: QualityBase or lower = base price.
	local quality = if finite(potion.quality) then math.clamp(potion.quality, 0, 100) else 0
	local span = math.max(100 - rules.QualityBase, 1)
	local above = math.clamp((quality - rules.QualityBase) / span, 0, 1)
	local qualityFactor = 1 + math.max(rules.QualityBonusAtMax, 0) * above
	local match: SellTypes.Match = if quality >= request.minQuality then "perfect" else "lowQuality"

	local combo = math.clamp(comboBonus or 0, 0, 1)
	local raw = base * customerType.priceMultiplier * qualityFactor * (1 + combo)
	local gold = if finite(raw) then math.floor(raw + 0.5) else 0
	gold = math.clamp(gold, 1, math.max(1, math.floor(rules.MaxGoldPerSale)))

	-- Ingredients only for what was asked, at the wished quality.
	local ingredientId: string? = nil
	local ids = customerType.ingredientIds
	if match == "perfect" and #ids > 0 and rewardRoll < customerType.ingredientChance then
		ingredientId = ids[pickIndex(#ids, pickRoll)]
	end

	return { accepted = true, match = match, gold = gold, ingredientId = ingredientId }
end

-- Expected ingredients handed back per ingredient spent, for the worst case:
-- every dose of the cheapest recipe (most doses per ingredient) sold to the
-- most generous customer type. Must stay below 1, or selling can grow stock.
function SaleRules.ingredientLoopRatio(types: { CustomerType }, recipes: { Types.Recipe }): number
	local bestChance = 0
	for _, t in types do
		if #t.ingredientIds > 0 then
			bestChance = math.max(bestChance, t.ingredientChance)
		end
	end
	local worst = 0
	for _, recipe in recipes do
		local spent = math.max(#recipe.steps, 1)
		worst = math.max(worst, recipe.batch * bestChance / spent)
	end
	return worst
end

return SaleRules
