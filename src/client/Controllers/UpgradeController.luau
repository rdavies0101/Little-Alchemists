--!strict
-- The upgrade menu, opened at the hub's upgrade station (its prompt uses the
-- big context button). Display only: the server owns levels and gold and
-- re-checks every purchase. Sized for phones first: big buttons, scrolling
-- list, and it closes itself when you walk away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

local player = Players.LocalPlayer

local UpgradeController = {}

local COLORS = {
	panel = Color3.fromRGB(46, 34, 52),
	row = Color3.fromRGB(70, 54, 78),
	cream = Color3.fromRGB(255, 248, 232),
	muted = Color3.fromRGB(205, 190, 200),
	gold = Color3.fromRGB(255, 214, 102),
	buy = Color3.fromRGB(110, 170, 90),
	disabled = Color3.fromRGB(105, 95, 110),
	pip = Color3.fromRGB(255, 214, 102),
	pipEmpty = Color3.fromRGB(100, 84, 108),
}
local DESIGN_SHORT_SIDE = 400
local MIN_SCALE, MAX_SCALE = 0.8, 1.5
local ROW_HEIGHT = 92
-- Close the menu once this far (studs) beyond the station's reach.
local WALK_AWAY_MARGIN = 4

type Row = {
	frame: Frame,
	level: TextLabel,
	pips: Frame,
	text: TextLabel,
	button: TextButton,
}

local action: RemoteEvent
local gui: ScreenGui
local panel: Frame
local list: ScrollingFrame
local coinsLabel: TextLabel
local messageLabel: TextLabel
local rows: { [string]: Row } = {}
local last: Types.UpgradeSnapshot? = nil
local open = false
local pending = false -- a purchase is waiting for the server's answer
local messageToken = 0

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
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
	return l
end

local function setOpen(value: boolean, tellServer: boolean)
	if open == value then
		return
	end
	open = value
	panel.Visible = value
	if not value and tellServer then
		action:FireServer("close")
	end
end

local function showMessage(text: string)
	messageToken += 1
	local token = messageToken
	messageLabel.Text = text
	task.delay(2.5, function()
		if messageToken == token then
			messageLabel.Text = ""
		end
	end)
end

local function buildRow(view: Types.UpgradeView, order: number): Row
	local frame = Instance.new("Frame")
	frame.Name = view.id
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
	frame.BackgroundColor3 = COLORS.row
	frame.Parent = list
	corner(frame, 10)

	local name = label(frame, view.name, 18, COLORS.cream)
	name.Position = UDim2.fromOffset(10, 6)
	name.Size = UDim2.new(1, -130, 0, 22)

	local level = label(frame, "", 13, COLORS.gold)
	level.Position = UDim2.fromOffset(10, 28)
	level.Size = UDim2.fromOffset(70, 16)

	local pips = Instance.new("Frame")
	pips.BackgroundTransparency = 1
	pips.Position = UDim2.fromOffset(80, 31)
	pips.Size = UDim2.new(1, -210, 0, 10)
	pips.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 4)
	layout.Parent = pips

	local text = label(frame, "", 13, COLORS.muted)
	text.Font = Enum.Font.Gotham
	text.Position = UDim2.fromOffset(10, 46)
	text.Size = UDim2.new(1, -130, 0, 42)
	text.TextYAlignment = Enum.TextYAlignment.Top

	-- Big enough for a thumb (Roblox guidance: 44px+).
	local button = Instance.new("TextButton")
	button.Name = "Buy"
	button.AnchorPoint = Vector2.new(1, 0.5)
	button.Position = UDim2.new(1, -8, 0.5, 0)
	button.Size = UDim2.fromOffset(110, 56)
	button.Font = Enum.Font.FredokaOne
	button.TextSize = 17
	button.TextColor3 = COLORS.cream
	button.TextWrapped = true
	button.AutoButtonColor = true
	button.Parent = frame
	corner(button, 12)

	local row: Row = { frame = frame, level = level, pips = pips, text = text, button = button }
	button.Activated:Connect(function()
		local snap = last
		if pending or not snap or not open then
			return
		end
		for _, v in snap.upgrades do
			if v.id == view.id and v.cost and not v.locked and snap.coins >= v.cost then
				pending = true
				button.Text = "..."
				action:FireServer("buy", v.id, v.level)
				-- Never stay stuck if the answer is lost.
				task.delay(2, function()
					pending = false
				end)
			end
		end
	end)
	return row
end

