--!strict
-- Builds the greybox town at server start: three tiers as plain blocks, the
-- hub plaza with its hex tower and camp slot outlines, roads, stairs, bridges,
-- simple landmarks, trees, and tagged marker parts for later systems
-- (CustomerSpot, GatheringPocket, DispenserPad). Everything comes from
-- Config.Map and shared/Map/TownLayout.luau; nothing here is gameplay.
--
-- Performance: ~400 anchored parts, mostly large and flat. Background parts
-- skip shadows and touch events, and nothing here moves after it is built.

local CollectionService = game:GetService("CollectionService")
local GeometryService = game:GetService("GeometryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CampLayout = require(ReplicatedStorage.Shared.Util.CampLayout)
local CentralHub = require(script.Parent.Parent.Lib.CentralHub)
local Config = require(ReplicatedStorage.Shared.Config)
local TownLayout = require(ReplicatedStorage.Shared.Map.TownLayout)

type Level = TownLayout.Level

local MapService = {}

local MAP = Config.Map
local SLAB_BOTTOM = -36
-- Small height steps so overlapping flat parts never z-fight.
local GROUND_DROP = 0.2 -- slab tops sit this far below their level
local ROAD_RISE = 0.06 -- road tops above the slab top

local STONE = Color3.fromRGB(196, 178, 150)
local PLAZA = Color3.fromRGB(224, 208, 178)
local WALK = Color3.fromRGB(236, 224, 198)
local ROAD = Color3.fromRGB(226, 210, 176)
local CLIFF = Color3.fromRGB(128, 120, 108)
local MARKER_GREY = Color3.fromRGB(160, 160, 166)

local root: Folder

local function levelTop(level: Level): number
	return MAP.Levels[level] - GROUND_DROP
end

type PartOptions = {
	shape: Enum.PartType?,
	material: Enum.Material?,
	transparency: number?,
	collide: boolean?,
	shadow: boolean?,
	query: boolean?,
}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	options: PartOptions?
): Part
	local o: PartOptions = options or {}
	local p = Instance.new("Part")
	if o.shape then
		p.Shape = o.shape
	end
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = o.material or Enum.Material.SmoothPlastic
	p.Transparency = o.transparency or 0
	p.Anchored = true
	p.CanCollide = if o.collide == nil then true else o.collide
	p.CanTouch = false
	p.CanQuery = if o.query == nil then true else o.query
	p.CastShadow = o.shadow == true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A flat disc whose top is at `top` (cylinders lie along X, so turn them up).
local function disc(
	parent: Instance,
	name: string,
	center: Vector3,
	radius: number,
	thickness: number,
	top: number,
	color: Color3,
	options: PartOptions?
): Part
	local o: PartOptions = options or {}
	o.shape = Enum.PartType.Cylinder
	return part(
		parent,
		name,
		Vector3.new(thickness, radius * 2, radius * 2),
		CFrame.new(center.X, top - thickness / 2, center.Z) * CFrame.Angles(0, 0, math.pi / 2),
		color,
		o
	)
end

-- A flat strip between two points on the ground (x, z), top at `top`.
local function strip(
	parent: Instance,
	name: string,
	a: Vector2,
	b: Vector2,
	width: number,
	top: number,
	color: Color3,
	thickness: number?
): Part?
	local length = (b - a).Magnitude
	if length < 0.01 then
		return nil
	end
	local t = thickness or 0.2
	local mid = (a + b) / 2
	local center = Vector3.new(mid.X, top - t / 2, mid.Y)
	local target = Vector3.new(b.X, top - t / 2, b.Y)
	return part(
		parent,
		name,
		Vector3.new(width, t, length),
		CFrame.lookAt(center, target),
		color,
		{ material = Enum.Material.SmoothPlastic }
	)
end

local function label(adornee: BasePart, text: string, height: number, maxDistance: number?)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(170, 30)
	gui.StudsOffsetWorldSpace = Vector3.new(0, height, 0)
	gui.MaxDistance = maxDistance or MAP.LabelDistance
	gui.LightInfluence = 0
	gui.Adornee = adornee
	local textLabel = Instance.new("TextLabel")
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextScaled = true
	textLabel.Text = text
	textLabel.TextColor3 = Color3.fromRGB(255, 248, 232)
	textLabel.TextStrokeTransparency = 0.35
	textLabel.Parent = gui
	gui.Parent = adornee
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Clearance checks so trees and houses stay off roads and landmarks -----------

