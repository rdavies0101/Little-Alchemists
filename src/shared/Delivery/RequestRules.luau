--!strict
-- Pure rules for per-player district delivery requests (no Instances, no
-- randomness inside: callers pass rolls in [0, 1)). A request is one customer
-- in one sub-district asking for doses of one potion effect.

local RequestRules = {}

-- A real town resident who can be the customer. `seed` is their look (the
-- same seed the resident is mounted with), `tier` their rarity (1..3).
export type Customer = { key: string, role: string, home: string, seed: number, tier: number }

export type Request = {
	effect: string,
	tier: number, -- lowest potion tier accepted; also the customer's rarity (1..3)
	count: number, -- doses wanted
	minQuality: number, -- 0..100, every dose must be at least this good
	seed: number, -- the customer's look (portrait key)
	customer: string?, -- resident key, when the customer is a real resident
	role: string?,
	home: string?, -- where they live, as a hint for finding them
	message: number, -- index into Config.Requests.Messages
	gold: number,
	xp: number,
	ingredient: string?, -- ingredient id given on completion
	ingredientCount: number,
	recipe: string?, -- recipe id taught on completion (uncommon and rare customers)
}

-- What is saved for one sub-district: a live request, or when the next one
-- will be made (os.time()).
export type Saved = { request: Request?, readyAt: number, rerolls: number } -- rerolls since the last hand-in

-- "Courier's Row" -> "couriers_row", "Ember Hearth Square" -> "ember_hearth_square".
function RequestRules.slug(name: string): string
	local lowered = string.lower(name)
	lowered = string.gsub(lowered, "[\u{2018}\u{2019}']", "")
	lowered = string.gsub(lowered, "[^%a%d]+", "_")
	lowered = string.gsub(lowered, "^_+", "")
	lowered = string.gsub(lowered, "_+$", "")
	return lowered
end

