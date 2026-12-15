--!strict
-- Testing reset button (Config.Testing.ResetButton). The client asks, the server
-- wipes that player's saved profile and sends them to the menu; rejoining
-- starts a fresh game (tour included).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local ResetService = {}

function ResetService.init()
	Network.get("ResetProfile").OnServerEvent:Connect(function(player: Player)
		if not Config.Testing.ResetButton.Enabled then
			return
		end
		if not RateLimiter.allow(player, "reset", 0.1, 1) then
			return
		end
		if DataService.reset(player) then
			player:Kick("Progress reset. Rejoin to start fresh.")
		end
	end)
end

return ResetService
