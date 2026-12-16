--!strict
-- Granny's delivery: the second half of the guided first order. Once a new
-- player has collected their first potion, Granny's request is put on the
-- board in the district nearest their camp. The player is guided to the notice
-- board, accepts it (a light trail leads to her), and hands the potion in
-- through the ordinary district delivery prompt. Rewards and the hand-in are
-- RequestService's job; this module only tracks which step the player is on
-- and tells their client. Steps are not saved: a player who leaves mid-way
-- simply finds Granny's request still on the board.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)

local DataService = require(script.Parent.DataService)
local DeliveryService = require(script.Parent.DeliveryService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local RequestService = require(script.Parent.RequestService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local GRANNY = Config.FirstOrder

type Run = {
	districtId: string,
	districtName: string,
	spot: Vector3,
	stage: string, -- "board" (go and take her order) | "deliver" (take it to her)
}

local GrannyService = {}

local runs: { [Player]: Run } = {}
local remote: RemoteEvent

local function send(player: Player, run: Run?, stage: string?)
	remote:FireClient(player, {
		stage = stage or (if run then run.stage else "none"),
		board = DeliveryService.boardPosition(),
		districtId = if run then run.districtId else nil,
		districtName = if run then run.districtName else nil,
		spot = if run then run.spot else nil,
		ingredient = Ingredients.byId[GRANNY.Ingredient].name,
		ingredientCount = GRANNY.IngredientCount,
	})
end

-- Start Granny's delivery for this player: `from` is where their camp is.
function GrannyService.begin(player: Player, from: Vector3)
	if runs[player] then
		return
	end
	RequestService.ensureGrannyPortrait(player)
	local order = RequestService.giveGranny(player, from)
	if not order then
		-- No delivery spots in this place: do not strand the player, just pay out.
		DataService.addCoins(player, GRANNY.Gold)
		InventoryService.add(player, GRANNY.Ingredient, GRANNY.IngredientCount)
		InventoryService.toast(player, `Granny thanks you!  +{GRANNY.Gold} gold`, "good")
		return
	end
	local run: Run = {
		districtId = order.districtId,
		districtName = order.districtName,
		spot = order.spot,
		stage = "board",
	}
	runs[player] = run
	send(player, run)
end

function GrannyService.init()
	remote = Network.get("GrannyState")
	Players.PlayerRemoving:Connect(function(player: Player)
		runs[player] = nil
	end)
	RequestService.onTracked(function(player: Player, districtId: string)
		local run = runs[player]
		if run and run.districtId == districtId and run.stage == "board" then
			run.stage = "deliver"
			send(player, run)
		end
	end)
	RequestService.onDelivered(function(player: Player, districtId: string)
		local run = runs[player]
		if run and run.districtId == districtId then
			runs[player] = nil
			RequestService.ensureGrannyPortrait(player)
			send(player, nil, "done")
		end
	end)
	-- A client that (re)starts its guide asks where it stands.
	remote.OnServerEvent:Connect(function(player: Player)
		if not RateLimiter.allow(player, "GrannyState", 1, 2) then
			return
		end
		local run = runs[player]
		if run and DataService.get(player) then
			send(player, run)
		end
	end)
end

return GrannyService
