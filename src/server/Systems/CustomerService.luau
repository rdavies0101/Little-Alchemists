--!strict
-- Grey-box customers who buy potions. Server-owned: it spawns customers at
-- map spots, gives each a readable request, and decides every sale. Players
-- sell through the ProximityPrompt on a customer; the server re-checks who,
-- where and how often, then takes the FRONT potion of the satchel (FIFO).
-- Customers ask for an effect; any tier of it sells at that potion's price.
-- Selling in a row without shuffling the satchel builds a combo bonus.
-- Any player can serve any customer; the first valid sale wins and the
-- customer is marked served before anything else can happen.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local PotionArtwork = require(ReplicatedStorage.Shared.Ui.PotionArtwork)
local EnchantedImages = require(ReplicatedStorage.Shared.Ui.EnchantedImageIds)
local SaleRules = require(ReplicatedStorage.Shared.Selling.SaleRules)
local SellTypes = require(ReplicatedStorage.Shared.Selling.SellTypes)

local DataService = require(script.Parent.DataService)
local UpgradeService = require(script.Parent.UpgradeService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local MarketRush = require(script.Parent.Parent.Lib.MarketRush)
local CustomerLooks = require(script.Parent.Parent.Lib.CustomerLooks)

type CustomerType = SellTypes.CustomerType
type CustomerState = "arriving" | "waiting" | "served" | "leaving"

type Spot = {
	id: string,
	marker: BasePart,
	occupied: boolean,
	freeAt: number, -- os.clock() when the spot can take a new customer
	markerTransparency: number, -- restored when the customer leaves
	approach: Vector3?,
}

type Customer = {
	id: number,
	spot: Spot,
	customerType: CustomerType,
	request: SellTypes.Request,
	state: CustomerState,
	leavesAt: number, -- os.clock() when patience runs out
	arrivalStart: number,
	arrivalDuration: number,
	model: Model,
	body: BasePart,
	speech: TextLabel,
}

local CustomerService = {}

local SELL = Config.Selling
local TYPES: { CustomerType } = SELL.Types :: any
local recipeEffect: { [string]: string } = {}
for _, recipe in Recipes.list do
	recipeEffect[recipe.id] = recipe.effect
end
local PRICE_RULES: SellTypes.PriceRules = {
	BasePrice = SELL.BasePrice,
	RecipeEffect = recipeEffect,
	QualityBase = SELL.QualityBase,
	QualityBonusAtMax = SELL.QualityBonusAtMax,
	MaxGoldPerSale = SELL.MaxGoldPerSale,
}
local CROWD = Config.Testing.CustomerCrowd
-- The test crowd (Config.Testing) overrides how many customers wait and how
-- fast they come back.
local MAX_CUSTOMERS = if CROWD.Enabled then CROWD.MaxCustomers else SELL.MaxCustomers
local SPAWN_EVERY = if CROWD.Enabled then CROWD.SpawnEverySeconds else SELL.SpawnEverySeconds
local INITIAL_CUSTOMERS = if CROWD.Enabled then CROWD.MaxCustomers else SELL.InitialCustomers
local MAX_VERTICAL_REACH = 8
local GREY = Color3.fromRGB(163, 162, 165)

local rng = Random.new()
local spots: { Spot } = {}
local customers: { [number]: Customer } = {}
local nextId = 0
local nextSpawnAt = 0
local nextRushAt = 0
local nextArrivalAt = 0
local remainingRush = 0
local wave = 0
local rushCapacity = 0
local folder: Folder
local stateRemote: RemoteEvent
local effectIds: { string } = {} -- effects with at least one sellable potion

-- Combo per player: streak points, when the last sale was, its effect.
type Combo = { points: number, lastAt: number, lastEffect: string }
local combos: { [Player]: Combo } = {}

-- Helpers ------------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function potionName(recipeId: string): string
	local recipe = Recipes.byId[recipeId]
	return if recipe then recipe.name else "?"
end

-- An effect's family colour (each tier's bottle is a shade of it).
local function effectColor(effectId: string): Color3
	local effect = Effects.byId[effectId]
	return if effect then effect.color else GREY
end

