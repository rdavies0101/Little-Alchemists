--!strict
-- Client side of the ingredient economy: gather messages, the wholesaler
-- panel, and regrowth indicators.
-- It only renders and asks; the server decides every gather and purchase.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

local player = Players.LocalPlayer

local EconomyController = {}

local COLORS = {
	plum = Color3.fromRGB(60, 43, 58),
	plumDark = Color3.fromRGB(37, 29, 36),
	gold = Color3.fromRGB(200, 155, 83),
	white = Color3.fromRGB(255, 248, 232),
	cream = Color3.fromRGB(251, 231, 192),
	good = Color3.fromRGB(143, 196, 94),
	bad = Color3.fromRGB(235, 96, 80),
}
local DESIGN_SHORT_SIDE = 400
local MIN_SCALE, MAX_SCALE = 0.85, 1.6
local TOAST_SECONDS = 2.6
local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- Close the shop when walking this far (studs) from the stall.
local SHOP_CLOSE_DISTANCE = Config.Wholesaler.InteractRange + 6

type ShopRow = { frame: Frame, info: TextLabel, buy: TextButton }

local actionRemote: RemoteEvent
local toastLabel: TextLabel
local toastToken = 0
local shopPanel: Frame
local shopRows: { [string]: ShopRow } = {}
local Art = require(game.ReplicatedStorage.Shared.Ui.UiArt)
local shopList: ScrollingFrame
local nodeReadyAt: { [string]: number } = {}
local stock: Types.EconomyStock? = nil

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function text(
	parent: Instance,
	name: string,
	value: string,
	size: number,
	color: Color3
): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextSize = size
	l.TextColor3 = color
	l.Text = value
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

local function showToast(message: string, tone: Types.EconomyTone)
	toastToken += 1
	local token = toastToken
	toastLabel.Text = message
	toastLabel.TextColor3 = if tone == "good"
		then COLORS.good
		elseif tone == "bad" then COLORS.bad
		else COLORS.cream
	TweenService:Create(toastLabel, FADE, { BackgroundTransparency = 0.15, TextTransparency = 0 })
		:Play()
	task.delay(TOAST_SECONDS, function()
		if token == toastToken then
			TweenService
				:Create(toastLabel, FADE, { BackgroundTransparency = 1, TextTransparency = 1 })
				:Play()
		end
	end)
end

-- Shop panel ------------------------------------------------------------------

local function closeShop()
	shopPanel.Visible = false
end

