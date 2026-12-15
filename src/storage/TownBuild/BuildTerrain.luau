-- Studio-only: rebuilds the town terrain from a height/material map image.
-- Image layout: 4-stud grid, rows = z, cols = x, origin (-1360, -1380).
-- R,G = 16-bit (h + 20) * 100, B = material * 36.
local AssetService = game:GetService("AssetService")
local MATS = {
	[0] = Enum.Material.Grass,
	[1] = Enum.Material.LeafyGrass,
	[2] = Enum.Material.Rock,
	[3] = Enum.Material.Ground,
	[4] = Enum.Material.Cobblestone,
	[5] = Enum.Material.Mud,
	[6] = Enum.Material.Sand,
}
local X0, Z0, YMIN = -1360, -1380, -24
local SHIFT = -2 -- terrain renders ~2 studs above the occupancy height
local WATER_Y = -1.5 + SHIFT
return function(assetId: number)
	local img = AssetService:CreateEditableImageAsync(Content.fromAssetId(assetId))
	local N = img.Size.X
	local buf = img:ReadPixelsBuffer(Vector2.zero, img.Size)
	local H, M = table.create(N * N, 0), table.create(N * N, 0)
	for k = 0, N * N - 1 do
		H[k + 1] = (buffer.readu8(buf, k * 4) * 256 + buffer.readu8(buf, k * 4 + 1)) / 100
			- 20
			+ SHIFT
		M[k + 1] = math.floor(buffer.readu8(buf, k * 4 + 2) / 36 + 0.5)
	end
	img:Destroy()
	local function at(i, j)
		i = math.clamp(i, 0, N - 1)
		j = math.clamp(j, 0, N - 1)
		return j * N + i + 1
	end
	local terrain = workspace.Terrain
	terrain:Clear()
	local CH, NV = 32, N - 1
	for cz = 0, math.ceil(NV / CH) - 1 do
		for cx = 0, math.ceil(NV / CH) - 1 do
			local vx0, vz0 = cx * CH, cz * CH
			local nx, nz = math.min(CH, NV - vx0), math.min(CH, NV - vz0)
			local hs, mats, hmax = {}, {}, WATER_Y
			for a = 1, nx do
				hs[a] = {}
				mats[a] = {}
				for c = 1, nz do
					local i, j = vx0 + a - 1, vz0 + c - 1
					local h = (
						H[at(i, j)]
						+ H[at(i + 1, j)]
						+ H[at(i, j + 1)]
						+ H[at(i + 1, j + 1)]
					) * 0.25
					local mat = M[at(i, j)]
					local hx = math.abs(H[at(i + 1, j)] - H[at(i, j)])
						+ math.abs(H[at(i + 1, j + 1)] - H[at(i, j + 1)])
					local hz = math.abs(H[at(i, j + 1)] - H[at(i, j)])
						+ math.abs(H[at(i + 1, j + 1)] - H[at(i + 1, j)])
					local m = MATS[mat]
					if math.max(hx, hz) / 8 > 1.2 and mat ~= 3 and mat ~= 4 then
						m = Enum.Material.Slate
					end
					hs[a][c] = h
					mats[a][c] = m
					if h > hmax then
						hmax = h
					end
				end
			end
			local ny = math.ceil((hmax - YMIN) / 4) + 1
			local mat3, occ3 = {}, {}
			for a = 1, nx do
				local mr, orow = table.create(ny), table.create(ny)
				mat3[a] = mr
				occ3[a] = orow
				for b = 1, ny do
					local mcol, ocol = table.create(nz), table.create(nz)
					mr[b] = mcol
					orow[b] = ocol
					local y0 = YMIN + (b - 1) * 4
					for c = 1, nz do
						local h = hs[a][c]
						local o = math.clamp((h - y0) / 4, 0, 1)
						if o <= 0.02 then
							if y0 + 2 < WATER_Y then
								mcol[c] = Enum.Material.Water
								ocol[c] = 1
							else
								mcol[c] = Enum.Material.Air
								ocol[c] = 0
							end
						else
							mcol[c] = if h - y0 > 10 then Enum.Material.Rock else mats[a][c]
							ocol[c] = o
						end
					end
				end
			end
			local p0 = Vector3.new(X0 + vx0 * 4, YMIN, Z0 + vz0 * 4)
			terrain:WriteVoxels(
				Region3.new(p0, p0 + Vector3.new(nx * 4, ny * 4, nz * 4)),
				4,
				mat3,
				occ3
			)
			task.wait()
		end
	end
end