local function renderRow(row: Row, view: Types.UpgradeView, coins: number)
	row.level.Text = `Lv {view.level}/{view.maxLevel}`
	for _, child in row.pips:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i = 1, view.maxLevel do
		local pip = Instance.new("Frame")
		pip.Size = UDim2.fromOffset(10, 10)
		pip.BackgroundColor3 = if i <= view.level then COLORS.pip else COLORS.pipEmpty
		pip.Parent = row.pips
		corner(pip, 5)
	end
	local lines = view.blurb
	if view.nextText then
		lines ..= `\nNow {view.now}  →  {view.nextText}`
	else
		lines ..= `\n{view.now} (max)`
	end
	row.text.Text = lines

	local cost = view.cost
	local canBuy = cost ~= nil and view.locked == nil and coins >= cost
	row.button.Text = if not cost
		then "Maxed"
		elseif view.locked then view.locked
		else `Buy\n{cost} gold`
	row.button.BackgroundColor3 = if canBuy then COLORS.buy else COLORS.disabled
	row.button.Active = canBuy
	row.button.AutoButtonColor = canBuy
end

local function render(snap: Types.UpgradeSnapshot)
	coinsLabel.Text = `{snap.coins} gold`
	for order, view in snap.upgrades do
		local row = rows[view.id]
		if not row then
			row = buildRow(view, order)
			rows[view.id] = row
		end
		renderRow(row, view, snap.coins)
	end
	if not snap.ready then
		showMessage("Loading your saved data...")
	end
end

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "UpgradeMenu"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 20

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	-- Slightly left of centre so the big action button (bottom right) stays clear.
	panel.Position = UDim2.fromScale(0.46, 0.5)
	panel.Size = UDim2.new(0, 380, 0.86, 0)
	panel.BackgroundColor3 = COLORS.panel
	panel.BackgroundTransparency = 0.05
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 16)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(380, 64 + 3 * (ROW_HEIGHT + 6) + 30)
	limit.Parent = panel
	local scale = Instance.new("UIScale")
	scale.Parent = panel

	local title = label(panel, "Upgrades", 22, COLORS.cream)
	title.Position = UDim2.fromOffset(14, 8)
	title.Size = UDim2.new(0.5, 0, 0, 28)

	coinsLabel = label(panel, "", 17, COLORS.gold)
	coinsLabel.Position = UDim2.fromOffset(14, 34)
	coinsLabel.Size = UDim2.new(0.6, 0, 0, 22)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -8, 0, 8)
	close.Size = UDim2.fromOffset(48, 48)
	close.BackgroundColor3 = COLORS.row
	close.Font = Enum.Font.FredokaOne
	close.TextSize = 22
	close.TextColor3 = COLORS.cream
	close.Text = "✕"
	close.Parent = panel
	corner(close, 24)
	close.Activated:Connect(function()
		setOpen(false, true)
	end)

	list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(8, 62)
	list.Size = UDim2.new(1, -16, 1, -62 - 30)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	messageLabel = label(panel, "", 15, COLORS.gold)
	messageLabel.TextXAlignment = Enum.TextXAlignment.Center
	messageLabel.AnchorPoint = Vector2.new(0.5, 1)
	messageLabel.Position = UDim2.new(0.5, 0, 1, -4)
	messageLabel.Size = UDim2.new(1, -16, 0, 24)

	gui.Parent = player:WaitForChild("PlayerGui")

	local function rescale()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local size = camera.ViewportSize
		local short = math.min(size.X, size.Y)
		scale.Scale = math.clamp(short / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
	end
	rescale()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end
end

-- Walking away closes the menu (the server also refuses purchases from afar).
local function watchDistance()
	local station = Workspace:WaitForChild("UpgradeStation", 30)
	local marker = station and station:WaitForChild("Interact", 10)
	if not marker or not marker:IsA("BasePart") then
		return
	end
	local reach = Config.Upgrades.Station.InteractRange + WALK_AWAY_MARGIN
	while true do
		task.wait(0.25)
		if open then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local far = true
			if root and root:IsA("BasePart") then
				local delta = root.Position - marker.Position
				far = Vector2.new(delta.X, delta.Z).Magnitude > reach
			end
			if far then
				setOpen(false, true)
			end
		end
	end
end

function UpgradeController.start()
	buildGui()
	action = Net.waitFor("UpgradeAction")
	Net.waitFor("UpgradeState").OnClientEvent:Connect(function(snap: Types.UpgradeSnapshot)
		last = snap
		pending = false
		render(snap)
		if snap.open then
			setOpen(true, false)
		end
		if snap.message then
			showMessage(snap.message)
		end
	end)
	action:FireServer("hello")
	task.spawn(watchDistance)
end

return UpgradeController
