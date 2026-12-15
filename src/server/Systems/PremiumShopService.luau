--!strict
-- Premium cosmetics shop (Config.PremiumShop). COSMETICS ONLY: robe colours now,
-- camp trims as labelled placeholders. No gameplay effect, no random items.
--
-- TestMode (default): nothing is charged. Only Studio, the place owner or
-- Config.Debug.AllowedUserIds can open the shop and "buy"; the buy grants the
-- item and it is saved in the profile (premiumOwned). With TestMode = false the
-- buy prompts the item's developer product (ProductId) and ProcessReceipt
-- grants it after Roblox confirms the payment.
-- Every action is re-checked here: standing at the stall, rate limit, known id.

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local RobeService: { choose: (Player, string) -> boolean } = (require :: any)(
	script.Parent.RobeService
)
local DebugAccess = require(script.Parent.Parent.Lib.DebugAccess)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local ShopSpots = require(script.Parent.Parent.Lib.ShopSpots)

local PremiumShopService = {}

local CFG = Config.PremiumShop
local MAX_VERTICAL_REACH = 8
local RANGE_SLACK = 3

local itemsById: { [string]: Types.PremiumItem } = {}
local itemsByProduct: { [number]: Types.PremiumItem } = {}
for _, item in CFG.Items do
	itemsById[item.id] = item
	if item.productId > 0 then
		itemsByProduct[item.productId] = item
	end
end

local remote: RemoteEvent
local stallPosition: Vector3? = nil

local function inReach(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local at = stallPosition
	if not at or not root or not root:IsA("BasePart") then
		return false
	end
	local offset = root.Position - at
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= CFG.InteractRange + RANGE_SLACK
		and math.abs(offset.Y) <= MAX_VERTICAL_REACH
end

-- Test mode is for allow-listed people only; live mode is for everyone.
local function mayUse(player: Player): boolean
	return not CFG.TestMode or DebugAccess.allowed(player)
end

local function sendView(player: Player, message: string?)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local equipped = player:GetAttribute("RobeColour")
	local rows = {}
	for _, item in CFG.Items do
		table.insert(rows, {
			id = item.id,
			kind = item.kind,
			name = item.name,
			hex = item.hex,
			robux = item.robux,
			owned = profile.premiumOwned[item.id] == true,
			equipped = item.kind == "robe" and equipped == item.id,
			placeholder = item.kind ~= "robe",
		})
	end
	remote:FireClient(player, "view", {
		testMode = CFG.TestMode,
		items = rows,
		message = message,
	})
end

local function grant(player: Player, item: Types.PremiumItem): boolean
	local profile = DataService.get(player)
	if not profile then
		return false
	end
	profile.premiumOwned[item.id] = true
	return true
end

local function onAction(player: Player, verb: unknown, id: unknown)
	if typeof(verb) ~= "string" then
		return
	end
	if not inReach(player) or not RateLimiter.allow(player, "premiumShop", CFG.Rate, CFG.Burst) then
		return
	end
	if not mayUse(player) then
		return
	end
	if verb == "refresh" then
		sendView(player, nil)
		return
	end
	if typeof(id) ~= "string" or #id > 40 then
		return
	end
	local item = itemsById[id]
	local profile = DataService.get(player)
	if not item or not profile then
		return
	end
	if verb == "buy" then
		if profile.premiumOwned[id] then
			sendView(player, "You already own that.")
		elseif CFG.TestMode then
			grant(player, item)
			sendView(player, `Test buy: {item.name} added (no Robux charged).`)
		elseif item.productId > 0 then
			MarketplaceService:PromptProductPurchase(player, item.productId)
		else
			sendView(player, "Not for sale yet.")
		end
	elseif verb == "equip" then
		if item.kind == "robe" and profile.premiumOwned[id] and RobeService.choose(player, id) then
			sendView(player, `{item.name} on.`)
		elseif item.kind ~= "robe" then
			sendView(player, "Placeholder item: no look yet.")
		end
	end
end

-- Developer product receipts (live mode). Granting is idempotent per item.
local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local item = itemsByProduct[info.ProductId]
	local player = game:GetService("Players"):GetPlayerByUserId(info.PlayerId)
	if not item or CFG.TestMode then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not player or not grant(player, item) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	sendView(player, `{item.name} is yours!`)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function buildStall(position: Vector3)
	local center = Config.Camps.HubCenter
	local outward = Vector3.new(position.X - center.X, 0, position.Z - center.Z)
	local facing = if outward.Magnitude > 0.01 then outward.Unit else Vector3.new(0, 0, 1)
	local base = CFrame.lookAt(position, position + facing)
	local model = Instance.new("Model")
	model.Name = "PremiumShop"

	local function part(
		name: string,
		size: Vector3,
		cframe: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cframe
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end
	local counter = part(
		"Counter",
		Vector3.new(8, 3, 2.5),
		base * CFrame.new(0, 1.5, 0),
		Color3.fromRGB(82, 52, 112),
		Enum.Material.WoodPlanks
	)
	for side = -1, 1, 2 do
		part(
			"Post",
			Vector3.new(0.6, 7, 0.6),
			base * CFrame.new(side * 3.7, 3.5, 1),
			Color3.fromRGB(82, 52, 112),
			Enum.Material.Wood
		)
	end
	part(
		"Awning",
		Vector3.new(9, 0.4, 4),
		base * CFrame.new(0, 7.2, 0) * CFrame.Angles(math.rad(-12), 0, 0),
		Color3.fromRGB(232, 185, 35),
		Enum.Material.Fabric
	)
	local gem = part(
		"Gem",
		Vector3.new(1.2, 1.2, 1.2),
		base * CFrame.new(0, 4, 0) * CFrame.Angles(0.6, 0.6, 0),
		Color3.fromRGB(154, 220, 242),
		Enum.Material.Neon
	)
	gem.CanCollide = false

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(190, 36)
	sign.StudsOffset = Vector3.new(0, 5.5, 0)
	sign.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(251, 231, 192)
	label.TextStrokeTransparency = 0.3
	label.Text = if CFG.TestMode then "Premium Shop (test)" else "Premium Shop"
	label.Parent = sign
	sign.Parent = counter

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PremiumShop"
	prompt.ActionText = "Browse"
	prompt.ObjectText = "Premium Shop"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = CFG.InteractRange
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.Parent = counter
	prompt.Triggered:Connect(function(player: Player)
		if not inReach(player) or not RateLimiter.allow(player, "premiumOpen", 2, 3) then
			return
		end
		if mayUse(player) then
			sendView(player, nil)
		else
			remote:FireClient(player, "closed")
		end
	end)

	model.PrimaryPart = counter
	model.Parent = Workspace
	stallPosition = counter.Position
end

function PremiumShopService.init()
	remote = Network.get("PremiumShop")
	remote.OnServerEvent:Connect(onAction)
	MarketplaceService.ProcessReceipt = processReceipt
end

function PremiumShopService.start()
	-- Test row by camp 1 when the layout switch is on; otherwise a spot on the
	-- hub walk between the upgrade station (0 deg) and the wholesaler (210 deg).
	local spot = ShopSpots.override("PremiumShop")
	if spot then
		buildStall(spot)
		return
	end
	local a = math.rad(150)
	local r = Config.Wholesaler.Radius
	buildStall(Config.Camps.HubCenter + Vector3.new(math.sin(a) * r, 0, math.cos(a) * r))
end

return PremiumShopService
