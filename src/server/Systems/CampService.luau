--!strict
-- Camp ownership. Slots come from Config.Camps; a player claims a free slot and
-- the camp model is cloned there. Nothing is hard-wired to a player or slot, so
-- growing the ring (6 -> 12) is a config + geometry change.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CampLayout = require(ReplicatedStorage.Shared.Util.CampLayout)
local Config = require(ReplicatedStorage.Shared.Config)

export type Markers = {
	cauldron: BasePart,
	wood: BasePart,
	cupboard: BasePart,
	chop: BasePart,
	grind: BasePart,
}

export type Camp = {
	slot: number,
	owner: Player,
	model: Model,
	cframe: CFrame,
	markers: Markers,
}

local CampService = {}

local campsBySlot: { [number]: Camp } = {}
local campsByPlayer: { [Player]: Camp } = {}
local claimedListeners: { (Camp) -> () } = {}
local releasedListeners: { (Camp) -> () } = {}

local campsFolder: Folder

local function findPart(root: Instance, path: { string }): BasePart
	local node: Instance = root
	for _, name in path do
		local child = node:FindFirstChild(name)
		assert(child, `camp template is missing {table.concat(path, ".")}`)
		node = child
	end
	assert(node:IsA("BasePart"), `{table.concat(path, ".")} must be a BasePart`)
	return node
end

local function template(): Model
	local assets = ServerStorage:FindFirstChild("Assets")
	local model = assets and assets:FindFirstChild("CampTemplate")
	assert(model and model:IsA("Model"), "ServerStorage.Assets.CampTemplate is missing")
	return model
end

-- Scale the arena shell and move each station to its scaled mount point.
-- Stations keep their real size; only the space between them grows.
local function applyArenaScale(model: Model, scale: number)
	local arena = model:FindFirstChild("Pack01_Arena")
	local equipment = model:FindFirstChild("Equipment")
	if scale == 1 or not arena or not arena:IsA("Model") or not equipment then
		return
	end
	arena.WorldPivot = CFrame.identity
	arena:ScaleTo(scale)
	local mounts = arena:FindFirstChild("Mounts")
	if not mounts then
		return
	end
	for _, station in equipment:GetChildren() do
		local origin = station:FindFirstChild("MountOrigin")
		local mount = mounts:FindFirstChild(station.Name)
		if
			station:IsA("Model")
			and origin
			and origin:IsA("BasePart")
			and mount
			and mount:IsA("BasePart")
		then
			station:PivotTo(CFrame.new(mount.Position - origin.Position) * station:GetPivot())
		end
	end
end

function CampService.onClaimed(listener: (Camp) -> ())
	table.insert(claimedListeners, listener)
	for _, camp in campsBySlot do
		task.spawn(listener, camp)
	end
end

function CampService.onReleased(listener: (Camp) -> ())
	table.insert(releasedListeners, listener)
end

function CampService.get(player: Player): Camp?
	return campsByPlayer[player]
end

-- Claim the next free slot for a player. Returns the existing camp if they
-- already own one, or nil when every slot is taken.
function CampService.claim(player: Player): Camp?
	local existing = campsByPlayer[player]
	if existing then
		return existing
	end

	local taken: { [number]: boolean } = {}
	for slot in campsBySlot do
		taken[slot] = true
	end
	local slot = CampLayout.firstFree(Config.Camps.ClaimOrder, Config.Camps.SlotCount, taken)
	if not slot then
		warn(`[CampService] no free camp for {player.Name}`)
		return nil
	end

	local cframe = CampLayout.slotCFrame(slot, Config.Camps)
	local model = template():Clone()
	model.Name = `Camp_{slot}`
	-- Template is authored with its tower end at the origin, facing +Z.
	model.WorldPivot = CFrame.identity
	applyArenaScale(model, Config.Camps.ArenaScale)
	model:PivotTo(cframe)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model:SetAttribute("CampSlot", slot)
	model:SetAttribute("OwnerUserId", player.UserId)

	local camp: Camp = {
		slot = slot,
		owner = player,
		model = model,
		cframe = cframe,
		markers = {
			cauldron = findPart(model, { "Equipment", "Cauldron", "Interact" }),
			wood = findPart(model, { "Equipment", "WoodRack", "Interact" }),
			cupboard = findPart(model, { "Equipment", "HerbCupboard", "Interact" }),
			chop = findPart(model, { "Equipment", "ChoppingStation", "Interact" }),
			grind = findPart(model, { "Equipment", "GrindingStation", "Interact" }),
		},
	}
	model.Parent = campsFolder
	campsBySlot[slot] = camp
	campsByPlayer[player] = camp

	for _, listener in claimedListeners do
		task.spawn(listener, camp)
	end
	return camp
end

function CampService.release(player: Player)
	local camp = campsByPlayer[player]
	if not camp then
		return
	end
	campsByPlayer[player] = nil
	campsBySlot[camp.slot] = nil
	for _, listener in releasedListeners do
		task.spawn(listener, camp)
	end
	camp.model:Destroy()
end

-- Is a world position inside this camp's wedge footprint?
function CampService.contains(camp: Camp, position: Vector3): boolean
	local f = Config.Camps.Footprint
	return CampLayout.isInside(
		camp.cframe,
		position,
		f.Depth,
		f.HalfWidthNear,
		f.HalfWidthFar,
		f.Margin
	)
end

-- Where the owner's character should appear, facing the cauldron/hub.
function CampService.spawnCFrame(camp: Camp): CFrame
	local offset = Config.Camps.SpawnOffset
	local s = Config.Camps.ArenaScale
	local position =
		camp.cframe:PointToWorldSpace(Vector3.new(offset.X * s, offset.Y, offset.Z * s))
	local facing = camp.cframe.Position
	return CFrame.lookAt(position, Vector3.new(facing.X, position.Y, facing.Z))
end

local function moveToCamp(player: Player, character: Model)
	local camp = campsByPlayer[player]
	if not camp then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root and campsByPlayer[player] == camp then
		character:PivotTo(CampService.spawnCFrame(camp))
	end
end

local function onPlayerAdded(player: Player)
	if Config.Camps.AutoClaimOnJoin then
		CampService.claim(player)
	end
	player.CharacterAdded:Connect(function(character: Model)
		moveToCamp(player, character)
	end)
	local character = player.Character
	if character then
		task.spawn(moveToCamp, player, character)
	end
end

function CampService.init()
	local folder = Instance.new("Folder")
	folder.Name = "Camps"
	folder.Parent = workspace
	campsFolder = folder
end

function CampService.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(CampService.release)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return CampService
