--!strict
-- Mutable client-side numbers the debug overlay reads. Written by the brewing
-- controller; display only, never sent to the server.

local DebugState = {
	mode = "-",
	gesture = "-", -- e.g. "stir:Circle"
	strokesSent = 0,
	chopsSent = 0,
	circleRadius = 0, -- studs from the potion centre, last circle sample
	circleResets = 0, -- times the circle gesture lost its place
	predictedStir = 0, -- locally measured stir speed, turns/s
	serverStir = 0, -- server-measured stir speed, turns/s
	strokeTimes = {} :: { number }, -- os.clock() of recent stroke messages
}

function DebugState.recordStrokes(count: number)
	DebugState.strokesSent += count
	local now = os.clock()
	for _ = 1, count do
		table.insert(DebugState.strokeTimes, now)
	end
	-- Keep only the last second.
	local times = DebugState.strokeTimes
	while #times > 0 and now - times[1] > 1 do
		table.remove(times, 1)
	end
end

function DebugState.strokesPerSecond(): number
	local now = os.clock()
	local count = 0
	for _, t in DebugState.strokeTimes do
		if now - t <= 1 then
			count += 1
		end
	end
	return count
end

return DebugState
