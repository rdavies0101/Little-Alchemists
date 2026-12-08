--!strict
-- Pure brewing rules: no Instances, no services. The server runs these to decide
-- outcomes; the client never needs to. Kept pure so it can be unit-tested.

local Types = require(script.Parent.Parent.Types)

type BrewState = Types.BrewState
type BrewTuning = Types.BrewTuning

local BrewRules = {}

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
		heat = tuning.StartHeat,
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

function BrewRules.addFuel(state: BrewState, tuning: BrewTuning): boolean
	if not BrewRules.current(state) then
		return false
	end
	state.heat = math.clamp(state.heat + tuning.HeatPerLog, 0, 100)
	return true
end

-- The server measures stirring speed (turns/s) and stores it before each tick.
function BrewRules.setStirSpeed(state: BrewState, turnsPerSecond: number)
	state.stirSpeed = math.max(0, turnsPerSecond)
end

-- Ingredient must match the unlocked card and be prepared if the card says so.
function BrewRules.canAdd(state: BrewState, ingredientId: string, prepared: boolean): boolean
	local step = BrewRules.current(state)
	if not step or state.added or step.ingredientId ~= ingredientId then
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
	state.heat = math.clamp(state.heat - tuning.HeatDecayPerSecond * dt, 0, 100)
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
