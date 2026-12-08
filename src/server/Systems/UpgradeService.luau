--!strict
-- Upgrades bought with gold at the hub's upgrade station. Server-owned: levels
-- live in the saved profile (DataService), every purchase is checked here, and
-- the client only shows the menu and asks.
--
-- API for other systems:
--   UpgradeService.getEffect(player, effectId): number  -- combined effect value
--   UpgradeService.getLevel(player, upgradeId): number
--   UpgradeService.onChanged(listener: (Player) -> ())
--
-- Purchase safety: rate limited, must stand at the station, profile loaded,
-- the client's expected level must match the saved one (a double tap can never
-- buy two levels), and gold is taken with DataService.addCoins, which refuses
-- to go below zero. Nothing yields between the check and the spend.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local UpgradeRules = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)

local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local UpgradeService = {}

local CFG = Config.Upgrades
local MAX_VERTICAL_REACH = 8
local PROMPT_DEBOUNCE = 0.3

local stateRemote: RemoteEvent
local marker: BasePart? = nil
local openFor: { [Player]: boolean } = {}
local lastPrompt: { [Player]: number } = {}
local changedListeners: { (Player) -> () } = {}

local REFUSALS: { [string]: string } = {
	maxed = "Already at the top level",
	locked = "Not unlocked yet",
	poor = "Not enough gold yet",
	stale = "", -- repeated / out-of-date tap: just resend the menu
	unknown = "",
}

-- Public API ------------------------------------------------------------------

function UpgradeService.getLevel(player: Player, upgradeId: string): number
	local profile = DataService.get(player)
	return UpgradeRules.level(if profile then profile.upgrades else nil, upgradeId)
end

-- Combined value of an effect for this player (Config.Upgrades.Effects base
-- when nothing is bought or the profile has not loaded).
function UpgradeService.getEffect(player: Player, effectId: string): number
	local profile = DataService.get(player)
	return UpgradeRules.effect(if profile then profile.upgrades else nil, effectId)
end

function UpgradeService.onChanged(listener: (Player) -> ())
	table.insert(changedListeners, listener)
end

-- Helpers -----------------------------------------------------------------------

