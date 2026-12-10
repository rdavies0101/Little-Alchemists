--!strict
-- Client view of the player's own potions: the satchel strip on the left,
-- and per-player labels on the communal dispensers (only this player's stock
-- is shown; other players' totals never reach this client). Display only:
-- the server decides every pickup.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)

local player = Players.LocalPlayer

local PotionController = {}

local COLORS = {
	panel = Color3.fromRGB(46, 34, 52),
	cream = Color3.fromRGB(255, 248, 232),
	slot = Color3.fromRGB(78, 62, 84),
	gold = Color3.fromRGB(255, 214, 102),
}

type DispenserView = {
	model: Model,
	recipeId: string,
	putBack: ProximityPrompt?,
	label: TextLabel,
	billboard: BillboardGui,
}

local last: Types.PotionSnapshot? = nil
local views: { [Model]: DispenserView } = {}
local gui: ScreenGui
local slots: { Frame } = {}
local slotCount = 0
local strip: Frame
local countLabel: TextLabel
local toast: TextLabel
local toastToken = 0

local function stars(quality: number): string
	return QualityStars.text(quality)
end

local function colorFor(snap: Types.PotionSnapshot, recipeId: string): Color3
	for _, entry in snap.stock do
		if entry.recipeId == recipeId then
			return entry.color
		end
	end
	return COLORS.slot
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function makeSlot(i: number): Frame
	local slot = Instance.new("Frame")
	slot.Name = `Slot{i}`
	slot.Size = UDim2.fromOffset(28, 28)
	slot.AnchorPoint = Vector2.new(0.5, 0)
	slot.BackgroundColor3 = COLORS.slot
	slot.Parent = strip
	corner(slot, 14)
	local q = Instance.new("TextLabel")
	q.Name = "Quality"
	q.Size = UDim2.fromScale(1, 1)
	q.BackgroundTransparency = 1
	q.Font = Enum.Font.GothamBold
	q.TextSize = 11
	q.TextColor3 = COLORS.cream
	q.TextStrokeTransparency = 0.3
	q.Text = ""
	q.Parent = slot
	-- Tier numeral beside the bottle (the colour shade also shows it).
	local tier = Instance.new("TextLabel")
	tier.Name = "Tier"
	tier.AnchorPoint = Vector2.new(0, 0.5)
	tier.Position = UDim2.new(1, 1, 0.5, 0)
	tier.Size = UDim2.fromOffset(17, 16)
	tier.BackgroundTransparency = 1
	tier.Font = Enum.Font.FredokaOne
	tier.TextSize = 11
	tier.TextColor3 = COLORS.gold
	tier.Text = ""
	tier.Parent = slot
	return slot
end

