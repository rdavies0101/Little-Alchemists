--!strict
-- Testing master unlock (Config.Testing.MasterUnlock): learns every recipe and
-- tops up Gold so each tier can be tested. Server-validated: only Studio, the
-- place owner or Config.Debug.AllowedUserIds may use it; others are ignored.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Config = require(ReplicatedStorage.Shared.Config)
local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local DebugAccess = require(script.Parent.Parent.Lib.DebugAccess)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local MasterUnlockService = {}

local allowed = DebugAccess.allowed

function MasterUnlockService.init()
	local remote = Network.get("MasterUnlock")
	remote.OnServerEvent:Connect(function(player: Player, verb: unknown)
		local cfg = Config.Testing.MasterUnlock
		if not cfg.Enabled or not allowed(player) then
			return
		end
		if not RateLimiter.allow(player, "masterUnlock", 0.5, 2) then
			return
		end
		if verb == "hello" then
			remote:FireClient(player, "show")
			return
		end
		if verb ~= "unlock" then
			return
		end
		local profile = DataService.get(player)
		if not profile then
			return
		end
		for _, recipe in Recipes.list do
			profile.learnedRecipes[recipe.id] = true
		end
		DataService.addCoins(player, cfg.Gold)
		remote:FireClient(player, true)
	end)
end

return MasterUnlockService
