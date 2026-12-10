--!strict
-- Read-only codex data. When a player opens the codex the client asks for a
-- snapshot; this answers with their own coins, potion counts and best stars.
-- Nothing here writes to the profile, and nothing the client sends is used
-- except the one "open" word.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CodexPages = require(ReplicatedStorage.Shared.Codex.CodexPages)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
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
	return snap
end

function CodexService.init()
	local remote = Network.get("CodexState")
	remote.OnServerEvent:Connect(function(player: Player, action: unknown)
		if action ~= "open" then
			return
		end
		if not RateLimiter.allow(player, "CodexState", RATE_PER_SECOND, BURST) then
			return
		end
		remote:FireClient(player, snapshot(player))
	end)
end

return CodexService