local function pick<T>(list: { T }, roll: number): T
	return list[math.clamp(math.floor(roll * #list) + 1, 1, #list)]
end

-- Gold and XP for `count` doses whose base price is `basePrice`.
function RequestRules.rewards(
	basePrice: number,
	count: number,
	goldMultiplier: number,
	xpPerDose: number
): (number, number)
	return math.max(1, math.floor(basePrice * count * goldMultiplier + 0.5)),
		math.max(1, math.floor(xpPerDose * count + 0.5))
end

-- Pick a tier from `tiers` (tier -> weight), only among tiers in `available`.
function RequestRules.pickTier(
	available: { [number]: boolean },
	weights: { number },
	roll: number
): number
	local total = 0
	for tier, ok in available do
		if ok then
			total += weights[tier] or 1
		end
	end
	if total <= 0 then
		return 1
	end
	local target = roll * total
	local best = 1
	for tier = 1, 3 do
		if available[tier] then
			best = tier
			target -= weights[tier] or 1
			if target < 0 then
				return tier
			end
		end
	end
	return best
end

-- Portrait seed for a customer of `tier`: common looks first, then uncommon,
-- then the few rare ones. `split` = { lastCommon, lastUncommon }.
function RequestRules.portraitFor(
	tier: number,
	portraits: number,
	split: { number },
	roll: number
): number
	local first, last = 1, split[1]
	if tier == 2 then
		first, last = split[1] + 1, split[2]
	elseif tier >= 3 then
		first, last = split[2] + 1, portraits
	end
	last = math.min(last, portraits)
	first = math.min(first, last)
	return math.clamp(first + math.floor(roll * (last - first + 1)), first, last)
end

-- Make a request. `options` is { { effect, tier, basePrice } } (one per potion the
-- player can brew). Rolls are in [0, 1).
function RequestRules.make(
	options: { { effect: string, tier: number, basePrice: number } },
	portraits: number,
	customers: { Customer },
	messages: number,
	doses: { number },
	qualityOptions: { { number } }, -- per tier: minimum quality choices
	goldMultiplier: number,
	xpPerDose: number,
	tierXp: { number },
	rolls: { number },
	reward: (number) -> (string?, number), -- tier -> ingredient id, count
	tierWeights: { number },
	tierGold: { number },
	portraitSplit: { number }
): Request?
	if #options == 0 or portraits < 1 or messages < 1 then
		return nil
	end
	local potionTiers: { [number]: boolean } = {}
	for _, option in options do
		potionTiers[math.clamp(option.tier, 1, 3)] = true
	end
	-- Only tiers the player can brew AND that someone in the district can ask for.
	local both: { [number]: boolean } = {}
	local anyBoth = false
	for _, customer in customers do
		if potionTiers[customer.tier] then
			both[customer.tier] = true
			anyBoth = true
		end
	end
	local tier =
		RequestRules.pickTier(if anyBoth then both else potionTiers, tierWeights, rolls[6] or 0)
	local pool: { Customer } = {}
	for _, customer in customers do
		if customer.tier == tier then
			table.insert(pool, customer)
		end
	end
	local who: Customer? = if #pool > 0 then pick(pool, rolls[4] or 0) else nil
	local ofTier: { { effect: string, tier: number, basePrice: number } } = {}
	for _, option in options do
		if math.clamp(option.tier, 1, 3) == tier then
			table.insert(ofTier, option)
		end
	end
	local chosen = pick(ofTier, rolls[1] or 0)
	local low, high = doses[1], doses[2]
	local count = low + math.floor((rolls[2] or 0) * (high - low + 1))
	count = math.clamp(count, low, high)
	local ingredient, ingredientCount = reward(tier)
	local gold, xp = RequestRules.rewards(
		chosen.basePrice,
		count,
		goldMultiplier * (tierGold[tier] or 1),
		xpPerDose * (tierXp[tier] or 1)
	)
	return {
		effect = chosen.effect,
		tier = tier,
		count = count,
		minQuality = pick(qualityOptions[tier] or qualityOptions[1], rolls[3] or 0),
		seed = if who
			then who.seed
			else RequestRules.portraitFor(tier, portraits, portraitSplit, rolls[4] or 0),
		customer = if who then who.key else nil,
		role = if who then who.role else nil,
		home = if who then who.home else nil,
		message = math.clamp(math.floor((rolls[5] or 0) * messages) + 1, 1, messages),
		gold = gold,
		xp = xp,
		ingredient = ingredient,
		ingredientCount = if ingredient then math.clamp(ingredientCount, 1, 5) else 0,
	}
end

-- Clean a saved entry read from a profile. Returns nil when it is unusable.
function RequestRules.cleanSaved(raw: any, _portraits: number, messages: number): Saved?
	if typeof(raw) ~= "table" then
		return nil
	end
	local readyAt = 0
	if typeof(raw.readyAt) == "number" and raw.readyAt == raw.readyAt and raw.readyAt >= 0 then
		readyAt = math.floor(raw.readyAt)
	end
	local request: Request? = nil
	local r = raw.request
	if
		typeof(r) == "table"
		and typeof(r.effect) == "string"
		and typeof(r.count) == "number"
		and typeof(r.minQuality) == "number"
		and typeof(r.seed) == "number"
		and typeof(r.message) == "number"
		and typeof(r.gold) == "number"
		and typeof(r.xp) == "number"
	then
		request = {
			effect = r.effect,
			tier = if typeof(r.tier) == "number" then math.clamp(math.floor(r.tier), 1, 3) else 1,
			count = math.clamp(math.floor(r.count), 1, 20),
			minQuality = math.clamp(math.floor(r.minQuality), 0, 100),
			seed = math.clamp(math.floor(r.seed), 1, 2147483647),
			customer = if typeof(r.customer) == "string" and #r.customer <= 96
				then r.customer
				else nil,
			role = if typeof(r.role) == "string" and #r.role <= 32 then r.role else nil,
			home = if typeof(r.home) == "string" and #r.home <= 48 then r.home else nil,
			message = math.clamp(math.floor(r.message), 1, math.max(1, messages)),
			gold = math.clamp(math.floor(r.gold), 0, 100000),
			xp = math.clamp(math.floor(r.xp), 0, 100000),
			ingredient = if typeof(r.ingredient) == "string" and #r.ingredient <= 48
				then r.ingredient
				else nil,
			recipe = if typeof(r.recipe) == "string" and #r.recipe <= 48 then r.recipe else nil,
			ingredientCount = if typeof(r.ingredientCount) == "number"
				then math.clamp(math.floor(r.ingredientCount), 0, 5)
				else 0,
		}
	end
	local rerolls = 0
	if typeof(raw.rerolls) == "number" and raw.rerolls == raw.rerolls then
		rerolls = math.clamp(math.floor(raw.rerolls), 0, 50)
	end
	return { request = request, readyAt = readyAt, rerolls = rerolls }
end

return RequestRules
