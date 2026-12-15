--!strict
-- Server-owned ingredient stock: the cupboard. Saved with the player profile
-- (DataService). Brewing takes from it; gathering, the wholesaler and customer
-- rewards add to it. Nothing here trusts the client: callers validate the
-- action, this module enforces counts, the cupboard cap and daily limits.
--
-- Also owns the "EconomyState" remote's stock / toast messages, so every
-- change reaches the owning client the same way.
--
-- API for other systems:
--   count(player, id) / has(player, id, n)
--   take(player, id): boolean              -- brewing: one from the cupboard
--   refund(player, id)                     -- put a taken one back (ignores cap)
--   add(player, id, amount): number        -- gathering/shop: added (stops at cap)
--   spend(player, { [id]: n }): boolean    -- atomic multi-ingredient cost
--   missingFor(player, recipe): { id }     -- what a recipe is short of
--   grantReward(player, id): GrantResult   -- customer rewards (daily cap + cap)
--   economyDay(player): EconomyDay?        -- rolled-over daily counters
--   tryRescue(player): boolean             -- safety-net free starter grant
--   onChanged(fn(player))

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)
local IngredientLedger = require(script.Parent.Parent.Lib.IngredientLedger)
local Network = require(script.Parent.Network)

export type GrantResult = "ok" | "dailyCap" | "full" | "notLoaded" | "unknown"

local InventoryService = {}

local INV = Config.Inventory
local CAPACITY = INV.CupboardCapacity

local stateRemote: RemoteEvent
local changedListeners: { (Player) -> () } = {}
local pendingPush: { [Player]: boolean } = {}

local function stockOf(player: Player): { [string]: number }?
	local profile = DataService.get(player)
	return if profile then profile.ingredients else nil
end

local function currentDay(): number
	return IngredientLedger.dayFor(os.time(), Config.Day.LengthSeconds)
end

local function snapshot(player: Player): Types.EconomyStock
	local stock = stockOf(player)
	local economy = InventoryService.economyDay(player)
	local view: { Types.IngredientStockView } = {}
	for _, ingredient in Ingredients.list do
		table.insert(view, {
			id = ingredient.id,
			name = ingredient.name,
			color = ingredient.color,
			count = if stock then IngredientLedger.count(stock, ingredient.id) else 0,
		})
	end
	return {
		ready = stock ~= nil,
		capacity = CAPACITY,
		ingredients = view,
		gatheredToday = if economy then economy.gathered else 0,
		gatherPerDay = Config.Gathering.MaxPerDay,
	}
end

-- Coalesce several changes in one frame into one message.
local function changed(player: Player)
	for _, listener in changedListeners do
		task.spawn(listener, player)
	end
	if pendingPush[player] then
		return
	end
	pendingPush[player] = true
	task.defer(function()
		pendingPush[player] = nil
		if player.Parent == Players then
			stateRemote:FireClient(player, "stock", snapshot(player))
		end
	end)
end

function InventoryService.name(id: string): string
	local ingredient = Ingredients.byId[id]
	return if ingredient then ingredient.name else id
end

function InventoryService.capacity(): number
	return CAPACITY
end

function InventoryService.isLoaded(player: Player): boolean
	return stockOf(player) ~= nil
end

function InventoryService.count(player: Player, id: string): number
	local stock = stockOf(player)
	return if stock then IngredientLedger.count(stock, id) else 0
end

function InventoryService.has(player: Player, id: string, amount: number): boolean
	return InventoryService.count(player, id) >= amount
end

-- Atomically take one ingredient. Returns false if none are left.
function InventoryService.take(player: Player, id: string): boolean
	local stock = stockOf(player)
	if not stock or not IngredientLedger.take(stock, id) then
		return false
	end
	changed(player)
	return true
end

-- Return one ingredient that was taken out (dropped from the hand). Ignores
-- the cupboard cap, since it was already counted when it was taken.
function InventoryService.refund(player: Player, id: string)
	local stock = stockOf(player)
	if stock and Ingredients.byId[id] then
		IngredientLedger.refund(stock, id)
		changed(player)
	end
end

-- Add up to `amount` (whole, positive) of a known ingredient. Returns how
-- many fitted under the cupboard cap.
function InventoryService.add(player: Player, id: string, amount: number): number
	local stock = stockOf(player)
	if
		not stock
		or not Ingredients.byId[id]
		or typeof(amount) ~= "number"
		or amount ~= math.floor(amount)
		or amount <= 0
	then
		return 0
	end
	local added = IngredientLedger.add(stock, id, amount, CAPACITY)
	if added > 0 then
		changed(player)
	end
	return added
end

