--!strict
-- Both the bench and HUD use the same Codex purchase surface.
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)
local Book = require(script.Parent.CodexController)
local Controller = {}
function Controller.start()
	Net.waitFor("UpgradeState").OnClientEvent:Connect(Book.updateSkills)
	Net.waitFor("UpgradeAction"):FireServer("hello")
end
return Controller
