--!strict
-- Camp ownership. Slots come from Config.Camps; a player (or a test bot) claims
-- a free slot and the camp model is cloned there. Nothing is hard-wired to a
-- player or slot, so growing the ring (6 -> 12) is a config + geometry change.
-- Bots only borrow camps: when a player needs one and the ring is full, the
-- first bot camp is released for them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CampLayout = require(ReplicatedStorage.Shared.Util.CampLayout)
local ArenaStationAppearance = require(script.Parent.ArenaStationAppearance)
local CampDressing = require(script.Parent.CampDressing)
local DataService = require(script.Parent.DataService)
local Config = require(ReplicatedStorage.Shared.Config)

export type Markers = {
	cauldron: BasePart,
	fire: BasePart, -- the fire switch at the foot of the cauldron
	lever: BasePart, -- its moving lever (tilts with the fire's state)
	cupboard: BasePart,
	chop: BasePart,
	grind: BasePart,
	infuse: BasePart,
	bin: BasePart,
	exit: BasePart,
}

export type Camp = {
	slot: number,
	-- The player who owns it, or nil for a bot camp (see BotService).
	owner: Player?,
	ownerName: string,
	isBot: boolean,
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
		if station.Name == "HerbCupboard" and station:IsA("Model") then
			-- Placed separately by placeCupboard.
			continue
		end
		local origin = station:FindFirstChild("MountOrigin")
		local mount = mounts:FindFirstChild(station.Name)
		local custom = (Config.Camps.StationMounts :: any)[station.Name]
		if custom and station:IsA("Model") and origin and origin:IsA("BasePart") then
			-- Ring layout: move to the configured spot and turn to face the cauldron.
			local target =
				Vector3.new(custom.Mount.X * scale, custom.Mount.Y, custom.Mount.Z * scale)
			local turn = CFrame.Angles(0, math.rad(custom.YawDegrees), 0)
			station:PivotTo(
				CFrame.new(target) * turn * CFrame.new(-origin.Position) * station:GetPivot()
			)
		elseif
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

-- The herb cupboard goes to the back of the camp between the stairs, bigger,
-- facing the cauldron (Config.Camps.Cupboard). Scales about its own pivot, then
-- puts its MountOrigin on the target and turns it about that point.
local function placeCupboard(model: Model, arenaScale: number)
	local equipment = model:FindFirstChild("Equipment")
	local cupboard = equipment and equipment:FindFirstChild("HerbCupboard")
	if not cupboard or not cupboard:IsA("Model") then
		return
	end
	local origin = cupboard:FindFirstChild("MountOrigin")
	if not origin or not origin:IsA("BasePart") then
		return
	end
	local cfg = Config.Camps.Cupboard
	cupboard:ScaleTo(cfg.Scale)
	local target = Vector3.new(cfg.Mount.X * arenaScale, cfg.Mount.Y, cfg.Mount.Z * arenaScale)
	local turn = CFrame.Angles(0, math.rad(cfg.RotationDegrees), 0)
	cupboard:PivotTo(CFrame.new(target) * turn * CFrame.new(-origin.Position) * cupboard:GetPivot())
end

-- An invisible tall cylinder round the cauldron, as wide as its (dressed) body,
-- so players walk round it instead of stepping onto its stone ring or sinking
-- into the mesh. Safe to call again after the dressing changes.
local function fitCauldronBlocker(model: Model)
	local equipment = model:FindFirstChild("Equipment")
	local cauldron = equipment and equipment:FindFirstChild("Cauldron")
	local origin = cauldron and cauldron:FindFirstChild("MountOrigin")
	if not cauldron or not origin or not origin:IsA("BasePart") then
		return
	end
	local visual = cauldron:FindFirstChild("GuildCauldronVisual")
	local width = 6
	if visual and visual:IsA("BasePart") then
		width = math.max(visual.Size.X, visual.Size.Z)
	else
		local core = cauldron:FindFirstChild("CollisionCore")
		if core and core:IsA("BasePart") then
			width = math.max(core.Size.Y, core.Size.Z) * 1.4
		end
	end
	local existing = cauldron:FindFirstChild("CauldronBlocker")
	local blocker: Part
	if existing and existing:IsA("Part") then
		blocker = existing
	else
		blocker = Instance.new("Part")
		blocker.Name = "CauldronBlocker"
		blocker.Shape = Enum.PartType.Cylinder
		blocker.Transparency = 1
		blocker.Anchored = true
		blocker.CanCollide = true
		blocker.CanTouch = false
		blocker.CanQuery = false
		blocker.CastShadow = false
		blocker.Parent = cauldron
	end
	local height = 8
	blocker.Size = Vector3.new(height, width, width)
	-- Cylinders lie along X: stand it upright with its base on the floor.
	blocker.CFrame = CFrame.new(origin.Position + Vector3.new(0, height / 2, 0))
		* CFrame.Angles(0, 0, math.pi / 2)
end

-- Scale a station model about the middle of its base, keeping it on the floor.
local function scaleAboutBase(item: Model, factor: number)
	local cf, size = item:GetBoundingBox()
	local anchor = Vector3.new(cf.Position.X, cf.Position.Y - size.Y / 2, cf.Position.Z)
	item:ScaleTo(item:GetScale() * factor)
	local cf2, size2 = item:GetBoundingBox()
	local anchor2 = Vector3.new(cf2.Position.X, cf2.Position.Y - size2.Y / 2, cf2.Position.Z)
	item:PivotTo(item:GetPivot() + (anchor - anchor2))
end

-- An invisible exit marker at the entrance: the only way out of the camp.
local function buildExit(model: Model, arenaScale: number): BasePart
	local equipment = model:FindFirstChild("Equipment")
	assert(equipment, "camp template is missing Equipment")
	local marker = Instance.new("Part")
	marker.Name = "ExitMarker"
	marker.Size = Vector3.new(0.45, 0.45, 0.45)
	marker.Position = Vector3.new(0, 1, Config.Camps.ExitZ * arenaScale + 1.5)
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Parent = equipment
	return marker
end

-- The template has no bin, so build a simple barrel with an Interact marker.
-- Positioned in the template's local space (before the camp is moved into
-- its slot), scaled with the arena so it keeps its distance from the stations.
local function buildBin(model: Model, offset: Vector3, scale: number): BasePart
	local equipment = model:FindFirstChild("Equipment")
	assert(equipment, "camp template is missing Equipment")
	local bin = Instance.new("Model")
	bin.Name = "Bin"
	local base = Vector3.new(offset.X * scale, offset.Y, offset.Z * scale)

	local function cylinder(
		name: string,
		height: number,
		diameter: number,
		y: number,
		color: Color3,
		material: Enum.Material,
		collide: boolean
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(height, diameter, diameter)
		p.CFrame = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.CanCollide = collide
		p.CanTouch = false
		p.CanQuery = true
		p.CastShadow = true
		p.Parent = bin
		return p
	end
	cylinder("Barrel", 3.2, 2.6, 1.6, Color3.fromRGB(110, 76, 48), Enum.Material.WoodPlanks, true)
	cylinder("Opening", 0.1, 2.2, 3.2, Color3.fromRGB(30, 22, 20), Enum.Material.Slate, false)
	cylinder("HoopLow", 0.3, 2.72, 0.9, Color3.fromRGB(88, 88, 96), Enum.Material.Metal, false)
	cylinder("HoopHigh", 0.3, 2.72, 2.4, Color3.fromRGB(88, 88, 96), Enum.Material.Metal, false)

	local marker = Instance.new("Part")
	marker.Name = "Interact"
	marker.Size = Vector3.new(0.45, 0.45, 0.45)
	marker.Position = base + Vector3.new(0, 2.2, 0)
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Parent = bin

	local tag = Instance.new("BillboardGui")
	tag.Name = "Label"
	tag.Size = UDim2.fromOffset(70, 26)
	tag.StudsOffset = Vector3.new(0, 2.6, 0)
	tag.MaxDistance = 70
	tag.Adornee = marker
	tag.Parent = bin
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 20
	text.Text = "Bin"
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = tag

	bin.Parent = equipment
	return marker
end

-- The fire switch: a stone plate with a lever at the foot of the cauldron, on
-- the hub side. Flipping it turns the fire on or off (BrewingService tilts the
-- lever to match). Built after the stations are placed and scaled, in the
-- template's local space, from the cauldron's own fuel-input point.
local function buildFireSwitch(model: Model, gap: number): (BasePart, BasePart)
	local equipment = model:FindFirstChild("Equipment")
	assert(equipment, "camp template is missing Equipment")
	local cauldron = equipment:FindFirstChild("Cauldron")
	local input = cauldron and cauldron:FindFirstChild("FuelInput")
	assert(input and input:IsA("BasePart"), "camp template is missing Cauldron.FuelInput")
	local center = Vector3.new(input.Position.X, 0, input.Position.Z - gap)
	local switch = Instance.new("Model")
	switch.Name = "FireSwitch"

	local function part(
		name: string,
		size: Vector3,
		cframe: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = shape or Enum.PartType.Block
		p.Size = size
		p.CFrame = cframe
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = true
		p.Parent = switch
		return p
	end
	local plate = part(
		"Plate",
		Vector3.new(2.6, 0.5, 2),
		CFrame.new(center + Vector3.new(0, 0.25, 0)),
		Color3.fromRGB(122, 118, 126),
		Enum.Material.Slate
	)
	plate.Name = "Interact"
	local hinge = plate.CFrame * CFrame.new(0, 0.25, 0)
	part(
		"Slot",
		Vector3.new(0.5, 0.12, 1.5),
		hinge * CFrame.new(0, 0.02, 0),
		Color3.fromRGB(40, 36, 44),
		Enum.Material.Slate
	)
	local lever = part(
		"Lever",
		Vector3.new(0.35, 2, 0.35),
		hinge * CFrame.Angles(math.rad(-35), 0, 0) * CFrame.new(0, 1, 0),
		Color3.fromRGB(120, 84, 52),
		Enum.Material.Wood
	)
	part(
		"Knob",
		Vector3.new(0.9, 0.9, 0.9),
		lever.CFrame * CFrame.new(0, 1, 0),
		Color3.fromRGB(240, 147, 69),
		Enum.Material.Neon,
		Enum.PartType.Ball
	)

	local tag = Instance.new("BillboardGui")
	tag.Name = "Label"
	tag.Size = UDim2.fromOffset(110, 26)
	tag.StudsOffset = Vector3.new(0, 3.6, 0)
	tag.MaxDistance = 70
	tag.Adornee = plate
	tag.Parent = switch
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 20
	text.Text = "Fire switch"
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = tag

	switch.Parent = equipment
	return plate, lever
end

-- The steeping jar for infusing: a glass jar on a small stool. Its "Liquid"
-- part is recoloured by BrewingService while something steeps.
local function buildInfuser(model: Model, offset: Vector3, scale: number): BasePart
	local equipment = model:FindFirstChild("Equipment")
	assert(equipment, "camp template is missing Equipment")
	local jar = Instance.new("Model")
	jar.Name = "SteepingJar"
	local base = Vector3.new(offset.X * scale, offset.Y, offset.Z * scale)

	local function cylinder(
		name: string,
		height: number,
		diameter: number,
		y: number,
		color: Color3,
		material: Enum.Material,
		transparency: number,
		collide: boolean
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(height, diameter, diameter)
		p.CFrame = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		p.Color = color
		p.Material = material
		p.Transparency = transparency
		p.Anchored = true
		p.CanCollide = collide
		p.CanTouch = false
		p.CanQuery = true
		p.Parent = jar
		return p
	end
	local wood = Color3.fromRGB(110, 76, 48)
	cylinder("Stool", 2.2, 2.8, 1.1, wood, Enum.Material.WoodPlanks, 0, true)
	cylinder("Glass", 2.6, 2.2, 3.5, Color3.fromRGB(210, 236, 240), Enum.Material.Glass, 0.6, false)
	cylinder(
		"Liquid",
		2,
		2,
		3.25,
		Color3.fromRGB(196, 224, 232),
		Enum.Material.SmoothPlastic,
		0.55,
		false
	)
	cylinder("Lid", 0.3, 1.6, 4.95, wood, Enum.Material.Wood, 0, false)
	local assets = game:GetService("ServerStorage"):FindFirstChild("Assets")
	local artwork = assets and assets:FindFirstChild("PrepArtwork")
	local trim = artwork and artwork:FindFirstChild("SteepingJarTrim")
	if trim and trim:IsA("Model") then
		local details = trim:Clone()
		details:PivotTo(CFrame.new(base + Vector3.new(0, 2.24, 0)))
		details.Parent = jar
	end

	local marker = Instance.new("Part")
	marker.Name = "Interact"
	marker.Size = Vector3.new(0.45, 0.45, 0.45)
	marker.Position = base + Vector3.new(0, 2.4, 0)
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Parent = jar

	local tag = Instance.new("BillboardGui")
	tag.Name = "Label"
	tag.Size = UDim2.fromOffset(110, 26)
	tag.StudsOffset = Vector3.new(0, 3.4, 0)
	tag.MaxDistance = 70
	tag.Adornee = marker
	tag.Parent = jar
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 20
	text.Text = "Steeping jar"
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = tag

	ArenaStationAppearance.fitInfuser(jar)
	jar.Parent = equipment
	return marker
end

-- Tilt the fire switch lever to show whether the fire is on.
function CampService.setFireSwitch(camp: Camp, on: boolean)
	local lever = camp.markers.lever
	if lever:GetAttribute("On") == on then
		return
	end
	lever:SetAttribute("On", on)
	local plate = camp.markers.fire
	local hinge = plate.CFrame
		* CFrame.new(0, 0.25, 0)
		* CFrame.Angles(math.rad(if on then 35 else -35), 0, 0)
	lever.CFrame = hinge * CFrame.new(0, 1, 0)
	local knob = lever.Parent and lever.Parent:FindFirstChild("Knob")
	if knob and knob:IsA("BasePart") then
		knob.CFrame = lever.CFrame * CFrame.new(0, 1, 0)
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

local function freeSlot(): number?
	local taken: { [number]: boolean } = {}
	for slot in campsBySlot do
		taken[slot] = true
	end
	return CampLayout.firstFree(Config.Camps.ClaimOrder, Config.Camps.SlotCount, taken)
end

local function releaseCamp(camp: Camp)
	if campsBySlot[camp.slot] ~= camp then
		return
	end
	campsBySlot[camp.slot] = nil
	local owner = camp.owner
	if owner and campsByPlayer[owner] == camp then
		campsByPlayer[owner] = nil
	end
	for _, listener in releasedListeners do
		task.spawn(listener, camp)
	end
	camp.model:Destroy()
end

-- Hand the first bot camp (in slot order) back so a player can have it.
local function evictBot(): boolean
	local slots: { number } = {}
	for slot, camp in campsBySlot do
		if camp.isBot then
			table.insert(slots, slot)
		end
	end
	if #slots == 0 then
		return false
	end
	table.sort(slots)
	releaseCamp(campsBySlot[slots[1]])
	return true
end

local function build(slot: number, owner: Player?, ownerName: string): Camp
	local cframe = CampLayout.slotCFrame(slot, Config.Camps)
	local model = template():Clone()
	model.Name = `Camp_{slot}`
	-- Template is authored with its tower end at the origin, facing +Z.
	model.WorldPivot = CFrame.identity
	applyArenaScale(model, Config.Camps.ArenaScale)
	placeCupboard(model, Config.Camps.ArenaScale)
	local equipment = model:FindFirstChild("Equipment")
	if equipment then
		ArenaStationAppearance.fitPreparation(equipment)
		-- No woodpile any more: the fire is a switch at the cauldron.
		local woodRack = equipment:FindFirstChild("WoodRack")
		if woodRack then
			woodRack:Destroy()
		end
	end
	local binMarker = buildBin(model, Config.Camps.BinOffset, Config.Camps.ArenaScale)
	local exitMarker = buildExit(model, Config.Camps.ArenaScale)
	local infuseMarker = buildInfuser(model, Config.Camps.InfuserOffset, Config.Camps.ArenaScale)
	local stationScale = Config.Camps.StationScale
	if equipment and stationScale and stationScale ~= 1 then
		for _, item in equipment:GetChildren() do
			if item:IsA("Model") and item.Name ~= "HerbCupboard" then
				scaleAboutBase(item, stationScale)
			end
		end
	end
	local fireMarker, leverPart =
		buildFireSwitch(model, Config.Camps.FireSwitchGap * Config.Camps.ArenaScale)
	local profile = if owner then DataService.get(owner) else nil
	CampDressing.apply(
		model,
		CFrame.identity,
		CampDressing.tierFor(if profile then profile.stats.brewed else 0)
	)
	fitCauldronBlocker(model)
	model:PivotTo(cframe + Vector3.new(0, Config.Camps.GroundLift, 0))
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model:SetAttribute("CampSlot", slot)
	model:SetAttribute("OwnerUserId", if owner then owner.UserId else 0)
	model:SetAttribute("OwnerName", ownerName)
	model:SetAttribute("IsBot", owner == nil)

	local camp: Camp = {
		slot = slot,
		owner = owner,
		ownerName = ownerName,
		isBot = owner == nil,
		model = model,
		cframe = cframe,
		markers = {
			cauldron = findPart(model, { "Equipment", "Cauldron", "Interact" }),
			fire = fireMarker,
			lever = leverPart,
			cupboard = findPart(model, { "Equipment", "HerbCupboard", "Interact" }),
			chop = findPart(model, { "Equipment", "ChoppingStation", "Interact" }),
			grind = findPart(model, { "Equipment", "GrindingStation", "Interact" }),
			infuse = infuseMarker,
			bin = binMarker,
			exit = exitMarker,
		},
	}
	model.Parent = campsFolder
	campsBySlot[slot] = camp
	if owner then
		campsByPlayer[owner] = camp
	end

	for _, listener in claimedListeners do
		task.spawn(listener, camp)
	end
	return camp
end

-- Claim the next free slot for a player. Returns the existing camp if they
-- already own one, or nil when every slot is taken by players. A bot gives
-- up its camp if that is the only way to fit the player in.
function CampService.claim(player: Player): Camp?
	local existing = campsByPlayer[player]
	if existing then
		return existing
	end
	local slot = freeSlot()
	if not slot and evictBot() then
		slot = freeSlot()
	end
	if not slot then
		warn(`[CampService] no free camp for {player.Name}`)
		return nil
	end
	return build(slot, player, player.DisplayName)
end

-- Claim a free slot for a test bot. Bots never push anyone out: nil when full.
function CampService.claimForBot(name: string): Camp?
	local slot = freeSlot()
	if not slot then
		return nil
	end
	return build(slot, nil, name)
end

-- Is this camp still claimed (bots check this to know they were evicted)?
function CampService.isActive(camp: Camp): boolean
	return campsBySlot[camp.slot] == camp
end

function CampService.release(player: Player)
	local camp = campsByPlayer[player]
	if camp then
		releaseCamp(camp)
	end
end

function CampService.releaseBot(camp: Camp)
	if camp.isBot then
		releaseCamp(camp)
	end
end

-- Is a world position inside this camp's wedge footprint?
function CampService.contains(camp: Camp, position: Vector3): boolean
	local f = Config.Camps.Footprint
	local s = Config.Camps.ArenaScale
	return CampLayout.isInside(
		camp.cframe,
		position,
		f.Depth * s,
		f.HalfWidthNear * s,
		f.HalfWidthFar * s,
		f.Margin
	)
end

-- Where the owner's character should appear (facing per Config.Camps.SpawnFacesOutward).
function CampService.spawnCFrame(camp: Camp): CFrame
	local offset = Config.Camps.SpawnOffset
	local s = Config.Camps.ArenaScale
	local position =
		camp.cframe:PointToWorldSpace(Vector3.new(offset.X * s, offset.Y, offset.Z * s))
	local direction = camp.cframe:VectorToWorldSpace(Vector3.new(0, 0, 1))
	if not Config.Camps.SpawnFacesOutward then
		direction = -direction
	end
	return CFrame.lookAt(position, position + Vector3.new(direction.X, 0, direction.Z))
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
		-- No climbing: the camp is flat, and stepping up onto stations looks wrong.
		task.spawn(function()
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
			end
		end)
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

function CampService.refreshLayout(player: Player): string?
	local camp = campsByPlayer[player]
	local profile = DataService.get(player)
	if not camp or not profile then
		return nil
	end
	local tier = player:GetAttribute("PreviewCamp") or CampDressing.tierFor(profile.stats.brewed)
	if CampDressing.apply(camp.model, camp.cframe, tier) then
		fitCauldronBlocker(camp.model)
		return tier
	end
	return nil
end

function CampService.start()
	DataService.onLoaded(function(player)
		CampService.refreshLayout(player)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(CampService.release)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return CampService