local function segmentDistance(p: Vector2, a: Vector2, b: Vector2): number
	local ab = b - a
	local lengthSq = ab:Dot(ab)
	local t = if lengthSq > 0 then math.clamp((p - a):Dot(ab) / lengthSq, 0, 1) else 0
	return (p - (a + ab * t)).Magnitude
end

local function isClear(p: Vector2, margin: number): boolean
	if p.Magnitude < MAP.Hub.PlazaRadius + 12 + margin then
		return false
	end
	for _, road in TownLayout.roads do
		for i = 1, #road.points - 1 do
			if segmentDistance(p, road.points[i], road.points[i + 1]) < road.width / 2 + margin then
				return false
			end
		end
	end
	for _, l in TownLayout.landmarks do
		if
			math.abs(p.X - l.x) < l.sizeX / 2 + margin
			and math.abs(p.Y - l.z) < l.sizeZ / 2 + margin
		then
			return false
		end
	end
	for _, s in TownLayout.stairs do
		if math.abs(p.X - s.x) < s.width / 2 + margin and math.abs(p.Y - s.edgeZ) < 36 + margin then
			return false
		end
	end
	for _, b in TownLayout.bridges do
		if math.abs(p.X - b.x) < b.width / 2 + margin then
			if p.Y > b.fromZ - 12 - margin and p.Y < b.toZ + 12 + margin then
				return false
			end
		end
	end
	for _, pocket in TownLayout.gatheringPockets do
		if (p - Vector2.new(pocket.x, pocket.z)).Magnitude < pocket.radius + margin then
			return false
		end
	end
	for _, spot in TownLayout.customerSpots do
		if (p - Vector2.new(spot.x, spot.z)).Magnitude < 6 + margin then
			return false
		end
	end
	return true
end

-- Which tier a point is on, or nil for the river, cliff edge or off the map.
local function levelAt(p: Vector2): Level?
	for _, slab in TownLayout.slabs do
		if
			p.X > slab.minX + 10
			and p.X < slab.maxX - 10
			and p.Y > slab.minZ + 10
			and p.Y < slab.maxZ - 10
		then
			return slab.level
		end
	end
	return nil
end

-- Builders --------------------------------------------------------------------

local function buildGround(parent: Folder)
	local ground = folder(parent, "Ground")
	-- A square hole through the slab under the hub's sunken pit, just wider than
	-- the pit; its corners hide under the hub's walkway ring.
	local hub = Config.Camps.HubCenter
	local hole = MAP.CentralHub.PitCutRadius + 0.4
	for _, slab in TownLayout.slabs do
		local top = levelTop(slab.level)
		local function box(name: string, minX: number, maxX: number, minZ: number, maxZ: number)
			if maxX - minX < 0.01 or maxZ - minZ < 0.01 then
				return
			end
			part(
				ground,
				name,
				Vector3.new(maxX - minX, top - SLAB_BOTTOM, maxZ - minZ),
				CFrame.new((minX + maxX) / 2, (top + SLAB_BOTTOM) / 2, (minZ + maxZ) / 2),
				slab.color,
				{ material = Enum.Material.Grass }
			)
		end
		local hx0, hx1, hz0, hz1 = hub.X - hole, hub.X + hole, hub.Z - hole, hub.Z + hole
		if hx0 > slab.minX and hx1 < slab.maxX and hz0 > slab.minZ and hz1 < slab.maxZ then
			box(`{slab.name}_N`, slab.minX, slab.maxX, slab.minZ, hz0)
			box(`{slab.name}_S`, slab.minX, slab.maxX, hz1, slab.maxZ)
			box(`{slab.name}_W`, slab.minX, hx0, hz0, hz1)
			box(`{slab.name}_E`, hx1, slab.maxX, hz0, hz1)
		else
			box(slab.name, slab.minX, slab.maxX, slab.minZ, slab.maxZ)
		end
	end
	-- Retaining wall face along the upper cliff (a stone skin over the slab edge).
	local upper = levelTop("Upper")
	local middle = levelTop("Middle")
	part(
		ground,
		"CliffFace",
		Vector3.new(840, upper - middle, 1),
		CFrame.new(0, (upper + middle) / 2, -259.6),
		CLIFF,
		{ material = Enum.Material.Slate, query = false }
	)
	-- The river: a shallow bed just below riverside height and a see-through
	-- water surface you can wade through.
	local r = TownLayout.river
	local riverside = levelTop("Riverside")
	local bedTop = riverside - 1.3
	part(
		ground,
		"RiverBed",
		Vector3.new(r.maxX - r.minX, bedTop - SLAB_BOTTOM, r.maxZ - r.minZ),
		CFrame.new((r.minX + r.maxX) / 2, (bedTop + SLAB_BOTTOM) / 2, (r.minZ + r.maxZ) / 2),
		Color3.fromRGB(96, 110, 96),
		{ material = Enum.Material.Mud }
	)
	part(
		ground,
		"RiverWater",
		Vector3.new(r.maxX - r.minX, 0.4, r.maxZ - r.minZ),
		CFrame.new((r.minX + r.maxX) / 2, riverside - 0.6, (r.minZ + r.maxZ) / 2),
		Color3.fromRGB(84, 170, 200),
		{ transparency = 0.35, collide = false, query = false, material = Enum.Material.Glass }
	)
	-- Invisible walls round the edge.
	local b = TownLayout.bounds
	-- From the bottom of the slabs to EdgeWallHeight above the upper tier.
	local h = levelTop("Upper") + MAP.EdgeWallHeight - SLAB_BOTTOM
	local y = SLAB_BOTTOM + h / 2
	local sizeX, sizeZ = b.maxX - b.minX, b.maxZ - b.minZ
	local walls = {
		{ Vector3.new(sizeX, h, 2), Vector3.new((b.minX + b.maxX) / 2, y, b.minZ - 1) },
		{ Vector3.new(sizeX, h, 2), Vector3.new((b.minX + b.maxX) / 2, y, b.maxZ + 1) },
		{ Vector3.new(2, h, sizeZ), Vector3.new(b.minX - 1, y, (b.minZ + b.maxZ) / 2) },
		{ Vector3.new(2, h, sizeZ), Vector3.new(b.maxX + 1, y, (b.minZ + b.maxZ) / 2) },
	}
	for i, w in walls do
		part(
			ground,
			`EdgeWall{i}`,
			w[1],
			CFrame.new(w[2]),
			STONE,
			{ transparency = 1, query = false }
		)
	end
