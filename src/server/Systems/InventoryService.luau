--!strict
-- Session-only, server-owned inventory: ingredient stock and brewed potions.
-- No persistence yet (no DataStore) — that arrives with the economy work.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Types = require(ReplicatedStorage.Shared.Types)

export type PotionStack = { recipeId: string, doses: number, quality: number }

type Inventory = {
	stock: { [string]: number },
	potions: { PotionStack },
}

local InventoryService = {}

local inventories: { [Player]: Inventory } = {}

local function get(player: Player): Inventory
	local inv = inventories[player]
	if not inv then
		local stock: { [string]: number } = {}
		for _, ingredient in Ingredients.list do
			stock[ingredient.id] = Config.Inventory.StarterStock
		end
		inv = { stock = stock, potions = {} }
		inventories[player] = inv
	end
	return inv
end

function InventoryService.count(player: Player, ingredientId: string): number
	return get(player).stock[ingredientId] or 0
end

-- Atomically take one ingredient. Returns false if none are left.
function InventoryService.take(player: Player, ingredientId: string): boolean
	local inv = get(player)
	local have = inv.stock[ingredientId] or 0
	if have < 1 then
		return false
	end
	inv.stock[ingredientId] = have - 1
	return true
end

function InventoryService.give(player: Player, ingredientId: string, amount: number)
	if not Ingredients.byId[ingredientId] or amount <= 0 then
		return
	end
	local inv = get(player)
	inv.stock[ingredientId] = (inv.stock[ingredientId] or 0) + amount
end

-- Prototype only: top every ingredient back up to the starter amount.
function InventoryService.practiceRestock(player: Player)
	if not Config.Inventory.PracticeRestock then
		return
	end
	local inv = get(player)
	for _, ingredient in Ingredients.list do
		inv.stock[ingredient.id] =
			math.max(inv.stock[ingredient.id] or 0, Config.Inventory.StarterStock)
	end
end

function InventoryService.addPotions(
	player: Player,
	recipeId: string,
	doses: number,
	quality: number
)
	table.insert(get(player).potions, { recipeId = recipeId, doses = doses, quality = quality })
end

function InventoryService.totalDoses(player: Player): number
	local total = 0
	for _, stack in get(player).potions do
		total += stack.doses
	end
	return total
end

function InventoryService.stockView(player: Player): { Types.StockView }
	local inv = get(player)
	local view: { Types.StockView } = {}
	for _, ingredient in Ingredients.list do
		table.insert(view, {
			id = ingredient.id,
			name = ingredient.name,
			category = ingredient.category,
			color = ingredient.color,
			count = inv.stock[ingredient.id] or 0,
		})
	end
	return view
end

function InventoryService.init()
	Players.PlayerRemoving:Connect(function(player: Player)
		inventories[player] = nil
	end)
end

return InventoryService
