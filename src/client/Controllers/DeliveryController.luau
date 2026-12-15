--!strict
-- Client side of town deliveries and VIPs. It renders the delivery board
-- panel, a small order tracker, server announcements, wayfinding markers over
-- landmarks you have orders for, and the VIP countdown. The server decides
-- every order, hand-in and payout.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Config = require(ReplicatedStorage.Shared.Config)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local DeliveryTypes = require(ReplicatedStorage.Shared.Delivery.DeliveryTypes)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)

type Order = DeliveryTypes.Order
type DeliveryView = DeliveryTypes.DeliveryView

local player = Players.LocalPlayer

local DeliveryController = {}

local COLORS = {
	plum = Color3.fromRGB(60, 43, 58),
	plumLight = Color3.fromRGB(86, 64, 82),
	gold = Color3.fromRGB(200, 155, 83),
	white = Color3.fromRGB(255, 248, 232),
	info = Color3.fromRGB(251, 231, 192),
	good = Color3.fromRGB(143, 196, 94),
	bad = Color3.fromRGB(235, 96, 80),
	vip = Color3.fromRGB(255, 220, 120),
}
local TOAST_SECONDS = 3.5
local BANNER_SECONDS = 5
local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local action: RemoteEvent
local gui: ScreenGui
local scale: UIScale
local panel: Frame
local panelList: ScrollingFrame
local panelTitle: TextLabel
local openedAt: Vector3? = nil
local tracker: Frame
local trackerText: TextLabel
local toastLabel: TextLabel
local bannerLabel: TextLabel
local toastToken = 0
local bannerToken = 0
local view: DeliveryView? = nil
local waypoints: { [string]: BillboardGui } = {}

-- Helpers -----------------------------------------------------------------------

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
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Font = Enum.Font.FredokaOne
	b.TextSize = 15
	b.TextColor3 = COLORS.plum
	b.Text = text
	b.Parent = parent
	corner(b, 8)
	return b
end

local function linesText(order: Order): string
	local parts = {}
	for _, line in order.lines do
		table.insert(parts, `{line.delivered}/{line.count} {Effects.name(line.effect)}`)
	end
	return table.concat(parts, ", ")
end

local function flash(target: TextLabel, text: string, color: Color3, token: number): number
	target.Text = text
	target.TextColor3 = color
	target.Visible = true
	target.TextTransparency = 1
	TweenService:Create(target, FADE, { TextTransparency = 0 }):Play()
	return token + 1
end

local function showToast(text: string)
	toastToken = flash(toastLabel, text, COLORS.info, toastToken)
	local mine = toastToken
	task.delay(TOAST_SECONDS, function()
		if toastToken == mine then
			toastLabel.Visible = false
		end
	end)
end

local function showBanner(text: string)
	bannerToken = flash(bannerLabel, text, COLORS.vip, bannerToken)
	local mine = bannerToken
	task.delay(BANNER_SECONDS, function()
		if bannerToken == mine then
			bannerLabel.Visible = false
		end
	end)
end

