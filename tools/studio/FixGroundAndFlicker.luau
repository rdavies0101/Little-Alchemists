-- Studio-only (command bar). Not run in CI and not yet tested in Studio.
-- 1) Paints the terrain under every landmark and social hub stone.
-- 2) Steps overlapping street/plaza tiles apart in height so they stop z-fighting.
-- Usage: paste this file into the Studio command bar as a function body, then call it with 2.5
local Workspace = game:GetService("Workspace")

return function(margin: number?)
	local pad = margin or 2.5
	local town = Workspace:FindFirstChild("LA_Town") or Workspace:FindFirstChild("LA_Town_V14")
	assert(town, "no LA_Town folder")
	local terrain = Workspace.Terrain

	-- 1) Stone under landmarks: every Model in Landmarks / SocialHubs folders.
	local painted = 0
	for _, folderName in { "Landmarks", "SocialHubs" } do
		local folder = town:FindFirstChild(folderName)
		if folder then
			for _, model in folder:GetChildren() do
				if model:IsA("Model") then
					local cf, size = model:GetBoundingBox()
					local footprint = Vector3.new(size.X + pad * 2, 6, size.Z + pad * 2)
					-- Only replace grass-like materials so cliffs and water stay untouched.
					local region = Region3.new(cf.Position - footprint / 2, cf.Position + footprint / 2):ExpandToGrid(4)
					for _, from in { Enum.Material.Grass, Enum.Material.LeafyGrass, Enum.Material.Ground, Enum.Material.Mud } do
						terrain:ReplaceMaterial(region, 4, from, Enum.Material.Cobblestone)
					end
					painted += 1
				end
			end
		end
	end

	-- 2) Coplanar street tiles: nudge each tile up by a tiny, unique amount.
	local streets = town:FindFirstChild("Streets") or town:FindFirstChild("City_Streets")
	local nudged = 0
	if streets then
		local tiles = {}
		for _, d in streets:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(tiles, d)
			end
		end
		-- Plazas and squares sit over streets, so sort by name: Streets < Squares < Plaza.
		local rank = { Streets = 0, Squares = 1, Plaza = 2 }
		table.sort(tiles, function(a, b)
			local ra = rank[string.split(a.Name, "_")[1]] or 0
			local rb = rank[string.split(b.Name, "_")[1]] or 0
			return ra < rb
		end)
		for i, tile in tiles do
			local layer = rank[string.split(tile.Name, "_")[1]] or 0
			tile.CFrame += Vector3.new(0, 0.04 * layer + 0.002 * (i % 10), 0)
			tile.CastShadow = false
			nudged += 1
		end
	end
	print(`[FixGroundAndFlicker] stone under {painted} landmarks, nudged {nudged} street parts`)
end
