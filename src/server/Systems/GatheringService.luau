--!strict
-- Town gathering. Every map marker tagged Config.Gathering.PocketTag gets a
-- ring of gather points (hold the interact button). Each point is on its own
-- respawn timer PER PLAYER, so nobody can strip a pocket for everyone else;
-- the client dims points that are regrowing for it. The server checks the
-- player is standing at the point, rate limits, and applies the saved daily
-- cap and the cupboard cap (InventoryService) before giving anything.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local IngredientLedger = require(script.Parent.Parent.Lib.IngredientLedger)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local GatheringService = {}

local CFG = Config.Gathering
local MAX_VERTICAL_REACH = 8
-- Extra studs on top of InteractRange (character vs prompt position, lag).
local RANGE_SLACK = 3

type Kind = {
	label: string,
	color: Color3,
	respawnSeconds: number,
	amount: { number },
	yields: { { id: string, weight: number } },
}

type Node = { id: string, kind: Kind, part: BasePart }

local nodes: { [string]: Node } = {}
-- player -> nodeId -> server time the point is ready again for that player.
local readyAt: { [Player]: { [string]: number } } = {}
local rng = Random.new()
local stateRemote: RemoteEvent

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function inReach(player: Player, node: Node): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local offset = root.Position - node.part.Position
	local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
	return flat <= CFG.InteractRange + RANGE_SLACK and math.abs(offset.Y) <= MAX_VERTICAL_REACH
end

local function sendTimers(player: Player)
	stateRemote:FireClient(player, "nodes", readyAt[player] or {})
end

local function gather(player: Player, node: Node)
	if not RateLimiter.allow(player, "gather", CFG.Rate, CFG.Burst) then
		return
	end
	if not inReach(player, node) then
		return
	end
	local economy = InventoryService.economyDay(player)
	if not economy then
		InventoryService.toast(player, "Your cupboard is still loading.", "info")
		return
	end
	local timers = readyAt[player]
	if not timers then
		timers = {}
		readyAt[player] = timers
	end
	local t = now()
	if (timers[node.id] or 0) > t then
		InventoryService.toast(player, "Still regrowing. Try another spot.", "info")
		return
	end
	if economy.gathered >= CFG.MaxPerDay then
		InventoryService.toast(player, "You've gathered all you can today. More tomorrow!", "info")
		return
	end
	local id = IngredientLedger.pickWeighted(node.kind.yields, rng:NextNumber())
	if not id then
		return
	end
	local amount =
		rng:NextInteger(node.kind.amount[1], math.max(node.kind.amount[1], node.kind.amount[2]))
	amount = math.min(amount, CFG.MaxPerDay - economy.gathered)
	local added = InventoryService.add(player, id, amount)
	if added <= 0 then
		InventoryService.toast(
			player,
			`Your cupboard is full of {InventoryService.name(id)}.`,
			"bad"
		)
		return
	end
	economy.gathered += added
	timers[node.id] = t + node.kind.respawnSeconds
	sendTimers(player)
	InventoryService.toast(
		player,
		`+{added} {InventoryService.name(id)}  ({InventoryService.count(player, id)}/{InventoryService.capacity()})`,
		"good"
	)
end

-- A small grey-box bush / mushroom / crystal cluster with a hold prompt.
local function buildNode(parent: Instance, id: string, kind: Kind, position: Vector3): Node
	local part = Instance.new("Part")
	part.Name = `GatherNode_{id}`
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(3, 2.4, 3)
	part.CFrame = CFrame.new(position + Vector3.new(0, 1, 0))
	part.Color = kind.color
	part.Material = Enum.Material.Grass
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part:SetAttribute("NodeId", id)
	part:SetAttribute("KindLabel", kind.label)
	CollectionService:AddTag(part, "GatherNode")

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Gather"
	prompt.ActionText = "Gather"
	prompt.ObjectText = kind.label
	prompt.HoldDuration = CFG.HoldSeconds
	prompt.MaxActivationDistance = CFG.InteractRange
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.Parent = part
	part.Parent = parent

	local node: Node = { id = id, kind = kind, part = part }
	prompt.Triggered:Connect(function(player: Player)
		gather(player, node)
	end)
	return node
end

local function buildPocket(parent: Instance, marker: BasePart, index: number)
	local kindName = marker:GetAttribute("Kind")
	local pocketId = marker:GetAttribute("PocketId")
	local kind: Kind? = if typeof(kindName) == "string" then CFG.Kinds[kindName] else nil
	if not kind then
		warn(`[Gathering] pocket {marker:GetFullName()} has no known Kind ({kindName})`)
		return
	end
	local name = if typeof(pocketId) == "string" then pocketId else `pocket{index}`
	-- Markers are flat discs or pads, possibly rotated: the thinnest axis is
	-- the thickness, the widest the diameter.
	local size = marker.Size
	local radius = math.max(size.X, size.Y, size.Z) / 2
	local ringRadius = radius * CFG.RingFraction
	local top = marker.Position.Y + math.min(size.X, size.Y, size.Z) / 2
	local count = math.max(CFG.NodesPerPocket, 1)
	for i = 1, count do
		local a = (i - 1) / count * math.pi * 2
		local position = Vector3.new(
			marker.Position.X + math.sin(a) * ringRadius,
			top,
			marker.Position.Z + math.cos(a) * ringRadius
		)
		local id = `{name}_{i}`
		nodes[id] = buildNode(parent, id, kind, position)
	end
end

function GatheringService.init()
	stateRemote = Network.get("EconomyState")
end

function GatheringService.start()
	local folder = Instance.new("Folder")
	folder.Name = "GatherNodes"
	local index = 0
	for _, marker in CollectionService:GetTagged(CFG.PocketTag) do
		if marker:IsA("BasePart") then
			index += 1
			buildPocket(folder, marker, index)
		end
	end
	folder.Parent = Workspace
	if index == 0 then
		warn(`[Gathering] no "{CFG.PocketTag}" markers on the map; gathering is unavailable`)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		readyAt[player] = nil
	end)
end

return GatheringService