-- GUI -------------------------------------------------------------------------------

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "DeliveryHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 20

	-- Everything scales together from a 400px short side.
	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	scale = Instance.new("UIScale")
	scale.Parent = root

	-- Announcement banner, top centre.
	bannerLabel = label(root, "", 18, COLORS.vip)
	bannerLabel.Name = "Banner"
	bannerLabel.AnchorPoint = Vector2.new(0.5, 0)
	bannerLabel.Position = UDim2.new(0.5, 0, 0, 52)
	bannerLabel.Size = UDim2.fromOffset(340, 40)
	bannerLabel.BackgroundColor3 = COLORS.plum
	bannerLabel.BackgroundTransparency = 0.1
	bannerLabel.Visible = false
	corner(bannerLabel, 12)
	local bannerStroke = Instance.new("UIStroke")
	bannerStroke.Color = COLORS.vip
	bannerStroke.Thickness = 2
	bannerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bannerStroke.Parent = bannerLabel

	-- Toast, just under the banner.
	toastLabel = label(root, "", 15, COLORS.info)
	toastLabel.Name = "Toast"
	toastLabel.AnchorPoint = Vector2.new(0.5, 0)
	toastLabel.Position = UDim2.new(0.5, 0, 0, 96)
	toastLabel.Size = UDim2.fromOffset(320, 30)
	toastLabel.BackgroundColor3 = COLORS.plum
	toastLabel.BackgroundTransparency = 0.2
	toastLabel.Visible = false
	corner(toastLabel, 10)

	-- Order tracker, left side under the coins.
	tracker = Instance.new("Frame")
	tracker.Name = "Orders"
	tracker.Position = UDim2.fromOffset(8, 48)
	tracker.Size = UDim2.fromOffset(190, 20)
	tracker.AutomaticSize = Enum.AutomaticSize.Y
	tracker.BackgroundColor3 = COLORS.plum
	tracker.BackgroundTransparency = 0.2
	tracker.Visible = false
	tracker.Parent = root
	corner(tracker, 10)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 5)
	pad.PaddingBottom = UDim.new(0, 5)
	pad.Parent = tracker
	trackerText = label(tracker, "", 13, COLORS.white)
	trackerText.Size = UDim2.fromScale(1, 0)
	trackerText.AutomaticSize = Enum.AutomaticSize.Y
	trackerText.TextXAlignment = Enum.TextXAlignment.Left
	trackerText.RichText = true

	-- Board panel, centred.
	panel = Instance.new("Frame")
	panel.Name = "Board"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(340, 300)
	panel.BackgroundColor3 = COLORS.plum
	panel.Visible = false
	panel.Parent = gui
	local boardScale = Instance.new("UIScale")
	boardScale.Parent = panel
	local function fitBoard()
		local size = gui.AbsoluteSize
		if size.X > 30 and size.Y > 30 then
			boardScale.Scale = math.min(1.18, (size.X - 16) / 340, (size.Y - 12) / 300)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBoard)
	task.defer(fitBoard)
	corner(panel, 14)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.gold
	stroke.Thickness = 2
	stroke.Parent = panel
	panelTitle = label(panel, "Delivery board", 20, COLORS.gold)
	panelTitle.Position = UDim2.fromOffset(12, 6)
	panelTitle.Size = UDim2.new(1, -60, 0, 30)
	panelTitle.TextXAlignment = Enum.TextXAlignment.Left
	panelTitle.TextTruncate = Enum.TextTruncate.AtEnd
	local close = button(panel, "✕", COLORS.info)
	close.Position = UDim2.new(1, -48, 0, 1)
	close.Size = UDim2.fromOffset(44, 40)
	close.Activated:Connect(function()
		panel.Visible = false
	end)

	panelList = Instance.new("ScrollingFrame")
	panelList.Name = "List"
	panelList.Position = UDim2.fromOffset(10, 42)
	panelList.Size = UDim2.new(1, -20, 1, -52)
	panelList.BackgroundTransparency = 1
	panelList.BorderSizePixel = 0
	panelList.ScrollBarThickness = 4
	panelList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panelList.CanvasSize = UDim2.new()
	panelList.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = panelList

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function row(order: Order, order_: number, taking: boolean)
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order_
	frame.Size = UDim2.new(1, -6, 0, 50)
	frame.BackgroundColor3 = COLORS.plumLight
	frame.Parent = panelList
	corner(frame, 8)
	local area = if order.area ~= "" then `, {order.area}` else ""
	local where = label(frame, `{order.person} · {order.landmarkName}{area}`, 15, COLORS.gold)
	where.Position = UDim2.fromOffset(8, 3)
	where.Size = UDim2.new(1, -96, 0, 20)
	where.TextXAlignment = Enum.TextXAlignment.Left
	where.TextTruncate = Enum.TextTruncate.AtEnd
	local what = label(frame, linesText(order), 13, COLORS.white)
	what.Position = UDim2.fromOffset(8, 24)
	what.Size = UDim2.new(1, -96, 0, 22)
	what.TextXAlignment = Enum.TextXAlignment.Left
	what.TextTruncate = Enum.TextTruncate.AtEnd
	local b =
		button(frame, if taking then "Take" else "Drop", if taking then COLORS.good else COLORS.bad)
	b.Position = UDim2.new(1, -82, 0.5, -15)
	b.Size = UDim2.fromOffset(74, 30)
	b.Activated:Connect(function()
		action:FireServer(if taking then "take" else "drop", order.id)
	end)
end

local function heading(text: string, order_: number)
	local l = label(panelList, text, 14, COLORS.info)
	l.LayoutOrder = order_
	l.Size = UDim2.new(1, -6, 0, 20)
	l.TextXAlignment = Enum.TextXAlignment.Left
end

