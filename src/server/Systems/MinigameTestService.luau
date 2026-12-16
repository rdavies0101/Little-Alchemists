--!strict
-- Minigame test menu (Config.Testing.MinigameTest): launches one minigame
-- directly with a test ingredient, without a full brew. Server-validated: only
-- Studio, the place owner or Config.Debug.AllowedUserIds may use it; others are
-- ignored. The work itself lives in BrewingService (it owns the brew session).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BrewingService = require(script.Parent.BrewingService)
local Network = require(script.Parent.Network)
local DebugAccess = require(script.Parent.Parent.Lib.DebugAccess)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local MinigameTestService = {}

function MinigameTestService.init()
	local remote = Network.get("MinigameTest")
	remote.OnServerEvent:Connect(
		function(player: Player, verb: unknown, arg: unknown, extra: unknown)
			if not Config.Testing.MinigameTest.Enabled or not DebugAccess.allowed(player) then
				return
			end
			if not RateLimiter.allow(player, "minigameTest", 2, 4) then
				return
			end
			if verb == "hello" then
				remote:FireClient(player, "show")
			elseif verb == "start" then
				local ok, message = BrewingService.startTest(player, arg, extra)
				remote:FireClient(player, "result", ok, message)
			elseif verb == "pull" then
				local ok, message = BrewingService.pullTest(player)
				remote:FireClient(player, "result", ok, message)
			elseif verb == "stop" then
				BrewingService.stopTest(player)
				remote:FireClient(player, "result", true, "Test stopped")
			end
		end
	)
end

return MinigameTestService
