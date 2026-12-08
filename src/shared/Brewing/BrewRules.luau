--!strict
-- Pure brewing rules: no Instances, no services. The server runs these to decide
-- outcomes; the client never needs to. Kept pure so it can be unit-tested.

local Fuels = require(script.Parent.Fuels)
local Ingredients = require(script.Parent.Ingredients)
local Types = require(script.Parent.Parent.Types)

type BrewState = Types.BrewState
type BrewTuning = Types.BrewTuning

local BrewRules = {}

-- Colour of an empty cauldron; the potion shifts away from it as ingredients cook.
BrewRules.BASE_COLOR = Color3.fromRGB(133, 86, 179)

local function inRange(value: number, range: Types.Range): boolean
	return value >= range[1] and value <= range[2]
end
BrewRules.inRange = inRange

function BrewRules.new(recipe: Types.Recipe, tuning: BrewTuning): BrewState
	return {
		recipe = recipe,
		stepIndex = 1,
		elapsed = 0,
		added = false,
		heat = tuning.AmbientHeat,
		lit = false,
		logs = {},
		stirSpeed = 0,
		complete = false,
		goodTime = 0,
		activeTime = 0,
		stepTime = 0,
	}
end

function BrewRules.current(state: BrewState?): Types.RecipeStep?
	if not state or state.complete then
		return nil
	end
	return state.recipe.steps[state.stepIndex]
end

-- Total heat power of the logs currently burning.
function BrewRules.burningPower(state: BrewState): number
	local total = 0
	for _, log in state.logs do
		local fuel = Fuels.byId[log.fuelId]
		if fuel and log.age < fuel.burnTime then
			local ramp = if fuel.ramp > 0 then math.min(1, log.age / fuel.ramp) else 1
			total += fuel.power * ramp
		end
	end
	return total
end

-- Put a log on the fire. The first log lights it. False if the hearth is full.
function BrewRules.addLog(state: BrewState, fuelId: string, tuning: BrewTuning): boolean
	if not BrewRules.current(state) or not Fuels.byId[fuelId] then
		return false
	end
	if #state.logs >= tuning.MaxBurningLogs then
		return false
	end
	table.insert(state.logs, { fuelId = fuelId, age = 0 })
	state.lit = true
	return true
end

-- How big the flames look, 0-1 (0 until the fire is lit).
function BrewRules.flame(state: BrewState): number
	if not state.lit then
		return 0
	end
	local power = BrewRules.burningPower(state)
	if power > 0 then
		return math.clamp(0.35 + power * 0.18, 0, 1)
	end
	return math.clamp((state.heat - 25) / 100, 0, 0.3)
end

-- Potion colour: starts as BASE_COLOR and shifts towards the mix of the
-- ingredients added so far, moving only while the step actually progresses.
local function mixAfter(recipe: Types.Recipe, count: number): Color3
	local mix = BrewRules.BASE_COLOR
	for i = 1, count do
		local ingredient = Ingredients.byId[recipe.steps[i].ingredientId]
		mix = if i == 1 then ingredient.color else mix:Lerp(ingredient.color, 1 / i)
	end
	return mix
end

