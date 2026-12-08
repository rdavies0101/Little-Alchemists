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

-- A request: any known recipe, and one of the type's quality wishes.
function SaleRules.makeRequest(
	customerType: CustomerType,
	recipeIds: { string },
	recipeRoll: number,
	wishRoll: number
): Request
	local wishes = customerType.qualityWishes
	local minQuality = if #wishes > 0 then wishes[pickIndex(#wishes, wishRoll)] else 0
	return {
		recipeId = recipeIds[pickIndex(#recipeIds, recipeRoll)],
		minQuality = minQuality,
	}
end

-- Decide a sale of `potion` (the satchel's front potion) to this customer.
-- rewardRoll decides whether an ingredient is given, pickRoll which one.
function SaleRules.evaluate(
	customerType: CustomerType,
	request: Request,
	potion: PotionItem,
	rules: PriceRules,
	rewardRoll: number,
	pickRoll: number
): SaleOutcome
	local base = rules.BasePrice[potion.recipeId]
	if base == nil then
		return { accepted = false, refusal = "unknownPotion", gold = 0 }
	end
	local exact = potion.recipeId == request.recipeId
	if not exact and not customerType.acceptsOtherPotions then
		return { accepted = false, refusal = "wrongPotion", gold = 0 }
	end

	local quality = if finite(potion.quality) then math.clamp(potion.quality, 0, 100) else 0
	local floorFactor = math.clamp(rules.QualityFloorFactor, 0, 1)
	local qualityFactor = floorFactor + (1 - floorFactor) * quality / 100
	local meets = quality >= request.minQuality

	local match: SellTypes.Match
	local matchFactor: number
	if not exact then
		match = "otherPotion"
		matchFactor = customerType.otherPotionRate
	elseif meets then
		match = "perfect"
		matchFactor = 1
	else
		match = "lowQuality"
		matchFactor = rules.BelowPreferenceRate
	end

	local raw = base * customerType.priceMultiplier * qualityFactor * matchFactor
	local gold = if finite(raw) then math.floor(raw + 0.5) else 0
	gold = math.clamp(gold, 1, math.max(1, math.floor(rules.MaxGoldPerSale)))

	-- Ingredients only for exactly what was asked, at the wished quality.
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

-- Short wish text for a minimum quality, using the brewing quality bands
-- ({ min, label, stars }, highest first).
function SaleRules.wishText(
	minQuality: number,
	bands: { { min: number, label: string, stars: number } }
): string
	if minQuality <= 0 then
		return "Any quality"
	end
	for _, band in bands do
		if minQuality >= band.min then
			return `{string.rep("★", band.stars)} {band.label} or better`
		end
	end
	return "Any quality"
end

return SaleRules
