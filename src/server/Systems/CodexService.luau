--!strict
-- Server-owned recipe purchases use the existing private Codex channel.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local CodexPages = require(ReplicatedStorage.Shared.Codex.CodexPages)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RequestService = require(script.Parent.RequestService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local CodexService = {}

local RATE_PER_SECOND = 1
local BURST = 3

local function snapshot(player: Player): CodexPages.Snapshot
	local snap = CodexPages.emptySnapshot()
	local profile = DataService.get(player)
	if not profile then
		return snap
	end
	snap.ready = true
	snap.learned = Recipes.ownership(profile.learnedRecipes)
	snap.capacity = PotionService.capacity(player)
	snap.coins = profile.coins
	snap.brewed = profile.stats.brewed
	snap.satchel = #profile.potions.satchel
	for recipeId, qualities in profile.potions.stock do
		snap.stock[recipeId] = #qualities
	end
	for recipeId, quality in profile.stats.bestQuality do
		snap.best[recipeId] = QualityStars.count(quality)
	end
	snap.requests = RequestService.listFor(player)
	return snap
end

function CodexService.init()
	local remote = Network.get("CodexState")
	remote.OnServerEvent:Connect(
		function(player: Player, action: unknown, id: unknown, shown: unknown)
			if action == "buyRecipe" then
				if not RateLimiter.allow(player, "buyRecipe", 2, 3) then
					return
				end
				if
					typeof(id) ~= "string"
					or #id > 64
					or not Recipes.byId[id]
					or typeof(shown) ~= "number"
				then
					return
				end
				local profile = DataService.get(player)
				if not profile then
					remote:FireClient(player, snapshot(player))
					return
				end
				local status, cost = Recipes.quote(profile.learnedRecipes, id, profile.coins)
				local message = "Check the current price."
				if status == "owned" then
					message = "Already learned"
				elseif status == "locked" then
					message = "Learn the previous tier first."
				elseif status == "poor" then
					message = "Not enough gold."
				elseif status == "available" and shown == cost then
					-- No yielding between validation, ownership and spend. Reject duplicate requests.
					profile.learnedRecipes[id] = true
					if DataService.addCoins(player, -cost) then
						message = "Recipe learned!"
					else
						profile.learnedRecipes[id] = nil
						message = "Not enough gold."
					end
				end
				local result = snapshot(player)
				result.receiptId = id
				result.receipt = message
				remote:FireClient(player, result)
				return
			end
			if action ~= "open" then
				return
			end
			if not RateLimiter.allow(player, "CodexState", RATE_PER_SECOND, BURST) then
				return
			end
			remote:FireClient(player, snapshot(player))
		end
	)
end

return CodexService