-- One column up to SINGLE_COLUMN_MAX slots, then two, so a bigger satchel
-- still fits a landscape phone's height.
local SINGLE_COLUMN_MAX = 7
local function layoutSlots(capacity: number)
	if capacity == slotCount then
		return
	end
	slotCount = capacity
	while #slots < capacity do
		table.insert(slots, makeSlot(#slots + 1))
	end
	while #slots > capacity do
		local slot = table.remove(slots) :: Frame
		slot:Destroy()
	end
	local columns = if capacity > SINGLE_COLUMN_MAX then 2 else 1
	local rows = math.ceil(capacity / columns)
	local width = if columns == 2 then 84 else 64
	strip.Size = UDim2.fromOffset(width, 40 + 34 * rows + 46)
	for i, slot in slots do
		local column = (i - 1) % columns
		local row = (i - 1) // columns
		local x = if columns == 2 then (if column == 0 then 0.3 else 0.7) else 0.5
		slot.Position = UDim2.new(x, 0, 0, 38 + 34 * row)
	end
end

local function buildHud()
	gui = Instance.new("ScreenGui")
	gui.Name = "PotionHUD"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 9

	-- Left middle: clear of the mobile joystick (bottom left) and jump (bottom right).
	-- Sized by layoutSlots() to the satchel's capacity (it grows with upgrades).
	strip = Instance.new("Frame")
	strip.Name = "Satchel"
	strip.AnchorPoint = Vector2.new(0, 0.5)
	strip.Position = UDim2.new(0, 6, 0.5, 0)
	strip.BackgroundColor3 = COLORS.panel
	strip.BackgroundTransparency = 0.25
	strip.Parent = gui
	corner(strip, 12)

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 16)
	title.Position = UDim2.fromOffset(0, 4)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.TextSize = 13
	title.TextColor3 = COLORS.cream
	title.Text = "Satchel"
	title.Parent = strip

	countLabel = Instance.new("TextLabel")
	countLabel.Size = UDim2.new(1, 0, 0, 14)
	countLabel.Position = UDim2.fromOffset(0, 20)
	countLabel.BackgroundTransparency = 1
	countLabel.Font = Enum.Font.GothamBold
	countLabel.TextSize = 12
	countLabel.TextColor3 = COLORS.gold
	countLabel.Text = ""
	countLabel.Parent = strip

	layoutSlots(Config.Satchel.Capacity)

	-- Shuffle: move the front potion to the back (a short fumble that resets
	-- the selling combo). Planning the order you load saves the time.
	local shuffle = Instance.new("TextButton")
	shuffle.Name = "Shuffle"
	shuffle.AnchorPoint = Vector2.new(0.5, 1)
	shuffle.Position = UDim2.new(0.5, 0, 1, -6)
	shuffle.Size = UDim2.fromOffset(56, 36)
	shuffle.BackgroundColor3 = COLORS.slot
	shuffle.Font = Enum.Font.FredokaOne
	shuffle.TextSize = 13
	shuffle.TextColor3 = COLORS.cream
	shuffle.Text = "Shuffle"
	shuffle.AutoButtonColor = true
	shuffle.Parent = strip
	corner(shuffle, 10)
	shuffle.Activated:Connect(function()
		Net.waitFor("PotionAction"):FireServer("shuffle")
	end)

	toast = Instance.new("TextLabel")
	toast.Name = "Toast"
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -150)
	toast.Size = UDim2.fromOffset(320, 30)
	toast.BackgroundColor3 = COLORS.panel
	toast.BackgroundTransparency = 0.2
	toast.Font = Enum.Font.FredokaOne
	toast.TextSize = 16
	toast.TextColor3 = COLORS.cream
	toast.Visible = false
	toast.Parent = gui
	corner(toast, 10)

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function showToast(text: string)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	toast.Visible = true
	task.delay(2.2, function()
		if toastToken == token then
			toast.Visible = false
		end
	end)
end

-- Dispenser tab ----------------------------------------------------------------
-- Opened from any dispenser: every potion you have in stock, tap one to add a
-- dose to the load-out queue (the queue order is the satchel order), then
-- Load out. Tap a queued dose to take it off again.

local tabPanel: Frame
local tabList: ScrollingFrame
local tabQueue: Frame
local loadButton: TextButton
local queue: { string } = {}
local openedAt: Vector3? = nil

local function rootPosition(): Vector3?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local function queued(recipeId: string): number
	local n = 0
	for _, id in queue do
		if id == recipeId then
			n += 1
		end
	end
	return n
end