-- Streak after a sale of `effect` now: +1 per sale inside the window, +NewEffect
-- points when the effect differs from the last sale's.
local function bumpCombo(player: Player, effect: string): Combo
	local cfg = SELL.Combo
	local now = os.clock()
	local combo = combos[player]
	if not combo or combo.points <= 0 or now - combo.lastAt > cfg.WindowSeconds then
		combo = { points = 1, lastAt = now, lastEffect = effect }
	else
		combo.points += if effect ~= combo.lastEffect then cfg.NewEffectPoints else 1
		combo.lastAt = now
		combo.lastEffect = effect
	end
	combos[player] = combo
	return combo
end

-- Points the next sale would be at (for its bonus), without changing anything.
local function pendingPoints(player: Player, effect: string): number
	local cfg = SELL.Combo
	local combo = combos[player]
	if not combo or combo.points <= 0 or os.clock() - combo.lastAt > cfg.WindowSeconds then
		return 1
	end
	return combo.points + (if effect ~= combo.lastEffect then cfg.NewEffectPoints else 1)
end

local function sendState(player: Player)
	if player.Parent ~= Players then
		return
	end
	local view: SellTypes.SellView = {
		coins = DataService.getCoins(player),
		front = PotionService.satchel(player)[1],
		ready = PotionService.isReady(player),
	}
	stateRemote:FireClient(player, "state", view)
end

local function toast(player: Player, text: string, tone: SellTypes.ToastTone)
	stateRemote:FireClient(player, "toast", text, tone)
end

-- Spots ----------------------------------------------------------------------------

local function addSpot(marker: BasePart, id: string, approach: Vector3?)
	for _, spot in spots do
		if spot.marker == marker then
			return
		end
	end
	table.insert(spots, {
		id = id,
		marker = marker,
		occupied = false,
		freeAt = 0,
		markerTransparency = marker.Transparency,
		approach = approach,
	})
end

local function makeMarkers(name: string, prefix: string, positions: { Vector3 })
	local markers = Instance.new("Folder")
	markers.Name = name
	for i, position in positions do
		local marker = Instance.new("Part")
		marker.Name = `{prefix}{i}`
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.Size = Vector3.new(4, 0.2, 4)
		marker.Position = position + Vector3.new(0, 0.1, 0)
		marker.Color = Color3.fromRGB(120, 110, 100)
		marker.Material = Enum.Material.SmoothPlastic
		marker:SetAttribute("SpotId", `{prefix}{i}`)
		marker.Parent = markers
		addSpot(marker, `{prefix}{i}`)
	end
	markers.Parent = Workspace
end

-- Ground under `flat` (near the hub's height), or nil when there is none or
-- something solid already stands there (a building, wall or camp).
local function groundAt(flat: Vector3): Vector3?
	local hubY = Config.Camps.HubCenter.Y
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("TestCustomerSpots") }
	local hit =
		Workspace:Raycast(Vector3.new(flat.X, hubY + 6, flat.Z), Vector3.new(0, -14, 0), params)
	if not hit then
		return nil
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { Workspace:FindFirstChild("TestCustomerSpots") }
	local blockers =
		Workspace:GetPartBoundsInRadius(hit.Position + Vector3.new(0, 3.5, 0), 2.5, overlap)
	for _, part in blockers do
		if part.CanCollide and part ~= hit.Instance then
			return nil
		end
	end
	return hit.Position
end

-- Test crowd: extra spots on the hub's outer walk and round the tower.
local function crowdPositions(): { Vector3 }
	local positions: { Vector3 } = {}
	local hub = Config.Camps.HubCenter
	local function at(degrees: number, radius: number)
		local a = math.rad(degrees)
		table.insert(positions, hub + Vector3.new(math.sin(a) * radius, 0, math.cos(a) * radius))
	end
	local count = math.max(CROWD.OuterRingCount, 0)
	for k = 0, count - 1 do
		-- Offset by half a step so no spot sits on a main road.
		at((k + 0.5) * 360 / math.max(count, 1), CROWD.OuterRingRadius)
	end
	for _, degrees in CROWD.InnerRingAngles do
		at(degrees, CROWD.InnerRingRadius)
	end
	-- The market rings (see Config.Testing.CustomerCrowd.MarketRings).
	for _, ring in CROWD.MarketRings do
		for k = 0, ring.count - 1 do
			local degrees = (k + 0.5) * 360 / ring.count
			-- Gate lanes sit at bearings 30 + 60n.
			local fromGate = math.abs((degrees - 30 + 30) % 60 - 30)
			if fromGate <= CROWD.GateClearDegrees then
				continue
			end
			local a = math.rad(degrees)
			local flat = hub + Vector3.new(math.sin(a) * ring.radius, 0, math.cos(a) * ring.radius)
			local ground = groundAt(flat)
			if ground then
				table.insert(positions, ground)
			end
		end
	end
	return positions
