--!strict
-- The wholesaler: a stall on the walk round the tower that sells common
-- ingredients for gold at fixed prices (Config.Wholesaler). The prompt opens
-- the shop on the player's screen; each buy is a "buy" EconomyAction that the
-- server re-checks: standing at the stall, rate limit, known item, daily
-- limit, cupboard space, then coins are spent before the ingredient is given
-- (no yields between, so nothing can be bought twice). No selling back, so
-- gold and ingredients cannot be cycled for profit.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local WholesalerService = {}

local CFG = Config.Wholesaler
local MAX_VERTICAL_REACH = 8
local RANGE_SLACK = 3

type Item = { id: string, price: number, dailyLimit: number }

local itemsById: { [string]: Item } = {}
for _, item in CFG.Items do
	itemsById[item.id] = item
end

local stateRemote: RemoteEvent
-- Counter positions and ranges of every stall (the wholesaler on the hub walk,
-- and the stand-in shop beside the Grand Brew cauldron). Both sell the same
-- items and share the saved daily limits.
local stalls: { { position: Vector3, range: number } } = {}

local function standPosition(): Vector3
	local a = math.rad(CFG.AngleDegrees)
	return Config.Camps.HubCenter
		+ Vector3.new(math.sin(a) * CFG.Radius, 0, math.cos(a) * CFG.Radius)
end

local function inReach(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	for _, stall in stalls do
		local offset = root.Position - stall.position
		local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if flat <= stall.range + RANGE_SLACK and math.abs(offset.Y) <= MAX_VERTICAL_REACH then
			return true
		end
	end
	return false
end

local function shopView(player: Player): Types.ShopView
	local economy = InventoryService.economyDay(player)
	local items: { Types.ShopItemView } = {}
	for _, item in CFG.Items do
		local ingredient = Ingredients.byId[item.id]
		if ingredient then
			table.insert(items, {
				id = item.id,
				name = ingredient.name,
				color = ingredient.color,
				price = item.price,
				boughtToday = if economy then economy.bought[item.id] or 0 else 0,
				dailyLimit = item.dailyLimit,
			})
		end
	end
	return { items = items }
end

local function sendShop(player: Player)
	stateRemote:FireClient(player, "shop", shopView(player))
end

local function buy(player: Player, id: string)
	local item = itemsById[id]
	if not item then
		return
	end
	local economy = InventoryService.economyDay(player)
	if not economy then
		return
	end
	local bought = economy.bought[id] or 0
	local name = InventoryService.name(id)
	if bought >= item.dailyLimit then
		InventoryService.toast(player, `Sold out of {name} for you today.`, "bad")
		return
	end
	if InventoryService.count(player, id) >= InventoryService.capacity() then
		InventoryService.toast(player, `Your cupboard is full of {name}.`, "bad")
		return
	end
	if not DataService.addCoins(player, -item.price) then
		InventoryService.toast(player, `{name} costs {item.price} coins.`, "bad")
		return
	end
	if InventoryService.add(player, id, 1) < 1 then
		-- Cannot happen (checked above, no yield), but never keep coins for nothing.
		DataService.addCoins(player, item.price)
		return
	end
	economy.bought[id] = bought + 1
	sendShop(player)
	InventoryService.toast(
		player,
		`Bought 1 {name} for {item.price} coins  ({InventoryService.count(player, id)}/{InventoryService.capacity()})`,
		"good"
	)
end

local function onAction(player: Player, verb: unknown, arg: unknown)
	if
		typeof(verb) ~= "string" or not RateLimiter.allow(player, "wholesaler", CFG.Rate, CFG.Burst)
	then
		return
	end
	if not inReach(player) then
		return
	end
	if verb == "buy" and typeof(arg) == "string" and #arg <= 40 then
		buy(player, arg)
	end
end

local function part(
	parent: Instance,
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
	p.Parent = parent
	return p
end

-- Grey-box stall: counter, two posts, an awning and a sign. The counter
-- faces away from the tower so players stand on the outer walk.
local function buildStall(
	modelName: string,
	title: string,
	position: Vector3,
	faceInward: boolean,
	range: number
): Model
	local model = Instance.new("Model")
	model.Name = modelName
	local center = Config.Camps.HubCenter
	local outward = Vector3.new(position.X - center.X, 0, position.Z - center.Z)
	local facing = if outward.Magnitude > 0.01 then outward.Unit else Vector3.new(0, 0, 1)
	if faceInward then
		-- The pit stall serves players standing between it and the cauldron.
		facing = -facing
	end
	-- base looks along `facing` (its -Z axis points outward).
	local base = CFrame.lookAt(position, position + facing)
	local wood = Color3.fromRGB(122, 86, 56)
	local counter = part(
		model,
		"Counter",
		Vector3.new(8, 3, 2.5),
		base * CFrame.new(0, 1.5, 0),
		wood,
		Enum.Material.WoodPlanks
	)
	for side = -1, 1, 2 do
		part(
			model,
			"Post",
			Vector3.new(0.6, 7, 0.6),
			base * CFrame.new(side * 3.7, 3.5, 1),
			wood,
			Enum.Material.Wood
		)
	end
	part(
		model,
		"Awning",
		Vector3.new(9, 0.4, 4),
		base * CFrame.new(0, 7.2, 0) * CFrame.Angles(math.rad(-12), 0, 0),
		Color3.fromRGB(196, 120, 70),
		Enum.Material.Fabric
	)
	-- Sacks of stock on the counter, one per item colour.
	for i, item in CFG.Items do
		local ingredient = Ingredients.byId[item.id]
		if ingredient then
			local x = (i - (#CFG.Items + 1) / 2) * 2.2
			local sack = part(
				model,
				`Sack_{item.id}`,
				Vector3.new(1.6, 1.4, 1.6),
				base * CFrame.new(x, 3.7, 0.2),
				ingredient.color,
				Enum.Material.Fabric
			)
			sack.Shape = Enum.PartType.Ball
			sack.CanCollide = false
		end
	end
	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(180, 36)
	sign.StudsOffset = Vector3.new(0, 5.5, 0)
	sign.MaxDistance = 120
	sign.AlwaysOnTop = false
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(251, 231, 192)
	text.TextStrokeTransparency = 0.3
	text.Text = title
	text.Parent = sign
	sign.Parent = counter

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Wholesaler"
	prompt.ActionText = "Shop"
	prompt.ObjectText = title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = range
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.Parent = counter
	prompt.Triggered:Connect(function(player: Player)
		if inReach(player) and RateLimiter.allow(player, "wholesaler", CFG.Rate, CFG.Burst) then
			sendShop(player)
		end
	end)

	model.PrimaryPart = counter
	table.insert(stalls, { position = counter.Position, range = range })
	model.Parent = Workspace
	return model
end

function WholesalerService.init()
	stateRemote = Network.get("EconomyState")
	Network.get("EconomyAction").OnServerEvent:Connect(onAction)
end

function WholesalerService.start()
	buildStall("Wholesaler", "Wholesaler", standPosition(), false, CFG.InteractRange)
	local grand = CFG.GrandBrewShop
	local hub = Config.Camps.HubCenter
	buildStall("GrandBrewShop", "Ingredient Shop", hub + grand.Offset, true, grand.InteractRange)
end

return WholesalerService
