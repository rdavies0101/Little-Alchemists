-- Studio-only: loads the street model asset and places each tile at its world centre.
-- GLB imports arrive rotated 180 degrees about Y, so each part is turned back.
local InsertService = game:GetService("InsertService")
local LOOK = {
	Streets = { Enum.Material.Cobblestone, Color3.fromRGB(150, 138, 120) },
	Squares = { Enum.Material.Pavement, Color3.fromRGB(196, 170, 128) },
	Plaza = { Enum.Material.Pavement, Color3.fromRGB(214, 200, 168) },
}
return function(assetId: number, centres: { [string]: { number } })
	local town = workspace:FindFirstChild("LA_Town") or Instance.new("Folder")
	town.Name = "LA_Town"
	town.Parent = workspace
	local holder = InsertService:LoadAsset(assetId)
	local model = holder:GetChildren()[1]
	model.Name = "Streets"
	for _, p in model:GetDescendants() do
		if p:IsA("MeshPart") then
			local c = centres[p.Name]
			assert(c, "no centre for " .. p.Name)
			p.CFrame = CFrame.new(c[1], c[2], c[3]) * CFrame.Angles(0, math.pi, 0)
			local look = LOOK[string.split(p.Name, "_")[1]]
			p.Material = look[1]
			p.Color = look[2]
			p.TextureID = ""
			for _, ch in p:GetChildren() do
				if ch:IsA("SurfaceAppearance") then
					ch:Destroy()
				end
			end
			p.RenderFidelity = Enum.RenderFidelity.Precise
			p.Anchored = true
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.CastShadow = false
		end
	end
	local old = town:FindFirstChild("Streets")
	if old then
		old:Destroy()
	end
	model.Parent = town
	holder:Destroy()
end
