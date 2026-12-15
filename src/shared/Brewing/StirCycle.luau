--!strict
-- Award strokes as the player reaches new ground on a continuous loop.
-- Backtracking does not award that section of the same turn again.
local StirCycle = {}
local TURN = 2 * math.pi
export type Cycle = { direction: number, progress: number, credited: number }

function StirCycle.new(): Cycle
	return { direction = 0, progress = 0, credited = 0 }
end

function StirCycle.advance(
	cycle: Cycle,
	delta: number,
	strokesPerTurn: number,
	reverse: boolean
): (number, boolean)
	if delta == 0 then
		return 0, false
	end
	if cycle.direction == 0 then
		cycle.direction = math.sign(delta)
	end
	local progress = math.max(0, cycle.progress + delta * cycle.direction)
	cycle.progress = math.min(TURN, progress)
	local reached =
		math.min(strokesPerTurn, math.floor(cycle.progress / TURN * strokesPerTurn + 1e-8))
	local added = math.max(0, reached - cycle.credited)
	cycle.credited = math.max(reached, cycle.credited)
	if reached < strokesPerTurn then
		return added, false
	end
	if reverse then
		cycle.progress = 0
		cycle.credited = 0
		cycle.direction *= -1
		return added, true
	end
	cycle.progress = progress - TURN
	cycle.credited = math.floor(cycle.progress / TURN * strokesPerTurn)
	return added + cycle.credited, false
end

return StirCycle
