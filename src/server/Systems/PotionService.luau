--!strict
-- Finished potions, server-owned and saved (DataService). Two places a dose
-- can be:
--   stock   - the player's own supply, shown at the communal dispensers
--   satchel - potions the player carries (Config.Satchel.Capacity plus the
--             Bigger Satchel upgrade, see capacity()), oldest
--             pickup first; selling takes from the front
-- Each dose carries its quality. Every change goes through this module, which
-- checks the profile is loaded; DispenserService checks proximity.
--
-- API for other systems (selling, etc.):
--   PotionService.isReady(player): boolean
--   PotionService.addToStock(player, recipeId, doses, quality): number (doses added)
--   PotionService.stockCount(player, recipeId): number
--   PotionService.satchel(player): { PotionItem } (copy, front = oldest)
--   PotionService.satchelCount(player): number
--   PotionService.popFront(player): PotionItem?
--   PotionService.takeFromSatchel(player, recipeId?): PotionItem?
--   PotionService.pickup(player, recipeId): (PotionItem?, string?)  -- stock -> satchel
--   PotionService.putBack(player, recipeId): (PotionItem?, string?) -- satchel -> stock
--   PotionService.capacity(player): number  -- satchel slots incl. upgrades
--   PotionService.refresh(player)           -- resend the owner's view
--   PotionService.onChanged(listener: (Player) -> ())

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Types = require(ReplicatedStorage.Shared.Types)
local UpgradeRules = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)

local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local PotionLedger = require(script.Parent.Parent.Lib.PotionLedger)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

type PotionItem = Types.PotionItem

local PotionService = {}

local changedListeners: { (Player) -> () } = {}
local stateRemote: RemoteEvent
local shuffledListeners: { (Player) -> () } = {}
local fumbleUntil: { [Player]: number } = {}
local messages: { [Player]: string } = {}
local pendingSend: { [Player]: boolean } = {}

local function potionsOf(player: Player)
	local profile = DataService.get(player)
	return if profile then profile.potions else nil
end

local function validRecipe(recipeId: unknown): boolean
	return typeof(recipeId) == "string" and Recipes.byId[recipeId] ~= nil
end

local function capacityOf(profile: Types.PlayerProfile?): number
	return UpgradeRules.satchelCapacity(if profile then profile.upgrades else nil)
end

local function snapshot(player: Player): Types.PotionSnapshot
	local profile = DataService.get(player)
	local stock: { Types.PotionStockView } = {}
	for _, recipe in Recipes.list do
		local list = profile and profile.potions.stock[recipe.id]
		table.insert(stock, {
			recipeId = recipe.id,
			name = recipe.name,
			color = BrewRules.finishedColor(recipe),
			count = if list then #list else 0,
			nextQuality = if list then list[1] else nil,
			bestQuality = profile and profile.stats.bestQuality[recipe.id],
		})
	end
	local satchel: { PotionItem } = {}
	if profile then
		for _, item in profile.potions.satchel do
			table.insert(satchel, { recipeId = item.recipeId, quality = item.quality })
		end
	end
	return {
		ready = profile ~= nil,
		saving = DataService.isPersistent(player),
		stock = stock,
		satchel = satchel,
		capacity = capacityOf(profile),
		brewed = if profile then profile.stats.brewed else 0,
		message = messages[player],
	}
end

-- Coalesce several changes in one frame into one message to the owner.
local function sendSoon(player: Player)
	if pendingSend[player] then
		return
	end
	pendingSend[player] = true
	task.defer(function()
		pendingSend[player] = nil
		if player.Parent == Players then
			stateRemote:FireClient(player, snapshot(player))
			messages[player] = nil
		end
	end)
end

local function changed(player: Player, message: string?)
	if message then
		messages[player] = message
	end
	sendSoon(player)
	for _, listener in changedListeners do
		task.spawn(listener, player)
	end
end

-- Feedback only (nothing changed): tell the owner without firing listeners.
local function notify(player: Player, message: string)
	messages[player] = message
	sendSoon(player)
end

-- Public API ------------------------------------------------------------------

function PotionService.isReady(player: Player): boolean
	return DataService.isLoaded(player)
end

