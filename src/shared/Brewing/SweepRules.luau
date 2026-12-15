--!strict
-- Repeat a broad stirring motion. Distance along one sweep is normalized to
-- a turn so that every shape feeds the same rolling speed meter.
local SweepRules = {}
export type Shape = {
	points: { Vector2 },
	along: { number },
	length: number,
	closed: boolean,
	hint: string,
}
export type State = { distance: number, direction: number, credited: number, started: boolean }

local function arc(
	samples: number,
	from: number,
	to: number,
	startRadius: number,
	endRadius: number
): { Vector2 }
	local points = {}
	for i = 0, samples do
		local f = i / samples
		local angle = from + (to - from) * f
		local radius = startRadius + (endRadius - startRadius) * f
		points[i + 1] = Vector2.new(math.cos(angle), math.sin(angle)) * radius
	end
	return points
end

local function shape(points: { Vector2 }, closed: boolean, hint: string): Shape
	local along = { 0 }
	for i = 2, #points do
		along[i] = along[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	return { points = points, along = along, length = along[#along], closed = closed, hint = hint }
end

local across = arc(24, math.pi, 0, 0.86, 0.86)
table.insert(across, across[1])
local shapes: { [string]: Shape } = {
	stir_zigzag = shape({
		Vector2.new(-0.76, -0.56),
		Vector2.new(0.70, -0.34),
		Vector2.new(-0.70, 0.08),
		Vector2.new(0.69, 0.43),
	}, false, "Sweep the zigzag, then back"),
	stir_spiral = shape(
		arc(56, math.pi, math.pi - 2 * math.pi * 1.25, 0.87, 0.18),
		false,
		"Spiral in, then spiral out"
	),
	stir_half = shape(arc(24, math.pi, 0, 0.86, 0.86), false, "Sweep the half-circle, then back"),
	stir_across = shape(across, true, "Sweep the rim, then cross the pot"),
}

function SweepRules.get(id: string): Shape?
	return shapes[id]
end

function SweepRules.new(): State
	return { distance = 0, direction = 1, credited = 0, started = false }
end

function SweepRules.pointAt(path: Shape, distance: number): Vector2
	distance = math.clamp(distance, 0, path.length)
	for i = 2, #path.points do
		if distance <= path.along[i] then
			local f = (distance - path.along[i - 1]) / (path.along[i] - path.along[i - 1])
			return path.points[i - 1]:Lerp(path.points[i], f)
		end
	end
	return path.points[#path.points]
end

local function nearest(path: Shape, point: Vector2, low: number, high: number): (number, number)
	local closest = low
	local best = math.huge
	for i = 2, #path.points do
		local a, b = path.along[i - 1], path.along[i]
		if b >= low and a <= high then
			local v = path.points[i] - path.points[i - 1]
			local t = math.clamp(
				(point - path.points[i - 1]):Dot(v) / v:Dot(v),
				math.max(0, (low - a) / (b - a)),
				math.min(1, (high - a) / (b - a))
			)
			local errorDistance = (point - (path.points[i - 1] + v * t)).Magnitude
			if errorDistance < best then
				best = errorDistance
				closest = a + (b - a) * t
			end
		end
	end
	return closest, best
end

function SweepRules.sample(
	path: Shape,
	state: State,
	point: Vector2,
	strokesPerTurn: number
): (number, number)
	if not state.started then
		state.started = (point - path.points[1]).Magnitude <= 0.3
		return 0, 0
	end
	-- Search near the last position. Close approaches between different parts of
	-- a spiral or zigzag must not let a gesture jump across the route.
	local reach = path.length * 0.17
	local distance, errorDistance = nearest(
		path,
		point,
		math.max(0, state.distance - reach),
		math.min(path.length, state.distance + reach)
	)
	if errorDistance > 0.28 then
		return 0, 0
	end
	local delta = (distance - state.distance) / path.length
	state.distance = distance
	local progress = if state.direction == 1 then distance else path.length - distance
	local reached =
		math.min(strokesPerTurn - 1, math.floor(progress / path.length * strokesPerTurn + 1e-7))
	local endpoint = if state.direction == 1 then path.points[#path.points] else path.points[1]
	local finished = progress >= path.length * 0.97 and (point - endpoint).Magnitude <= 0.14
	if finished then
		reached = strokesPerTurn
	end
	local count = math.max(0, reached - state.credited)
	state.credited = math.max(state.credited, reached)
	if finished then
		state.credited = 0
		if path.closed then
			state.distance = 0
		else
			state.distance = if state.direction == 1 then path.length else 0
			state.direction *= -1
		end
	end
	return count, delta * 2 * math.pi
end

return SweepRules