-- Spend several ingredients at once, or nothing if any is short.
function InventoryService.spend(player: Player, cost: { [string]: number }): boolean
	local stock = stockOf(player)
	if not stock then
		return false
	end
	for id, n in cost do
		if typeof(n) ~= "number" or n < 0 or IngredientLedger.count(stock, id) < n then
			return false
		end
	end
	for id, n in cost do
		stock[id] = IngredientLedger.count(stock, id) - n
	end
	changed(player)
	return true
end

function InventoryService.missingFor(player: Player, recipe: Types.Recipe): { string }
	local stock = stockOf(player)
	if not stock then
		local all: { string } = {}
		for id in IngredientLedger.needs(recipe) do
			table.insert(all, id)
		end
		return all
	end
	return IngredientLedger.missing(stock, recipe)
end

-- Today's counters (rolled over to the current economy day), or nil before load.
function InventoryService.economyDay(player: Player): Types.EconomyDay?
	local profile = DataService.get(player)
	if not profile then
		return nil
	end
	return IngredientLedger.rollDay(profile.economy, currentDay())
end

-- A customer's ingredient reward: respects the daily reward cap and the
-- cupboard cap. Only counts against the daily cap when it was actually given.
function InventoryService.grantReward(player: Player, id: string): GrantResult
	if not Ingredients.byId[id] then
		return "unknown"
	end
	local economy = InventoryService.economyDay(player)
	if not economy then
		return "notLoaded"
	end
	if economy.rewards >= Config.Selling.MaxIngredientRewardsPerDay then
		return "dailyCap"
	end
	if InventoryService.add(player, id, 1) < 1 then
		return "full"
	end
	economy.rewards += 1
	return "ok"
end

-- Cheapest price on the wholesaler's list (math.huge if it sells nothing).
local function cheapestPrice(): number
	local cheapest = math.huge
	for _, item in Config.Wholesaler.Items do
		cheapest = math.min(cheapest, item.price)
	end
	return cheapest
end

-- Safety net: if the player cannot brew any recipe and cannot afford even the
-- cheapest wholesaler ingredient, hand over Config.Inventory.Rescue.Grant (a
-- few times per day). Returns true when something was given.
function InventoryService.tryRescue(player: Player): boolean
	local rescue = INV.Rescue
	local stock = stockOf(player)
	local economy = InventoryService.economyDay(player)
	if not rescue.Enabled or not stock or not economy then
		return false
	end
	if economy.rescues >= rescue.MaxPerDay then
		return false
	end
	local profile = DataService.get(player)
	if not profile then
		return false
	end
	local owned = Recipes.ownership(profile.learnedRecipes)
	local usable = {}
	for _, r in Recipes.list do
		if owned[r.id] then
			table.insert(usable, r)
		end
	end
	if IngredientLedger.canBrewAny(stock, usable) then
		return false
	end
	if DataService.getCoins(player) >= cheapestPrice() then
		return false
	end
	local given = 0
	for id, n in rescue.Grant do
		given += IngredientLedger.add(stock, id, n, CAPACITY)
	end
	if given == 0 then
		return false
	end
	economy.rescues += 1
	changed(player)
	return true
end

-- Short message for the owning client (gathering, shop, rewards).
function InventoryService.toast(player: Player, text: string, tone: Types.EconomyTone)
	stateRemote:FireClient(player, "toast", text, tone)
end

function InventoryService.onChanged(listener: (Player) -> ())
	table.insert(changedListeners, listener)
end

-- Legacy view for the brewing HUD's cupboard tiles.
function InventoryService.stockView(player: Player): { Types.StockView }
	local stock = stockOf(player)
	local view: { Types.StockView } = {}
	for _, ingredient in Ingredients.list do
		table.insert(view, {
			id = ingredient.id,
			name = ingredient.name,
			category = ingredient.category,
			color = ingredient.color,
			count = if stock then IngredientLedger.count(stock, ingredient.id) else 0,
		})
	end
	return view
end

function InventoryService.init()
	stateRemote = Network.get("EconomyState")
	Players.PlayerRemoving:Connect(function(player: Player)
		pendingPush[player] = nil
	end)
end

function InventoryService.start()
	DataService.onLoaded(function(player: Player, profile: Types.PlayerProfile)
		local free = Config.Testing.FreeIngredients
		if free.Enabled then
			for _, ingredient in Ingredients.list do
				local have = profile.ingredients[ingredient.id] or 0
				local target = math.min(free.TopUpTo, CAPACITY)
				if have < target then
					profile.ingredients[ingredient.id] = target
				end
			end
		end
		changed(player)
	end)
end

return InventoryService
