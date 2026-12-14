--!strict
-- The central hub tower in the middle of the camp ring (art/central-hub).
--
-- Ported from the art pack's SetupHub_CommandBar.lua so it runs at server start
-- instead of by hand in Studio:
--   * Collision is always the same simple invisible blocks: a walkable ring of
--     72 boxes, the pit floor, 6 x 5 stair blocks, the dais, the cauldron and
--     the six pillars. The mesh itself never collides.
--   * The look comes from the imported mesh model when there is one (a model
--     named LA_CentralHub in ServerStorage.Assets, or Config.Map.CentralHub
--     .ModelAssetId loaded with InsertService). Without it, greybox blocks of
--     the same shape stand in, so the layout can be played before the mesh is
--     uploaded.
--   * Crystal and cauldron lights, motes and a faint beacon, plus six
--     GrandBrewApproach markers on the pit floor (no gameplay yet).
--
-- Local hub space (from the mesh): origin at the centre on the walkway datum,
-- +Y up, walkway top at y = 0.12, pit floor at y = -2.88. Angles in this file
-- follow the mesh source: a point at angle a is (cos a, sin a) in (x, z).
-- With no yaw the stairs (30 + 60n degrees) face the camp entrances.

local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

local CentralHub = {}

local HUB = Config.Map.CentralHub
local MODEL_NAME = "LA_CentralHub"
local FOUNDATION_DIAMETER = 58
local FOUNDATION_HEIGHT = 4.52
-- Foundation spans y -4.4 to +0.12, so its centre is 2.14 below the datum.
local FOUNDATION_MID_Y = -2.14

local STONE = Color3.fromRGB(215, 181, 140)
local LIGHT_STONE = Color3.fromRGB(239, 210, 165)
local FLOOR = Color3.fromRGB(166, 160, 174)
local WOOD = Color3.fromRGB(131, 81, 57)
local ROOF = Color3.fromRGB(119, 80, 140)
local IRON = Color3.fromRGB(53, 49, 63)
local CRYSTAL = Color3.fromRGB(166, 92, 240)
local LIQUID = Color3.fromRGB(185, 74, 240)

type BlockOptions = {
	shape: Enum.PartType?,
	color: Color3?,
	material: Enum.Material?,
	visible: boolean?,
	collide: boolean?,
}

local function block(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	o: BlockOptions
): Part
	local p = Instance.new("Part")
	if o.shape then
		p.Shape = o.shape
	end
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Anchored = true
	p.CanCollide = o.collide ~= false
	p.CanTouch = false
	p.CastShadow = o.visible == true
	p.Transparency = if o.visible then 0 else 1
	p.Color = o.color or STONE
	p.Material = o.material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- An upright cylinder (Roblox cylinders lie along X) centred at local `pos`.
local function upright(origin: CFrame, pos: Vector3): CFrame
	return origin * CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2)
end

-- A box at local `pos`, turned so its X axis points out along angle `a`.
local function radial(origin: CFrame, pos: Vector3, a: number): CFrame
	return origin * CFrame.new(pos) * CFrame.Angles(0, -a, 0)
end

local function ringPoint(radius: number, a: number, y: number): Vector3
	return Vector3.new(radius * math.cos(a), y, radius * math.sin(a))
end

-- Collision (and, with `visible`, the greybox look of the same blocks).
local function buildColliders(model: Model, origin: CFrame, visible: boolean)
	local folder = Instance.new("Folder")
	folder.Name = "HubCollision"
	folder.Parent = model
	-- Never one solid disc across the pit: the walkable part is a ring.
	block(
		folder,
		"PitFloor",
		Vector3.new(1.52, 30.4, 30.4),
		upright(origin, Vector3.new(0, -3.64, 0)),
		{ shape = Enum.PartType.Cylinder, visible = visible, color = FLOOR }
	)
	for i = 0, 71 do
		local a = i * 2 * math.pi / 72
		block(
			folder,
			`WalkRing_{i}`,
			Vector3.new(13.5, 3, 2.52),
			radial(origin, ringPoint(21.75, a, -1.38), a),
			{ visible = visible, color = if i % 2 == 0 then FLOOR else LIGHT_STONE }
		)
	end
	for i = 0, 5 do
		local a = math.pi / 6 + i * math.pi / 3
		for j = 0, 4 do
			local r = 11.3 + (j + 0.5) * 0.8
			local h = (j + 1) * 0.6
			block(
				folder,
				`PitStep_{i}_{j}`,
				Vector3.new(0.8, h, 8),
				radial(origin, ringPoint(r, a, -2.88 + h / 2), a),
				{ visible = visible, color = if j % 2 == 0 then LIGHT_STONE else STONE }
			)
		end
	end
	block(
		folder,
		"Dais",
		Vector3.new(0.84, 16.8, 16.8),
		upright(origin, Vector3.new(0, -2.46, 0)),
		{ shape = Enum.PartType.Cylinder, visible = visible, color = LIGHT_STONE }
	)
	block(
		folder,
		"Cauldron",
		Vector3.new(4.75, 9.4, 9.4),
		upright(origin, Vector3.new(0, 0.35, 0)),
		{
			shape = Enum.PartType.Cylinder,
			visible = visible,
			color = IRON,
			material = Enum.Material.Metal,
		}
	)
	for i = 0, 5 do
		local a = i * math.pi / 3
		block(
			folder,
			`Pillar_{i + 1}`,
			Vector3.new(3.5, 14.8, 3.5),
			radial(origin, ringPoint(23, a, 7.4), a),
			{ visible = visible, color = WOOD, material = Enum.Material.Wood }
		)
	end
