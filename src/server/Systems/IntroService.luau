--!strict
-- Remembers whether a player has finished (or skipped) the intro tour, so it
-- only auto-shows once. The client asks nothing but "done"; the server flips a
-- single boolean on the profile and tells the client the saved state on load.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local RequestService = require(script.Parent.RequestService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local IntroService = {}

function IntroService.init()
	local remote = Network.get("IntroState")
	remote.OnServerEvent:Connect(function(player: Player, action: unknown)
		if action ~= "done" then
			return
		end
		if not RateLimiter.allow(player, "IntroState", 1, 3) then
			return
		end
		local profile = DataService.get(player)
		if profile then
			profile.introDone = true
		end
	end)
	DataService.onLoaded(function(player: Player, profile: Types.PlayerProfile)
		if not profile.introDone then
			-- Granny's face for the opening message.
			RequestService.ensureGrannyPortrait(player)
		end
		remote:FireClient(player, { done = profile.introDone })
	end)
end

return IntroService