local function renderPanel()
	for _, child in panelList:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	local current = view
	if not current then
		return
	end
	panelTitle.Text = current.boardName
	local n = 0
	heading(`Your orders ({#current.active}/{current.maxActive})`, n)
	for _, order in current.active do
		n += 1
		row(order, n, false)
	end
	n += 1
	heading(
		if #current.active >= current.maxActive then "Board (deliver one first)" else "Board",
		n
	)
	for _, order in current.offers do
		n += 1
		row(order, n, #current.active < current.maxActive)
	end
	n += 1
	local hint = label(
		panelList,
		`Chain stops on one trip for +{math.round(Config.Deliveries.ExtraStopBonus * 100)}% each. Farther pays more.`,
		12,
		COLORS.info
	)
	hint.LayoutOrder = n
	hint.Size = UDim2.new(1, -6, 0, 32)
end

local function renderTracker()
	local current = view
	if not current or #current.active == 0 then
		tracker.Visible = false
		return
	end
	local lines = {
		`<b>Deliveries</b>{if current.tripStops > 0 then ` · trip x{current.tripStops}` else ""}`,
	}
	for _, order in current.active do
		table.insert(lines, `{order.person} @ {order.landmarkName}: {linesText(order)}`)
	end
	trackerText.Text = table.concat(lines, "\n")
	tracker.Visible = true
end

-- World -----------------------------------------------------------------------------

local function deliveriesFolder(): Instance?
	return Workspace:FindFirstChild("Deliveries")
end

-- Show the Deliver prompt and a marker only where you have an order.
local function renderWorld()
	local wanted: { [string]: { Order } } = {}
	local current = view
	if current then
		for _, order in current.active do
			wanted[order.landmarkId] = wanted[order.landmarkId] or {}
			table.insert(wanted[order.landmarkId], order)
		end
	end
	local folder = deliveriesFolder()
	if folder then
		for _, marker in folder:GetChildren() do
			local id = marker:GetAttribute("LandmarkId")
			if marker:IsA("BasePart") and typeof(id) == "string" then
				local prompt = marker:FindFirstChild("Deliver")
				if prompt and prompt:IsA("ProximityPrompt") then
					prompt.Enabled = wanted[id] ~= nil
				end
				local orders = wanted[id]
				local pin: BillboardGui? = waypoints[id]
				if orders and not pin then
					local made = Instance.new("BillboardGui")
					made.Name = "DeliveryPin"
					made.Size = UDim2.fromOffset(150, 40)
					made.StudsOffset = Vector3.new(0, 10, 0)
					made.AlwaysOnTop = true
					made.MaxDistance = 3000
					made.Adornee = marker
					local text = label(made, "", 14, COLORS.gold)
					text.Name = "Text"
					text.Size = UDim2.fromScale(1, 1)
					text.BackgroundColor3 = COLORS.plum
					text.BackgroundTransparency = 0.2
					corner(text, 10)
					made.Parent = gui
					waypoints[id] = made
					pin = made
				end
				if orders and pin then
					local text = pin:FindFirstChild("Text")
					if text and text:IsA("TextLabel") then
						local rows = {}
						for _, order in orders do
							table.insert(rows, `📦 {order.person}: {linesText(order)}`)
						end
						text.Text = table.concat(rows, "\n")
						pin.Size = UDim2.fromOffset(190, 14 + 22 * #orders)
					end
				end
			end
		end
	end
	for id, pin in waypoints do
		if not wanted[id] then
			pin:Destroy()
			waypoints[id] = nil
		end
	end
end

-- The VIP card shows a countdown, worked out here from the view.
local function tickVip()
	local current = view
	local vip = current and current.vip
	local folder = deliveriesFolder()
	if not vip or not folder then
		return
	end
	for _, model in folder:GetDescendants() do
		if model:IsA("BillboardGui") and model.Name == "VipCard" then
			local text = model:FindFirstChild("Text")
			if text and text:IsA("TextLabel") then
				local left = math.max(0, math.ceil(vip.leavesAt - Workspace:GetServerTimeNow()))
				text.Text = if vip.served
					then "VIP served!"
					else `VIP wants {Effects.name(vip.effect)}\n{QualityStars.wish(
						vip.minQuality
					)} · {left}s`
			end
		end
	end
end

-- Wiring -----------------------------------------------------------------------------

local function isView(value: unknown): boolean
	return typeof(value) == "table" and typeof((value :: any).active) == "table"
end

local function onState(kind: unknown, a: unknown)
	if kind == "state" and isView(a) then
		view = a :: any
		if (a :: any).open == true then
			panel.Visible = true
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			openedAt = if root and root:IsA("BasePart") then root.Position else nil
		end
		renderTracker()
		renderWorld()
		if panel.Visible then
			renderPanel()
		end
	elseif kind == "toast" and typeof(a) == "string" then
		showToast(a)
	elseif kind == "announce" and typeof(a) == "string" then
		showBanner(a)
	end
end

function DeliveryController.start()
	build()
	ScreenScale.bind({ scale })

	action = Net.waitFor("DeliveryAction")
	Net.waitFor("DeliveryState").OnClientEvent:Connect(onState)

	-- Landmark markers stream in; re-apply prompt filtering as they arrive.
	task.spawn(function()
		local folder = Workspace:WaitForChild("Deliveries", 60)
		if folder then
			folder.ChildAdded:Connect(function()
				task.defer(renderWorld)
			end)
		end
		renderWorld()
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			tickVip()
			-- Walking away from the board closes it.
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if
				panel.Visible
				and openedAt
				and root
				and root:IsA("BasePart")
				and (root.Position - openedAt).Magnitude > 20
			then
				panel.Visible = false
			end
		end
	end)

	action:FireServer("hello")
end

return DeliveryController