local function textLabel(parent: Instance, text: string, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextSize = size
	l.TextColor3 = color
	l.Text = text
	l.Parent = parent
	return l
end

local function renderTab()
	if not tabPanel or not tabPanel.Visible then
		return
	end
	for _, child in tabList:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	for _, child in tabQueue:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	local snap = last
	if not snap then
		return
	end
	local room = snap.capacity - #snap.satchel - #queue
	for i, entry in snap.stock do
		local left = entry.count - queued(entry.recipeId)
		local recipe = Recipes.byId[entry.recipeId]
		local row = Instance.new("TextButton")
		row.LayoutOrder = i
		row.Size = UDim2.new(1, -6, 0, 40)
		row.BackgroundColor3 = COLORS.slot
		row.AutoButtonColor = left > 0 and room > 0
		row.Text = ""
		row.Parent = tabList
		corner(row, 8)
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(24, 24)
		dot.Position = UDim2.fromOffset(8, 8)
		dot.BackgroundColor3 = entry.color
		dot.Parent = row
		corner(dot, 12)
		local name = textLabel(row, entry.name, 15, COLORS.cream)
		name.Position = UDim2.fromOffset(40, 2)
		name.Size = UDim2.new(1, -110, 0, 20)
		name.TextXAlignment = Enum.TextXAlignment.Left
		local effect = if recipe then Effects.name(recipe.effect) else ""
		local detail = textLabel(
			row,
			if entry.nextQuality then `{effect} · next {stars(entry.nextQuality)}` else effect,
			12,
			COLORS.gold
		)
		detail.Position = UDim2.fromOffset(40, 21)
		detail.Size = UDim2.new(1, -110, 0, 16)
		detail.TextXAlignment = Enum.TextXAlignment.Left
		local count = textLabel(row, `x{left}`, 18, if left > 0 then COLORS.gold else COLORS.slot)
		count.AnchorPoint = Vector2.new(1, 0.5)
		count.Position = UDim2.new(1, -10, 0.5, 0)
		count.Size = UDim2.fromOffset(60, 30)
		count.TextXAlignment = Enum.TextXAlignment.Right
		row.Activated:Connect(function()
			local current = last
			if not current then
				return
			end
			if current.capacity - #current.satchel - #queue <= 0 then
				showToast("Your satchel is full")
			elseif entry.count - queued(entry.recipeId) <= 0 then
				showToast(`No {entry.name} left in stock`)
			else
				table.insert(queue, entry.recipeId)
				renderTab()
			end
		end)
	end
	-- The queue: what Load out will put in the satchel, front first.
	for i, id in queue do
		local chip = Instance.new("TextButton")
		chip.LayoutOrder = i
		chip.Size = UDim2.fromOffset(30, 30)
		chip.BackgroundColor3 = colorFor(snap, id)
		chip.Font = Enum.Font.FredokaOne
		chip.TextSize = 11
		chip.TextColor3 = COLORS.cream
		chip.TextStrokeTransparency = 0.3
		local recipe = Recipes.byId[id]
		chip.Text = if recipe then Effects.tierName(recipe.tier) else ""
		chip.Parent = tabQueue
		corner(chip, 15)
		chip.Activated:Connect(function()
			table.remove(queue, i)
			renderTab()
		end)
	end
	local free = snap.capacity - #snap.satchel
	loadButton.Text = if #queue > 0 then `Load out ({#queue})` else `Tap potions ({free} free)`
	loadButton.AutoButtonColor = #queue > 0
	loadButton.BackgroundTransparency = if #queue > 0 then 0 else 0.5
end

local function closeTab()
	tabPanel.Visible = false
	table.clear(queue)
end

local function openTab()
	table.clear(queue)
	tabPanel.Visible = true
	openedAt = rootPosition()
	renderTab()
end

local function buildTab()
	tabPanel = Instance.new("Frame")
	tabPanel.Name = "DispenserTab"
	tabPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	tabPanel.Position = UDim2.fromScale(0.5, 0.5)
	tabPanel.Size = UDim2.fromOffset(320, 330)
	tabPanel.BackgroundColor3 = COLORS.panel
	tabPanel.Visible = false
	tabPanel.Parent = gui
	corner(tabPanel, 14)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.gold
	stroke.Thickness = 2
	stroke.Parent = tabPanel
	local scale = Instance.new("UIScale")
	scale.Parent = tabPanel
	local camera = Workspace.CurrentCamera
	local function rescale()
		local size = camera.ViewportSize
		scale.Scale = math.clamp(math.min(size.X, size.Y) / 400, 0.85, 1.4)
	end
	rescale()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

	local title = textLabel(tabPanel, "Your potions", 20, COLORS.gold)
	title.Position = UDim2.fromOffset(12, 6)
	title.Size = UDim2.new(1, -60, 0, 28)
	title.TextXAlignment = Enum.TextXAlignment.Left
	local close = Instance.new("TextButton")
	close.Position = UDim2.new(1, -40, 0, 8)
	close.Size = UDim2.fromOffset(30, 28)
	close.BackgroundColor3 = COLORS.slot
	close.Font = Enum.Font.FredokaOne
	close.TextSize = 15
	close.TextColor3 = COLORS.cream
	close.Text = "✕"
	close.Parent = tabPanel
	corner(close, 8)
	close.Activated:Connect(closeTab)

	tabList = Instance.new("ScrollingFrame")
	tabList.Position = UDim2.fromOffset(10, 40)
	tabList.Size = UDim2.new(1, -20, 1, -140)
	tabList.BackgroundTransparency = 1
	tabList.BorderSizePixel = 0
	tabList.ScrollBarThickness = 4
	tabList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	tabList.CanvasSize = UDim2.new()
	tabList.Parent = tabPanel
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 6)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = tabList

	tabQueue = Instance.new("Frame")
	tabQueue.Position = UDim2.new(0, 10, 1, -94)
	tabQueue.Size = UDim2.new(1, -20, 0, 34)
	tabQueue.BackgroundTransparency = 1
	tabQueue.Parent = tabPanel
	local queueLayout = Instance.new("UIListLayout")
	queueLayout.FillDirection = Enum.FillDirection.Horizontal
	queueLayout.Padding = UDim.new(0, 4)
	queueLayout.SortOrder = Enum.SortOrder.LayoutOrder
	queueLayout.Parent = tabQueue

	loadButton = Instance.new("TextButton")
	loadButton.AnchorPoint = Vector2.new(0.5, 1)
	loadButton.Position = UDim2.new(0.5, 0, 1, -10)
	loadButton.Size = UDim2.new(1, -20, 0, 44)
	loadButton.BackgroundColor3 = COLORS.gold
	loadButton.Font = Enum.Font.FredokaOne
	loadButton.TextSize = 18
	loadButton.TextColor3 = COLORS.panel
	loadButton.Parent = tabPanel
	corner(loadButton, 10)
	loadButton.Activated:Connect(function()
		if #queue == 0 then
			return
		end
		Net.waitFor("PotionAction"):FireServer("loadout", table.clone(queue))
		closeTab()
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "Dispenser" then
			openTab()
		end
	end)
	-- Walking away closes it.
	task.spawn(function()
		while true do
			task.wait(0.5)
			local at = rootPosition()
			if tabPanel.Visible and openedAt and at and (at - openedAt).Magnitude > 14 then
				closeTab()
			end
		end
	end)