local function renderShop(view: Types.ShopView)
	local counts: { [string]: number } = {}
	local capacity = 0
	if stock then
		capacity = stock.capacity
		for _, ingredient in stock.ingredients do
			counts[ingredient.id] = ingredient.count
		end
	end
	for i, item in view.items do
		local row = shopRows[item.id]
		if not row then
			local frame = Instance.new("Frame")
			frame.Name = item.id
			frame.Size = UDim2.new(1, -9, 0, 66)
			frame.BackgroundColor3 = COLORS.plumDark
			frame.BackgroundTransparency = 0.2
			frame.LayoutOrder = i
			frame.Parent = shopList
			corner(frame, 12)
			local icon = Instance.new("ImageLabel")
			icon.Name = "Ingredient"
			icon.Size = UDim2.fromOffset(40, 40)
			icon.Position = UDim2.fromOffset(6, 13)
			icon.Image = Art.ingredient(item.id) or ""
			icon.BackgroundTransparency = 1
			icon.ScaleType = Enum.ScaleType.Fit
			icon.Parent = frame
			local name =
				text(frame, "Name", `{item.name}  ·  {item.price} coins`, 17, COLORS.white)
			name.Position = UDim2.fromOffset(50, 8)
			name.Size = UDim2.new(1, -147, 0, 24)
			local info = text(frame, "Info", "", 14, COLORS.cream)
			info.Position = UDim2.fromOffset(50, 34)
			info.Size = UDim2.new(1, -147, 0, 20)
			for _, l in { name, info } do
				l.TextScaled = true
				local cap = Instance.new("UITextSizeConstraint")
				cap.MaxTextSize = l.TextSize
				cap.MinTextSize = 8
				cap.Parent = l
			end
			local buy = Instance.new("TextButton")
			buy.Name = "Buy"
			buy.AnchorPoint = Vector2.new(1, 0.5)
			buy.Position = UDim2.new(1, -10, 0.5, 0)
			buy.Size = UDim2.fromOffset(80, 46)
			buy.BackgroundColor3 = COLORS.gold
			buy.Font = Enum.Font.FredokaOne
			buy.TextSize = 18
			buy.TextColor3 = COLORS.plumDark
			buy.Text = "Buy 1"
			buy.Parent = frame
			corner(buy, 12)
			local id = item.id
			buy.Activated:Connect(function()
				actionRemote:FireServer("buy", id)
			end)
			local created: ShopRow = { frame = frame, info = info, buy = buy }
			shopRows[item.id] = created
			row = created
		end
		assert(row, "row")
		local have = counts[item.id] or 0
		local left = math.max(item.dailyLimit - item.boughtToday, 0)
		row.info.Text = `Owned {have}/{capacity}  ·  {left} left today`
		local canBuy = left > 0 and (capacity == 0 or have < capacity)
		row.buy.AutoButtonColor = canBuy
		row.buy.BackgroundTransparency = if canBuy then 0 else 0.55
		row.buy.Text = if left <= 0
			then "Sold out"
			elseif capacity > 0 and have >= capacity then "Full"
			else "Buy 1"
	end
	shopList.CanvasSize = UDim2.fromOffset(0, 74 * #view.items)
	if not shopPanel.Visible then
		shopList.CanvasPosition = Vector2.zero
	end
	shopPanel.Visible = true
end

local function makeGui(): { UIScale }
	local gui = Instance.new("ScreenGui")
	gui.Name = "EconomyHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 24

	-- Messages, upper middle below the selling messages, never blocking taps.
	toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "Toast"
	toastLabel.AnchorPoint = Vector2.new(0.5, 0)
	toastLabel.Position = UDim2.new(0.5, 0, 0, 146)
	toastLabel.Size = UDim2.fromOffset(340, 40)
	toastLabel.BackgroundColor3 = COLORS.plum
	toastLabel.BackgroundTransparency = 1
	toastLabel.TextTransparency = 1
	toastLabel.BorderSizePixel = 0
	toastLabel.Font = Enum.Font.FredokaOne
	toastLabel.TextSize = 16
	toastLabel.TextWrapped = true
	toastLabel.Active = false
	toastLabel.Parent = gui
	corner(toastLabel, 12)
	local toastScale = Instance.new("UIScale")
	toastScale.Parent = toastLabel

	-- Wholesaler panel, centred.
	shopPanel = Instance.new("Frame")
	shopPanel.Name = "Wholesaler"
	shopPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	shopPanel.Position = UDim2.fromScale(0.5, 0.5)
	shopPanel.Size = UDim2.fromOffset(360, 270)
	shopPanel.BackgroundColor3 = COLORS.plum
	shopPanel.BackgroundTransparency = 0.04
	shopPanel.Visible = false
	shopPanel.Parent = gui
	corner(shopPanel, 16)
	stroke(shopPanel, COLORS.gold, 2)
	local shopScale = Instance.new("UIScale")
	shopScale.Parent = shopPanel
	local title = text(shopPanel, "Title", "Wholesaler", 22, COLORS.cream)
	title.Position = UDim2.fromOffset(16, 8)
	title.Size = UDim2.new(1, -80, 0, 34)
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 3)
	close.Size = UDim2.fromOffset(46, 44)
	close.BackgroundColor3 = COLORS.plumDark
	close.Font = Enum.Font.FredokaOne
	close.TextSize = 20
	close.TextColor3 = COLORS.cream
	close.Text = "✕"
	close.Parent = shopPanel
	corner(close, 10)
	close.Activated:Connect(closeShop)
	shopList = Instance.new("ScrollingFrame")
	shopList.ClipsDescendants = true
	shopList.Active = true
	shopList.ScrollingDirection = Enum.ScrollingDirection.Y
	shopList.ScrollBarThickness = 5
	shopList.ScrollBarImageColor3 = COLORS.gold
	shopList.BorderSizePixel = 0
	shopList.Name = "Items"
	shopList.BackgroundTransparency = 1
	shopList.Position = UDim2.fromOffset(10, 50)
	shopList.Size = UDim2.new(1, -20, 1, -58)
	shopList.Parent = shopPanel
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = shopList

	gui.Parent = player:WaitForChild("PlayerGui")
	local function fit()
		local w, h = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
		if w < 50 or h < 50 then
			return
		end
		local unit = math.min(1.12, (w - 16) / 366, (h - 12) / 156)
		shopScale.Scale = unit
		shopPanel.Size =
			UDim2.fromOffset(math.min(460, (w - 16) / unit), math.min(432, (h - 14) / unit))
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return { toastScale }
end