end

local function collectSpots()
	for i, instance in CollectionService:GetTagged(SELL.SpotTag) do
		if instance:IsA("BasePart") then
			local spotId = instance:GetAttribute("SpotId")
			addSpot(instance, if typeof(spotId) == "string" then spotId else `map{i}`)
		end
	end
	CollectionService:GetInstanceAddedSignal(SELL.SpotTag):Connect(function(instance: Instance)
		if instance:IsA("BasePart") then
			local spotId = instance:GetAttribute("SpotId")
			addSpot(instance, if typeof(spotId) == "string" then spotId else instance:GetFullName())
		end
	end)
	if CROWD.Enabled then
		makeMarkers("TestCustomerSpots", "crowd", crowdPositions())
	end
	if #spots == 0 then
		-- No map markers: plain fallback markers from Config so they can be moved.
		makeMarkers("CustomerSpots", "fallback", SELL.FallbackSpots)
	end
end

local function makeRushSpots()
	local markers = Instance.new("Folder")
	markers.Name = "RushCustomerSpots"
	for index, route in MarketRush.routes(Config.Camps.HubCenter) do
		local marker = Instance.new("Part")
		marker.Name = "Rush_" .. index
		marker.Size = Vector3.new(0.5, 0.2, 0.5)
		marker.Position = route.to + Vector3.yAxis * 0.1
		marker.Anchored = true
		marker.Transparency = 1
		marker.CanCollide = false
		marker.CanTouch = false
		marker.CanQuery = false
		marker.Parent = markers
		addSpot(marker, marker.Name, route.from)
		rushCapacity += 1
	end
	markers.Parent = Workspace
end

