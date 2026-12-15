--!strict
local _PrepRules = require(script.Parent.PrepRules)
local PluckRules = {}

export type Round = {
	id: number,
	ingredientId: string?,
	leaves: { string },
	picked: { [number]: boolean },
	goal: number,
	collected: number,
	mistakes: number,
	attempts: number,
}
local planner = require(script.Parent.RandomSprig)
local layouts = require(script.Parent.PlantLayout)
local assembly = require(script.Parent.SprigAssembly)
function PluckRules.new(
	id: number,
	_rarity: string?,
	rng: Random,
	ingredientId: string?,
	_recipeTier: number?,
	previousMask: string?
): Round
	local key = assembly.key(ingredientId or "sunbloom")
	local plan = planner.generate(layouts[key], rng, { previousMask = previousMask })
	local leaves = {}
	for i, slot in plan.slots do
		leaves[i] = slot.state:lower()
	end
	return {
		id = id,
		ingredientId = ingredientId,
		leaves = leaves,
		picked = table.create(#leaves, false),
		goal = plan.requiredHealthy,
		collected = 0,
		mistakes = 0,
		attempts = 0,
	}
end

function PluckRules.pick(round: Round, index: unknown): boolean
	if
		typeof(index) ~= "number"
		or index < 1
		or index > #round.leaves
		or index ~= math.floor(index)
		or round.picked[index]
		or round.collected >= round.goal
	then
		return false
	end
	round.picked[index] = true
	round.attempts += 1
	if round.leaves[index] == "healthy" then
		round.collected += 1
	else
		round.mistakes += 1
	end
	return true
end

function PluckRules.score(round: Round): number
	return math.max(0.3, 1 - 0.18 * round.mistakes)
end

return PluckRules