end

-- Greybox stand-ins for the mesh: roof, tower, crystal and the parts the client
-- animates, named like the mesh parts so the same setup and animation apply.
local function buildGreybox(model: Model, origin: CFrame)
	local folder = Instance.new("Folder")
	folder.Name = "Greybox"
	folder.Parent = model
	local function o(extra: BlockOptions): BlockOptions
		extra.visible = true
		extra.collide = false
		return extra
	end
	-- Ring beam on the pillars, a dome and a two-storey tower.
	for i = 0, 5 do
		local a = i * math.pi / 3 + math.pi / 6
		block(
			folder,
			`Beam_{i + 1}`,
			Vector3.new(3, 2.4, 24),
			radial(origin, ringPoint(23 * math.cos(math.pi / 6), a, 16), a),
			o({ color = WOOD, material = Enum.Material.Wood })
		)
	end
	block(
		folder,
		"Dome_Roof",
		Vector3.new(52, 22, 52),
		origin * CFrame.new(0, 18, 0),
		o({ shape = Enum.PartType.Ball, color = ROOF, material = Enum.Material.Slate })
	)
	block(
		folder,
		"Tower",
		Vector3.new(26, 12, 12),
		upright(origin, Vector3.new(0, 38, 0)),
		o({ shape = Enum.PartType.Cylinder, color = WOOD, material = Enum.Material.Wood })
	)
	block(
		folder,
		"Crown_Base",
		Vector3.new(2, 15, 15),
		upright(origin, Vector3.new(0, 52, 0)),
		o({ shape = Enum.PartType.Cylinder, color = ROOF })
	)
	local crystalLook = o({ color = CRYSTAL, material = Enum.Material.Neon })
	block(
		folder,
		"FX_Crystal",
		Vector3.new(4, 12, 4),
		origin * CFrame.new(0, 62, 0) * CFrame.Angles(0, math.pi / 4, 0),
		crystalLook
	)
	block(
		folder,
		"FX_OrbitRing1",
		Vector3.new(0.3, 13, 13),
		upright(origin, Vector3.new(0, 60, 0)),
		o({ shape = Enum.PartType.Cylinder, color = CRYSTAL, material = Enum.Material.ForceField })
	)
	block(
		folder,
		"FX_OrbitRing2",
		Vector3.new(0.3, 17, 17),
		upright(origin, Vector3.new(0, 63, 0)),
		o({ shape = Enum.PartType.Cylinder, color = CRYSTAL, material = Enum.Material.ForceField })
	)
	for i = 1, 3 do
		local a = i * 2 * math.pi / 3
		block(
			folder,
			`FX_Shard{i}`,
			Vector3.new(1, 2.4, 1),
			origin * CFrame.new(ringPoint(7, a, 64)),
			crystalLook
		)
	end
	block(
		folder,
		"FX_Liquid",
		Vector3.new(0.3, 7.6, 7.6),
		upright(origin, Vector3.new(0, 2.5, 0)),
		o({ shape = Enum.PartType.Cylinder, color = LIQUID, material = Enum.Material.Neon })
	)
end

-- The imported mesh model, if there is one, already scaled and placed.
local function loadMesh(origin: CFrame): Model?
	local source: Model? = nil
	local assets = ServerStorage:FindFirstChild("Assets")
	local stored = assets and assets:FindFirstChild(MODEL_NAME)
	if stored and stored:IsA("Model") then
		source = stored:Clone()
	elseif HUB.ModelAssetId > 0 then
		local ok, result = pcall(function()
			return InsertService:LoadAsset(HUB.ModelAssetId)
		end)
		if ok and result then
			-- LoadAsset wraps the asset in a Model; use the model holding Foundation.
			local foundation = result:FindFirstChild("Foundation", true)
			local holder = foundation and foundation:FindFirstAncestorWhichIsA("Model")
			if holder and holder ~= result then
				holder.Parent = nil
				result:Destroy()
			end
			source = holder
		else
			warn(
				`[CentralHub] could not load hub model {HUB.ModelAssetId}: {result}; using greybox`
			)
		end
	end
	if not source then
		return nil
	end
	local mesh: Model = source
	local foundation = mesh:FindFirstChild("Foundation", true)
	if not (foundation and foundation:IsA("BasePart")) then
		warn("[CentralHub] hub model has no Foundation part; using greybox")
		mesh:Destroy()
		return nil
	end
	-- Scale the whole model so the foundation is 58 across (importers may
	-- bring the GLB in as metres or studs).
	local across = math.max(foundation.Size.X, foundation.Size.Z)
	if across > 0 and math.abs(across / FOUNDATION_DIAMETER - 1) > 0.03 then
		mesh:ScaleTo(mesh:GetScale() * FOUNDATION_DIAMETER / across)
	end
	if math.abs(foundation.Size.Y - FOUNDATION_HEIGHT) > 0.2 then
		warn(
			`[CentralHub] Foundation is {foundation.Size.Y} tall, expected {FOUNDATION_HEIGHT}: is the model upright?`
		)
	end
	-- Move it so the foundation centre lands where the hub origin says.
	local offset = foundation.CFrame:ToObjectSpace(mesh:GetPivot())
	mesh:PivotTo(origin * CFrame.new(0, FOUNDATION_MID_Y, 0) * offset)
	mesh.Name = "Mesh"
	for _, d in mesh:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = true
		elseif d:IsA("PackageLink") then
			d:Destroy()
		end
	end
	return mesh