-- Put freshly brewed doses into the player's stock. Returns the number added
-- (0 if data is not loaded or that potion's stock is full).
function PotionService.addToStock(
	player: Player,
	recipeId: string,
	doses: number,
	quality: number
): number
	local profile = DataService.get(player)
	if not profile or not validRecipe(recipeId) or doses < 1 then
		return 0
	end
	local q = math.clamp(math.floor(quality + 0.5), 0, 100)
	local added = PotionLedger.addToStock(
		profile.potions,
		recipeId,
		math.floor(doses),
		q,
		Config.Potions.MaxStockPerRecipe
	)
	if added > 0 then
		profile.stats.brewed += added
		local best = profile.stats.bestQuality[recipeId]
		if not best or q > best then
			profile.stats.bestQuality[recipeId] = q
		end
		changed(player)
	end
	return added
end

-- Room left in stock for a recipe (for refusing a collect before it happens).
function PotionService.stockRoom(player: Player, recipeId: string): number
	local potions = potionsOf(player)
	if not potions then
		return 0
	end
	return Config.Potions.MaxStockPerRecipe - PotionLedger.stockCount(potions, recipeId)
end

-- All-time doses brewed and collected.
function PotionService.brewedCount(player: Player): number
	local profile = DataService.get(player)
	return if profile then profile.stats.brewed else 0
end

function PotionService.stockCount(player: Player, recipeId: string): number
	local potions = potionsOf(player)
	return if potions then PotionLedger.stockCount(potions, recipeId) else 0
end

function PotionService.satchel(player: Player): { PotionItem }
	local copy: { PotionItem } = {}
	local potions = potionsOf(player)
	if potions then
		for _, item in potions.satchel do
			table.insert(copy, { recipeId = item.recipeId, quality = item.quality })
		end
	end
	return copy
end

function PotionService.satchelCount(player: Player): number
	local potions = potionsOf(player)
	return if potions then #potions.satchel else 0
end

-- Remove and return the oldest carried potion (selling).
function PotionService.popFront(player: Player): PotionItem?
	return PotionService.takeFromSatchel(player, nil)
end

-- Remove and return the oldest carried potion of a recipe (or any if nil).
function PotionService.takeFromSatchel(player: Player, recipeId: string?): PotionItem?
	local potions = potionsOf(player)
	if not potions then
		return nil
	end
	local item = PotionLedger.takeFromSatchel(potions, recipeId)
	if item then
		changed(player)
	end
	return item
end

-- Remove and return the carried potion at a satchel position (1 = front), as
-- listed by PotionService.satchel (deliveries pick the best dose for a VIP).
function PotionService.takeSatchelAt(player: Player, index: number): PotionItem?
	local potions = potionsOf(player)
	if not potions or index < 1 or index > #potions.satchel then
		return nil
	end
	local item = table.remove(potions.satchel, index)
	changed(player)
	return item
end

-- Stock -> satchel, one dose. Caller has checked the player is at the
-- dispenser. Returns the item, or nil and a reason for the player.
function PotionService.pickup(player: Player, recipeId: string): (PotionItem?, string?)
	local profile = DataService.get(player)
	if not profile then
		return nil, "Still loading your potions..."
	end
	local potions = profile.potions
	if not validRecipe(recipeId) then
		return nil, nil
	end
	local capacity = capacityOf(profile)
	if #potions.satchel >= capacity then
		notify(player, "Your satchel is full")
		return nil, "Your satchel is full"
	end
	local item = PotionLedger.pickup(potions, recipeId, capacity)
	if not item then
		local reason = `No {Recipes.byId[recipeId].name} in stock: brew some first`
		notify(player, reason)
		return nil, reason
	end
	changed(player, `Took a {Recipes.byId[recipeId].name}`)
	return item, nil
end

-- Satchel -> stock, the most recent dose of that recipe.
function PotionService.putBack(player: Player, recipeId: string): (PotionItem?, string?)
	local potions = potionsOf(player)
	if not potions or not validRecipe(recipeId) then
		return nil, nil
	end
	local item = PotionLedger.putBack(potions, recipeId, Config.Potions.MaxStockPerRecipe)
	if not item then
		return nil, nil
	end
	changed(player, `Put back a {Recipes.byId[recipeId].name}`)
	return item, nil
end

-- Is the player mid-shuffle (no selling until it ends)?
function PotionService.isFumbling(player: Player): boolean
	return os.clock() < (fumbleUntil[player] or 0)
end

-- Called after a player shuffles their satchel (selling resets its combo).
function PotionService.onShuffled(listener: (Player) -> ())
	table.insert(shuffledListeners, listener)
end

-- Move the front potion to the back of the satchel (a short fumble).
local function shuffle(player: Player)
	local potions = potionsOf(player)
	if not potions or PotionService.isFumbling(player) then
		return
	end
	if #potions.satchel < 2 then
		notify(player, "Nothing to shuffle")
		return
	end
	local front = table.remove(potions.satchel, 1)
	if front then
		table.insert(potions.satchel, front)
	end
	local profile = DataService.get(player)
	local cut = UpgradeRules.effect(if profile then profile.upgrades else nil, "shuffleCut")
	fumbleUntil[player] = os.clock() + Config.Selling.ShuffleSeconds * math.clamp(1 - cut, 0, 1)
	changed(player, "Shuffling...")
	for _, listener in shuffledListeners do
		task.spawn(listener, player)
	end
end

-- Satchel slots this player has (base plus upgrades).
function PotionService.capacity(player: Player): number
	return capacityOf(DataService.get(player))
end

-- Resend the owner's view (e.g. after an upgrade changed their capacity).
function PotionService.refresh(player: Player)
	sendSoon(player)
end

function PotionService.onChanged(listener: (Player) -> ())
	table.insert(changedListeners, listener)
end

-- Lifecycle -------------------------------------------------------------------

function PotionService.init()
	stateRemote = Network.get("PotionState")
	Network.get("PotionAction").OnServerEvent:Connect(function(player: Player, verb: unknown)
		if verb == "shuffle" then
			if RateLimiter.allow(player, "potionShuffle", 2, 2) then
				shuffle(player)
			end
			return
		end
		if verb ~= "hello" or not RateLimiter.allow(player, "potionHello", 1, 3) then
			return
		end
		sendSoon(player)
	end)
end

-- TEST SETTING (Config.Testing.FreeDispenserStock): top each potion's stock
-- up to one dose per listed quality, so dispensers can be tried without brewing.
-- Does not count as brewed (stats untouched).
local function grantFreeStock(player: Player)
	local free = Config.Testing.FreeDispenserStock
	local potions = potionsOf(player)
	if not free.Enabled or not potions then
		return
	end
	for _, recipe in Recipes.list do
		if recipe.effect ~= "stamina" then
			continue
		end
		local have = PotionLedger.stockCount(potions, recipe.id)
		for i = have + 1, #free.Qualities do
			local q = math.clamp(math.floor(free.Qualities[i]), 0, 100)
			PotionLedger.addToStock(potions, recipe.id, 1, q, Config.Potions.MaxStockPerRecipe)
		end
	end
end

function PotionService.start()
	DataService.onLoaded(function(player: Player)
		grantFreeStock(player)
		changed(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		messages[player] = nil
		pendingSend[player] = nil
		fumbleUntil[player] = nil
	end)
end

return PotionService
