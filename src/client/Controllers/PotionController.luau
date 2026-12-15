--!strict
-- Personal stock and satchel at any universal potion post.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local _Config = require(ReplicatedStorage.Shared.Config)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)

local Skin = require(script.Parent.Parent.Ui.Skin)
local Artwork = require(ReplicatedStorage.Shared.Ui.PotionArtwork)
local Images = require(ReplicatedStorage.Shared.Ui.EnchantedImageIds)

local player = Players.LocalPlayer

local PotionController = {}

local COLORS = {
	panel = Color3.fromRGB(46, 34, 52),
	cream = Color3.fromRGB(255, 248, 232),
	slot = Color3.fromRGB(78, 62, 84),
	gold = Color3.fromRGB(255, 214, 102),
}

local last: Types.PotionSnapshot? = nil
local gui: ScreenGui
local slots: { Frame } = {}
local slotArt: { [Frame]: any } = {}
local slotBacks: { [Frame]: ImageLabel } = {}
local market: any
local slotCount = 0
local strip: ScrollingFrame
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

local function kitImage(parent: GuiObject, name: string, imageId: string?): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.Size = UDim2.fromScale(1, 1)
	image.BackgroundTransparency = 1
	image.Image = imageId or ""
	image.ScaleType = Enum.ScaleType.Fit
	image.Parent = parent
	return image
end

local function makeSlot(i: number): Frame
	local slot = Instance.new("Frame")
	slot.Name = `Slot{i}`
	slot.Size = UDim2.fromOffset(76, 86)
	slot.AnchorPoint = Vector2.new(0.5, 0)
	slot.BackgroundColor3 = COLORS.slot
	slot.Parent = strip
	corner(slot, 14)
	local rail = kitImage(slot, "Rail", Images.HeldSlotRail)
	rail.Size = UDim2.fromOffset(88, 94)
	rail.Position = UDim2.fromOffset(-6, -4)
	rail.ScaleType = Enum.ScaleType.Stretch
	slotBacks[slot] = kitImage(slot, "SlotArtwork", Images.HeldPotionSlot)
	slotArt[slot] = Artwork.mount(slot, { assets = Images, size = UDim2.fromOffset(56, 70), z = 3 })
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
	tier.Position = UDim2.new(1, -17, 0.5, 0)
	tier.Size = UDim2.fromOffset(17, 16)
	tier.BackgroundTransparency = 1
	tier.Font = Enum.Font.FredokaOne
	tier.TextSize = 11
	tier.TextColor3 = COLORS.gold
	tier.Text = ""
	tier.Parent = slot
	return slot
end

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
		slotArt[slot] = nil
		slotBacks[slot] = nil
		slot:Destroy()
	end
	for i, slot in slots do
		local cols = if capacity >= 4 then 2 else 1
		local col = (i - 1) % cols
		slot.Position =
			UDim2.fromOffset(44 + 88 * col, 4 + math.floor((i - 1) / cols) * 94 + 4 * col)
	end
end

