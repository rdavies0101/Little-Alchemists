--!strict
-- Client side of selling: shows coins and sale messages, animates customer
-- patience bars and marks customers whose request matches the potion at the
-- front of your satchel. It only renders; the server decides every sale.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local SellTypes = require(ReplicatedStorage.Shared.Selling.SellTypes)

local player = Players.LocalPlayer

local SellingController = {}

local COLORS = {
	plum = Color3.fromRGB(60, 43, 58),
	gold = Color3.fromRGB(200, 155, 83),
	coin = Color3.fromRGB(245, 205, 90),
	white = Color3.fromRGB(255, 248, 232),
	good = Color3.fromRGB(143, 196, 94),
	bad = Color3.fromRGB(235, 96, 80),
	info = Color3.fromRGB(251, 231, 192),
	patienceLow = Color3.fromRGB(235, 96, 80),
}
local DESIGN_SHORT_SIDE = 400
local MIN_SCALE, MAX_SCALE = 0.85, 1.6
local TOAST_SECONDS = 3
local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local coinsLabel: TextLabel
local toastLabel: TextLabel
local toastToken = 0
local front: SellTypes.PotionItem? = nil

local function makeGui(): (ScreenGui, UIScale, UIScale)
	local gui = Instance.new("ScreenGui")
	gui.Name = "SellingHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 11

	-- Coins, top left (clear of the top recipe bar and the right-hand meters).
	local pill = Instance.new("Frame")
	pill.Name = "Coins"
	pill.AnchorPoint = Vector2.new(0, 0)
	pill.Position = UDim2.fromOffset(8, 8)
	pill.Size = UDim2.fromOffset(112, 34)
	pill.BackgroundColor3 = COLORS.plum
	pill.BackgroundTransparency = 0.1
	pill.BorderSizePixel = 0
	pill.Parent = gui
	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(1, 0)
	pillCorner.Parent = pill
	local pillStroke = Instance.new("UIStroke")
	pillStroke.Color = COLORS.gold
	pillStroke.Thickness = 2
	pillStroke.Parent = pill
	local pillScale = Instance.new("UIScale")
	pillScale.Parent = pill

	local coin = Instance.new("Frame")
	coin.Name = "Coin"
	coin.Size = UDim2.fromOffset(22, 22)
	coin.Position = UDim2.fromOffset(7, 6)
	coin.BackgroundColor3 = COLORS.coin
	coin.BorderSizePixel = 0
	coin.Parent = pill
	local coinCorner = Instance.new("UICorner")
	coinCorner.CornerRadius = UDim.new(1, 0)
	coinCorner.Parent = coin

	coinsLabel = Instance.new("TextLabel")
	coinsLabel.Name = "Amount"
	coinsLabel.BackgroundTransparency = 1
	coinsLabel.Position = UDim2.fromOffset(34, 2)
	coinsLabel.Size = UDim2.fromOffset(72, 30)
	coinsLabel.Font = Enum.Font.FredokaOne
	coinsLabel.TextSize = 20
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Left
	coinsLabel.TextColor3 = COLORS.white
	coinsLabel.Text = "0"
	coinsLabel.Parent = pill

	-- Sale messages, upper middle (below the recipe bar), never blocking taps.
	toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "Toast"
	toastLabel.AnchorPoint = Vector2.new(0.5, 0)
	toastLabel.Position = UDim2.new(0.5, 0, 0, 96)
	toastLabel.Size = UDim2.fromOffset(340, 44)
	toastLabel.BackgroundColor3 = COLORS.plum
	toastLabel.BackgroundTransparency = 1
	toastLabel.TextTransparency = 1
	toastLabel.BorderSizePixel = 0
	toastLabel.Font = Enum.Font.FredokaOne
	toastLabel.TextSize = 17
	toastLabel.TextWrapped = true
	toastLabel.TextColor3 = COLORS.info
	toastLabel.Active = false
	toastLabel.Parent = gui
	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(0, 12)
	toastCorner.Parent = toastLabel
	local toastPad = Instance.new("UIPadding")
	toastPad.PaddingLeft = UDim.new(0, 10)
	toastPad.PaddingRight = UDim.new(0, 10)
	toastPad.Parent = toastLabel
	local toastScale = Instance.new("UIScale")
	toastScale.Parent = toastLabel

	gui.Parent = player:WaitForChild("PlayerGui")
	return gui, pillScale, toastScale