-- Gather points ---------------------------------------------------------------

local function updateNodes()
	local now = Workspace:GetServerTimeNow()
	for _, node in CollectionService:GetTagged("GatherNode") do
		if not node:IsA("BasePart") then
			continue
		end
		local id = node:GetAttribute("NodeId")
		local ready = typeof(id) ~= "string" or (nodeReadyAt[id] or 0) <= now
		node.Transparency = if ready then 0 else 0.75
		local prompt = node:FindFirstChild("Gather")
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.Enabled = ready
		end
	end
end

local function shopDistance(): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return math.huge
	end
	-- Nearest of the wholesaler and the Grand Brew stand-in shop.
	local nearest = math.huge
	for _, name in { "Wholesaler", "GrandBrewShop" } do
		local stall = Workspace:FindFirstChild(name)
		if stall and stall:IsA("Model") then
			local offset = root.Position - stall:GetPivot().Position
			nearest = math.min(nearest, Vector3.new(offset.X, 0, offset.Z).Magnitude)
		end
	end
	return nearest
end

-- Remote payloads (validated shapes only) ------------------------------------

local function onState(kind: unknown, a: unknown, b: unknown)
	if kind == "stock" and typeof(a) == "table" and typeof((a :: any).ingredients) == "table" then
		stock = a :: Types.EconomyStock
	elseif kind == "shop" and typeof(a) == "table" and typeof((a :: any).items) == "table" then
		renderShop(a :: Types.ShopView)
	elseif kind == "nodes" and typeof(a) == "table" then
		local timers: { [string]: number } = {}
		for id, t in a :: { [any]: any } do
			if typeof(id) == "string" and typeof(t) == "number" then
				timers[id] = t
			end
		end
		nodeReadyAt = timers
		updateNodes()
	elseif kind == "toast" and typeof(a) == "string" then
		local tone: Types.EconomyTone = if b == "good"
			then "good"
			elseif b == "bad" then "bad"
			else "info"
		showToast(a, tone)
	end
end

function EconomyController.start()
	local scales = makeGui()
	local function rescale()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local size = camera.ViewportSize
		local s = math.clamp(math.min(size.X, size.Y) / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
		for _, scale in scales do
			scale.Scale = s
		end
	end
	rescale()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end

	actionRemote = Net.waitFor("EconomyAction")
	Net.waitFor("EconomyState").OnClientEvent:Connect(onState)

	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < 0.5 then
			return
		end
		accumulator = 0
		updateNodes()
		if shopPanel.Visible and shopDistance() > SHOP_CLOSE_DISTANCE then
			closeShop()
		end
	end)
end

return EconomyController