local function isNear(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local at = marker
	if not at or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false
	end
	local delta = root.Position - at.Position
	return Vector2.new(delta.X, delta.Z).Magnitude <= CFG.Station.InteractRange
		and math.abs(delta.Y) <= MAX_VERTICAL_REACH
end

local function snapshot(player: Player, message: string?): Types.UpgradeSnapshot
	local profile = DataService.get(player)
	local levels = if profile then profile.upgrades else nil
	local rows: { Types.UpgradeView } = {}
	for _, def in UpgradeRules.list do
		local level = UpgradeRules.level(levels, def.id)
		local maxLevel = UpgradeRules.maxLevel(def)
		table.insert(rows, {
			id = def.id,
			name = def.name,
			blurb = def.blurb,
			level = level,
			maxLevel = maxLevel,
			cost = UpgradeRules.costOfNext(def, level),
			now = UpgradeRules.describe(def, level),
			nextText = if level < maxLevel then UpgradeRules.describe(def, level + 1) else nil,
			locked = UpgradeRules.missingRequirement(levels, def),
		})
	end
	return {
		ready = profile ~= nil,
		open = openFor[player] == true,
		coins = if profile then profile.coins else 0,
		upgrades = rows,
		message = message,
	}
end

local function send(player: Player, message: string?)
	if player.Parent == Players then
		stateRemote:FireClient(player, snapshot(player, message))
	end
end

local function buy(player: Player, upgradeId: unknown, expectedLevel: unknown)
	if typeof(upgradeId) ~= "string" or #upgradeId > 64 then
		return
	end
	if
		typeof(expectedLevel) ~= "number"
		or expectedLevel ~= expectedLevel
		or expectedLevel ~= math.floor(expectedLevel)
	then
		return
	end
	if not isNear(player) then
		openFor[player] = nil
		send(player, "Walk back to the upgrade station")
		return
	end
	local profile = DataService.get(player)
	if not profile then
		send(player, "Still loading your saved data...")
		return
	end
	local check, cost =
		UpgradeRules.canBuy(profile.upgrades, profile.coins, upgradeId, expectedLevel)
	if check ~= "ok" or not cost then
		local reason = REFUSALS[check]
		send(player, if reason and reason ~= "" then reason else nil)
		return
	end
	-- Level first, so the coin listeners' resend already shows it; addCoins
	-- re-checks the balance and refuses to go negative, and then we undo.
	local newLevel = expectedLevel + 1
	profile.upgrades[upgradeId] = newLevel
	if not DataService.addCoins(player, -cost) then
		profile.upgrades[upgradeId] = expectedLevel -- 0 is the same as unbought
		send(player, REFUSALS.poor)
		return
	end
	local def = UpgradeRules.byId[upgradeId]
	send(player, `{def.name} is now level {newLevel}!`)
	for _, listener in changedListeners do
		task.spawn(listener, player)
	end
end

local function onAction(player: Player, verb: unknown, upgradeId: unknown, expectedLevel: unknown)
	if verb == "buy" then
		if RateLimiter.allow(player, "upgradeBuy", CFG.BuyRate, CFG.BuyBurst) then
			buy(player, upgradeId, expectedLevel)
		end
	elseif verb == "close" then
		if RateLimiter.allow(player, "upgradeMisc", 2, 4) then
			openFor[player] = nil
		end
	elseif verb == "hello" then
		if RateLimiter.allow(player, "upgradeMisc", 2, 4) then
			send(player, nil)
		end
	end
end

-- Station (greybox) ------------------------------------------------------------------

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

local function buildStation(): BasePart
	local hub = Config.Camps.HubCenter
	local offset = CFG.Station.Offset
	local position = hub + offset
	local outward = Vector3.new(offset.X, 0, offset.Z)
	-- Face away from the hub centre, like the dispensers.
	local base = if outward.Magnitude > 0.01
		then CFrame.lookAt(position, position + outward.Unit)
		else CFrame.new(position)

	local model = Instance.new("Model")
	model.Name = "UpgradeStation"
	local wood = Color3.fromRGB(120, 84, 56)
	part(
		model,
		"Bench",
		Vector3.new(7, 3, 3.5),
		base * CFrame.new(0, 1.5, 0),
		wood,
		Enum.Material.Wood
	)
	part(
		model,
		"Anvil",
		Vector3.new(2.6, 1.2, 1.4),
		base * CFrame.new(-1.6, 3.6, 0),
		Color3.fromRGB(90, 92, 100),
		Enum.Material.Metal
	)
	local gem = part(
		model,
		"Crystal",
		Vector3.new(1, 1.8, 1),
		base * CFrame.new(2, 3.9, 0) * CFrame.Angles(0, math.rad(45), 0),
		Color3.fromRGB(255, 205, 90),
		Enum.Material.Neon
	)
	local glow = Instance.new("PointLight")
	glow.Color = gem.Color
	glow.Brightness = 1.2
	glow.Range = 10
	glow.Parent = gem

	local interact = part(
		model,
		"Interact",
		Vector3.new(0.5, 0.5, 0.5),
		base * CFrame.new(0, 2.6, -2.2),
		Color3.new(1, 1, 1),
		Enum.Material.SmoothPlastic
	)
	interact.Transparency = 1
	interact.CanCollide = false
	interact.CanTouch = false
	interact.CanQuery = false

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(170, 30)
	sign.StudsOffset = Vector3.new(0, 4.5, 0)
	sign.MaxDistance = 90
	sign.Adornee = interact
	sign.Parent = model
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 22
	text.Text = "Upgrades"
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = sign

	-- The big context button picks this up (ActionButtonsController styles
	-- every prompt as Custom), so it works the same on phones.
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Upgrades"
	prompt.ObjectText = "Upgrade station"
	prompt.ActionText = "Upgrades"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = CFG.Station.InteractRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = interact
	prompt.Triggered:Connect(function(player: Player)
		local now = os.clock()
		if now - (lastPrompt[player] or 0) < PROMPT_DEBOUNCE or not isNear(player) then
			return
		end
		lastPrompt[player] = now
		openFor[player] = true
		send(player, nil)
	end)

	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model.Parent = workspace
	return interact
end

-- Lifecycle -------------------------------------------------------------------

function UpgradeService.init()
	stateRemote = Network.get("UpgradeState")
	Network.get("UpgradeAction").OnServerEvent:Connect(onAction)
	local problems = UpgradeRules.validate()
	for _, problem in problems do
		warn(`[UpgradeService] Config.Upgrades: {problem}`)
	end
end

function UpgradeService.start()
	marker = buildStation()
	-- A bigger satchel shows at once.
	UpgradeService.onChanged(PotionService.refresh)
	-- Keep an open menu's gold in step with sales.
	DataService.onCoinsChanged(function(player: Player)
		if openFor[player] then
			send(player, nil)
		end
	end)
	DataService.onLoaded(function(player: Player)
		send(player, nil)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		openFor[player] = nil
		lastPrompt[player] = nil
	end)
end

return UpgradeService