end

local function refreshDispenser(view: DispenserView, snap: Types.PotionSnapshot?)
	local entry: Types.PotionStockView? = nil
	local carried = 0
	if snap then
		for _, e in snap.stock do
			if e.recipeId == view.recipeId then
				entry = e
			end
		end
		for _, item in snap.satchel do
			if item.recipeId == view.recipeId then
				carried += 1
			end
		end
	end
	local count = if entry then entry.count else 0
	if not snap or not snap.ready then
		view.label.Text = "Loading your potions..."
	elseif count == 0 then
		view.label.Text = "Your stock: none yet"
	else
		local nextQ = entry and entry.nextQuality
		view.label.Text = if nextQ
			then `Your stock: {count}   next {stars(nextQ)}`
			else `Your stock: {count}`
	end
	local putBack = view.putBack
	if putBack then
		putBack.Enabled = carried > 0
	end
end

local function render(snap: Types.PotionSnapshot)
	layoutSlots(snap.capacity)
	local full = #snap.satchel >= snap.capacity
	countLabel.Text = `{#snap.satchel}/{snap.capacity}`
	countLabel.TextColor3 = if full then Color3.fromRGB(255, 140, 120) else COLORS.gold
	for i, slot in slots do
		local item = snap.satchel[i]
		local q = slot:FindFirstChild("Quality") :: TextLabel
		local tier = slot:FindFirstChild("Tier") :: TextLabel
		local recipe = item and Recipes.byId[item.recipeId]
		if item then
			slot.BackgroundColor3 = colorFor(snap, item.recipeId)
			q.Text = stars(item.quality)
			tier.Text = if recipe then Effects.tierName(recipe.tier) else ""
		else
			slot.BackgroundColor3 = COLORS.slot
			q.Text = ""
			tier.Text = ""
		end
	end
	for _, view in views do
		refreshDispenser(view, snap)
	end
	renderTab()
	if snap.message then
		showToast(snap.message)
	end
end

local function track(model: Instance)
	if not model:IsA("Model") or views[model] then
		return
	end
	local recipeId = model:GetAttribute("RecipeId")
	local marker = model:WaitForChild("Interact", 10)
	if typeof(recipeId) ~= "string" or not marker or not marker:IsA("BasePart") then
		return
	end
	local putBack = marker:WaitForChild("PutBack", 5)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = `Stock_{recipeId}`
	billboard.Size = UDim2.fromOffset(200, 26)
	billboard.StudsOffset = Vector3.new(0, 6.5, 0)
	billboard.MaxDistance = 60
	billboard.Adornee = marker
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextColor3 = COLORS.gold
	label.TextStrokeTransparency = 0.3
	label.Parent = billboard
	billboard.Parent = gui

	local view: DispenserView = {
		model = model,
		recipeId = recipeId,
		putBack = if putBack and putBack:IsA("ProximityPrompt") then putBack else nil,
		label = label,
		billboard = billboard,
	}
	views[model] = view
	model.Destroying:Connect(function()
		views[model] = nil
		billboard:Destroy()
	end)
	refreshDispenser(view, last)
end

function PotionController.start()
	buildHud()
	buildTab()
	local stateRemote = Net.waitFor("PotionState")
	stateRemote.OnClientEvent:Connect(function(snap: Types.PotionSnapshot)
		last = snap
		render(snap)
	end)
	Net.waitFor("PotionAction"):FireServer("hello")

	local folder = Workspace:WaitForChild("Dispensers")
	folder.ChildAdded:Connect(function(child)
		task.spawn(track, child)
	end)
	for _, child in folder:GetChildren() do
		task.spawn(track, child)
	end
end

return PotionController