local function freeSpot(now: number, rush: boolean): Spot?
	local free: { Spot } = {}
	local hub = Config.Camps.HubCenter
	for _, spot in spots do
		local usable = (spot.approach ~= nil) == rush
			and not spot.occupied
			and now >= spot.freeAt
			and spot.marker.Parent ~= nil
		if usable and CROWD.Enabled then
			-- The test crowd stays around the hub.
			local d = spot.marker.Position - hub
			usable = Vector2.new(d.X, d.Z).Magnitude <= CROWD.HubRadius
		end
		if usable then
			table.insert(free, spot)
		end
	end
	if #free == 0 then
		return nil
	end
	return free[rng:NextInteger(1, #free)]
end

-- Customer model ------------------------------------------------------------------

local function part(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function textLabel(
	parent: Instance,
	name: string,
	text: string,
	y: number,
	height: number
): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Text = text
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, -12, 0, height)
	l.Position = UDim2.fromOffset(6, y)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(255, 248, 232)
	l.Parent = parent
	return l
end

-- The request card above the head: who, which potion, which quality, patience.
local function buildBillboard(
	head: BasePart,
	customerType: CustomerType,
	request: SellTypes.Request,
	rush: boolean
): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Request"
	gui.Size = UDim2.fromOffset(190, 92)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
	gui.MaxDistance = if rush then 30 else 90
	gui.Enabled = not rush
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Adornee = head

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	card.BackgroundTransparency = 0.1
	card.BorderSizePixel = 0
	card.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card
	local outline = Instance.new("UIStroke")
	outline.Name = "Outline"
	outline.Color = customerType.hat or Color3.fromRGB(200, 155, 83)
	outline.Thickness = 2
	outline.Parent = card

	local who = textLabel(card, "Who", customerType.name, 4, 18)
	who.TextColor3 = customerType.hat or Color3.fromRGB(220, 205, 180)

	local swatch = Instance.new("Frame")
	swatch.Name = "Swatch"
	swatch.Size = UDim2.fromOffset(22, 22)
	swatch.Position = UDim2.fromOffset(8, 25)
	swatch.BackgroundColor3 = effectColor(request.effect)
	swatch.BorderSizePixel = 0
	swatch.Parent = card
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = swatch
	local iconId = PotionArtwork.icon(EnchantedImages, request.effect)
	if iconId then
		swatch.BackgroundTransparency = 1
		PotionArtwork.mount(swatch, {
			assets = EnchantedImages,
			requestOnly = true,
			data = { typeId = request.effect },
		})
	end

	local want = textLabel(card, "Want", `{Effects.name(request.effect)}  ·  any tier`, 24, 22)
	want.Size = UDim2.new(1, -44, 0, 24)
	want.Position = UDim2.fromOffset(36, 24)
	want.TextXAlignment = Enum.TextXAlignment.Left

	local wish = textLabel(card, "Wish", QualityStars.wish(request.minQuality), 50, 18)
	wish.TextColor3 = Color3.fromRGB(245, 215, 120)
	wish.Font = Enum.Font.GothamMedium

	-- Patience bar: the client animates Fill from the customer's LeavesAt attribute.
	local track = Instance.new("Frame")
	track.Name = "Patience"
	track.Size = UDim2.new(1, -16, 0, 8)
	track.Position = UDim2.fromOffset(8, 76)
	track.BackgroundColor3 = Color3.fromRGB(37, 29, 36)
	track.BorderSizePixel = 0
	track.Parent = card
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(143, 196, 94)
	fill.BorderSizePixel = 0
	fill.Parent = track
	-- Only customers who can give up show a patience bar.
	if not rush and not customerType.leavesWhenImpatient and request.effect == "luck" then
		track.Visible = false
		gui.Size = UDim2.fromOffset(190, 78)
	end

	-- Speech line (thanks / grumble), hidden until the customer leaves.
	local speech = textLabel(gui, "Speech", "", -30, 26)
	speech.Size = UDim2.new(1, 0, 0, 26)
	speech.Position = UDim2.fromOffset(0, -30)
	speech.TextStrokeTransparency = 0.3
	speech.Visible = false

	gui.Parent = head
	return speech
end

local function face(ground: Vector3, target: Vector3): CFrame
	local flat = Vector3.new(target.X - ground.X, 0, target.Z - ground.Z)
	return if flat.Magnitude > 0.1 then CFrame.lookAt(ground, ground + flat) else CFrame.new(ground)
end

local function buildModel(
	ground: Vector3,
	customerType: CustomerType,
	request: SellTypes.Request,
	id: number,
	rush: boolean
): (Model, BasePart, TextLabel)
	local facing = face(ground, Config.Camps.HubCenter)
	local model = Instance.new("Model")
	model.Name = `Customer{id}`
	model.WorldPivot = facing
	local seed = rng:NextInteger(1, 2147483646)
	model:SetAttribute("VisualSeed", seed)
	local height = CustomerLooks.mount(model, facing, seed)
	local body = part(
		model,
		"Body",
		Vector3.new(2.2, 2.9, 1.4),
		facing * CFrame.new(0, 1.45, 0),
		customerType.color
	)
	local head = part(
		model,
		"Head",
		Vector3.new(1.5, 1.5, 1.5),
		facing * CFrame.new(0, if height then height - 0.9 else 3.55, 0),
		GREY
	)
	head.Shape = Enum.PartType.Ball
	if height then
		body.Transparency = 1
		head.Transparency = 1
	else
		local random = Random.new(seed)
		local hue, sat, value = customerType.color:ToHSV()
		body.Color = Color3.fromHSV((hue + random:NextNumber(-0.07, 0.07)) % 1, sat, value)
		head.Color = Color3.fromRGB(154, 104, 76)
			:Lerp(Color3.fromRGB(244, 205, 166), random:NextNumber())
		if customerType.hat and random:NextNumber() < 0.8 then
			local hat = part(
				model,
				"Hat",
				Vector3.new(0.45, 1.7, 1.7),
				facing * CFrame.new(0, 4.39, 0),
				customerType.hat
			)
			hat.Shape = Enum.PartType.Cylinder
			hat.CFrame *= CFrame.Angles(0, 0, math.pi / 2)
		end
		model:ScaleTo(random:NextNumber(0.72, 0.94))
	end
	model:SetAttribute("CustomerType", customerType.id)
	model:SetAttribute("Effect", request.effect)
	model:SetAttribute("MinQuality", request.minQuality)
	model:SetAttribute("State", if rush then "arriving" else "waiting")
	model:SetAttribute("MarketRush", rush)
	local speech = buildBillboard(head, customerType, request, rush)
	return model, body, speech
end

-- Lifecycle ----------------------------------------------------------------------

local function leave(customer: Customer, text: string)
	if customer.state == "leaving" then
		return
	end
	if customer.state ~= "served" then
		customer.state = "leaving"
	end
	customer.model:SetAttribute("State", customer.state)
	local prompt = customer.body:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = false
	end
	customer.speech.Text = text
	customer.speech.Visible = true
	task.delay(SELL.LeaveDelaySeconds, function()
		customers[customer.id] = nil
		customer.spot.occupied = false
		customer.spot.marker.Transparency = customer.spot.markerTransparency
		customer.spot.freeAt = os.clock() + SELL.SpotCooldownSeconds
		customer.model:Destroy()
	end)
end

local function refusalText(
	customer: Customer,
	front: SellTypes.PotionItem,
	refusal: SellTypes.Refusal?
): string
	if refusal == "wrongPotion" then
		return `They want {Effects.name(customer.request.effect)}. Your next potion is {potionName(
			front.recipeId
		)}: shuffle your satchel.`
	end
	return "They won't take that potion."
end

-- The whole sale. Runs without yielding, so two players can't both win it.
local function trySell(player: Player, customer: Customer)
	if customer.state ~= "waiting" or customers[customer.id] ~= customer then
		return
	end
	if not RateLimiter.allow(player, "sell", SELL.SellRate, SELL.SellBurst) then
		return
	end
	local root = rootOf(player)
	if not root then
		return
	end
	local delta = root.Position - customer.body.Position
	if
		Vector2.new(delta.X, delta.Z).Magnitude > SELL.InteractRange + 1
		or math.abs(delta.Y) > MAX_VERTICAL_REACH
	then
		return
	end
	if not PotionService.isReady(player) then
		toast(player, "Your potions are still loading.", "info")
		return
	end
	if PotionService.isFumbling(player) then
		toast(player, "Still sorting your satchel...", "info")
		return
	end
	local front = PotionService.satchel(player)[1]
	if not front then
		toast(player, "Your satchel is empty. Fill it at a potion dispenser.", "info")
		return
	end

	local effect = recipeEffect[front.recipeId] or ""
	local points = pendingPoints(player, effect)
	local outcome = SaleRules.evaluate(
		customer.customerType,
		customer.request,
		front,
		PRICE_RULES,
		rng:NextNumber(),
		rng:NextNumber(),
		SaleRules.comboBonus(points, SELL.Combo.StepBonus, SELL.Combo.MaxBonus)
	)
	if not outcome.accepted then
		toast(player, refusalText(customer, front, outcome.refusal), "bad")
		return
	end

	-- Claim the customer first, then take the potion.
	customer.state = "served"
	local sold = PotionService.popFront(player)
	if not sold or sold.recipeId ~= front.recipeId or sold.quality ~= front.quality then
		-- The satchel changed under us; should not happen (no yields). Undo the claim.
		warn(`[Selling] satchel front changed during sale for {player.Name}`)
		customer.state = "waiting"
		sendState(player)
		return
	end

	local combo = bumpCombo(player, effect)
	local gold = math.min(
		SELL.MaxGoldPerSale,
		math.round(outcome.gold * (1 + UpgradeService.getEffect(player, "saleBoost")))
	)
	if not DataService.addCoins(player, gold) then
		warn(`[Selling] could not add {gold} coins for {player.Name}`)
	else
		UpgradeService.award(player, Config.Upgrades.XP.Sale)
	end
	local bonus = SaleRules.comboBonus(combo.points, SELL.Combo.StepBonus, SELL.Combo.MaxBonus)
	local comboText = if bonus > 0
		then `  ·  combo {combo.points} +{math.floor(bonus * 100 + 0.5)}%`
		else ""
	local reward =
		`{potionName(sold.recipeId)} {QualityStars.text(sold.quality)}  +{gold} coins{comboText}`
	local ingredientId = outcome.ingredientId
	if ingredientId and Ingredients.byId[ingredientId] then
		-- Saved cupboard stock; the daily cap and cupboard cap live in InventoryService.
		local granted = InventoryService.grantReward(player, ingredientId)
		local name = Ingredients.byId[ingredientId].name
		if granted == "ok" then
			reward ..= ` and 1 {name}`
		elseif granted == "full" then
			reward ..= ` ({name} reward lost: cupboard full)`
		end
	end

	local lead = if outcome.match == "perfect"
		then "Perfect!"
		else "Sold! (Below the quality they hoped for.)"
	toast(player, `{lead} {reward}`, if outcome.match == "perfect" then "good" else "info")
	leave(customer, if outcome.match == "perfect" then "Thank you!" else "Hmm, thanks.")
	sendState(player)
end

local function stockedEffects(): { string }
	local available = { luck = true } :: { [string]: boolean }
	for _, player in Players:GetPlayers() do
		for _, recipe in Recipes.list do
			if not available[recipe.effect] and PotionService.stockCount(player, recipe.id) > 0 then
				available[recipe.effect] = true
			end
		end
		for _, item in PotionService.satchel(player) do
			local effect = recipeEffect[item.recipeId]
			if effect then
				available[effect] = true
			end
		end
	end
	local result = {}
	for _, effect in effectIds do
		if available[effect] then
			table.insert(result, effect)
		end
	end
	return result
end

local function spawnCustomer(now: number, rush: boolean): boolean
	local spot = freeSpot(now, rush)
	if not spot or #effectIds == 0 then
		return false
	end
	local customerType = SaleRules.pickType(TYPES, rng:NextNumber())
	local request =
		SaleRules.makeRequest(customerType, stockedEffects(), rng:NextNumber(), rng:NextNumber())
	local hasPatience = customerType.leavesWhenImpatient or request.effect ~= "luck"
	nextId += 1
	local id = nextId
	local finish = spot.marker.Position - Vector3.yAxis * spot.marker.Size.Y / 2
	local ground = spot.approach or finish
	local model, body, speech = buildModel(ground, customerType, request, id, rush)
	local customer: Customer = {
		id = id,
		spot = spot,
		customerType = customerType,
		request = request,
		state = if rush then "arriving" else "waiting",
		leavesAt = if not rush and hasPatience then now + customerType.patience else math.huge,
		arrivalStart = now,
		arrivalDuration = (finish - ground).Magnitude / rng:NextNumber(8, 11),
		model = model,
		body = body,
		speech = speech,
	}
	if not rush and hasPatience then
		model:SetAttribute("LeavesAt", Workspace:GetServerTimeNow() + customerType.patience)
		model:SetAttribute("Patience", customerType.patience)
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Sell"
	prompt.ActionText = "Sell"
	prompt.ObjectText = customerType.name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = SELL.InteractRange
	prompt.RequiresLineOfSight = false
	prompt.Enabled = not rush
	prompt.Parent = body
	prompt.Triggered:Connect(function(who: Player)
		trySell(who, customer)
	end)

	spot.occupied = true
	-- The map's stand-in box is hidden while a real customer stands there.
	spot.marker.Transparency = 1
	customers[id] = customer
	model.Parent = folder
	return true
end

local function countWaiting(): number
	local n = 0
	for _, customer in customers do
		if customer.state == "waiting" and not customer.spot.approach then
			n += 1
		end
	end
	return n
end

local function tick()
	local now = os.clock()
	if rushCapacity > 0 and now >= nextRushAt then
		wave += 1
		remainingRush = rushCapacity
		nextArrivalAt = now
		nextRushAt = now + MarketRush.interval(Config.Day.LengthSeconds, wave)
		folder:SetAttribute("RushNumber", wave)
		for _, player in Players:GetPlayers() do
			toast(player, "Customer rush! Bring potions to the central cauldron plaza.", "info")
		end
	end
	if remainingRush > 0 and now >= nextArrivalAt then
		if spawnCustomer(now, true) then
			remainingRush -= 1
			nextArrivalAt = now + 0.35
		else
			remainingRush = 0
		end
	end
	local rushActive = remainingRush > 0
	for _, customer in customers do
		if customer.state == "arriving" then
			local from = customer.spot.approach
			assert(from, "missing from")
			local marker = customer.spot.marker
			local at = marker.Position - Vector3.yAxis * marker.Size.Y / 2
			local progress =
				math.clamp((now - customer.arrivalStart) / customer.arrivalDuration, 0, 1)
			if progress >= 1 then
				customer.model:PivotTo(face(at, Config.Camps.HubCenter))
				customer.state = "waiting"
				customer.leavesAt = now + 65
				customer.model:SetAttribute("Patience", 65)
				customer.model:SetAttribute("LeavesAt", Workspace:GetServerTimeNow() + 65)
				customer.model:SetAttribute("State", "waiting")
				local gui = customer.speech.Parent
				if gui and gui:IsA("BillboardGui") then
					gui.Enabled = true
				end
				local prompt = customer.body:FindFirstChildOfClass("ProximityPrompt")
				if prompt then
					prompt.Enabled = true
				end
			else
				local position = from:Lerp(at, progress)
					+ Vector3.yAxis * (0.12 * math.sin(now * 12 + customer.id))
				customer.model:PivotTo(face(position, at))
			end
		elseif customer.state == "waiting" and now >= customer.leavesAt then
			leave(customer, "Too slow!")
		end
		if
			customer.spot.approach and (customer.state == "arriving" or customer.state == "waiting")
		then
			rushActive = true
		end
	end
	folder:SetAttribute("RushActive", rushActive)
	if now >= nextSpawnAt and countWaiting() < MAX_CUSTOMERS then
		spawnCustomer(now, false)
		nextSpawnAt = now + rng:NextNumber(SPAWN_EVERY[1], SPAWN_EVERY[2])
	end
end

function CustomerService.init()
	stateRemote = Network.get("SellState")
	for _, recipe in Recipes.list do
		if SELL.BasePrice[recipe.id] then
			if not table.find(effectIds, recipe.effect) then
				table.insert(effectIds, recipe.effect)
			end
		else
			warn(`[Selling] no BasePrice for {recipe.id}; customers won't ask for it`)
		end
	end
	local ratio = SaleRules.ingredientLoopRatio(TYPES, Recipes.list)
	if ratio >= 1 then
		warn(
			`[Selling] ingredient rewards can return {ratio} ingredients per ingredient brewed; `
				.. "lower ingredientChance (MaxIngredientRewardsPerDay still caps it)"
		)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		combos[player] = nil
	end)
	-- Shuffling the satchel breaks the combo.
	PotionService.onShuffled(function(player: Player)
		local combo = combos[player]
		if combo and combo.points > 0 then
			combo.points = 0
			toast(player, "Shuffled: combo reset", "info")
		end
	end)
end

function CustomerService.start()
	PotionService.onChanged(sendState)
	DataService.onCoinsChanged(function(player: Player, _coins: number)
		sendState(player)
	end)

	folder = Instance.new("Folder")
	folder.Name = "Customers"
	folder.Parent = Workspace

	-- Wait briefly for the map to tag its spots before falling back.
	task.wait(2)
	collectSpots()
	CustomerLooks.refresh()
	if Config.Selling.RushesEnabled then
		makeRushSpots()
	end
	nextRushAt = os.clock()
		+ MarketRush.secondsUntilNext(Config.Day.LengthSeconds, Config.Day.StartHour)

	Players.PlayerAdded:Connect(function(player: Player)
		task.delay(1, sendState, player)
	end)
	for _, player in Players:GetPlayers() do
		sendState(player)
	end

	for _ = 1, INITIAL_CUSTOMERS do
		spawnCustomer(os.clock(), false)
	end
	nextSpawnAt = os.clock() + SPAWN_EVERY[1]
	while true do
		task.wait(0.1)
		tick()
	end
end

return CustomerService
