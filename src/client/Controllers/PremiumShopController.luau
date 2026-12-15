--!strict
-- Premium cosmetics shop panel (Config.PremiumShop). Renders what the server
-- sends and asks to buy / wear; the server decides everything. Phone friendly:
-- big tap targets, scrolling list, scaled from the screen's short side.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)

local player = Players.LocalPlayer

local PremiumShopController = {}

local COLORS = {
	plum = Color3.fromRGB(60, 43, 58),
	plumDark = Color3.fromRGB(37, 29, 36),
	gold = Color3.fromRGB(200, 155, 83),
	cream = Color3.fromRGB(251, 231, 192),
	good = Color3.fromRGB(143, 196, 94),
	violet = Color3.fromRGB(134, 82, 203),
}
local CLOSE_DISTANCE = Config.PremiumShop.InteractRange + 8

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Parent = parent
	return l
end

function PremiumShopController.start()
	local remote = Net.waitFor("PremiumShop")

	local gui = Instance.new("ScreenGui")
	gui.Name = "PremiumShop"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 26
	gui.Enabled = false

	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(380, 330)
	panel.BackgroundColor3 = COLORS.plum
	panel.BorderSizePixel = 0
	panel.Parent = gui
	corner(panel, 16)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.gold
	stroke.Thickness = 2
	stroke.Parent = panel
	local scale = Instance.new("UIScale")
	scale.Parent = panel

	local title = label(panel, "Premium Shop", 22, COLORS.cream)
	title.Position = UDim2.fromOffset(16, 6)
	title.Size = UDim2.new(1, -80, 0, 34)
	local note = label(panel, "", 13, COLORS.gold)
	note.Position = UDim2.fromOffset(16, 38)
	note.Size = UDim2.new(1, -32, 0, 18)

	local close = Instance.new("TextButton")
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 4)
	close.Size = UDim2.fromOffset(46, 44)
	close.BackgroundColor3 = COLORS.plumDark
	close.Font = Enum.Font.FredokaOne
	close.TextSize = 20
	close.TextColor3 = COLORS.cream
	close.Text = "✕"
	close.Parent = panel
	corner(close, 10)

	local list = Instance.new("ScrollingFrame")
	list.Active = true
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.ScrollBarThickness = 5
	list.ScrollBarImageColor3 = COLORS.gold
	list.BorderSizePixel = 0
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(10, 62)
	list.Size = UDim2.new(1, -20, 1, -70)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	gui.Parent = player:WaitForChild("PlayerGui")

	local function fit()
		local w, h = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
		if w < 50 or h < 50 then
			return
		end
		local unit = math.min(ScreenScale.value(), (w - 16) / 380, (h - 12) / 330)
		scale.Scale = unit
		panel.Size =
			UDim2.fromOffset(math.min(460, (w - 16) / unit), math.min(420, (h - 12) / unit))
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()

	local function hide()
		gui.Enabled = false
	end
	close.Activated:Connect(hide)

	local function render(view: any)
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local text = if view.testMode then "TEST MODE: no Robux charged. " else ""
		note.Text = text
			.. (if typeof(view.message) == "string" then view.message else "Cosmetics only.")
		for order, item in view.items do
			local row = Instance.new("Frame")
			row.LayoutOrder = order
			row.Size = UDim2.new(1, -8, 0, 64)
			row.BackgroundColor3 = COLORS.plumDark
			row.BorderSizePixel = 0
			row.Parent = list
			corner(row, 12)

			local swatch = Instance.new("Frame")
			swatch.Position = UDim2.fromOffset(8, 12)
			swatch.Size = UDim2.fromOffset(40, 40)
			swatch.BackgroundColor3 = Color3.fromHex(item.hex)
			swatch.BorderSizePixel = 0
			swatch.Parent = row
			corner(swatch, if item.kind == "robe" then 20 else 6)

			local name = label(row, item.name, 15, COLORS.cream)
			name.Position = UDim2.fromOffset(56, 6)
			name.Size = UDim2.new(1, -170, 0, 28)
			name.TextTruncate = Enum.TextTruncate.AtEnd
			local price = label(row, `R$ {item.robux}`, 13, COLORS.gold)
			price.Position = UDim2.fromOffset(56, 34)
			price.Size = UDim2.new(1, -170, 0, 22)

			local button = Instance.new("TextButton")
			button.AnchorPoint = Vector2.new(1, 0.5)
			button.Position = UDim2.new(1, -8, 0.5, 0)
			button.Size = UDim2.fromOffset(100, 46)
			button.Font = Enum.Font.FredokaOne
			button.TextSize = 16
			button.TextColor3 = Color3.new(1, 1, 1)
			button.BorderSizePixel = 0
			button.Parent = row
			corner(button, 10)
			local verb: string? = nil
			if item.equipped then
				button.Text = "Worn"
				button.BackgroundColor3 = COLORS.plum
				button.Active = false
			elseif item.owned then
				button.Text = if item.placeholder then "Owned" else "Wear"
				button.BackgroundColor3 = COLORS.good
				verb = if item.placeholder then nil else "equip"
			else
				button.Text = if view.testMode then "Test buy" else "Buy"
				button.BackgroundColor3 = COLORS.violet
				verb = "buy"
			end
			if verb then
				local id = item.id
				button.Activated:Connect(function()
					remote:FireServer(verb, id)
				end)
			end
		end
	end

	remote.OnClientEvent:Connect(function(kind: unknown, payload: unknown)
		if kind == "view" and typeof(payload) == "table" then
			render(payload)
			gui.Enabled = true
		elseif kind == "closed" then
			hide()
		end
	end)

	-- Walk away and it closes.
	task.spawn(function()
		while true do
			task.wait(0.5)
			if gui.Enabled then
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local stall = Workspace:FindFirstChild("PremiumShop")
				if root and root:IsA("BasePart") and stall and stall:IsA("Model") then
					local offset = root.Position - stall:GetPivot().Position
					if Vector3.new(offset.X, 0, offset.Z).Magnitude > CLOSE_DISTANCE then
						hide()
					end
				end
			end
		end
	end)
end

return PremiumShopController
