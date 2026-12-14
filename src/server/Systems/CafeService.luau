--!strict
-- The Cafe: the fast, silly brewing loop (Config.Cafe). Eight stations ring a
-- cafe-style centre on a platform above the town. Each player owns a station
-- with three pots and a counter:
--   1. put ONE ingredient in an empty pot (it is taken from the cupboard),
--   2. wait for it to brew (several pots run at once),
--   3. play the timing minigame to enhance it (the server runs the clock),
--   4. the potion goes on the counter and a customer sits down, gets the
--      potion's silly effect, and pays when they leave.
-- Everything is decided here; the client only shows snapshots and sends verbs.
-- Pots and customers are session-only for now. Coins use DataService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CafeRules = require(ReplicatedStorage.Shared.Cafe.CafeRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

type PotState = "empty" | "brewing" | "ready" | "enhancing" | "waiting"

type Pot = {
	state: PotState,
	ingredientId: string?,
	startedAt: number, -- os.clock() when brewing began
	readyAt: number, -- os.clock() when brewing ends
	enhanceStart: number, -- os.clock() when the minigame began
	target: number, -- centre of the target zone, 0-1
	quality: number, -- set when enhanced
	liquid: BasePart,
}

type Customer = {
	model: Model,
	base: CFrame,
	label: TextLabel,
	effect: string,
	leavesAt: number,
	pay: number,
	spinning: boolean,
}

type Station = {
	index: number,
	owner: Player?,
	model: Model,
	spawn: CFrame,
	seatBases: { CFrame },
	pots: { Pot },
	customers: { [number]: Customer }, -- by seat
	sign: TextLabel,
	dirty: boolean,
}

local CafeService = {}

local CAFE = Config.Cafe
local STAY = CAFE.StaySeconds
local MAX_ENHANCE_SECONDS = 15
local STEP_SECONDS = 0.2
local IDLE_POT = Color3.fromRGB(70, 60, 80)
local BODY_OFFSET = CFrame.new(0, 1.8, 0) -- the model pivots on its body

local rng = Random.new()
local stations: { Station } = {}
local stationOf: { [Player]: Station } = {}
local spinners: { [Customer]: boolean } = {}
local wasIn: { [Player]: boolean } = {}
local stateRemote: RemoteEvent
local actionRemote: RemoteEvent
local cafeFolder: Folder

-- Building ---------------------------------------------------------------------

local function newPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function newCylinder(
	parent: Instance,
	name: string,
	height: number,
	diameter: number,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local part = newPart(
		parent,
		name,
		Vector3.new(height, diameter, diameter),
		cframe * CFrame.Angles(0, 0, math.pi / 2),
		color,
		material
	)
	part.Shape = Enum.PartType.Cylinder
	return part
end

local function newLabel(parent: Instance, text: string, size: UDim2, offsetY: number): TextLabel
	local billboard = Instance.new("BillboardGui")
	billboard.Size = size
	billboard.StudsOffset = Vector3.new(0, offsetY, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 90
	billboard.Parent = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.fromRGB(255, 248, 232)
	label.TextStrokeTransparency = 0.3
	label.Parent = billboard
	return label
end

local function buildStation(index: number, centre: Vector3): Station
	local angle = (index - 1) / CAFE.StationCount * math.pi * 2
	local direction = Vector3.new(math.sin(angle), 0, math.cos(angle))
	local position = centre + direction * CAFE.RingRadius
	-- Local -Z faces the cafe centre; the wall is behind (+Z).
	local base = CFrame.lookAt(position, Vector3.new(centre.X, position.Y, centre.Z))

	local model = Instance.new("Model")
	model.Name = `Station{index}`
	model.Parent = cafeFolder

	local wood = Color3.fromRGB(150, 104, 70)
	newPart(
		model,
		"Wall",
		Vector3.new(24, 11, 1),
		base * CFrame.new(0, 5.5, 9),
		Color3.fromRGB(110, 86, 120)
	)
	newPart(
		model,
		"Counter",
		Vector3.new(21, 3, 3),
		base * CFrame.new(0, 1.5, -3.5),
		wood,
		Enum.Material.Wood
	)
	local signPart = newPart(
		model,
		"Sign",
		Vector3.new(10, 2, 0.4),
		base * CFrame.new(0, 9, 8.4),
		Color3.fromRGB(60, 43, 58)
	)
	local sign = newLabel(signPart, `Station {index}`, UDim2.fromOffset(220, 50), 0)

	local pots: { Pot } = {}
	for slot = 1, CAFE.PotsPerPlayer do
		local x = (slot - (CAFE.PotsPerPlayer + 1) / 2) * 6.5
		newCylinder(
			model,
			`Cauldron{slot}`,
			4,
			5,
			base * CFrame.new(x, 2, 5),
			Color3.fromRGB(58, 52, 66),
			Enum.Material.Metal
		)
		local liquid = newCylinder(
			model,
			`Liquid{slot}`,
			0.2,
			4,
			base * CFrame.new(x, 4.1, 5),
			IDLE_POT,
			Enum.Material.Neon
		)
		table.insert(pots, {
			state = "empty" :: PotState,
			ingredientId = nil,
			startedAt = 0,
			readyAt = 0,
			enhanceStart = 0,
			target = 0.5,
			quality = 0,
			liquid = liquid,
		})
	end

	local seatBases: { CFrame } = {}
	for slot = 1, CAFE.PotsPerPlayer do
		local x = (slot - (CAFE.PotsPerPlayer + 1) / 2) * 6.5
		newCylinder(
			model,
			`Stool{slot}`,
			2,
			2.4,
			base * CFrame.new(x, 1, -9),
			Color3.fromRGB(200, 155, 83),
			Enum.Material.Wood
		)
		-- Customers face the counter (+Z in station space).
		table.insert(seatBases, base * CFrame.new(x, 2, -9) * CFrame.Angles(0, math.pi, 0))
	end

	return {
		index = index,
		owner = nil,
		model = model,
		spawn = base * CFrame.new(0, 3.5, 0.5),
		seatBases = seatBases,
		pots = pots,
		customers = {},
		sign = sign,
		dirty = false,
	}
end

local function build()
	local centre = CAFE.Origin
	cafeFolder = Instance.new("Folder")
	cafeFolder.Name = "Cafe"
	cafeFolder.Parent = Workspace

	local radius = CAFE.RingRadius + 20
	newCylinder(
		cafeFolder,
		"Floor",
		2,
		radius * 2,
		CFrame.new(centre - Vector3.new(0, 1, 0)),
		Color3.fromRGB(198, 170, 130),
		Enum.Material.WoodPlanks
	)
	-- Low rim so nobody walks off by accident.
	for i = 1, 24 do
		local a = i / 24 * math.pi * 2
		local p = centre + Vector3.new(math.sin(a), 0, math.cos(a)) * (radius - 1)
		newPart(
			cafeFolder,
			"Rim",
			Vector3.new(10, 6, 1.5),
			CFrame.lookAt(p + Vector3.new(0, 3, 0), centre + Vector3.new(0, 3, 0)),
			Color3.fromRGB(110, 86, 120)
		)
	end
	-- Cafe centre: a round table with a return-to-town pad.
	newCylinder(
		cafeFolder,
		"CentreFloor",
		0.4,
		CAFE.CentreRadius * 2,
		CFrame.new(centre + Vector3.new(0, 0.2, 0)),
		Color3.fromRGB(235, 220, 190),
		Enum.Material.Marble
	)
	local pad = newCylinder(
		cafeFolder,
		"TownPad",
		0.5,
		6,
		CFrame.new(centre + Vector3.new(0, 0.6, 0)),
		Color3.fromRGB(143, 196, 94),
		Enum.Material.Neon
	)
	newLabel(pad, "Back to town", UDim2.fromOffset(200, 40), 4)
	local backPrompt = Instance.new("ProximityPrompt")
	backPrompt.ActionText = "Back to town"
	backPrompt.ObjectText = "Cafe"
	backPrompt.HoldDuration = 0.3
	backPrompt.MaxActivationDistance = 10
	backPrompt.Parent = pad
	backPrompt.Triggered:Connect(function(player: Player)
		local character = player.Character
		if character then
			character:PivotTo(CFrame.new(CAFE.TownPortal + Vector3.new(0, 4, 0)))
		end
	end)

	for index = 1, CAFE.StationCount do
		table.insert(stations, buildStation(index, centre))
	end
end

local function buildTownPortal()
	local pad = newCylinder(
		Workspace,
		"CafePortal",
		0.5,
		7,
		CFrame.new(CAFE.TownPortal),
		Color3.fromRGB(180, 120, 230),
		Enum.Material.Neon
	)
	pad.CanCollide = false
	newLabel(pad, "The Cafe", UDim2.fromOffset(220, 44), 5)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Enter the Cafe"
	prompt.ObjectText = "Brew silly potions"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 12
	prompt.Parent = pad
	prompt.Triggered:Connect(function(player: Player)
		local station = stationOf[player]
		local character = player.Character
		if not station then
			stateRemote:FireClient(player, "notice", "The cafe is full right now. Try again soon!")
			return
		end
		if character then
			character:PivotTo(station.spawn)
		end
	end)
end

-- Snapshots --------------------------------------------------------------------

local function inCafe(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local delta = root.Position - CAFE.Origin
	return Vector2.new(delta.X, delta.Z).Magnitude <= CAFE.RingRadius + 24
		and math.abs(delta.Y) <= 40
end

local function send(station: Station)
	local player = station.owner
	if not player then
		return
	end
	local now = os.clock()
	local pots = {}
	for _, pot in station.pots do
		local entry: { [string]: any } = { state = pot.state, ingredientId = pot.ingredientId }
		if pot.state == "brewing" then
			entry.remaining = math.max(0, pot.readyAt - now)
			entry.total = pot.readyAt - pot.startedAt
		elseif pot.state == "enhancing" then
			entry.ago = now - pot.enhanceStart
			entry.target = pot.target
		end
		table.insert(pots, entry)
	end
	local stock = {}
	for _, ingredient in Ingredients.list do
		local info = CAFE.Ingredients[ingredient.id]
		if info then
			table.insert(stock, {
				id = ingredient.id,
				name = ingredient.name,
				color = ingredient.color,
				count = InventoryService.count(player, ingredient.id),
				brewSeconds = info.brewSeconds,
				rarity = info.rarity,
			})
		end
	end
	local seated = 0
	for _ in station.customers do
		seated += 1
	end
	stateRemote:FireClient(player, "state", {
		inCafe = inCafe(player),
		station = station.index,
		pots = pots,
		stock = stock,
		seated = seated,
		seats = #station.seatBases,
		coins = DataService.getCoins(player),
		sweepSeconds = CAFE.SweepSeconds,
		zoneWidth = CAFE.ZoneWidth,
	})
	station.dirty = false
end

-- Customers --------------------------------------------------------------------

local function applyEffect(head: Part, body: Part, effect: string, customer: Customer)
	if effect == "bighead" then
		TweenService:Create(
			head,
			TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Size = Vector3.new(3.6, 3.6, 3.6), CFrame = head.CFrame + Vector3.new(0, 1.1, 0) }
		):Play()
	elseif effect == "glow" then
		body.Material = Enum.Material.Neon
		body.Color = Color3.fromRGB(190, 120, 255)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(190, 120, 255)
		light.Range = 18
		light.Brightness = 3
		light.Parent = head
	elseif effect == "fire" then
		local fire = Instance.new("Fire")
		fire.Size = 8
		fire.Heat = 6
		fire.Parent = head
	elseif effect == "frost" then
		body.Material = Enum.Material.Ice
		body.Color = Color3.fromRGB(170, 225, 245)
		head.Material = Enum.Material.Ice
		head.Color = Color3.fromRGB(170, 225, 245)
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(200, 240, 255)
		sparkles.Parent = body
	elseif effect == "spin" then
		customer.spinning = true
		spinners[customer] = true
	end
end

local function spawnCustomer(station: Station, seat: number, ingredientId: string, quality: number)
	local info = CAFE.Ingredients[ingredientId]
	local rarity = CAFE.Rarities[info.rarity]
	local base = station.seatBases[seat]

	local model = Instance.new("Model")
	model.Name = `Customer{seat}`
	local skin = Color3.fromRGB(240, 200, 160)
	local coat = Color3.fromRGB(120, 140, 125)
	if info.rarity == "uncommon" then
		coat = Color3.fromRGB(86, 150, 92)
	elseif info.rarity == "rare" then
		coat = Color3.fromRGB(140, 128, 150)
	end
	local body =
		newPart(model, "Body", Vector3.new(2.2, 3, 1.6), base * CFrame.new(0, 1.8, 0), coat)
	local head =
		newPart(model, "Head", Vector3.new(1.8, 1.8, 1.8), base * CFrame.new(0, 4.2, 0), skin)
	head.Shape = Enum.PartType.Ball
	if info.rarity ~= "common" then
		local hat = newPart(
			model,
			"Hat",
			Vector3.new(1.6, 0.7, 1.6),
			base * CFrame.new(0, 5.4, 0),
			if info.rarity == "rare"
				then Color3.fromRGB(230, 190, 80)
				else Color3.fromRGB(86, 150, 92),
			if info.rarity == "rare" then Enum.Material.Neon else nil
		)
		hat.Parent = model
	end
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end
	model.PrimaryPart = body
	local label = newLabel(head, rarity.name, UDim2.fromOffset(160, 36), 3.2)
	model.Parent = station.model

	local pay =
		CafeRules.payout(info.basePay, quality, CAFE.PayFloor, CAFE.PayRange, rarity.payMultiplier)
	local customer: Customer = {
		model = model,
		base = base,
		label = label,
		effect = info.effect,
		leavesAt = os.clock() + STAY,
		pay = pay,
		spinning = false,
	}
	applyEffect(head, body, info.effect, customer)
	station.customers[seat] = customer
end

local function dismissCustomer(station: Station, seat: number, paid: boolean)
	local customer = station.customers[seat]
	if not customer then
		return
	end
	station.customers[seat] = nil
	spinners[customer] = nil
	local owner = station.owner
	if paid and owner then
		DataService.addCoins(owner, customer.pay)
		stateRemote:FireClient(owner, "notice", `+{customer.pay} coins from a happy customer!`)
	end
	customer.label.Text = if paid then `+{customer.pay}!` else ""
	customer.model:PivotTo(customer.base * BODY_OFFSET)
	task.delay(if paid then 1.2 else 0, function()
		customer.model:Destroy()
	end)
	station.dirty = true
end

-- Pots -------------------------------------------------------------------------

local function freeSeat(station: Station): number?
	for seat = 1, #station.seatBases do
		if not station.customers[seat] then
			return seat
		end
	end
	return nil
end

local function resetPot(pot: Pot)
	pot.state = "empty"
	pot.ingredientId = nil
	pot.liquid.Color = IDLE_POT
end

local function placeOnCounter(station: Station, pot: Pot): boolean
	local seat = freeSeat(station)
	local ingredientId = pot.ingredientId
	if not seat or not ingredientId then
		return false
	end
	spawnCustomer(station, seat, ingredientId, pot.quality)
	resetPot(pot)
	return true
end

local function finishEnhance(station: Station, pot: Pot, quality: number)
	pot.quality = quality
	if not placeOnCounter(station, pot) then
		pot.state = "waiting"
	end
	station.dirty = true
end

local function potAt(station: Station, index: unknown): Pot?
	if typeof(index) ~= "number" or index ~= math.floor(index) then
		return nil
	end
	return station.pots[index]
end

local function onAction(player: Player, verb: unknown, a: unknown, b: unknown)
	if typeof(verb) ~= "string" or not RateLimiter.allow(player, "cafe", 8, 10) then
		return
	end
	local station = stationOf[player]
	if not station then
		return
	end
	local pot = potAt(station, a)
	if not pot then
		return
	end
	local now = os.clock()
	if verb == "start" then
		if pot.state ~= "empty" or typeof(b) ~= "string" then
			return
		end
		local info = CAFE.Ingredients[b]
		local ingredient = Ingredients.byId[b]
		if not info or not ingredient or not InventoryService.take(player, b) then
			return
		end
		pot.state = "brewing"
		pot.ingredientId = b
		pot.startedAt = now
		pot.readyAt = now + info.brewSeconds
		pot.liquid.Color = ingredient.color
		station.dirty = true
	elseif verb == "enhance" then
		if pot.state ~= "ready" then
			return
		end
		pot.state = "enhancing"
		pot.enhanceStart = now
		pot.target = rng:NextNumber(0.2, 0.8)
		station.dirty = true
	elseif verb == "tap" then
		if pot.state ~= "enhancing" then
			return
		end
		local cursor = CafeRules.cursorAt(now - pot.enhanceStart, CAFE.SweepSeconds)
		finishEnhance(
			station,
			pot,
			CafeRules.enhanceQuality(cursor, pot.target, CAFE.ZoneWidth, CAFE.MinQuality)
		)
	end
end

local function stepStation(station: Station, now: number)
	for _, pot in station.pots do
		if pot.state == "brewing" and now >= pot.readyAt then
			pot.state = "ready"
			station.dirty = true
		elseif pot.state == "enhancing" and now - pot.enhanceStart > MAX_ENHANCE_SECONDS then
			finishEnhance(station, pot, CAFE.MinQuality)
		elseif pot.state == "waiting" then
			if placeOnCounter(station, pot) then
				station.dirty = true
			end
		end
	end
	for seat, customer in station.customers do
		if now >= customer.leavesAt then
			dismissCustomer(station, seat, true)
		end
	end
end

-- Claiming ---------------------------------------------------------------------

local function claim(player: Player)
	for _, station in stations do
		if not station.owner then
			station.owner = player
			stationOf[player] = station
			station.sign.Text = player.DisplayName
			station.dirty = true
			return
		end
	end
end

local function release(player: Player)
	local station = stationOf[player]
	if not station then
		return
	end
	stationOf[player] = nil
	station.owner = nil
	station.sign.Text = `Station {station.index}`
	for seat = 1, #station.seatBases do
		dismissCustomer(station, seat, false)
	end
	for _, pot in station.pots do
		resetPot(pot)
	end
end

-- Lifecycle --------------------------------------------------------------------

function CafeService.init()
	stateRemote = Network.get("CafeState")
	actionRemote = Network.get("CafeAction")
end

function CafeService.start()
	if not CAFE.Enabled then
		return
	end
	build()
	buildTownPortal()
	actionRemote.OnServerEvent:Connect(onAction)
	Players.PlayerAdded:Connect(claim)
	Players.PlayerRemoving:Connect(function(player: Player)
		release(player)
		wasIn[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		claim(player)
	end
	InventoryService.onChanged(function(player: Player)
		local station = stationOf[player]
		if station then
			station.dirty = true
		end
	end)
	DataService.onCoinsChanged(function(player: Player)
		local station = stationOf[player]
		if station then
			station.dirty = true
		end
	end)

	local accumulated = 0
	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for customer in spinners do
			customer.model:PivotTo(customer.base * BODY_OFFSET * CFrame.Angles(0, now * 5, 0))
		end
		accumulated += dt
		if accumulated < STEP_SECONDS then
			return
		end
		accumulated = 0
		for _, station in stations do
			local owner = station.owner
			if owner then
				stepStation(station, now)
				local here = inCafe(owner)
				if here ~= wasIn[owner] then
					wasIn[owner] = here
					station.dirty = true
				end
				if station.dirty then
					send(station)
				end
			end
		end
	end)
end

return CafeService
