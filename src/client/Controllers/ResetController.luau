--!strict
-- Testing reset button (Config.Testing.ResetButton): a small button with a
-- confirm step. The server does the wipe and sends you to the menu.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local ResetController = {}

local COLORS = {
	paper = Color3.fromRGB(242, 223, 194),
	ink = Color3.fromRGB(83, 57, 47),
	plum = Color3.fromRGB(60, 43, 58),
	danger = Color3.fromRGB(170, 70, 62),
	sage = Color3.fromRGB(120, 136, 93),
}

local function makeButton(parent: Instance, text: string, color: Color3, size: UDim2): TextButton
	local button = Instance.new("TextButton")
	button.AutoButtonColor = true
	button.BackgroundColor3 = color
	button.Size = size
	button.Font = Enum.Font.FredokaOne
	button.Text = text
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 18
	button.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button
	return button
end

function ResetController.start()
	if not Config.Testing.ResetButton.Enabled then
		return
	end
	local remote = Net.waitFor("ResetProfile")

	local gui = Instance.new("ScreenGui")
	gui.Name = "ResetButton"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")

	local open = makeButton(gui, "Reset", COLORS.plum, UDim2.fromOffset(76, 36))
	open.Position = UDim2.fromOffset(12, 150)

	local panel = Instance.new("Frame")
	panel.Visible = false
	panel.BackgroundColor3 = COLORS.paper
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(300, 170)
	panel.Parent = gui
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 12)
	panelCorner.Parent = panel

	local message = Instance.new("TextLabel")
	message.BackgroundTransparency = 1
	message.Position = UDim2.fromOffset(14, 12)
	message.Size = UDim2.new(1, -28, 0, 90)
	message.Font = Enum.Font.GothamMedium
	message.TextWrapped = true
	message.TextSize = 16
	message.TextColor3 = COLORS.ink
	message.Text =
		"Reset all progress?\nPotions, ingredients, upgrades and XP are wiped, the tour restarts, and you go back to the menu. Rejoin to start fresh."
	message.Parent = panel

	local confirm = makeButton(panel, "Reset", COLORS.danger, UDim2.fromOffset(128, 40))
	confirm.Position = UDim2.new(0, 14, 1, -54)
	local cancel = makeButton(panel, "Cancel", COLORS.sage, UDim2.fromOffset(128, 40))
	cancel.Position = UDim2.new(1, -142, 1, -54)

	open.Activated:Connect(function()
		panel.Visible = true
	end)
	cancel.Activated:Connect(function()
		panel.Visible = false
	end)
	confirm.Activated:Connect(function()
		confirm.Active = false
		confirm.Text = "..."
		remote:FireServer()
	end)
end

return ResetController
