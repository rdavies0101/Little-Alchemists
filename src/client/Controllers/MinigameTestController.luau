--!strict
-- Minigame test menu (Config.Testing.MinigameTest): a "Minigames" button that
-- opens a small list. Tap one to launch it straight away. The server decides
-- (Studio, place owner or allow-listed only) and shows this on request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local MinigameTestController = {}

local CHOICES: { { id: string, label: string } } = {
	{ id = "chop", label = "Chop" },
	{ id = "grind", label = "Crush" },
	{ id = "pluck", label = "Pluck" },
	{ id = "infuse", label = "Steep" },
	{ id = "stir", label = "Stir" },
}

local function corner(parent: GuiObject)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = parent
end

local function makeButton(parent: Instance, text: string, y: number, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = color
	button.Position = UDim2.fromOffset(8, y)
	button.Size = UDim2.new(1, -16, 0, 44) -- 44 high: a phone-sized touch target
	button.Font = Enum.Font.FredokaOne
	button.Text = text
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 18
	button.Parent = parent
	corner(button)
	return button
end

function MinigameTestController.start()
	if not Config.Testing.MinigameTest.Enabled then
		return
	end
	local remote = Net.waitFor("MinigameTest")

	local gui = Instance.new("ScreenGui")
	gui.Name = "MinigameTestMenu"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Under the Unlock all button.
	local open = Instance.new("TextButton")
	open.BackgroundColor3 = Color3.fromRGB(110, 96, 150)
	open.Position = UDim2.fromOffset(12, 244)
	open.Size = UDim2.fromOffset(110, 44)
	open.Font = Enum.Font.FredokaOne
	open.Text = "Minigames"
	open.TextColor3 = Color3.new(1, 1, 1)
	open.TextSize = 18
	open.Parent = gui
	corner(open)

	local rows = #CHOICES + 3 -- choices, Pull, Stop, status line
	local panel = Instance.new("Frame")
	panel.BackgroundColor3 = Color3.fromRGB(37, 29, 36)
	panel.Position = UDim2.fromOffset(130, 244)
	panel.Size = UDim2.fromOffset(150, 8 + rows * 50)
	panel.Visible = false
	panel.Parent = gui
	corner(panel)

	local status = Instance.new("TextLabel")
	status.BackgroundTransparency = 1
	status.Position = UDim2.fromOffset(8, 8 + (rows - 1) * 50)
	status.Size = UDim2.new(1, -16, 0, 44)
	status.Font = Enum.Font.FredokaOne
	status.Text = "Stand in your camp"
	status.TextColor3 = Color3.fromRGB(251, 231, 192)
	status.TextSize = 14
	status.TextWrapped = true
	status.Parent = panel

	for i, choice in CHOICES do
		local button =
			makeButton(panel, choice.label, 8 + (i - 1) * 50, Color3.fromRGB(120, 136, 93))
		button.Activated:Connect(function()
			remote:FireServer("start", choice.id)
		end)
	end
	local pull = makeButton(panel, "Pull jar", 8 + #CHOICES * 50, Color3.fromRGB(200, 155, 83))
	pull.Activated:Connect(function()
		remote:FireServer("pull")
	end)
	local stop =
		makeButton(panel, "Stop test", 8 + (#CHOICES + 1) * 50, Color3.fromRGB(170, 80, 70))
	stop.Activated:Connect(function()
		remote:FireServer("stop")
	end)

	open.Activated:Connect(function()
		panel.Visible = not panel.Visible
	end)
	remote.OnClientEvent:Connect(function(kind: unknown, ok: unknown, message: unknown)
		if kind == "show" then
			gui.Enabled = true
		elseif kind == "result" and typeof(message) == "string" then
			status.Text = message
			status.TextColor3 = if ok == true
				then Color3.fromRGB(251, 231, 192)
				else Color3.fromRGB(235, 130, 110)
			if ok == true and message == "Test started" then
				panel.Visible = false -- get out of the way of the minigame
			end
		end
	end)
	remote:FireServer("hello")
end

return MinigameTestController
