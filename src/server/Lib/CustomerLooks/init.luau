local ServerStorage = game:GetService("ServerStorage")
local F = script:WaitForChild("GuildFolk")
local A = require(F.Appearance)
local C = require(F.Catalog)
local legacy = require(F.OriginalLooks)
local Looks = {}
local ready = false
local templates = {}
function Looks.refresh()
	legacy.refresh()
	ready = false
	table.clear(templates)
	local root = ServerStorage.Assets:FindFirstChild("GuildModules")
	if not root then
		return
	end
	for _, item in root:GetChildren() do
		if item:IsA("MeshPart") and item.MeshId ~= "" and C[item.Name] then
			if templates[item.Name] then
				warn("Duplicate Guild module", item.Name)
				return
			end
			templates[item.Name] = item
		end
	end
	for name in C do
		if not name:match("^Far_") and not templates[name] then
			warn("Guild Folk missing", name)
			return
		end
	end
	ready = true
end
-- Granny: the elderly regular who opens the game. A fixed human look with
-- white hair, a muted plum robe and a herbalist's kit (Appearance names only).
local GRANNY = {
	species = "Human",
	role = "Herbalist",
	seed = 1999,
	variant = 2,
	palette = 8,
	kit = 1,
	face = 2,
	hair = 4,
	hairColor = 7,
	beard = 0,
}

function Looks.mount(parent, floorCFrame, seed, preferredHeight, lookOverride: any?)
	if not ready then
		return legacy.mount(parent, floorCFrame, seed, preferredHeight)
	end
	local role = A.Roles[A.hash("job/" .. tostring(seed)) % #A.Roles + 1]
	local look = lookOverride or A.choose(role, seed, script:GetAttribute("AnimalPercent"))

	local model = Instance.new("Model")
	model.Name = "Appearance"
	local top = 0
	for _, d in A.parts(look, "near") do
		local p = templates[d.name]:Clone()
		for _, ch in p:GetChildren() do
			if not ch:IsA("SurfaceAppearance") then
				ch:Destroy()
			end
		end
		local m = C[d.name]
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.Massless = true
		p.PivotOffset = CFrame.identity
		p.Size = Vector3.new(unpack(m.size))
		p.CFrame = CFrame.new(unpack(m.center))
		top = math.max(top, m.center[2] + m.size[2] * 0.5)
		local tint = d.color and Color3.fromHex(d.color) or Color3.new(1, 1, 1)
		local surface = p:FindFirstChildOfClass("SurfaceAppearance")
		if surface then
			surface.Color = tint
			p.Color = Color3.new(1, 1, 1)
		else
			p.Color = tint
		end
		p.Parent = model
	end
	model.WorldPivot = CFrame.identity
	local factor = if preferredHeight
		then preferredHeight / model:GetExtentsSize().Y
		else Random.new(seed):NextNumber(1.84, 2.04)
	model:ScaleTo(factor)
	local bounds, size = model:GetBoundingBox()
	local bottom = bounds.Position.Y - size.Y * 0.5
	model:PivotTo(floorCFrame * CFrame.new(0, -bottom, 0) * CFrame.Angles(0, math.pi, 0))
	model.Parent = parent
	parent:SetAttribute("VisualVariant", A.key(look))
	return size.Y
end
-- Granny, a little shorter than other folk and leaning forward on her toes. Falls
-- back to an ordinary look until the Guild Folk modules are loaded.
function Looks.mountGranny(parent: Instance, floorCFrame: CFrame, preferredHeight: number?): number?
	local height = if preferredHeight then preferredHeight * 0.9 else 4.4
	local made: number? = Looks.mount(
		parent,
		floorCFrame * CFrame.Angles(math.rad(-6), 0, 0),
		GRANNY.seed,
		height,
		if ready then GRANNY else nil
	)
	if made then
		parent:SetAttribute("Granny", true)
	end
	return made
end

return Looks
