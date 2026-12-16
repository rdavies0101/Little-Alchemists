--!strict
-- Minigame test menu (Config.Testing.MinigameTest): a "Minigames" button that
-- opens a scrollable list (sized as a fraction of the screen, so it never runs
-- off a phone). Tap one to launch it straight away. The server decides
-- (Studio, place owner or allow-listed only) and shows this on request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Net = require(ReplicatedStorage.Shared.Net)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)

local player = Players.LocalPlayer

local MinigameTestController = {}

local CHOICES: { { id: string, label: string } } = {
	{ id = "chop", label = "Chop" },
	{ id = "grind", label = "Crush" },
	{ id = "pluck", label = "Pluck" },
	{ id = "infuse", label = "Steep" },
	{ id = "stir", label = "Stir" },
}

local PREP_LABEL: { [string]: string } = {
	chop = "Chop",
	grind = "Crush",
	pluck = "Pluck",
	infuse = "Steep",
}
local PREP_ORDER = { "chop", "grind", "pluck", "infuse" }

-- Every (ingredient, prep) pair that some recipe uses, so each ingredient's own
-- prep minigame can be tested. Ordered by ingredient catalogue, then prep.
local function ingredientChoices(): { { kind: string, ingredient: string, label: string } }
	local used: { [string]: { [string]: boolean } } = {}
	for _, recipe in Recipes.list do
		for _, step in recipe.steps do
			if step.prep then
				used[step.ingredientId] = used[step.ingredientId] or {}
				used[step.ingredientId][step.prep] = true
			end
		end
	end
	local out = {}
	for _, ingredient in Ingredients.list do
		local preps = used[ingredient.id]
		if preps then
			for _, prep in PREP_ORDER do
				if preps[prep] then
					table.insert(out, {
						kind = prep,
						ingredient = ingredient.id,
						label = `{ingredient.name}: {PREP_LABEL[prep]}`,
					})
				end
			end
		end
	end
	return out
end

local ROW = math.floor(44 * ScreenScale.value()) -- 44 on a phone, bigger on large screens
local GAP = 6

local function corner(parent: GuiObject)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = parent
end

local function makeButton(parent: Instance, text: string, color: Color3, order: number): TextButton
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = color
	button.Size = UDim2.new(1, 0, 0, ROW) -- 44 high: a phone-sized touch target
	button.LayoutOrder = order
	button.Font = Enum.Font.FredokaOne
	button.Text = text
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 18
	button.TextScaled = false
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
	-- Stay inside the notch / home bar / Roblox top bar.
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Under the Unlock all button.
	local open = Instance.new("TextButton")
	open.BackgroundColor3 = Color3.fromRGB(110, 96, 150)
	open.Position = UDim2.fromOffset(12, 176)
	open.Size = UDim2.fromOffset(110, 44)
	open.Font = Enum.Font.FredokaOne
	open.Text = "Minigames"
	open.TextColor3 = Color3.new(1, 1, 1)
	open.TextSize = 18
	open.Parent = gui
	corner(open)

	-- The panel is a fraction of the screen (never taller than it), centred, with
	-- a scrolling list inside; row height uses the shared HUD scale (ScreenScale).
	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = Color3.fromRGB(37, 29, 36)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.5, 0.86)
	panel.Visible = false
	panel.Parent = gui
	corner(panel)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(460, math.huge)
	limit.Parent = panel

	local status = Instance.new("TextLabel")
	status.BackgroundTransparency = 1
	status.Position = UDim2.fromOffset(8, 4)
	status.Size = UDim2.new(1, -16, 0, 36)
	status.Font = Enum.Font.FredokaOne
	status.Text = "Stand in your camp"
	status.TextColor3 = Color3.fromRGB(251, 231, 192)
	status.TextSize = 14
	status.TextWrapped = true
	status.Parent = panel

	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromOffset(8, 44)
	list.Size = UDim2.new(1, -16, 1, -52)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.ScrollBarThickness = 6
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, GAP)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local green = Color3.fromRGB(120, 136, 93)
	local function section(text: string)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, 0, 0, 24)
		label.LayoutOrder = nextOrder()
		label.Font = Enum.Font.FredokaOne
		label.Text = text
		label.TextColor3 = Color3.fromRGB(200, 155, 83)
		label.TextSize = 15
		label.Parent = list
	end

	local pull = makeButton(list, "Pull jar", Color3.fromRGB(200, 155, 83), nextOrder())
	pull.Activated:Connect(function()
		remote:FireServer("pull")
	end)
	local stop = makeButton(list, "Stop test", Color3.fromRGB(170, 80, 70), nextOrder())
	stop.Activated:Connect(function()
		remote:FireServer("stop")
	end)

	section("By minigame")
	for _, choice in CHOICES do
		local button = makeButton(list, choice.label, green, nextOrder())
		button.Activated:Connect(function()
			remote:FireServer("start", choice.id)
		end)
	end

	section("By ingredient")
	for _, choice in ingredientChoices() do
		local button = makeButton(list, choice.label, green, nextOrder())
		button.TextSize = 16
		button.Activated:Connect(function()
			remote:FireServer("start", choice.kind, choice.ingredient)
		end)
	end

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