function BrewRules.potionColor(state: BrewState): Color3
	local steps = state.recipe.steps
	if state.complete then
		return mixAfter(state.recipe, #steps)
	end
	local from = mixAfter(state.recipe, state.stepIndex - 1)
	if not state.added then
		return from
	end
	local to = mixAfter(state.recipe, state.stepIndex)
	local fraction = math.clamp(state.elapsed / steps[state.stepIndex].duration, 0, 1)
	-- A small immediate tint when the ingredient goes in, then the slow shift.
	return from:Lerp(to, 0.12 + 0.88 * fraction)
end

-- The server measures stirring speed (turns/s) and stores it before each tick.
function BrewRules.setStirSpeed(state: BrewState, turnsPerSecond: number)
	state.stirSpeed = math.max(0, turnsPerSecond)
end

-- Ingredient must match the unlocked card and be prepared if the card says so.
function BrewRules.canAdd(state: BrewState, ingredientId: string, prepared: boolean): boolean
	local step = BrewRules.current(state)
	if not step or state.added or not state.lit or step.ingredientId ~= ingredientId then
		return false
	end
	if step.prep ~= nil and not prepared then
		return false
	end
	return true
end

function BrewRules.add(state: BrewState, ingredientId: string, prepared: boolean): boolean
	if not BrewRules.canAdd(state, ingredientId, prepared) then
		return false
	end
	state.added = true
	state.stepTime = 0
	return true
end

export type TickResult = "none" | "stepAdvanced" | "completed"

-- Advance the simulation by dt seconds. The brew only moves while the player
-- is stirring: at the right speed with the right heat it progresses fully; at
-- the right speed with the wrong heat, partially; at the wrong speed, not at all.
-- Not stirring pauses the brew without hurting quality.
function BrewRules.tick(state: BrewState, dt: number, tuning: BrewTuning): TickResult
	local step = BrewRules.current(state)
	if not step then
		return "none"
	end
	-- Heat: burning logs add power, the pot cools towards ambient.
	local power = BrewRules.burningPower(state)
	local cooling = tuning.HeatCoolPerSecond * (state.heat - tuning.AmbientHeat)
	state.heat = math.clamp(state.heat + (power - cooling) * dt, 0, 100)
	for i = #state.logs, 1, -1 do
		local log = state.logs[i]
		log.age += dt
		local fuel = Fuels.byId[log.fuelId]
		if not fuel or log.age >= fuel.burnTime then
			table.remove(state.logs, i)
		end
	end
	if not state.added then
		return "none"
	end

	state.stepTime += dt
	local stirring = state.stirSpeed >= tuning.StirIdleSpeed
	if not stirring then
		return "none"
	end
	local heatOk = inRange(state.heat, step.heat)
	local speedOk = inRange(state.stirSpeed, step.stir)
	if heatOk and speedOk then
		state.elapsed += dt
		state.goodTime += dt
		state.activeTime += dt
	else
		if state.stepTime > tuning.QualityGraceSeconds then
			state.activeTime += dt
		end
		if speedOk then
			state.elapsed += dt * tuning.PartialProgressRate
		end
	end

	if state.elapsed + 1e-8 >= step.duration then
		if state.stepIndex >= #state.recipe.steps then
			state.complete = true
			state.elapsed = step.duration
			return "completed"
		end
		state.stepIndex += 1
		state.elapsed = 0
		state.added = false
		return "stepAdvanced"
	end
	return "none"
end

function BrewRules.progress(state: BrewState): number
	if state.complete then
		return 1
	end
	local step = state.recipe.steps[state.stepIndex]
	local stepFraction = math.clamp(state.elapsed / step.duration, 0, 1)
	return ((state.stepIndex - 1) + stepFraction) / #state.recipe.steps
end

-- Percent of counted brewing time spent with both meters in range.
function BrewRules.quality(state: BrewState): number
	if state.activeTime <= 0 then
		return 100
	end
	return math.floor(100 * state.goodTime / state.activeTime + 0.5)
end

function BrewRules.warning(state: BrewState, tuning: BrewTuning): Types.Warning
	local step = BrewRules.current(state)
	if not step or not state.added then
		return ""
	end
	if state.stirSpeed < tuning.StirIdleSpeed then
		return "still"
	elseif state.stirSpeed < step.stir[1] then
		return "slow"
	elseif state.stirSpeed > step.stir[2] then
		return "fast"
	elseif state.heat < step.heat[1] then
		return "cold"
	elseif state.heat > step.heat[2] then
		return "hot"
	end
	return ""
end

-- Which gesture the current step needs ("circle" unless a recipe says otherwise).
function BrewRules.stirPattern(state: BrewState): Types.StirPattern
	local step = BrewRules.current(state)
	return if step and step.stirPattern then step.stirPattern else "circle"
end

return BrewRules
