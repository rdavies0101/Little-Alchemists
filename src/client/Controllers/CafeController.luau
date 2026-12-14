--!strict
-- Client side of the Cafe loop (server/Systems/CafeService). Shows one card
-- per pot along the bottom of the screen while you are in the cafe:
--   empty    -> tap to pick ONE ingredient
--   brewing  -> countdown bar
--   ready    -> tap to enhance
--   enhancing-> a marker sweeps the bar; tap while it is in the green zone
--   waiting  -> enhanced, waiting for a free counter seat
-- It only renders and sends verbs; the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CafeRules = require(ReplicatedStorage.Shared.Cafe.CafeRules)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local CafeController = {}

type StockEntry = {
	id: string,
	name: string,
	color: Color3,
	count: number,
	brewSeconds: number,
	rarity: string,
}
type PotView = {
	state: string,
	ingredientId: string?,
	remaining: number?,
	total: number?,
	ago: number?,
	target: number?,
}
type Snapshot = {
	inCafe: boolean,
	station: number,
	pots: { PotView },
	stock: { StockEntry },
	seated: number,
	seats: number,
	coins: number,
	sweepSeconds: number,
	zoneWidth: number,
}

local PLUM = Color3.fromRGB(60, 43, 58)
local GOLD = Color3.fromRGB(200, 155, 83)
local CREAM = Color3.fromRGB(255, 248, 232)
local GREEN = Color3.fromRGB(143, 196, 94)

local actionRemote: RemoteEvent
local gui: ScreenGui
local root: Frame
local cardsFrame: Frame
local pickerFrame: Frame
local infoLabel: TextLabel
local noticeLabel: TextLabel
local snapshot: Snapshot? = nil
local receivedAt = 0
local pickingPot: number? = nil
local noticeToken = 0

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function text(parent: Instance, content: string, size: number, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Text = content
	label.Font = Enum.Font.FredokaOne
	label.TextSize = size
	label.TextColor3 = color or CREAM
	label.Parent = parent
	return label
end

local function notice(message: string)
	noticeToken += 1
	local token = noticeToken
	noticeLabel.Text = message
	noticeLabel.Visible = true
	task.delay(3, function()
		if token == noticeToken then
			noticeLabel.Visible = false
		end
	end)
end

local function send(verb: string, potIndex: number, extra: string?)
	actionRemote:FireServer(verb, potIndex, extra)
end

local function stockEntry(id: string?): StockEntry?
	local snap = snapshot
	if not snap or not id then
		return nil
	end
	for _, entry in snap.stock do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

-- One card ---------------------------------------------------------------------

type Card = {
	frame: TextButton,
	title: TextLabel,
	sub: TextLabel,
	bar: Frame,
	fill: Frame,
	zone: Frame,
	marker: Frame,
}
local cards: { Card } = {}

local function makeCard(index: number): Card
	local frame = Instance.new("TextButton")
	frame.Name = `Pot{index}`
	frame.Size = UDim2.new(0.32, -6, 1, 0)
	frame.AutoButtonColor = false
	frame.Text = ""
	frame.BackgroundColor3 = PLUM
	frame.BackgroundTransparency = 0.05
	frame.LayoutOrder = index
	frame.Parent = cardsFrame
	corner(frame, 14)
	stroke(frame, GOLD, 2)

	local title = text(frame, "", 20)
	title.Size = UDim2.new(1, -12, 0, 30)
	title.Position = UDim2.fromOffset(6, 6)
	local sub = text(frame, "", 15)
	sub.Size = UDim2.new(1, -12, 0, 24)
	sub.Position = UDim2.fromOffset(6, 36)

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, -20, 0, 22)
	bar.Position = UDim2.new(0, 10, 1, -34)
	bar.BackgroundColor3 = Color3.fromRGB(35, 25, 38)
	bar.BorderSizePixel = 0
	bar.Parent = frame
	corner(bar, 11)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = GOLD
	fill.BorderSizePixel = 0
	fill.Parent = bar
	corner(fill, 11)

	local zone = Instance.new("Frame")
	zone.BackgroundColor3 = GREEN
	zone.BorderSizePixel = 0
	zone.Size = UDim2.fromScale(0.2, 1)
	zone.Visible = false
	zone.Parent = bar

	local marker = Instance.new("Frame")
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Size = UDim2.new(0, 8, 1, 10)
	marker.BackgroundColor3 = CREAM
	marker.BorderSizePixel = 0
	marker.Visible = false
	marker.ZIndex = 3
	marker.Parent = bar
	corner(marker, 4)

	frame.Activated:Connect(function()
		local snap = snapshot
		local pot = snap and snap.pots[index]
		if not pot then
			return
		end
		if pot.state == "empty" then
			pickingPot = if pickingPot == index then nil else index
		elseif pot.state == "ready" then
			send("enhance", index)
		elseif pot.state == "enhancing" then
			send("tap", index)
		end
	end)
	return {
		frame = frame,
		title = title,
		sub = sub,
		bar = bar,
		fill = fill,
		zone = zone,
		marker = marker,
	}
end

