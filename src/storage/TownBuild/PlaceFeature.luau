-- Places one outer village feature set from layout rows "ti,x,y,z,yawDeg[,s];..." (x,y,z in town studs, kit authored frame).
-- opts: centre Vector3 (xz used), front Vector3 (unit xz dir the set's +Z front faces), flatten bool, waterY number?, name string
local CS = game:GetService("CollectionService")
local SS = game:GetService("ServerStorage")
local KITS = { o = SS.OuterVillageKit, n = SS.NatureKit2, t = SS.TownKit }
local NOCOLLIDE = {
	"Flower",
	"Grass",
	"Patch",
	"Meadow",
	"Ripple",
	"Foam",
	"Lily",
	"Water",
	"Bee",
	"Butterfly",
	"Banner",
	"Bunting",
	"Span",
	"Lantern",
	"Mushroom",
	"Herb",
	"Cattail",
	"Reed",
	"Fern",
	"Bush",
	"Shrub",
	"Mulch",
	"Border",
	"Rug",
	"Tuft",
	"Crop",
	"Seedling",
	"Basket",
	"Jar",
	"Shears",
	"Hook",
	"Oar",
	"Rod",
	"Smoker",
	"Frame",
	"Wax",
	"Pollen",
	"Can",
	"Pot",
	"Sack",
	"Tray",
	"Rope",
	"Net",
	"Buoy",
	"Lobster",
	"Floating",
	"Sapling",
	"Tree",
	"Oak",
	"Pine",
	"Willow",
	"Cypress",
	"Poplar",
}
local function noCollide(name)
	for _, w in NOCOLLIDE do
		if string.find(name, w) then
			return true
		end
	end
	return false
end
local rt = RaycastParams.new()
rt.FilterType = Enum.RaycastFilterType.Include
rt.FilterDescendantsInstances = { workspace.Terrain }
local function groundY(x, z)
	local h = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), rt)
	return h and h.Position.Y or nil, h
end
local M = {}
function M.flatten(cx, cz, halfX, halfZ, theta, baseY, blend)
	local T = workspace.Terrain
	local c, s = math.cos(theta), math.sin(theta)
	local R = math.max(halfX, halfZ) + blend
	local n = 0
	for gx = -R, R, 4 do
		for gz = -R, R, 4 do
			local wx, wz = cx + gx, cz + gz
			local lx = c * gx - s * gz
			local lz = s * gx + c * gz
			local dx = math.max(math.abs(lx) - halfX, 0)
			local dz = math.max(math.abs(lz) - halfZ, 0)
			local d = math.sqrt(dx * dx + dz * dz)
			if d < blend then
				local cur = groundY(wx, wz)
				if cur then
					local t = d / blend
					t = t * t * (3 - 2 * t)
					local target = baseY + (cur - baseY) * t
					if cur > target + 0.3 then
						T:FillBlock(
							CFrame.new(wx, (cur + target) / 2 + 2, wz),
							Vector3.new(4, cur - target + 4, 4),
							Enum.Material.Air
						)
						T:FillBlock(
							CFrame.new(wx, target - 2, wz),
							Vector3.new(4, 4, 4),
							Enum.Material.Grass
						)
					elseif cur < target - 0.3 then
						T:FillBlock(
							CFrame.new(wx, (cur + target) / 2 - 1, wz),
							Vector3.new(4, target - cur + 2, 4),
							Enum.Material.Grass
						)
					end
					n += 1
				end
			end
		end
		task.wait()
	end
	return n