local function buildHud()
	gui = Instance.new("ScreenGui")
	gui.Name = "PotionHUD"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.DisplayOrder = 9

	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	market = require(script.Parent.Parent.Ui.MarketHUD).new(gui, function()
		Net.waitFor("PotionAction"):FireServer("shuffle")
	end)
	strip = market.strip
	toast = Instance.new("TextLabel")
	toast.Name = "Toast"
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -150)
	toast.Size = UDim2.new(0.9, 0, 0, 40)
	toast.TextWrapped = true
	local toastLimit = Instance.new("UISizeConstraint")
	toastLimit.MaxSize = Vector2.new(360, 40)
	toastLimit.Parent = toast
	toast.BackgroundColor3 = COLORS.panel
	toast.BackgroundTransparency = 0.2
	toast.Font = Enum.Font.FredokaOne
	toast.TextSize = 16
	toast.TextColor3 = COLORS.cream
	toast.Visible = false
	toast.Parent = gui
	corner(toast, 10)
	Skin.backdrop(toast, "EnchantedToast")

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
	local seen: { [string]: boolean } = {}
	for index, item in snap.satchel do
		local id = item.recipeId
		if seen[id] then
			continue
		end
		seen[id] = true
		local recipe = Recipes.byId[id]
		if not recipe then
			continue
		end
		local row = Instance.new("TextButton")
		row.Name = "ReturnDose"
		row.LayoutOrder = -100 + index
		row.Size = UDim2.new(1, -6, 0, 46)
		row.BackgroundColor3 = COLORS.slot
		row.TextColor3 = COLORS.gold
		row.Font = Enum.Font.FredokaOne
		row.TextSize = 15
		row.TextWrapped = true
		row.Text = "Return one  ·  " .. recipe.name
		corner(row, 8)
		row.Parent = tabList
		row.Activated:Connect(function()
			Net.waitFor("PotionAction"):FireServer("returnDose", id)
		end)
	end
	local room = snap.capacity - #snap.satchel - #queue
	for i, entry in snap.stock do
		local left = entry.count - queued(entry.recipeId)
		local recipe = Recipes.byId[entry.recipeId]
		local row = Instance.new("TextButton")
		row.LayoutOrder = i
		row.Size = UDim2.new(1, -6, 0, 48)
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
		if recipe and Artwork.icon(Images, recipe.effect) then
			dot.BackgroundTransparency = 1
			Artwork.mount(dot, { assets = Images, data = Artwork.fromRecipe(entry.recipeId, nil) })
		end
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
		if recipe and Artwork.icon(Images, recipe.effect) then
			chip.Text = ""
			chip.BackgroundColor3 = COLORS.slot
			Artwork.mount(chip, { assets = Images, data = Artwork.fromRecipe(id, nil) })
		end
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
	tabPanel.Position = UDim2.new(0.5, 0, 0.5, 26)
	tabPanel.Size = UDim2.fromOffset(320, 330)
	tabPanel.BackgroundColor3 = COLORS.panel
	tabPanel.Visible = false
	tabPanel.Parent = gui
	corner(tabPanel, 14)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.gold
	stroke.Thickness = 2
	stroke.Parent = tabPanel
	Skin.backdrop(tabPanel, "EnchantedPanelPurple")
	local scale = Instance.new("UIScale")
	scale.Parent = tabPanel
	local camera = Workspace.CurrentCamera
	local function rescale()
		local size = camera.ViewportSize
		local safe = gui.AbsoluteSize
		scale.Scale = math.min(
			math.max(1, math.min(size.X, size.Y) / 400),
			1.4,
			(safe.X - 12) / 320,
			(safe.Y - 70) / 216
		)
		tabPanel.Size = UDim2.fromOffset(320, math.clamp((safe.Y - 70) / scale.Scale, 216, 360))
	end
	rescale()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)

	local title = textLabel(tabPanel, "Potion inventory", 20, COLORS.gold)
	title.Position = UDim2.fromOffset(12, 6)
	title.Size = UDim2.new(1, -60, 0, 28)
	title.TextXAlignment = Enum.TextXAlignment.Left
	local close = Instance.new("TextButton")
	close.Position = UDim2.new(1, -48, 0, 1)
	close.Size = UDim2.fromOffset(44, 44)
	close.BackgroundColor3 = COLORS.slot
	close.Font = Enum.Font.FredokaOne
	close.TextSize = 15
	close.TextColor3 = COLORS.cream
	close.Text = "✕"
	close.Parent = tabPanel
	corner(close, 8)
	close.Activated:Connect(closeTab)

	tabList = Instance.new("ScrollingFrame")
	tabList.Position = UDim2.fromOffset(10, 46)
	tabList.Size = UDim2.new(1, -20, 1, -146)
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
	Skin.backdrop(loadButton, "EnchantedButtonPrimary")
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

local function render(snap: Types.PotionSnapshot)
	layoutSlots(snap.capacity)
	market:update(snap)
	for i, slot in slots do
		local item = snap.satchel[i]
		local q = slot:FindFirstChild("Quality") :: TextLabel
		local tier = slot:FindFirstChild("Tier") :: TextLabel
		local recipe = item and Recipes.byId[item.recipeId]
		local hasArt = recipe ~= nil and Artwork.icon(Images, recipe.effect) ~= nil
		local back = slotBacks[slot]
		back.Image = (
			if i == 1 and item
				then Images.HeldPotionSelected or Images.HeldPotionSlot
				else Images.HeldPotionSlot
		) or ""
		slotArt[slot]:Set(
			if item and hasArt then Artwork.fromRecipe(item.recipeId, item.quality) else nil
		)
		q.Visible = not hasArt or not Images.StarGold or not Images.StarEmpty
		tier.Visible = not hasArt
		slot.BackgroundTransparency = if back.Image ~= "" then 1 else 0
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
	renderTab()
	if snap.message then
		showToast(snap.message)
	end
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
end

return PotionController
