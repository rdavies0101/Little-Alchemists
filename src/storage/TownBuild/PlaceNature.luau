-- Studio-only: places nature items encoded in an Image asset (see nature.py / encode.py).
-- Each item = 4 RGB pixels: tIdx, gIdx, x16, z16, y16, yaw8, scale8, 0xA5 check, n.
-- Templates come from ServerStorage.NatureKit or ServerStorage.TownKit (kit-local, imported rotated pi).
local AssetService = game:GetService("AssetService")
local CS = game:GetService("CollectionService")
local TREE = {}
for _, n in
	{
		"OakLarge",
		"OakMedium",
		"AutumnOak",
		"Poplar",
		"Cypress",
		"PineTree",
		"BlossomTree",
		"FruitTree",
		"YoungOrchardTree",
		"Willow",
		"MagicTree",
		"TwistedDeadTree",
		"AncientTree",
		"LanternTree",
	}
do
	TREE["LA_Nature_" .. n] = true
end
TREE["LA_Social_ConiferCluster"] = true
local SOLID = {}
for _, n in
	{
		"LA_Nature_Rock",
		"LA_Nature_StandingStone",
		"LA_Nature_StandingStoneLarge",
		"LA_Nature_HedgeEdge",
		"LA_Nature_HedgeCorner",
		"LA_Nature_StonePlanter",
		"LA_Nature_RaisedPlanterIsland",
		"LA_Social_BoulderCluster",
		"LA_Social_FlowerPlanter",
		"LA_Nature_Crystals",
	}
do
	SOLID[n] = true
end
return function(
	imageId: number,
	T: { string },
	groups: { string },
	count: number,
	first: number?,
	last: number?
)
	local img = AssetService:CreateEditableImageAsync(Content.fromAssetId(imageId))
	local w, _h = img.Size.X, img.Size.Y
	local buf = img:ReadPixelsBuffer(Vector2.zero, img.Size)
	local per = w // 4
	local root = workspace.LA_Town:FindFirstChild("Nature") or Instance.new("Folder")
	root.Name = "Nature"
	root.Parent = workspace.LA_Town
	local bad, n = 0, 0
	local function byte(item, k) -- k = 0..11
		local r, c = item // per, item % per
		local px = c * 4 + k // 3
		return buffer.readu8(buf, ((r * w + px) * 4) + (k % 3))
	end
	for i = (first or 1) - 1, math.min(count, last or count) - 1 do
		if byte(i, 10) ~= 0xA5 then
			bad += 1
			continue
		end
		local t, g = T[byte(i, 0)], groups[byte(i, 1)]
		local x = (byte(i, 2) * 256 + byte(i, 3) - 32768) / 8
		local z = (byte(i, 4) * 256 + byte(i, 5) - 32768) / 8
		local y = (byte(i, 6) * 256 + byte(i, 7)) / 100 - 100
		local yaw = byte(i, 8) / 256 * 360
		local s = byte(i, 9) / 80
		local tmpl = game.ServerStorage.NatureKit2:FindFirstChild(t)
			or game.ServerStorage.NatureKit:FindFirstChild(t)
			or game.ServerStorage.TownKit:FindFirstChild(t)
		if not tmpl or not g then
			bad += 1
			continue
		end
		local grp = root:FindFirstChild(g)
		if not grp then
			grp = Instance.new("Model")
			grp.Name = g
			grp.Parent = root
		end
		local m = tmpl:Clone()
		local base = CFrame.new(x, y, z)
			* CFrame.Angles(0, math.rad(yaw), 0)
			* CFrame.Angles(0, math.pi, 0)
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") then
				local rel = p.CFrame
				p.Size = p.Size * s
				p.CFrame = base * (CFrame.new(rel.Position * s) * rel.Rotation)
				p.Anchored = true
				p.CanCollide = SOLID[t] == true
				p.CanTouch = false
				p.CanQuery = p.CanCollide
			end
		end
		if TREE[t] then
			local tr = Instance.new("Part")
			tr.Name = "TrunkCollider"
			tr.Shape = Enum.PartType.Cylinder
			tr.Size = Vector3.new(8 * s, 2.2 * s, 2.2 * s)
			tr.CFrame = CFrame.new(x, y + 4 * s, z) * CFrame.Angles(0, 0, math.pi / 2)
			tr.Anchored = true
			tr.Transparency = 1
			tr.CanTouch = false
			tr.CastShadow = false
			tr.Parent = m
		end
		m.Name = string.gsub(t, "^LA_%a+_", "")
		CS:AddTag(m, "Nature")
		m.Parent = grp
		n += 1
		if n % 150 == 0 then
			task.wait()
		end
	end
	img:Destroy()
	return n, bad
end