end
function M.place(names, data, opts)
	local theta = math.atan2(-opts.front.X, -opts.front.Z)
	local rows = {}
	local hx, hz = 0, 0
	for row in string.gmatch(data, "[^;]+") do
		local v = {}
		for num in string.gmatch(row, "[^,]+") do
			table.insert(v, tonumber(num))
		end
		table.insert(rows, v)
		hx = math.max(hx, math.abs(v[2]))
		hz = math.max(hz, math.abs(v[4]))
	end
	local cx, cz = opts.centre.X, opts.centre.Z
	local reach = math.max(hx, hz) + 8
	local cleared = 0
	for _, m in workspace.LA_Town.Nature:GetDescendants() do
		if
			m:IsA("Model")
			and m.Parent
			and m.Parent:IsA("Model")
			and m:FindFirstChildWhichIsA("BasePart")
		then
			local p = m:GetPivot().Position
			if (Vector2.new(p.X - cx, p.Z - cz)).Magnitude < reach then
				m:Destroy()
				cleared += 1
			end
		end
	end
	local baseY = opts.baseY
	if opts.flatten then
		if not baseY then
			local hs = {}
			for gx = -hx, hx, 8 do
				for gz = -hz, hz, 8 do
					local y = groundY(cx + gx, cz + gz)
					if y then
						table.insert(hs, y)
					end
				end
			end
			table.sort(hs)
			baseY = hs[math.max(1, #hs // 2)]
		end
		M.flatten(cx, cz, hx + 6, hz + 6, theta, baseY, 28)
	end
	local plotCF = CFrame.new(cx, baseY or 0, cz) * CFrame.Angles(0, theta, 0)
	local folder = Instance.new("Model")
	folder.Name = opts.name
	folder.ModelStreamingMode = Enum.ModelStreamingMode.Nonatomic
	folder:SetAttribute("Feature", opts.name)
	local counts = { placed = 0, missing = 0, collide = 0 }
	for i, v in rows do
		local key = names[v[1] + 1]
		local kind, tn = string.sub(key, 1, 1), string.sub(key, 3)
		local tmpl = KITS[kind] and KITS[kind]:FindFirstChild(tn)
		if not tmpl then
			counts.missing += 1
			continue
		end
		local x, y, z, yaw, s = v[2], v[3], v[4], v[5], v[6] or 1
		local local_ = CFrame.new(-x, y, -z)
		local base
		if opts.waterY then
			local w = plotCF * local_
			if z <= -3.4 then
				base = CFrame.new(w.X, opts.waterY + y, w.Z) * plotCF.Rotation
			else
				local g = groundY(w.X, w.Z)
				base = CFrame.new(w.X, (g or opts.waterY) + math.max(y - 1.488, 0), w.Z)
					* plotCF.Rotation
			end
			base = base * CFrame.Angles(0, math.rad(yaw), 0)
		else
			base = plotCF * local_ * CFrame.Angles(0, math.rad(yaw), 0)
		end
		local m = Instance.new("Model")
		m.Name = (tn:gsub("^LA_OV_", ""):gsub("^LA_Nature_", ""):gsub("^LA_", ""))
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		for _, p in tmpl:GetChildren() do
			if p:IsA("BasePart") then
				local c = p:Clone()
				c.CFrame = base * CFrame.new(p.CFrame.Position * s) * p.CFrame.Rotation
				c.Size = p.Size * s
				c.Anchored = true
				c.CanTouch = false
				local big = c.Size.Y >= 3.5 and math.min(c.Size.X, c.Size.Z) >= 2.5
				if big and not noCollide(tn) then
					c.CanCollide = true
					c.CollisionFidelity = Enum.CollisionFidelity.Box
					counts.collide += 1
				else
					c.CanCollide = false
					c.CanQuery = false
					c.CollisionFidelity = Enum.CollisionFidelity.Box
				end
				if math.max(c.Size.X, c.Size.Y, c.Size.Z) < 4 then
					c.CastShadow = false
				end
				c.Parent = m
			end
		end
		if string.find(tn, "Pivot") then
			CS:AddTag(m, "FeatureSpinner")
		end
		CS:AddTag(m, "FeatureProp")
		m.Parent = folder
		counts.placed += 1
		if i % 120 == 0 then
			task.wait()
		end
	end
	local parent = workspace.LA_Town:FindFirstChild("Features") or Instance.new("Folder")
	parent.Name = "Features"
	parent.Parent = workspace.LA_Town
	local old = parent:FindFirstChild(opts.name)
	if old then
		old:Destroy()
	end
	folder.Parent = parent
	counts.cleared = cleared
	counts.baseY = baseY
	counts.theta = math.deg(theta)
	return folder, counts, plotCF
end
return M
