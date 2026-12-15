--!strict
-- Who may use test-only tools (master unlock, test premium purchases): Studio,
-- the place owner (Config.Debug.AllowPlaceOwner) or Config.Debug.AllowedUserIds.
-- Always checked on the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local DebugAccess = {}

function DebugAccess.allowed(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if table.find(Config.Debug.AllowedUserIds, player.UserId) then
		return true
	end
	return Config.Debug.AllowPlaceOwner
		and game.CreatorType == Enum.CreatorType.User
		and player.UserId == game.CreatorId
end

return DebugAccess
