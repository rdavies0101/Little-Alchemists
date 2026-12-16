--!strict
-- Town deliveries and VIPs: the slow pace of selling (the hub is the fast one).
--
-- Deliveries: landmarks post bulk orders on a board in the hub. A player takes
-- up to Config.Deliveries.MaxActive, loads the satchel and walks them out. At a
-- landmark, hand-in takes every matching potion at once (any order, any tier of
-- the effect). Each further landmark on one trip pays more, plus gold for the
-- straight-line distance from the last stop; finishing an order adds a bonus.
-- A trip ends when the player is back in the hub.
--
-- VIPs: every few minutes one appears at an outer landmark (weighted towards
-- players out on deliveries) with a server-wide announcement. The first player
-- to hand them a high-quality potion of the effect they want wins; anyone else
-- who reaches them before they leave gets a small thank-you.
--
-- Orders are session-only for now (not saved).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local DeliveryRules = require(ReplicatedStorage.Shared.Delivery.DeliveryRules)
local DeliveryTypes = require(ReplicatedStorage.Shared.Delivery.DeliveryTypes)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local SaleRules = require(ReplicatedStorage.Shared.Selling.SaleRules)
local SellTypes = require(ReplicatedStorage.Shared.Selling.SellTypes)

local DataService = require(script.Parent.DataService)
local DayCycleService = require(script.Parent.DayCycleService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RequestService = require(script.Parent.RequestService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

type Order = DeliveryTypes.Order
type Landmark = { id: string, name: string, area: string, position: Vector3, marker: BasePart }

type PlayerState = {
	boards: { [string]: { day: number, offers: { Order } } }, -- by board id
	openBoard: string, -- "hub" or a landmark id: the board last opened
	active: { Order },
	tripStops: number,
	lastStop: Vector3?, -- where the trip's last hand-in was (nil = from the hub)
	ingredientDay: number,
	ingredientCount: number,
}

type Vip = {
	id: number,
	effect: string,
	landmark: Landmark,
	model: Model,
	leavesAt: number, -- os.clock()
	leavesAtServer: number,
	served: boolean,
	thanked: { [Player]: boolean },
}

local DeliveryService = {}

local CFG = Config.Deliveries
local VIP = Config.Vip
local SELL = Config.Selling
local MAX_VERTICAL_REACH = 10
local HUB_BOARD = "hub"

local rng = Random.new()
local landmarks: { Landmark } = {}
local landmarksById: { [string]: Landmark } = {}
local states: { [Player]: PlayerState } = {}
local nextOrderId = 0
local nextVipId = 0
local vip: Vip? = nil
local stateRemote: RemoteEvent
local recipeEffect: { [string]: string } = {}
local sellableEffects: { string } = {}
local folder: Folder

-- Pricing a delivered dose: a sale to a plain customer (x1), no combo.
local PLAIN_CUSTOMER: SellTypes.CustomerType = {
	id = "delivery",
	name = "Delivery",
	weight = 0,
	patience = 0,
	leavesWhenImpatient = false,
	priceMultiplier = 1,
	qualityWishes = {},
	ingredientChance = 0,
	ingredientIds = {},
	color = Color3.new(1, 1, 1),
}
local VIP_CUSTOMER: SellTypes.CustomerType = table.clone(PLAIN_CUSTOMER)
VIP_CUSTOMER.priceMultiplier = VIP.PriceMultiplier

local PRICE_RULES: SellTypes.PriceRules = {
	BasePrice = SELL.BasePrice,
	RecipeEffect = recipeEffect,
	QualityBase = SELL.QualityBase,
	QualityBonusAtMax = SELL.QualityBonusAtMax,
	MaxGoldPerSale = SELL.MaxGoldPerSale,
}
local VIP_RULES: SellTypes.PriceRules = table.clone(PRICE_RULES)
VIP_RULES.MaxGoldPerSale = VIP.MaxGold

-- Helpers ---------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function within(player: Player, position: Vector3, range: number): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local delta = root.Position - position
	return Vector2.new(delta.X, delta.Z).Magnitude <= range
		and math.abs(delta.Y) <= MAX_VERTICAL_REACH
end

local function hubCenter(): Vector3
	return Config.Camps.HubCenter
end

local function inHub(position: Vector3): boolean
	local delta = position - hubCenter()
	return Vector2.new(delta.X, delta.Z).Magnitude <= CFG.HubRadius
end

local function today(): number
	local _, day = DayCycleService.now()
	return day
end

local function prettyName(raw: string): string
	local words = {}
	for word in string.gmatch((string.gsub(raw, "[_%-]", " ")), "%S+") do
		table.insert(words, string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2))
	end
	return table.concat(words, " ")
end

local function linesText(order: Order): string
	local parts = {}
	for _, line in order.lines do
		table.insert(parts, `{line.count} {Effects.name(line.effect)}`)
	end
	return table.concat(parts, " + ")
end

-- State -----------------------------------------------------------------------

local function stateOf(player: Player): PlayerState
	local state = states[player]
	if not state then
		state = {
			boards = {},
			openBoard = HUB_BOARD,
			active = {},
			tripStops = 0,
			lastStop = nil,
			ingredientDay = 0,
			ingredientCount = 0,
		}
		states[player] = state
	end
	return state
end

local function newOrder(): Order?
	if #landmarks == 0 or #sellableEffects == 0 then
		return nil
	end
	nextOrderId += 1
	local landmark = landmarks[rng:NextInteger(1, #landmarks)]
	local order = DeliveryRules.makeOrder(
		nextOrderId,
		landmark,
		sellableEffects,
		rng:NextInteger(CFG.Doses[1], CFG.Doses[2]),
		today(),
		rng:NextNumber(),
		rng:NextNumber(),
		rng:NextNumber()
	)
	order.person = CFG.People[rng:NextInteger(1, #CFG.People)]
	return order
end

-- The orders a board offers this player: the hub board posts orders for any
-- landmark, a landmark's board posts orders for the other landmarks (so trips
-- can chain). Each board refreshes every in-game day; taken orders never
-- expire (distance is the only limit).
local function offersFor(state: PlayerState, boardId: string): { Order }
	local day = today()
	local board = state.boards[boardId]
	local offers: { Order }
	if board and board.day == day then
		offers = board.offers
	else
		offers = {}
		state.boards[boardId] = { day = day, offers = offers }
	end
	local tries = 0
	while #offers < CFG.OffersShown and tries < 20 do
		tries += 1
		local order = newOrder()
		if not order then
			break
		end
		if order.landmarkId ~= boardId then
			table.insert(offers, order)
		end
	end
	return offers
end

local function vipView(): DeliveryTypes.VipView?
	local current = vip
	if not current then
		return nil
	end
	return {
		id = current.id,
		effect = current.effect,
		minQuality = VIP.MinQuality,
		position = current.landmark.position,
		landmarkName = current.landmark.name,
		leavesAt = current.leavesAtServer,
		served = current.served,
	}
end

-- Where a board stands, how close you must be, and what it is called.
local function boardSpot(boardId: string): (Vector3?, number, string)
	if boardId == HUB_BOARD then
		return hubCenter() + CFG.BoardOffset, CFG.BoardRange + 4, "Hub delivery board"
	end
	local landmark = landmarksById[boardId]
	if not landmark then
		return nil, 0, ""
	end
	return landmark.position, CFG.DeliverRange + 4, `{landmark.name} notice board`
end

local function send(player: Player, open: boolean?)
	if player.Parent ~= Players then
		return
	end
	local state = stateOf(player)
	local views: { DeliveryTypes.LandmarkView } = {}
	for _, landmark in landmarks do
		table.insert(views, {
			id = landmark.id,
			name = landmark.name,
			area = landmark.area,
			position = landmark.position,
		})
	end
	local _, _, boardName = boardSpot(state.openBoard)
	local view: DeliveryTypes.DeliveryView = {
		offers = offersFor(state, state.openBoard),
		boardName = boardName,
		open = open == true,
		active = state.active,
		maxActive = CFG.MaxActive,
		landmarks = views,
		tripStops = state.tripStops,
		vip = vipView(),
	}
	stateRemote:FireClient(player, "state", view)
end

-- Where the hub notice board stands (the guided first order points players to it).
function DeliveryService.boardPosition(): Vector3
	return hubCenter() + CFG.BoardOffset
end

local function sendAll()
	for _, player in Players:GetPlayers() do
		send(player)
	end
end

-- A board's prompt was used: show this player that board's orders.
local function openBoard(player: Player, boardId: string)
	local at, range = boardSpot(boardId)
	if not at or not within(player, at, range) then
		return
	end
	stateOf(player).openBoard = boardId
	if RequestService.enabled() then
		-- District requests replace the landmark order boards: open the town map.
		RequestService.open(player)
		return
	end
	send(player, true)
end

local function toast(player: Player, text: string)
	stateRemote:FireClient(player, "toast", text)
end

local function announce(text: string)
	stateRemote:FireAllClients("announce", text)
end

local function giveIngredient(player: Player, state: PlayerState, ids: { string }): string?
	local day = today()
	if state.ingredientDay ~= day then
		state.ingredientDay = day
		state.ingredientCount = 0
	end
	if state.ingredientCount >= CFG.MaxIngredientRewardsPerDay or #ids == 0 then
		return nil
	end
	local id = ids[rng:NextInteger(1, #ids)]
	local ingredient = Ingredients.byId[id]
	if not ingredient then
		return nil
	end
	state.ingredientCount += 1
	InventoryService.give(player, id, 1)
	return ingredient.name
end

-- Landmarks -------------------------------------------------------------------

-- Group the map's customer spots into landmarks (outside the hub).
local function collectLandmarks()
	local groups: { [string]: { BasePart } } = {}
	for _, instance in CollectionService:GetTagged(SELL.SpotTag) do
		if instance:IsA("BasePart") and not inHub(instance.Position) then
			local key = instance:GetAttribute("Landmark") or instance:GetAttribute("SpotId")
			if typeof(key) == "string" and key ~= "" then
				groups[key] = groups[key] or {}
				table.insert(groups[key], instance)
			end
		end
	end
	for key, parts in groups do
		local sum = Vector3.zero
		for _, p in parts do
			sum += p.Position
		end
		local centre = sum / #parts
		-- An invisible marker carries the hand-in prompt.
		local marker: BasePart = Instance.new("Part")
		marker.Name = `Delivery_{key}`
		marker.Size = Vector3.new(1, 1, 1)
		marker.Position = centre + Vector3.new(0, 2.5, 0)
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.Transparency = 1
		marker:SetAttribute("LandmarkId", key)
		marker.Parent = folder
		local district = parts[1]:GetAttribute("District")
		local landmark: Landmark = {
			id = key,
			name = prettyName(key),
			area = if typeof(district) == "string" then prettyName(district) else "",
			position = centre,
			marker = marker,
		}
		table.insert(landmarks, landmark)
		landmarksById[key] = landmark
	end
	table.sort(landmarks, function(a, b)
		return a.id < b.id
	end)
end

-- The board in the hub (a signpost with a prompt; the client opens the panel).
local function buildBoard()
	local base = hubCenter() + CFG.BoardOffset
	local model = Instance.new("Model")
	model.Name = "DeliveryBoard"
	local function part(name: string, size: Vector3, cframe: CFrame, color: Color3)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cframe
		p.Color = color
		p.Material = Enum.Material.WoodPlanks
		p.Anchored = true
		p.Parent = model
		return p
	end
	local wood = Color3.fromRGB(120, 84, 52)
	local facing = CFrame.lookAt(base, Vector3.new(hubCenter().X, base.Y, hubCenter().Z))
	part("PostL", Vector3.new(0.5, 7, 0.5), facing * CFrame.new(-2.6, 3.5, 0), wood)
	part("PostR", Vector3.new(0.5, 7, 0.5), facing * CFrame.new(2.6, 3.5, 0), wood)
	local board = part(
		"Board",
		Vector3.new(5.6, 3.4, 0.3),
		facing * CFrame.new(0, 4.6, 0),
		Color3.fromRGB(196, 160, 110)
	)
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(150, 28)
	tag.StudsOffset = Vector3.new(0, 2.6, 0)
	tag.MaxDistance = 90
	tag.Adornee = board
	tag.Parent = model
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 20
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Text = "Delivery board"
	text.Parent = tag
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DeliveryBoard"
	prompt.ObjectText = "Delivery board"
	prompt.ActionText = "Orders"
	prompt.MaxActivationDistance = CFG.BoardRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = board
	prompt.Triggered:Connect(function(who: Player)
		openBoard(who, HUB_BOARD)
	end)
	model.Parent = folder
end

-- Hand-in -----------------------------------------------------------------------

local function handIn(player: Player, landmark: Landmark)
	if not RateLimiter.allow(player, "deliver", 2, 2) then
		return
	end
	if not within(player, landmark.position, CFG.DeliverRange) then
		-- The prompt can show from a different height than the server allows
		-- (stairs, upper streets): say so rather than doing nothing.
		toast(player, `Step closer to hand in at {landmark.name}`)
		return
	end
	local state = stateOf(player)
	local orders: { Order } = {}
	for _, order in state.active do
		if order.landmarkId == landmark.id then
			table.insert(orders, order)
		end
	end
	if #orders == 0 then
		toast(player, `No orders for {landmark.name}`)
		return
	end
	-- Which carried potions this stop can use, front of the satchel first.
	local stopIndex = state.tripStops + 1
	local multiplier = DeliveryRules.stopMultiplier(stopIndex, CFG.ExtraStopBonus)
	local delivered, gold = 0, 0
	for _, item in PotionService.satchel(player) do
		local effect = recipeEffect[item.recipeId]
		local target: Order? = nil
		for _, order in orders do
			if effect and DeliveryRules.remaining(order, effect) > 0 then
				target = order
				break
			end
		end
		if target and effect then
			local taken = PotionService.takeFromSatchel(player, item.recipeId)
			if taken then
				local outcome = SaleRules.evaluate(
					PLAIN_CUSTOMER,
					{ effect = effect, minQuality = 0 },
					taken,
					PRICE_RULES,
					1,
					1
				)
				local doseGold = math.floor(outcome.gold * multiplier + 0.5)
				DeliveryRules.deliver(target, effect)
				target.paid += doseGold
				gold += doseGold
				delivered += 1
			end
		end
	end
	if delivered == 0 then
		toast(player, `{landmark.name} wants {linesText(orders[1])}: nothing in your satchel fits`)
		return
	end
	-- Distance from the last stop (or the hub) on this trip.
	local from = state.lastStop or hubCenter()
	local distance =
		Vector2.new(landmark.position.X - from.X, landmark.position.Z - from.Z).Magnitude
	local distanceGold = DeliveryRules.distanceGold(distance, CFG.DistanceGoldPerStud)
	gold += distanceGold
	state.tripStops = stopIndex
	state.lastStop = landmark.position

	local lines = { `Delivered {delivered} to {landmark.name}` }
	if stopIndex > 1 then
		table.insert(lines, `stop {stopIndex} +{math.floor((multiplier - 1) * 100 + 0.5)}%`)
	end
	if distanceGold > 0 then
		table.insert(lines, `distance +{distanceGold}`)
	end
	for i = #state.active, 1, -1 do
		local order = state.active[i]
		if order.landmarkId == landmark.id and DeliveryRules.isComplete(order) then
			local bonus =
				DeliveryRules.completionGold(order, CFG.CompletionBonus, CFG.MixedEffectBonus)
			gold += bonus
			table.insert(lines, `order done +{bonus}`)
			table.remove(state.active, i)
			if rng:NextNumber() < CFG.IngredientChance then
				local name = giveIngredient(player, state, CFG.IngredientIds)
				if name then
					table.insert(lines, `+1 {name}`)
				end
			end
		end
	end
	DataService.addCoins(player, gold)
	table.insert(lines, `+{gold} coins`)
	toast(player, table.concat(lines, "  ·  "))
	send(player)
end

-- VIPs ----------------------------------------------------------------------------

local function removeVip()
	local current = vip
	if current then
		current.model:Destroy()
		vip = nil
		sendAll()
	end
end

local function serveVip(player: Player, current: Vip)
	if vip ~= current or not RateLimiter.allow(player, "vip", 2, 2) then
		return
	end
	if not within(player, current.landmark.position, VIP.ServeRange + 4) then
		return
	end
	if current.served then
		if current.thanked[player] then
			return
		end
		current.thanked[player] = true
		DataService.addCoins(player, VIP.ThankYouGold)
		toast(
			player,
			`The VIP was already served, but thanks for coming! +{VIP.ThankYouGold} coins`
		)
		return
	end
	-- Any carried potion of the effect at the wished quality (best first).
	local bestIndex: number? = nil
	local bestQuality = -1
	for i, item in PotionService.satchel(player) do
		if
			recipeEffect[item.recipeId] == current.effect
			and item.quality >= VIP.MinQuality
			and item.quality > bestQuality
		then
			bestIndex, bestQuality = i, item.quality
		end
	end
	if not bestIndex then
		toast(
			player,
			`The VIP wants {Effects.name(current.effect)} {QualityStars.wish(VIP.MinQuality)}`
		)
		return
	end
	local taken = PotionService.takeSatchelAt(player, bestIndex)
	if not taken then
		return
	end
	current.served = true
	local outcome = SaleRules.evaluate(
		VIP_CUSTOMER,
		{ effect = current.effect, minQuality = VIP.MinQuality },
		taken,
		VIP_RULES,
		1,
		1
	)
	local gold = outcome.gold
	DataService.addCoins(player, gold)
	local reward = `+{gold} coins`
	if rng:NextNumber() < VIP.RareIngredientChance then
		local name = giveIngredient(player, stateOf(player), VIP.IngredientIds)
		if name then
			reward ..= ` and 1 {name}`
		end
	end
	toast(player, `The VIP loved it! {reward}`)
	announce(`{player.DisplayName} served the VIP at {current.landmark.name}!`)
	current.leavesAt = math.min(current.leavesAt, os.clock() + VIP.LingerSeconds)
	current.leavesAtServer = Workspace:GetServerTimeNow() + (current.leavesAt - os.clock())
	sendAll()
end

local function buildVipModel(current: Vip): Model
	local model = Instance.new("Model")
	model.Name = `Vip_{current.id}`
	local at = current.landmark.position
	local function part(
		name: string,
		shape: Enum.PartType,
		size: Vector3,
		offset: Vector3,
		color: Color3
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = shape
		p.Size = size
		p.Position = at + offset
		p.Color = color
		p.Anchored = true
		p.Parent = model
		return p
	end
	local body = part(
		"Body",
		Enum.PartType.Block,
		Vector3.new(2, 3, 1.4),
		Vector3.new(0, 1.5, 0),
		Color3.fromRGB(120, 70, 150)
	)
	local head = part(
		"Head",
		Enum.PartType.Ball,
		Vector3.new(1.6, 1.6, 1.6),
		Vector3.new(0, 3.8, 0),
		Color3.fromRGB(240, 200, 170)
	)
	part(
		"Crown",
		Enum.PartType.Cylinder,
		Vector3.new(0.6, 1.5, 1.5),
		Vector3.new(0, 4.8, 0),
		Color3.fromRGB(240, 196, 70)
	).CFrame = CFrame.new(
		at + Vector3.new(0, 4.8, 0)
	) * CFrame.Angles(0, 0, math.rad(90))
	local sparkle = Instance.new("Sparkles")
	sparkle.SparkleColor = Color3.fromRGB(255, 220, 120)
	sparkle.Parent = head

	-- Seen from across town: who, what, where (the client adds the countdown).
	local gui = Instance.new("BillboardGui")
	gui.Name = "VipCard"
	gui.Size = UDim2.fromOffset(200, 54)
	gui.StudsOffset = Vector3.new(0, 4, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 2000
	gui.Adornee = head
	gui.Parent = model
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	text.BackgroundTransparency = 0.15
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 16
	text.TextColor3 = Color3.fromRGB(255, 220, 120)
	text.TextWrapped = true
	text.Text = `VIP wants {Effects.name(current.effect)}\n{QualityStars.wish(VIP.MinQuality)}`
	text.Parent = gui
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, 10)
	round.Parent = text

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "VipServe"
	prompt.ObjectText = "VIP"
	prompt.ActionText = "Serve"
	prompt.MaxActivationDistance = VIP.ServeRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
	prompt.Triggered:Connect(function(who: Player)
		serveVip(who, current)
	end)
	model.Parent = folder
	return model
end

-- Is this player out on deliveries (has orders and is outside the hub)?
local function delivering(player: Player): Vector3?
	local state = states[player]
	local root = rootOf(player)
	if not state or #state.active == 0 or not root or inHub(root.Position) then
		return nil
	end
	return root.Position
end

local function spawnVip()
	if vip or #landmarks == 0 or #sellableEffects == 0 then
		return
	end
	-- Weight landmarks towards players out on deliveries.
	local out: { Vector3 } = {}
	for _, player in Players:GetPlayers() do
		local at = delivering(player)
		if at then
			table.insert(out, at)
		end
	end
	local weights = {}
	for i, landmark in landmarks do
		local w = 1
		for _, at in out do
			local d = Vector2.new(at.X - landmark.position.X, at.Z - landmark.position.Z).Magnitude
			if d <= VIP.NearRadius then
				w += VIP.NearWeight
			end
		end
		weights[i] = w
	end
	local landmark = landmarks[DeliveryRules.weightedIndex(weights, rng:NextNumber())]
	nextVipId += 1
	local current: Vip = {
		id = nextVipId,
		effect = sellableEffects[rng:NextInteger(1, #sellableEffects)],
		landmark = landmark,
		model = nil :: any,
		leavesAt = os.clock() + VIP.LifetimeSeconds,
		leavesAtServer = Workspace:GetServerTimeNow() + VIP.LifetimeSeconds,
		served = false,
		thanked = {},
	}
	current.model = buildVipModel(current)
	vip = current
	announce(
		`A VIP is at {landmark.name}, wanting {Effects.name(current.effect)} {QualityStars.wish(
			VIP.MinQuality
		)}!`
	)
	sendAll()
end

-- Actions ---------------------------------------------------------------------------

local function onAction(player: Player, verb: unknown, arg: unknown)
	if typeof(verb) ~= "string" or not RateLimiter.allow(player, "deliveryAction", 4, 6) then
		return
	end
	local state = stateOf(player)
	if verb == "hello" then
		send(player)
	elseif verb == "take" then
		if typeof(arg) ~= "number" or #state.active >= CFG.MaxActive then
			return
		end
		local at, range = boardSpot(state.openBoard)
		if not at or not within(player, at, range) then
			toast(player, "Take orders at a notice board")
			return
		end
		local offers = offersFor(state, state.openBoard)
		for i, order in offers do
			if order.id == arg then
				table.remove(offers, i)
				table.insert(state.active, order)
				toast(
					player,
					`Order taken: {linesText(order)} for {order.person} at {order.landmarkName}`
				)
				break
			end
		end
		send(player)
	elseif verb == "drop" then
		if typeof(arg) ~= "number" then
			return
		end
		for i, order in state.active do
			if order.id == arg then
				table.remove(state.active, i)
				break
			end
		end
		send(player)
	end
end

-- Lifecycle -------------------------------------------------------------------------

function DeliveryService.init()
	stateRemote = Network.get("DeliveryState")
	Network.get("DeliveryAction").OnServerEvent:Connect(onAction)
	for _, recipe in Recipes.list do
		recipeEffect[recipe.id] = recipe.effect
		if SELL.BasePrice[recipe.id] and not table.find(sellableEffects, recipe.effect) then
			table.insert(sellableEffects, recipe.effect)
		end
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
	end)
end

function DeliveryService.start()
	folder = Instance.new("Folder")
	folder.Name = "Deliveries"
	folder.Parent = Workspace
	buildBoard()
	-- Wait for the map to tag its spots (as CustomerService does).
	task.wait(2.5)
	collectLandmarks()
	if #landmarks == 0 then
		warn("[Deliveries] no landmarks found (CustomerSpot markers outside the hub)")
	end
	-- With district requests on, the map and its spot prompts replace these.
	local promptLandmarks: { Landmark } = if RequestService.enabled() then {} else landmarks
	for _, landmark in promptLandmarks do
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "Deliver"
		prompt.ObjectText = landmark.name
		prompt.ActionText = "Deliver"
		prompt.MaxActivationDistance = CFG.DeliverRange
		prompt.RequiresLineOfSight = false
		prompt.Enabled = true -- each client shows it only where it has orders
		prompt.Parent = landmark.marker
		prompt.Triggered:Connect(function(who: Player)
			handIn(who, landmark)
		end)
		-- Each landmark also posts orders for the others, so trips chain.
		local notice = Instance.new("ProximityPrompt")
		notice.Name = "LandmarkBoard"
		notice.ObjectText = `{landmark.name} notice board`
		notice.ActionText = "Orders"
		notice.MaxActivationDistance = CFG.DeliverRange
		notice.RequiresLineOfSight = false
		notice.UIOffset = Vector2.new(0, 60)
		notice.Parent = landmark.marker
		notice.Triggered:Connect(function(who: Player)
			openBoard(who, landmark.id)
		end)
	end
	Players.PlayerAdded:Connect(function(player: Player)
		task.delay(1, send, player)
	end)
	sendAll()

	local nextVipAt = os.clock() + VIP.FirstSpawnSeconds
	local lastDay = today()
	while true do
		task.wait(1)
		local now = os.clock()
		-- Back in the hub ends a trip.
		for player, state in states do
			local root = rootOf(player)
			if state.tripStops > 0 and root and inHub(root.Position) then
				state.tripStops = 0
				state.lastStop = nil
				send(player)
			end
		end
		local current = vip
		if current and now >= current.leavesAt then
			if not current.served then
				announce(`The VIP at {current.landmark.name} has left`)
			end
			removeVip()
			nextVipAt = now + rng:NextNumber(VIP.SpawnEverySeconds[1], VIP.SpawnEverySeconds[2])
		elseif VIP.Enabled and not current and now >= nextVipAt then
			spawnVip()
		end
		local day = today()
		if day ~= lastDay then
			lastDay = day
			sendAll() -- new orders on the board, yesterday's expire
		end
	end
end

return DeliveryService
