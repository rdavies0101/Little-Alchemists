--!strict
-- Rolling stir-speed measurement, shared so the server (authoritative) and the
-- client (instant gauge) compute speed the same way.

local StirSpeed = {}
StirSpeed.__index = StirSpeed

type Sample = { at: number, count: number }

export type StirSpeed = typeof(setmetatable(
	{} :: { samples: { Sample }, window: number, perTurn: number },
	StirSpeed
))

function StirSpeed.new(window: number, strokesPerTurn: number): StirSpeed
	return setmetatable({ samples = {}, window = window, perTurn = strokesPerTurn }, StirSpeed)
end

function StirSpeed.add(self: StirSpeed, now: number, count: number)
	table.insert(self.samples, { at = now, count = count })
end

function StirSpeed.clear(self: StirSpeed)
	table.clear(self.samples)
end

-- Turns per second over the last `window` seconds.
function StirSpeed.measure(self: StirSpeed, now: number): number
	local kept: { Sample } = {}
	local total = 0
	for _, sample in self.samples do
		if now - sample.at <= self.window then
			table.insert(kept, sample)
			total += sample.count
		end
	end
	self.samples = kept
	return total / self.perTurn / self.window
end

return StirSpeed