end

-- Cuts a round hole through a flat disc (for the hub's sunken pit). The result
-- is visual only: the slab below (with its own hole) and the hub's colliders
-- carry the players. If the cut fails the disc is kept whole, without
-- collision, and the pit shows a floor at plaza height.
local function cutPit(layer: Part, center: Vector3, radius: number)
	layer.CanCollide = false
	layer.CanQuery = false
	local cutter = Instance.new("Part")
	cutter.Shape = Enum.PartType.Cylinder
	cutter.Size = Vector3.new(layer.Size.X + 2, radius * 2, radius * 2)
	cutter.CFrame = CFrame.new(center.X, layer.Position.Y, center.Z)
		* CFrame.Angles(0, 0, math.pi / 2)
	cutter.Anchored = true
	local ok, result = pcall(function()
		return GeometryService:SubtractAsync(layer, { cutter }, {
			CollisionFidelity = Enum.CollisionFidelity.Box,
			RenderFidelity = Enum.RenderFidelity.Precise,
			SplitApart = false,
		})
	end)
	cutter:Destroy()
	local cut = if ok and typeof(result) == "table" then result[1] else nil
	if not (cut and cut:IsA("BasePart")) then
		warn(`[MapService] could not cut the hub pit out of {layer.Name}: {result}`)
		return
	end
	cut.Name = layer.Name
	cut.Anchored = true
	cut.CanCollide = false
	cut.CanQuery = false
	cut.CanTouch = false
	cut.CastShadow = false
	cut.Parent = layer.Parent
	layer:Destroy()
end

local function buildHub(parent: Folder, external: boolean)
	local hub = folder(parent, "Hub")
	local camps = Config.Camps
	local h = MAP.Hub
	local center = camps.HubCenter
	local y0 = center.Y
	local slotCount = camps.SlotCount
	if not external then
		local pit = MAP.CentralHub.PitCutRadius
		-- Layered discs: outer ring walk, plaza, walk round the central hub. Each
		-- has the hub's sunken pit cut out of its middle.
		local layers = {
			disc(
				hub,
				"OuterWalk",
				center,
				h.PlazaRadius,
				2,
				y0 - 0.1,
				STONE,
				{ material = Enum.Material.Cobblestone }
			),
			disc(
				hub,
				"Plaza",
				center,
				h.OuterWalkInnerRadius,
				0.5,
				y0 - 0.08,
				PLAZA,
				{ material = Enum.Material.Sandstone }
			),
			disc(
				hub,
				"HubWalk",
				center,
				camps.InnerRadius,
				0.5,
				y0 - 0.06,
				WALK,
				{ material = Enum.Material.Sandstone }
			),
		}
		for _, layer in layers do
			cutPit(layer, center, pit)
		end

		-- Radial walks between neighbouring camps, from the hub walk to the outer ring.
		local spacing = 2 * math.pi / slotCount
		for i = 1, slotCount do
			local angle = CampLayout.slotAngle(i, slotCount) + spacing / 2
			local dir = Vector2.new(math.sin(angle), math.cos(angle))
			local a = Vector2.new(center.X, center.Z) + dir * (camps.InnerRadius - 2)
			local b = Vector2.new(center.X, center.Z) + dir * (h.OuterWalkInnerRadius + 2)
			strip(hub, `Lane{i}`, a, b, h.LaneWidth, y0 - 0.07, WALK)
		end

		-- The central hub tower: its walkway top sits just above the plaza.
		local origin = CFrame.new(center.X, y0 - 0.1, center.Z)
			* CFrame.Angles(0, math.rad(MAP.CentralHub.YawDegrees), 0)
		local tower = CentralHub.build(hub, origin)
		local labelAnchor = tower:FindFirstChild("BeaconAnchor", true)
		if labelAnchor and labelAnchor:IsA("BasePart") then
			label(labelAnchor, "Hub", 12, 400)
		end
	end

	-- Faint outline and number for every camp slot, so free slots are visible.
	if MAP.ShowSlotOutlines then
		local outlines = folder(hub, "SlotOutlines")
		local f = camps.Footprint
		local s = camps.ArenaScale
		local depth, near, far = f.Depth * s, f.HalfWidthNear * s, f.HalfWidthFar * s
		local color = Color3.fromRGB(170, 140, 200)
		for slot = 1, slotCount do
			local cf = CampLayout.slotCFrame(slot, camps)
			local function edge(name: string, from: Vector3, to: Vector3)
				local a = cf:PointToWorldSpace(from)
				local b = cf:PointToWorldSpace(to)
				local p = strip(
					outlines,
					name,
					Vector2.new(a.X, a.Z),
					Vector2.new(b.X, b.Z),
					1,
					y0 - 0.03,
					color
				)
				if p then
					p.CanCollide = false
					p.CanQuery = false
				end
			end
			edge(`Slot{slot}Left`, Vector3.new(-near, 0, 0), Vector3.new(-far, 0, depth))
			edge(`Slot{slot}Right`, Vector3.new(near, 0, 0), Vector3.new(far, 0, depth))
			edge(`Slot{slot}Back`, Vector3.new(-far, 0, depth), Vector3.new(far, 0, depth))
			local post = part(
				outlines,
				`Slot{slot}Post`,
				Vector3.new(1, 3, 1),
				cf * CFrame.new(near + 3, 1.4, -1.5),
				color,
				{ query = false, collide = false }
			)
			label(post, `Camp {slot}`, 3, 90)
		end
	end
end

local function buildRoads(parent: Folder)
	local roads = folder(parent, "Roads")
	for i, road in TownLayout.roads do
		local top = levelTop(road.level) + ROAD_RISE
		for j = 1, #road.points - 1 do
			strip(roads, `Road{i}_{j}`, road.points[j], road.points[j + 1], road.width, top, ROAD)
		end
		-- Round joints so bends do not show gaps.
		for j = 2, #road.points - 1 do
			local p = road.points[j]
			disc(
				roads,
				`Road{i}_Joint{j}`,
				Vector3.new(p.X, 0, p.Y),
				road.width / 2,
				0.2,
				top,
				ROAD
			)
		end
	end
end

local function buildStairs(parent: Folder)
	local stairs = folder(parent, "Stairs")
	local low, high = levelTop("Middle"), levelTop("Upper")
	local rise = high - low
	local steps = math.max(1, math.round(rise))
	local tread = 2.5
	for i, s in TownLayout.stairs do
		-- Step k = 0 touches the cliff and is the highest; steps go out south.
		for k = 0, steps - 1 do
			local top = low + rise * (steps - k) / (steps + 1)
			local z = s.edgeZ + tread * (k + 0.5)
			part(
				stairs,
				`Stair{i}_{k + 1}`,
				Vector3.new(s.width, top - low + 1, tread),
				CFrame.new(s.x, (top + low - 1) / 2, z),
				STONE,
				{ material = Enum.Material.Cobblestone }
			)
		end
		-- Low side walls.
		local length = tread * steps
		for side = -1, 1, 2 do
			part(
				stairs,
				`Stair{i}_Side{side}`,
				Vector3.new(1, rise + 2, length),
				CFrame.new(
					s.x + side * (s.width / 2 + 0.5),
					low + (rise + 2) / 2,
					s.edgeZ + length / 2
				),
				CLIFF,
				{ material = Enum.Material.Slate }
			)
		end
	end
end

local function buildBridges(parent: Folder)
	local bridges = folder(parent, "Bridges")
	local fromY, toY = levelTop("Middle"), levelTop("Riverside")
	for i, b in TownLayout.bridges do
		local a = Vector3.new(b.x, fromY, b.fromZ)
		local c = Vector3.new(b.x, toY, b.toZ)
		local length = (c - a).Magnitude
		local mid = (a + c) / 2
		local deck = CFrame.lookAt(mid, c)
		part(
			bridges,
			`Bridge{i}`,
			Vector3.new(b.width, 1, length),
			deck * CFrame.new(0, -0.5, 0),
			Color3.fromRGB(160, 116, 76),
			{ material = Enum.Material.WoodPlanks }
		)
		for side = -1, 1, 2 do
			part(
				bridges,
				`Bridge{i}_Rail{side}`,
				Vector3.new(0.8, 2.5, length),
				deck * CFrame.new(side * (b.width / 2 + 0.4), 1.25, 0),
				Color3.fromRGB(120, 84, 52),
				{ material = Enum.Material.Wood }
			)
		end
	end
end

local function buildLandmarks(parent: Folder)
	local landmarks = folder(parent, "Landmarks")
	for _, l in TownLayout.landmarks do
		local base = levelTop(l.level) + ROAD_RISE
		local p: Part
		if l.shape == "Disc" then
			p = disc(
				landmarks,
				l.name,
				Vector3.new(l.x, 0, l.z),
				l.sizeX / 2,
				0.3,
				base + 0.04,
				l.color,
				{
					material = Enum.Material.Grass,
				}
			)
		else
			p = part(
				landmarks,
				l.name,
				Vector3.new(l.sizeX, l.height + 0.3, l.sizeZ),
				CFrame.new(l.x, base + (l.height - 0.3) / 2, l.z),
				l.color,
				{ material = Enum.Material.SmoothPlastic, shadow = l.height > 1 }
			)
		end
		label(p, l.name, math.max(l.height, 0) + 6)
	end
	local market = levelTop("Middle") + ROAD_RISE
	for i, s in TownLayout.stalls do
		part(
			landmarks,
			`MarketStall{i}`,
			Vector3.new(12, 8, 8),
			CFrame.new(s.X, market + 4, s.Y),
			Color3.fromRGB(200, 120, 96),
			{ shadow = true }
		)
	end
	local houses = folder(parent, "Houses")
	for i, house in TownLayout.houses do
		local p = Vector2.new(house.x, house.z)
		if not isClear(p, math.max(house.sizeX, house.sizeZ) / 2) then
			warn(`[MapService] house {i} overlaps a road or landmark; skipped`)
			continue
		end
		local top = levelTop(house.level)
		part(
			houses,
			`House{i}`,
			Vector3.new(house.sizeX, 12, house.sizeZ),
			CFrame.new(house.x, top + 6, house.z),
			Color3.fromRGB(214, 180, 140),
			{ shadow = true }
		)
	end
end

local function buildTrees(parent: Folder)
	local trees = folder(parent, "Trees")
	local rng = Random.new(MAP.TreeSeed)
	local b = TownLayout.bounds
	local placed, attempts = 0, 0
	while placed < MAP.TreeCount and attempts < MAP.TreeCount * 40 do
		attempts += 1
		local p = Vector2.new(rng:NextNumber(b.minX, b.maxX), rng:NextNumber(b.minZ, b.maxZ))
		local level = levelAt(p)
		if not level or not isClear(p, 7) then
			continue
		end
		placed += 1
		local top = levelTop(level :: Level)
		local trunkHeight = rng:NextNumber(6, 9)
		local canopy = rng:NextNumber(9, 13)
		part(
			trees,
			`Trunk{placed}`,
			Vector3.new(trunkHeight, 1.6, 1.6),
			CFrame.new(p.X, top + trunkHeight / 2, p.Y) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(120, 86, 58),
			{ shape = Enum.PartType.Cylinder, query = false }
		)
		part(
			trees,
			`Canopy{placed}`,
			Vector3.new(canopy, canopy, canopy),
			CFrame.new(p.X, top + trunkHeight + canopy * 0.3, p.Y),
			Color3.fromRGB(96, 146, 84),
			{ shape = Enum.PartType.Ball, collide = false, query = false, shadow = true }
		)
	end
end

local function buildMarkers(parent: Folder, hubOnly: boolean)
	local markers = folder(parent, "Markers")

	local customers = folder(markers, "CustomerSpots")
	local spotList: { TownLayout.Spot } = if hubOnly then {} else TownLayout.customerSpots
	for _, spot in spotList do
		local top = levelTop(spot.level) + ROAD_RISE
		local p = part(
			customers,
			`CustomerSpot_{spot.id}`,
			Vector3.new(5, 0.2, 5),
			CFrame.new(spot.x, top + 0.04, spot.z),
			MARKER_GREY,
			{ collide = false, material = Enum.Material.SmoothPlastic }
		)
		p:SetAttribute("SpotId", spot.id)
		p:SetAttribute("District", spot.district)
		CollectionService:AddTag(p, "CustomerSpot")
	end

	local pockets = folder(markers, "GatheringPockets")
	local pocketList: { TownLayout.Pocket } = if hubOnly then {} else TownLayout.gatheringPockets
	for _, pocket in pocketList do
		local top = levelTop(pocket.level) + ROAD_RISE
		local p = disc(
			pockets,
			`GatheringPocket_{pocket.id}`,
			Vector3.new(pocket.x, 0, pocket.z),
			pocket.radius,
			0.2,
			top + 0.03,
			Color3.fromRGB(120, 190, 110),
			{ transparency = 0.45, collide = false }
		)
		p:SetAttribute("PocketId", pocket.id)
		p:SetAttribute("Kind", pocket.kind)
		CollectionService:AddTag(p, "GatheringPocket")
		label(p, `{pocket.kind} (gathering)`, 4, 120)
	end

	local dispensers = folder(markers, "DispenserPads")
	local center = Config.Camps.HubCenter
	for i, offset in MAP.DispenserPads do
		local position = center + offset
		local p = part(
			dispensers,
			`DispenserPad_{i}`,
			Vector3.new(7, 0.2, 7),
			CFrame.new(position.X, center.Y - 0.02, position.Z),
			Color3.fromRGB(200, 186, 150),
			{ collide = false, material = Enum.Material.Slate }
		)
		p:SetAttribute("Index", i)
		CollectionService:AddTag(p, "DispenserPad")
	end
end

-- The imported hub already in the Studio town: tag it and tell the client where
-- its middle is, so HubAnimationController can animate its crystal parts.
local function adoptStudioHub(hub: Model)
	local center = Config.Camps.HubCenter
	hub:SetAttribute("LAHub", true)
	hub:SetAttribute("Center", center)
	hub:SetAttribute("Look", "Studio")
	CollectionService:AddTag(hub, "CentralHub")
end

function MapService.init()
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		existing:Destroy()
	end
	root = Instance.new("Folder")
	root.Name = "Map"

	-- The real town is built by hand in Studio (Config.Map.StudioTown): its
	-- ground, roads, houses, bridges and the central hub are already in the
	-- place, so the generated greybox town stays out of the way. Only the
	-- camp-slot outlines and dispenser pads are added, round Config.Camps.HubCenter.
	local studio = MAP.StudioTown
	local town: Instance? = nil
	for _, name in studio.FolderNames do
		town = Workspace:FindFirstChild(name)
		if town then
			break
		end
	end
	if town then
		local hub = Workspace:FindFirstChild("LA_CentralHub")
		if hub and hub:IsA("Model") then
			adoptStudioHub(hub)
		else
			warn(
				"[MapService] Studio town found but no LA_CentralHub model; building the greybox hub"
			)
		end
		buildHub(root, hub ~= nil)
		buildMarkers(root, true)
		root.Parent = Workspace
		return
	end

	-- No Studio town (a bare Rojo place): the old greybox town, for quick tests.
	buildGround(root)
	buildHub(root, false)
	buildRoads(root)
	buildStairs(root)
	buildBridges(root)
	buildLandmarks(root)
	buildTrees(root)
	buildMarkers(root, false)
	root.Parent = Workspace
end

-- The tier a world position stands on (nil off the map), for later systems.
function MapService.levelAt(position: Vector3): Level?
	return levelAt(Vector2.new(position.X, position.Z))
end

return MapService
