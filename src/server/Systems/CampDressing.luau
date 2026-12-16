--!strict
local ServerStorage = game:GetService("ServerStorage")
local CampDressing = {}

-- Profile totals count collected doses. Each standard batch yields three.
local ESTABLISHED_DOSES = 24
local MASTER_DOSES = 75

function CampDressing.tierFor(doses: number): string
	if doses >= MASTER_DOSES then
		return "Master"
	end
	if doses >= ESTABLISHED_DOSES then
		return "Established"
	end
	return "Starter"
end

local function flatten(model: Model, origin: CFrame)
	local arena = model:FindFirstChild("Pack01_Arena")
	if not arena then
		return
	end

	-- The stone floor already spans the full wedge, including beneath the old deck.
	local equipment = model:FindFirstChild("Equipment")
	local spare = equipment and equipment:FindFirstChild("SpareTable")
	local foot = spare and spare:FindFirstChild("MountOrigin")
	if spare and spare:IsA("Model") and foot and foot:IsA("BasePart") then
		local inward = origin:VectorToWorldSpace(Vector3.new(0, 0, -3))
		spare:PivotTo(
			spare:GetPivot() + inward + Vector3.yAxis * (origin.Position.Y - foot.Position.Y)
		)
	end
	local jar = equipment and equipment:FindFirstChild("SteepingJar")
	if jar and jar:IsA("Model") then
		-- Room to approach the wide vessel without clipping the right rail.
		jar:PivotTo(jar:GetPivot() + origin:VectorToWorldSpace(Vector3.new(-3, 0, 0)))
	end
	for _, name in { "UpperPlatform", "Awning", "Decor" } do
		local old = arena:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local boundaries = arena:FindFirstChild("Boundaries")
	if boundaries then
		for _, part in boundaries:GetDescendants() do
			if part:IsA("BasePart") then
				part.Transparency = 1
			end
		end
	end
end

-- The template's purple liquid disc (with its bubbles and spoon) was sized for
-- the old 2.9-wide body, so on the dressed cauldron it floated above and wider
-- than the rim. Shrink and lower it to sit just inside the dressed rim.
-- The fractions are guesses from screenshots: tune here if it still looks off.
local LIQUID_WIDTH_FRACTION = 0.66 -- liquid diameter / cauldron mesh width
local LIQUID_HEIGHT_FRACTION = 0.82 -- liquid surface height / cauldron mesh height
local SPOON_REACH_FRACTION = 0.9 -- spoon may reach this far across the liquid radius

local function fitLiquid(cauldron: Instance, marker: BasePart, visual: BasePart)
	local liquidModel = cauldron:FindFirstChild("Liquid")
	local surface = liquidModel and liquidModel:FindFirstChild("LiquidSurface")
	if not liquidModel or not surface or not surface:IsA("BasePart") then
		return
	end
	local oldCenter = surface.Position
	local oldDiameter = math.max(surface.Size.Y, surface.Size.Z)
	local k = visual.Size.X * LIQUID_WIDTH_FRACTION / oldDiameter
	local newCenter = Vector3.new(
		marker.Position.X,
		marker.Position.Y + visual.Size.Y * LIQUID_HEIGHT_FRACTION,
		marker.Position.Z
	)
	local parts: { BasePart } = {}
	for _, root in { liquidModel, cauldron:FindFirstChild("Spoon") } do
		if root then
			if root:IsA("BasePart") then
				table.insert(parts, root)
			end
			for _, part in root:GetDescendants() do
				if part:IsA("BasePart") then
					table.insert(parts, part)
				end
			end
		end
	end
	for _, part in parts do
		local offset = part.Position - oldCenter
		part.Size = part.Size * k
		part.CFrame = part.CFrame.Rotation + newCenter + offset * k
	end

	-- The spoon handle was modelled to poke out of the old pot; on the dressed
	-- cauldron it showed as a log sticking out sideways. Shrink the spoon about
	-- the liquid centre until all of it sits inside the liquid disc.
	local spoon = cauldron:FindFirstChild("Spoon")
	if spoon then
		local radius = visual.Size.X * LIQUID_WIDTH_FRACTION / 2 * SPOON_REACH_FRACTION
		local reach = 0
		local spoonParts: { BasePart } = {}
		if spoon:IsA("BasePart") then
			table.insert(spoonParts, spoon)
		end
		for _, part in spoon:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(spoonParts, part)
			end
		end
		for _, part in spoonParts do
			local flat =
				Vector3.new(part.Position.X - newCenter.X, 0, part.Position.Z - newCenter.Z)
			reach = math.max(reach, flat.Magnitude + math.max(part.Size.X, part.Size.Z) / 2)
		end
		if reach > radius and reach > 0 then
			local shrink = radius / reach
			for _, part in spoonParts do
				local offset = part.Position - newCenter
				part.Size = part.Size * shrink
				part.CFrame = part.CFrame.Rotation + newCenter + offset * shrink
			end
		end
	end
end

local function fitWorkshopCauldron(model: Model, tier: string)
	local assets = ServerStorage:FindFirstChild("Assets")
	local kit = assets and assets:FindFirstChild("GuildWorkshopKit")
	local equipment = model:FindFirstChild("Equipment")
	local cauldron = equipment and equipment:FindFirstChild("Cauldron")
	local marker = cauldron and cauldron:FindFirstChild("MountOrigin")
	if not kit or not cauldron or not marker or not marker:IsA("BasePart") then
		return
	end

	local modelTier = if tier == "Starter" or tier == "Established" then tier else "Master"
	local template = kit:FindFirstChild(modelTier .. "Cauldron", true)
	if not template or not template:IsA("MeshPart") then
		return
	end

	local visual = template:Clone()
	visual.Name = "GuildCauldronVisual"
	visual.CFrame = marker.CFrame * CFrame.new(0, visual.Size.Y / 2, 0)
	visual.Anchored = true
	visual.CanCollide = false
	visual.CanTouch = false
	visual.CanQuery = false
	local previous = cauldron:FindFirstChild(visual.Name)
	if previous then
		previous:Destroy()
	end
	-- The old pot's side pipe (Outlet) is a tan cylinder that lay on the floor
	-- beside the dressed cauldron, pointing at the player. Nothing uses it.
	local outlet = cauldron:FindFirstChild("Outlet")
	if outlet then
		for _, part in outlet:GetDescendants() do
			if part:IsA("BasePart") then
				part.Transparency = 1
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
			end
		end
	end
	for _, name in { "Hearth", "Body" } do
		local legacy = cauldron:FindFirstChild(name)
		if legacy then
			for _, part in legacy:GetDescendants() do
				if part:IsA("BasePart") then
					part.Transparency = 1
				end
			end
		end
	end
	visual.Parent = cauldron
	fitLiquid(cauldron, marker, visual)
end

function CampDressing.apply(model: Model, origin: CFrame, tier: string): boolean
	if model:GetAttribute("CampLayoutTier") == tier then
		return false
	end
	local layouts = ServerStorage:FindFirstChild("CampTierLayouts")
	local source = layouts and layouts:FindFirstChild(tier)
	if not source or not source:IsA("Model") then
		return false
	end

	local layout = source:Clone()
	layout.Name = "GuildCampDressing"
	layout:PivotTo(origin)
	local previous = model:FindFirstChild(layout.Name)
	if previous then
		previous:Destroy()
	else
		flatten(model, origin)
	end
	layout.Parent = model
	fitWorkshopCauldron(model, tier)
	model:SetAttribute("CampLayoutTier", tier)
	return true
end

return CampDressing
