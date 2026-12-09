--!strict
-- Pure ingredient bookkeeping on a profile's ingredients table and its daily
-- economy counters. No services here, so it is unit-testable; InventoryService
-- adds ownership, loading and change events. Every change is one table write
-- with no yield, so a count can never be spent twice.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type Stock = { [string]: number }

local IngredientLedger = {}

function IngredientLedger.count(stock: Stock, id: string): number
	return stock[id] or 0
end

-- Add up to `amount`, stopping at `capacity`. Returns how many were added.
function IngredientLedger.add(stock: Stock, id: string, amount: number, capacity: number): number
	if amount <= 0 then
		return 0
	end
	local have = stock[id] or 0
	local added = math.clamp(capacity - have, 0, amount)
	stock[id] = have + added
	return added
end

-- Put back one that was taken this session (an item dropped from the hand).
-- Ignores the cap: it was already counted when it was taken out.
function IngredientLedger.refund(stock: Stock, id: string)
	stock[id] = (stock[id] or 0) + 1
end

function IngredientLedger.take(stock: Stock, id: string): boolean
	local have = stock[id] or 0
	if have < 1 then
		return false
	end
	stock[id] = have - 1
	return true
end

-- Ingredient counts a recipe needs: ingredientId -> count.
function IngredientLedger.needs(recipe: Types.Recipe): Stock
	local needed: Stock = {}
	for _, step in recipe.steps do
		needed[step.ingredientId] = (needed[step.ingredientId] or 0) + 1
	end
	return needed
end

-- Ingredient ids the stock is short of for this recipe (empty = can brew).
function IngredientLedger.missing(stock: Stock, recipe: Types.Recipe): { string }
	local short: { string } = {}
	for id, n in IngredientLedger.needs(recipe) do
		if (stock[id] or 0) < n then
			table.insert(short, id)
		end
	end
	table.sort(short)
	return short
end

function IngredientLedger.canBrewAny(stock: Stock, recipes: { Types.Recipe }): boolean
	for _, recipe in recipes do
		if #IngredientLedger.missing(stock, recipe) == 0 then
			return true
		end
	end
	return false
end

-- Economy day number for a unix time (shared by all servers).
function IngredientLedger.dayFor(unixTime: number, dayLength: number): number
	return math.floor(unixTime / math.max(dayLength, 1))
end

function IngredientLedger.newDay(day: number): Types.EconomyDay
	return { day = day, gathered = 0, rewards = 0, rescues = 0, bought = {} }
end

-- Reset the counters when the day has changed. Returns the (same) table.
function IngredientLedger.rollDay(economy: Types.EconomyDay, day: number): Types.EconomyDay
	if economy.day ~= day then
		economy.day = day
		economy.gathered = 0
		economy.rewards = 0
		economy.rescues = 0
		economy.bought = {}
	end
	return economy
end

-- Weighted pick from { id, weight } entries with roll in [0, 1).
function IngredientLedger.pickWeighted(
	yields: { { id: string, weight: number } },
	roll: number
): string?
	local total = 0
	for _, entry in yields do
		total += math.max(entry.weight, 0)
	end
	if total <= 0 then
		return nil
	end
	local target = roll * total
	for _, entry in yields do
		target -= math.max(entry.weight, 0)
		if target < 0 then
			return entry.id
		end
	end
	return yields[#yields].id
end

return IngredientLedger
