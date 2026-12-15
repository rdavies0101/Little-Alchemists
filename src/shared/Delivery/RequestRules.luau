--!strict
-- Pure rules for per-player district delivery requests (no Instances, no
-- randomness inside: callers pass rolls in [0, 1)). A request is one customer
-- in one sub-district asking for doses of one potion effect.

local RequestRules = {}

export type Request = {
	effect: string,
	count: number, -- doses wanted
	minQuality: number, -- 0..100, every dose must be at least this good
	seed: number, -- picks the customer's portrait (1..portraits)
	message: number, -- index into Config.Requests.Messages
	gold: number,
	xp: number,
	ingredient: string?, -- ingredient id given on completion
	ingredientCount: number,
}

-- What is saved for one sub-district: a live request, or when the next one
-- will be made (os.time()).
export type Saved = { request: Request?, readyAt: number }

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

-- Make a request. `effects` is { { effect, basePrice } }. Rolls are in [0, 1).
function RequestRules.make(
	effects: { { effect: string, basePrice: number } },
	portraits: number,
	messages: number,
	doses: { number },
	qualityOptions: { number },
	goldMultiplier: number,
	xpPerDose: number,
	rolls: { number },
	ingredient: string?,
	ingredientCount: number
): Request?
	if #effects == 0 or portraits < 1 or messages < 1 then
		return nil
	end
	local chosen = pick(effects, rolls[1] or 0)
	local low, high = doses[1], doses[2]
	local count = low + math.floor((rolls[2] or 0) * (high - low + 1))
	count = math.clamp(count, low, high)
	local gold, xp = RequestRules.rewards(chosen.basePrice, count, goldMultiplier, xpPerDose)
	return {
		effect = chosen.effect,
		count = count,
		minQuality = pick(qualityOptions, rolls[3] or 0),
		seed = math.clamp(math.floor((rolls[4] or 0) * portraits) + 1, 1, portraits),
		message = math.clamp(math.floor((rolls[5] or 0) * messages) + 1, 1, messages),
		gold = gold,
		xp = xp,
		ingredient = ingredient,
		ingredientCount = if ingredient then math.clamp(ingredientCount, 1, 5) else 0,
	}
end

-- Clean a saved entry read from a profile. Returns nil when it is unusable.
function RequestRules.cleanSaved(raw: any, portraits: number, messages: number): Saved?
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
			count = math.clamp(math.floor(r.count), 1, 20),
			minQuality = math.clamp(math.floor(r.minQuality), 0, 100),
			seed = math.clamp(math.floor(r.seed), 1, math.max(1, portraits)),
			message = math.clamp(math.floor(r.message), 1, math.max(1, messages)),
			gold = math.clamp(math.floor(r.gold), 0, 100000),
			xp = math.clamp(math.floor(r.xp), 0, 100000),
			ingredient = if typeof(r.ingredient) == "string" and #r.ingredient <= 48
				then r.ingredient
				else nil,
			ingredientCount = if typeof(r.ingredientCount) == "number"
				then math.clamp(math.floor(r.ingredientCount), 0, 5)
				else 0,
		}
	end
	return { request = request, readyAt = readyAt }
end

return RequestRules
