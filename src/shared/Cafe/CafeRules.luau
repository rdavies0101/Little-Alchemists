--!strict
-- Pure rules for the Cafe loop: the enhance minigame and what a customer pays.
-- No Roblox services here, so the server and any test can share it.

local CafeRules = {}

-- Position (0-1) of the sweeping marker `elapsed` seconds after the minigame
-- began: a triangle wave, 0 -> 1 -> 0 every `sweepSeconds`.
function CafeRules.cursorAt(elapsed: number, sweepSeconds: number): number
	if sweepSeconds <= 0 or elapsed ~= elapsed then
		return 0
	end
	local phase = (math.max(elapsed, 0) / sweepSeconds) % 1
	return 1 - math.abs(phase * 2 - 1)
end

-- Quality 0-100 for a tap: full marks inside the zone, then falling in a
-- straight line to minQuality half a bar away from the zone's edge.
function CafeRules.enhanceQuality(
	cursor: number,
	target: number,
	zoneWidth: number,
	minQuality: number
): number
	local distance = math.max(0, math.abs(cursor - target) - zoneWidth / 2)
	local miss = math.clamp(distance / 0.5, 0, 1)
	return math.floor(100 - (100 - minQuality) * miss + 0.5)
end

-- Gold paid when the customer leaves.
function CafeRules.payout(
	basePay: number,
	quality: number,
	payFloor: number,
	payRange: number,
	rarityMultiplier: number
): number
	local q = math.clamp(quality, 0, 100) / 100
	return math.max(1, math.floor(basePay * (payFloor + payRange * q) * rarityMultiplier + 0.5))
end

return table.freeze(CafeRules)
