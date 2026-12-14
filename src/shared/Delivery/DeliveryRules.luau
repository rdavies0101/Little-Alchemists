--!strict
-- Pure delivery rules (no Instances, no randomness inside: callers pass rolls
-- in [0, 1)). Making orders, what a stop pays, and the completion bonus.

local DeliveryTypes = require(script.Parent.DeliveryTypes)

type Order = DeliveryTypes.Order

local DeliveryRules = {}

local function pick<T>(list: { T }, roll: number): T
	return list[math.clamp(math.floor(roll * #list) + 1, 1, #list)]
end

-- A new order at `landmark` for `doses` doses, split over one or two effects
-- (two only when more than one effect can be sold and splitRoll says so).
function DeliveryRules.makeOrder(
	id: number,
	landmark: DeliveryTypes.LandmarkView,
	effects: { string },
	doses: number,
	day: number,
	effectRoll: number,
	splitRoll: number,
	secondRoll: number
): Order
	local first = pick(effects, effectRoll)
	local lines: { DeliveryTypes.OrderLine } = {}
	if #effects > 1 and doses >= 3 and splitRoll < 0.5 then
		local others = {}
		for _, effect in effects do
			if effect ~= first then
				table.insert(others, effect)
			end
		end
		local second = pick(others, secondRoll)
		local a = math.ceil(doses / 2)
		table.insert(lines, { effect = first, count = a, delivered = 0 })
		table.insert(lines, { effect = second, count = doses - a, delivered = 0 })
	else
		table.insert(lines, { effect = first, count = doses, delivered = 0 })
	end
	return {
		id = id,
		landmarkId = landmark.id,
		landmarkName = landmark.name,
		person = "",
		area = landmark.area,
		lines = lines,
		day = day,
		paid = 0,
	}
end

function DeliveryRules.remaining(order: Order, effect: string): number
	local left = 0
	for _, line in order.lines do
		if line.effect == effect then
			left += line.count - line.delivered
		end
	end
	return left
end

-- Mark one dose of `effect` delivered. False if the order doesn't need it.
function DeliveryRules.deliver(order: Order, effect: string): boolean
	for _, line in order.lines do
		if line.effect == effect and line.delivered < line.count then
			line.delivered += 1
			return true
		end
	end
	return false
end

function DeliveryRules.isComplete(order: Order): boolean
	for _, line in order.lines do
		if line.delivered < line.count then
			return false
		end
	end
	return true
end

-- Multiplier on a stop's dose gold: the nth landmark of a trip pays
-- 1 + (n - 1) x extraStopBonus.
function DeliveryRules.stopMultiplier(stopIndex: number, extraStopBonus: number): number
	return 1 + math.max(stopIndex - 1, 0) * math.max(extraStopBonus, 0)
end

-- Gold for the straight-line distance from the last stop (studs).
function DeliveryRules.distanceGold(distance: number, perStud: number): number
	if distance ~= distance or distance <= 0 then
		return 0
	end
	return math.floor(distance * math.max(perStud, 0) + 0.5)
end

-- Completion bonus: a share of what the order paid, more for mixed orders.
function DeliveryRules.completionGold(order: Order, bonus: number, mixedBonus: number): number
	local share = bonus + math.max(#order.lines - 1, 0) * mixedBonus
	return math.floor(order.paid * math.max(share, 0) + 0.5)
end

-- Pick an index from weights (all >= 0; falls back to the last).
function DeliveryRules.weightedIndex(weights: { number }, roll: number): number
	local total = 0
	for _, w in weights do
		total += math.max(w, 0)
	end
	local target = roll * total
	for i, w in weights do
		target -= math.max(w, 0)
		if target < 0 then
			return i
		end
	end
	return #weights
end

return DeliveryRules
