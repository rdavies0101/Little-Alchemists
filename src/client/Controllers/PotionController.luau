--!strict
-- Client view of the player's own potions: the satchel strip on the left,
-- and per-player labels on the communal dispensers (only this player's stock
-- is shown; other players' totals never reach this client). Display only:
-- the server decides every pickup.

local Players = game:GetService("Players")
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
	take: ProximityPrompt?,
	putBack: ProximityPrompt?,
	label: TextLabel,
	billboard: BillboardGui,
}

local last: Types.PotionSnapshot? = nil
local views: { [Model]: DispenserView } = {}
local gui: ScreenGui
local slots: { Frame } = {}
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

local function buildHud()
	gui = Instance.new("ScreenGui")
	gui.Name = "PotionHUD"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 9

	-- Left middle: clear of the mobile joystick (bottom left) and jump (bottom right).
	local strip = Instance.new("Frame")
	strip.Name = "Satchel"
	strip.AnchorPoint = Vector2.new(0, 0.5)
	strip.Position = UDim2.new(0, 6, 0.5, 0)
	strip.Size = UDim2.fromOffset(64, 40 + 34 * Config.Satchel.Capacity + 46)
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

	for i = 1, Config.Satchel.Capacity do
		local slot = Instance.new("Frame")
		slot.Name = `Slot{i}`
		slot.Size = UDim2.fromOffset(28, 28)
		slot.AnchorPoint = Vector2.new(0.5, 0)
		slot.Position = UDim2.new(0.5, 0, 0, 38 + 34 * (i - 1))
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
		table.insert(slots, slot)
	end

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
	-- Local-only prompt changes: every player sees their own numbers.
	local take = view.take
	if take then
		take.ActionText = if count > 0 then `Take potion ({count})` else "None in stock"
	end
	local putBack = view.putBack
	if putBack then
		putBack.Enabled = carried > 0
	end
end

local function render(snap: Types.PotionSnapshot)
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
	local take = marker:WaitForChild("Take", 5)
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
		take = if take and take:IsA("ProximityPrompt") then take else nil,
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