local function rebuildPicker()
	for _, child in pickerFrame:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	local snap = snapshot
	local potIndex = pickingPot
	pickerFrame.Visible = snap ~= nil and potIndex ~= nil
	if not snap or not potIndex then
		return
	end
	for order, entry in snap.stock do
		local button = Instance.new("TextButton")
		button.LayoutOrder = order
		button.Size = UDim2.fromOffset(112, 62)
		button.BackgroundColor3 = entry.color
		button.AutoButtonColor = entry.count > 0
		button.BackgroundTransparency = if entry.count > 0 then 0 else 0.7
		button.Font = Enum.Font.FredokaOne
		button.TextSize = 16
		button.TextColor3 = PLUM
		button.Text = `{entry.name}\nx{entry.count}  ·  {entry.brewSeconds}s`
		button.Parent = pickerFrame
		corner(button, 12)
		stroke(button, PLUM, 2)
		button.Activated:Connect(function()
			if entry.count <= 0 then
				notice(`No {entry.name} left. Gather or buy more!`)
				return
			end
			send("start", potIndex, entry.id)
			pickingPot = nil
			rebuildPicker()
		end)
	end
end

-- Rendering --------------------------------------------------------------------

local function render()
	local snap = snapshot
	if not snap then
		return
	end
	root.Visible = snap.inCafe
	if not snap.inCafe then
		return
	end
	infoLabel.Text =
		`Station {snap.station}   Customers {snap.seated}/{snap.seats}   Coins {snap.coins}`
	local sinceReceived = os.clock() - receivedAt
	for index, card in cards do
		local pot = snap.pots[index]
		if not pot then
			card.frame.Visible = false
			continue
		end
		card.frame.Visible = true
		card.zone.Visible = false
		card.marker.Visible = false
		card.fill.Size = UDim2.fromScale(0, 1)
		local entry = stockEntry(pot.ingredientId)
		if pot.state == "empty" then
			card.title.Text = "Empty pot"
			card.sub.Text = "Tap to add an ingredient"
		elseif pot.state == "brewing" then
			local remaining = math.max(0, (pot.remaining or 0) - sinceReceived)
			local total = math.max(pot.total or 1, 0.1)
			card.title.Text = if entry then entry.name else "Brewing"
			card.sub.Text = `Brewing... {math.ceil(remaining)}s`
			card.fill.Size = UDim2.fromScale(1 - remaining / total, 1)
			card.fill.BackgroundColor3 = if entry then entry.color else GOLD
		elseif pot.state == "ready" then
			card.title.Text = "READY!"
			card.sub.Text = "Tap to enhance"
			card.fill.Size = UDim2.fromScale(1, 1)
			card.fill.BackgroundColor3 = GREEN
		elseif pot.state == "enhancing" then
			card.title.Text = "TAP in the green!"
			card.sub.Text = ""
			local cursor = CafeRules.cursorAt((pot.ago or 0) + sinceReceived, snap.sweepSeconds)
			local target = pot.target or 0.5
			card.zone.Visible = true
			card.zone.Size = UDim2.fromScale(snap.zoneWidth, 1)
			card.zone.Position = UDim2.fromScale(target - snap.zoneWidth / 2, 0)
			card.marker.Visible = true
			card.marker.Position = UDim2.fromScale(cursor, 0.5)
		else
			card.title.Text = "Enhanced"
			card.sub.Text = "Waiting for a free seat..."
		end
	end
end

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "CafeHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")

	root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	root.Parent = gui

	infoLabel = text(root, "", 20)
	infoLabel.AnchorPoint = Vector2.new(0.5, 0)
	infoLabel.Position = UDim2.new(0.5, 0, 0, 8)
	infoLabel.Size = UDim2.fromOffset(460, 34)
	infoLabel.BackgroundColor3 = PLUM
	infoLabel.BackgroundTransparency = 0.1
	corner(infoLabel, 17)
	stroke(infoLabel, GOLD, 2)

	noticeLabel = text(root, "", 22, Color3.fromRGB(251, 231, 192))
	noticeLabel.AnchorPoint = Vector2.new(0.5, 0)
	noticeLabel.Position = UDim2.new(0.5, 0, 0, 52)
	noticeLabel.Size = UDim2.fromOffset(520, 36)
	noticeLabel.TextStrokeTransparency = 0.4
	noticeLabel.Visible = false

	cardsFrame = Instance.new("Frame")
	cardsFrame.AnchorPoint = Vector2.new(0.5, 1)
	cardsFrame.Position = UDim2.new(0.5, 0, 1, -10)
	cardsFrame.Size = UDim2.new(0.9, 0, 0, 104)
	cardsFrame.BackgroundTransparency = 1
	cardsFrame.Parent = root
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = cardsFrame

	pickerFrame = Instance.new("Frame")
	pickerFrame.AnchorPoint = Vector2.new(0.5, 1)
	pickerFrame.Position = UDim2.new(0.5, 0, 1, -122)
	pickerFrame.Size = UDim2.new(0.9, 0, 0, 70)
	pickerFrame.BackgroundTransparency = 1
	pickerFrame.Visible = false
	pickerFrame.Parent = root
	local pickerLayout = Instance.new("UIListLayout")
	pickerLayout.FillDirection = Enum.FillDirection.Horizontal
	pickerLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	pickerLayout.Padding = UDim.new(0, 6)
	pickerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	pickerLayout.Parent = pickerFrame
end

function CafeController.init()
	actionRemote = Net.waitFor("CafeAction")
end

function CafeController.start()
	local stateRemote = Net.waitFor("CafeState")
	buildGui()
	for index = 1, 3 do
		table.insert(cards, makeCard(index))
	end
	stateRemote.OnClientEvent:Connect(function(kind: unknown, payload: unknown)
		if kind == "notice" and typeof(payload) == "string" then
			notice(payload)
		elseif kind == "state" and typeof(payload) == "table" then
			snapshot = payload :: any
			receivedAt = os.clock()
			rebuildPicker()
		end
	end)
	RunService.RenderStepped:Connect(render)
end

return CafeController