end

local function showToast(text: string, tone: SellTypes.ToastTone)
	toastToken += 1
	local token = toastToken
	toastLabel.Text = text
	toastLabel.TextColor3 = if tone == "good"
		then COLORS.good
		elseif tone == "bad" then COLORS.bad
		else COLORS.info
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

local function isView(value: unknown): boolean
	return typeof(value) == "table" and typeof((value :: any).coins) == "number"
end

local function onState(kind: unknown, a: unknown, b: unknown)
	if kind == "state" and isView(a) then
		local view = a :: SellTypes.SellView
		coinsLabel.Text = tostring(math.floor(view.coins))
		front = view.front
	elseif kind == "toast" and typeof(a) == "string" then
		local tone: SellTypes.ToastTone = if b == "good"
			then "good"
			elseif b == "bad" then "bad"
			else "info"
		showToast(a, tone)
	end
end

-- Will this customer take the potion at the front of my satchel, and at the
-- quality they asked for? (Display only; the server decides.)
type Match = "yes" | "partly" | "no"

local function matchKind(model: Model): Match
	local item = front
	if not item then
		return "no"
	end
	-- Any tier of the asked-for effect sells.
	local effect = model:GetAttribute("Effect")
	local minQuality = model:GetAttribute("MinQuality")
	local recipe = Recipes.byId[item.recipeId]
	if recipe and recipe.effect == effect then
		if typeof(minQuality) == "number" and item.quality < minQuality then
			return "partly"
		end
		return "yes"
	end
	return "no"
end

local function updateCustomers(folder: Instance)
	local now = Workspace:GetServerTimeNow()
	for _, model in folder:GetChildren() do
		if not model:IsA("Model") then
			continue
		end
		local body = model:FindFirstChild("Body")
		local head = model:FindFirstChild("Head")
		local gui = head and head:FindFirstChild("Request")
		local card = gui and gui:FindFirstChild("Card")
		if not body or not card or not card:IsA("Frame") then
			continue
		end
		card.Visible = model:GetAttribute("State") == "waiting"

		local track = card:FindFirstChild("Patience")
		local fill = track and track:FindFirstChild("Fill")
		local leavesAt = model:GetAttribute("LeavesAt")
		local patience = model:GetAttribute("Patience")
		if
			fill
			and fill:IsA("Frame")
			and typeof(leavesAt) == "number"
			and typeof(patience) == "number"
		then
			local left = math.clamp((leavesAt - now) / math.max(patience, 1), 0, 1)
			fill.Size = UDim2.fromScale(left, 1)
			fill.BackgroundColor3 = if left < 0.3 then COLORS.patienceLow else COLORS.good
		end

		local outline = card:FindFirstChild("Outline")
		local match = matchKind(model)
		if outline and outline:IsA("UIStroke") then
			outline.Thickness = if match == "yes" then 4 else 2
			if match == "yes" then
				outline.Color = COLORS.good
			end
		end
		local prompt = body:FindFirstChild("Sell")
		if prompt and prompt:IsA("ProximityPrompt") then
			local item = front
			local recipe = item and Recipes.byId[item.recipeId]
			if not item then
				prompt.ActionText = "Satchel empty"
			elseif match == "no" then
				prompt.ActionText = "Wrong potion"
			else
				prompt.ActionText = `Sell {if recipe then recipe.name else "potion"}`
			end
		end
	end
end

function SellingController.start()
	local gui, pillScale, toastScale = makeGui()
	local function rescale()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local size = camera.ViewportSize
		local s = math.clamp(math.min(size.X, size.Y) / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
		pillScale.Scale = s
		toastScale.Scale = s
	end
	rescale()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end
	gui.Enabled = true

	Net.waitFor("SellState").OnClientEvent:Connect(onState)

	local folder = Workspace:WaitForChild("Customers")
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < 0.1 then
			return
		end
		accumulator = 0
		updateCustomers(folder)
	end)
end

return SellingController
