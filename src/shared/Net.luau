--!strict
-- Remote names, in one place. The server creates them (server/Systems/Network);
-- the client only waits for them.

export type RemoteName =
	"BrewAction"
	| "BrewState"
	| "BrewCue"
	| "PotionState"
	| "PotionAction"
	| "SellState"
	| "MoveAction"
	| "CodexState"
	| "DeliveryState"
	| "DeliveryAction"
	| "EconomyState"
	| "EconomyAction"
	| "UpgradeAction"
	| "UpgradeState"
	| "IntroState"
	| "ResetProfile"
	| "RequestState"
	| "RequestAction"
	| "MasterUnlock"
	| "MinigameTest"
	| "PremiumShop"
	| "GrannyState"

local Net = {}

Net.FOLDER_NAME = "Remotes"
local names: { RemoteName } = {
	"BrewAction",
	"BrewState",
	"BrewCue",
	"PotionState",
	"PotionAction",
	"SellState",
	"MoveAction",
	"CodexState",
	"DeliveryState",
	"DeliveryAction",
	"EconomyState",
	"EconomyAction",
	"UpgradeAction",
	"UpgradeState",
	"IntroState",
	"ResetProfile",
	"RequestState",
	"RequestAction",
	"MasterUnlock",
	"MinigameTest",
	"PremiumShop",
	"GrannyState",
}
Net.NAMES = table.freeze(names)

-- Client helper: wait for a server-created RemoteEvent.
function Net.waitFor(name: RemoteName): RemoteEvent
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local folder = ReplicatedStorage:WaitForChild(Net.FOLDER_NAME)
	local remote = folder:WaitForChild(name)
	assert(remote:IsA("RemoteEvent"), `{name} must be a RemoteEvent`)
	return remote
end

return Net
