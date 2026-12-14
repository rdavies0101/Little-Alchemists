--!strict
-- Pure potion bookkeeping on a profile's potions table: stock per recipe
-- (oldest first) and the carried satchel (oldest pickup first). Every move is
-- one table operation, so a dose is never in two places. No services here, so
-- this is unit-testable; PotionService adds ownership, proximity and limits.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type Potions = { stock: { [string]: { number } }, satchel: { Types.PotionItem } }

local PotionLedger = {}

function PotionLedger.stockCount(potions: Potions, recipeId: string): number
	local list = potions.stock[recipeId]
	return if list then #list else 0
end

-- Add doses to stock. Returns how many fit under maxStock (0..doses).
function PotionLedger.addToStock(
	potions: Potions,
	recipeId: string,
	doses: number,
	quality: number,
	maxStock: number
): number
	local list = potions.stock[recipeId]
	if not list then
		list = {}
		potions.stock[recipeId] = list
	end
	local added = 0
	while added < doses and #list < maxStock do
		table.insert(list, quality)
		added += 1
	end
	if #list == 0 then
		potions.stock[recipeId] = nil
	end
	return added
end

-- Move the oldest dose of a recipe from stock to the back of the satchel.
function PotionLedger.pickup(
	potions: Potions,
	recipeId: string,
	capacity: number
): Types.PotionItem?
	local list = potions.stock[recipeId]
	if not list or #list == 0 or #potions.satchel >= capacity then
		return nil
	end
	local quality = table.remove(list, 1) :: number
	if #list == 0 then
		potions.stock[recipeId] = nil
	end
	local item: Types.PotionItem = { recipeId = recipeId, quality = quality }
	table.insert(potions.satchel, item)
	return item
end

-- Put the most recently picked-up dose of a recipe back at the front of its
-- stock (it will be the next one taken).
function PotionLedger.putBack(
	potions: Potions,
	recipeId: string,
	maxStock: number
): Types.PotionItem?
	if PotionLedger.stockCount(potions, recipeId) >= maxStock then
		return nil
	end
	for i = #potions.satchel, 1, -1 do
		local item = potions.satchel[i]
		if item.recipeId == recipeId then
			table.remove(potions.satchel, i)
			local list = potions.stock[recipeId]
			if not list then
				list = {}
				potions.stock[recipeId] = list
			end
			table.insert(list, 1, item.quality)
			return item
		end
	end
	return nil
end

-- Remove and return the oldest carried dose (of a recipe, or any if nil).
function PotionLedger.takeFromSatchel(potions: Potions, recipeId: string?): Types.PotionItem?
	for i, item in potions.satchel do
		if recipeId == nil or item.recipeId == recipeId then
			table.remove(potions.satchel, i)
			return item
		end
	end
	return nil
end

function PotionLedger.countCarried(potions: Potions, recipeId: string): number
	local n = 0
	for _, item in potions.satchel do
		if item.recipeId == recipeId then
			n += 1
		end
	end
	return n
end

return PotionLedger
