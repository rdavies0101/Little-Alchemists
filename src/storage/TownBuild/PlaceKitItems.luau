-- Studio-only: clones TownKit templates into Workspace. rows = "templateIdx,groupIdx,x,y,z,yawDeg,isHouse;..."
-- Kit models are in kit-local space (base centre at origin, front +Z) but imported rotated 180 deg, hence the extra pi.
local CS = game:GetService("CollectionService")
return function(
	T: { string },
	groupNames: { string },
	rows: string,
	parentName: string,
	houseTag: string?
)
	local kit = game.ServerStorage.TownKit
	local root = workspace.LA_Town:FindFirstChild(parentName) or Instance.new("Folder")
	root.Name = parentName
	root.Parent = workspace.LA_Town
	local n = 0
	for row in string.gmatch(rows, "[^;]+") do
		local f = string.split(row, ",")
		local tname, gname = T[tonumber(f[1])], groupNames[tonumber(f[2])]
		local x, y, z, yaw, house =
			tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6]), f[7] == "1"
		local grp = root:FindFirstChild(gname)
		if not grp then
			grp = Instance.new("Model")
			grp.Name = gname
			grp.Parent = root
		end
		local m = kit[tname]:Clone()
		local base = CFrame.new(x, y - 0.1, z)
			* CFrame.Angles(0, math.rad(yaw), 0)
			* CFrame.Angles(0, math.pi, 0)
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") then
				p.CFrame = base * p.CFrame
			end
		end
		m.Name = string.gsub(tname, "^LA_[A-Za-z]+_", "")
		if house then
			CS:AddTag(m, houseTag or "HubHouse")
		else
			CS:AddTag(m, "HubProp")
		end
		m.Parent = grp
		n += 1
		if n % 60 == 0 then
			task.wait()
		end
	end
	return n
end
