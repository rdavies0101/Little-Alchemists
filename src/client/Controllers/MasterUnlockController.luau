--!strict
-- Testing master unlock button (Config.Testing.MasterUnlock). The server tells
-- this client to show it (Studio, place owner or allow-listed), and does the work.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local MasterUnlockController = {}

function MasterUnlockController.start()
	if not Config.Testing.MasterUnlock.Enabled then
		return
	end
	local remote = Net.waitFor("MasterUnlock")

	local gui = Instance.new("ScreenGui")
	gui.Name = "MasterUnlockButton"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Under the Reset button; 44 studs-high touch target for phones.
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = Color3.fromRGB(120, 136, 93)
	button.Position = UDim2.fromOffset(12, 130)
	button.Size = UDim2.fromOffset(110, 44)
	button.Font = Enum.Font.FredokaOne
	button.Text = "Unlock all"
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 18
	button.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button

	button.Activated:Connect(function()
		remote:FireServer("unlock")
	end)
	remote.OnClientEvent:Connect(function(message: unknown)
		if message == "show" then
			gui.Enabled = true
		elseif message == true then
			button.Text = "Unlocked!"
			task.delay(1.5, function()
				button.Text = "Unlock all"
			end)
		end
	end)
	remote:FireServer("hello")
end

return MasterUnlockController