end

local function addLight(
	part: BasePart,
	name: string,
	color: Color3,
	range: number,
	brightness: number
)
	local light = Instance.new("PointLight")
	light.Name = name
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = part
end

local function addMotes(
	part: BasePart,
	name: string,
	color: Color3,
	rate: number,
	life: number,
	speed: number,
	size: number
)
	local e = Instance.new("ParticleEmitter")
	e.Name = name
	e.Color = ColorSequence.new(color)
	e.Rate = rate
	e.Lifetime = NumberRange.new(life, life * 1.4)
	e.Speed = NumberRange.new(speed, speed * 1.3)
	e.SpreadAngle = Vector2.new(20, 20)
	e.LightEmission = 0.85
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Parent = part
end

local function addEffects(model: Model, origin: CFrame)
	local crystal = model:FindFirstChild("FX_Crystal", true)
	if crystal and crystal:IsA("BasePart") then
		crystal.Material = Enum.Material.Neon
		addLight(crystal, "CrystalLight", Color3.fromRGB(181, 99, 255), 32, 2)
		addMotes(crystal, "CrystalMotes", Color3.fromRGB(215, 146, 255), 4, 3, 0.6, 0.3)
	end
	local liquid = model:FindFirstChild("FX_Liquid", true)
	if liquid and liquid:IsA("BasePart") then
		liquid.Material = Enum.Material.Neon
		addLight(liquid, "BrewLight", Color3.fromRGB(190, 78, 255), 18, 2)
		addMotes(liquid, "BrewMotes", Color3.fromRGB(224, 145, 255), 9, 2, 1.6, 0.5)
	end

	local markers = Instance.new("Folder")
	markers.Name = "HubMarkers"
	markers.Parent = model
	-- Where players will stand round the master cauldron for the Grand Brew.
	for i = 0, 5 do
		local b = i * math.pi / 3 + math.pi / 6
		local spot = origin * CFrame.new(ringPoint(10.5, b, -2.84))
		local marker = block(
			markers,
			`GrandBrewApproach_{i + 1}`,
			Vector3.one,
			CFrame.lookAt(spot.Position, (origin * CFrame.new(0, -2.84, 0)).Position),
			{ collide = false }
		)
		marker.CanQuery = false
	end
	-- One subtle vertical beacon above the crystal; cosmetic only.
	local anchor = block(
		markers,
		"BeaconAnchor",
		Vector3.one,
		origin * CFrame.new(0, 66, 0),
		{ collide = false }
	)
	anchor.CanQuery = false
	local low = Instance.new("Attachment")
	low.Parent = anchor
	local high = Instance.new("Attachment")
	high.Position = Vector3.new(0, 28, 0)
	high.Parent = anchor
	local beam = Instance.new("Beam")
	beam.Name = "Beacon"
	beam.Attachment0 = low
	beam.Attachment1 = high
	beam.FaceCamera = true
	beam.Width0 = 2.2
	beam.Width1 = 0.3
	beam.Color = ColorSequence.new(Color3.fromRGB(192, 108, 255))
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.68),
		NumberSequenceKeypoint.new(1, 1),
	})
	beam.LightEmission = 1
	beam.Parent = anchor
end

-- Builds the hub with its local datum at `origin` and parents it to `parent`.
-- Yields while the mesh model loads.
function CentralHub.build(parent: Instance, origin: CFrame): Model
	local model = Instance.new("Model")
	model.Name = MODEL_NAME
	-- Always streamed in: it is the landmark everyone navigates by, and the
	-- client animates its crystal parts.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model:SetAttribute("LAHub", true)
	model:SetAttribute("Center", origin.Position)
	CollectionService:AddTag(model, "CentralHub")

	local mesh = loadMesh(origin)
	buildColliders(model, origin, mesh == nil)
	if mesh then
		mesh.Parent = model
		model:SetAttribute("Look", "Mesh")
	else
		buildGreybox(model, origin)
		model:SetAttribute("Look", "Greybox")
	end
	addEffects(model, origin)
	model.Parent = parent
	return model
end

return CentralHub
