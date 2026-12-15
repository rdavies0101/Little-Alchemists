--!strict
-- Codex purchases and XP are server-owned. The hub station is a shortcut.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local UpgradeRules = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)

local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local ShopSpots = require(script.Parent.Parent.Lib.ShopSpots)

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
	local xp = if profile then profile.stats.xp else 0
	local level, points, progress, needed = UpgradeRules.progress(xp, levels)
	local rows: { Types.UpgradeView } = {}
	for _, def in UpgradeRules.list do
		local defLevel = UpgradeRules.level(levels, def.id)
		local maxLevel = UpgradeRules.maxLevel(def)
		table.insert(rows, {
			id = def.id,
			name = def.name,
			blurb = def.blurb,
			level = defLevel,
			maxLevel = maxLevel,
			cost = UpgradeRules.costOfNext(def, defLevel),
			now = UpgradeRules.describe(def, defLevel),
			nextText = if defLevel < maxLevel
				then UpgradeRules.describe(def, defLevel + 1)
				else nil,
			locked = UpgradeRules.missingRequirement(levels, def),
		})
	end
	return {
		testTools = profile ~= nil
			and game:GetService("RunService"):IsStudio()
			and not DataService.isPersistent(player),
		level = level,
		points = points,
		xp = xp,
		progress = progress,
		needed = needed,
		ready = profile ~= nil,
		open = openFor[player] == true,
		coins = if profile then profile.coins else 0,
		upgrades = rows,
		message = message,
	}
end

local function send(player: Player, message: string?)
	if player.Parent == Players then
		local s = snapshot(player, message)
		player:SetAttribute("AlchemyLevel", s.level)
		player:SetAttribute("SkillPoints", s.points)
		player:SetAttribute("AlchemyXP", s.xp)
		stateRemote:FireClient(player, s)
	end
end

function UpgradeService.award(player: Player, amount: number)
	local profile = DataService.get(player)
	if not profile or amount <= 0 then
		return
	end
	local stats = profile.stats
	local before = UpgradeRules.progress(stats.xp, profile.upgrades)
	stats.xp = math.min(1000000000, stats.xp + amount)
	local after = UpgradeRules.progress(stats.xp, profile.upgrades)
	send(player, if after > before then `Level {after}  ·  Skill point earned!` else nil)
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
	local profile = DataService.get(player)
	if not profile then
		send(player, "Still loading your saved data...")
		return
	end
	local _, points = UpgradeRules.progress(profile.stats.xp, profile.upgrades)
	if points < 1 then
		send(player, "Earn another skill point first")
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
	profile.stats.skillGold += cost
	local def = UpgradeRules.byId[upgradeId]
	send(player, `{def.name} is now level {newLevel}!`)
	for _, listener in changedListeners do
		task.spawn(listener, player)
	end
end

local function onAction(player: Player, verb: unknown, upgradeId: unknown, expectedLevel: unknown)
	if verb == "testLevel" or verb == "testReset" then
		if
			not game:GetService("RunService"):IsStudio()
			or DataService.isPersistent(player)
			or not RateLimiter.allow(player, "testSkills", 2, 3)
		then
			return
		end
		local p = DataService.get(player)
		if not p then
			return
		end
		if verb == "testLevel" then
			local _, _, progress, needed = UpgradeRules.progress(p.stats.xp, p.upgrades)
			if needed > 0 then
				UpgradeService.award(player, needed - progress)
			end
			DataService.addCoins(player, 500)
		else
			if #p.potions.satchel > UpgradeRules.satchelCapacity(nil) then
				send(player, "Empty extra satchel slots first")
				return
			end
			for _, d in UpgradeRules.list do
				p.upgrades[d.id] = nil
			end
			local gold = p.stats.skillGold
			p.stats.skillGold = 0
			DataService.addCoins(player, gold)
			for _, fn in changedListeners do
				task.spawn(fn, player)
			end
			send(player, "Test ranks refunded")
		end
	elseif verb == "buy" then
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
	local override = ShopSpots.override("UpgradeStation")
	local offset = if override then override - hub else CFG.Station.Offset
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
	text.Text = "Skill tree"
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = sign

	-- The big context button picks this up (ActionButtonsController styles
	-- every prompt as Custom), so it works the same on phones.
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Upgrades"
	prompt.ObjectText = "Upgrade station"
	prompt.ActionText = "Skills"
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
		openFor[player] = nil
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
		send(player, nil)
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
