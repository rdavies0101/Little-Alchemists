local manifest = require(script.Parent.CutManifest)
local T = { names = {}, paths = {}, width = 3.95, height = 16 }
for key, data in manifest do
	T.names[key:lower()] = key
	T.paths[key] = {}
	for i, s in data.steps do
		local p = data.poses[s.phase]
		local cf = CFrame.new(unpack(p.offset))
			* CFrame.Angles(0, math.rad(p.yaw), 0)
			* CFrame.Angles(math.rad(p.pitch), 0, 0)
		local path = {}
		for _, v in s.points do
			local q = cf:PointToWorldSpace(Vector3.new(unpack(v)))
			table.insert(
				path,
				Vector2.new(0.5, 0.5)
					+ Vector2.new(q.X, q.Z) * (T.height / (T.height - q.Y) / T.width)
			)
		end
		T.paths[key][i] = path
	end
end
local function sample(path)
	local total = 0
	local lengths = { 0 }
	for i = 2, #path do
		total += (path[i] - path[i - 1]).Magnitude
		lengths[i] = total
	end
	local out = {}
	local j = 2
	for i = 0, 24 do
		local d = total * i / 24
		while j < #path and lengths[j] < d do
			j += 1
		end
		out[i + 1] = path[j - 1]:Lerp(
			path[j],
			(d - lengths[j - 1]) / math.max(1e-7, lengths[j] - lengths[j - 1])
		)
	end
	return out, total
end
function T.grade(key, index, points)
	if typeof(points) ~= "table" or #points < 2 or #points > 96 then
		return
	end
	for i = 1, #points do
		local p = points[i]
		if typeof(p) ~= "Vector2" or not (p.Magnitude < 2) then
			return
		end
	end
	local a, len = sample(points)
	local b, target = sample(T.paths[key][index])
	if len < math.min(0.035, target * 0.32) then
		return
	end
	local forward, reverse = 0, 0
	for i = 1, 25 do
		forward += (a[i] - b[i]).Magnitude
		reverse += (a[i] - b[26 - i]).Magnitude
	end
	local err = math.min(forward, reverse) / 25 + math.abs(len - target) * 0.12
	if len < target * 0.45 or len > target * 2.4 then
		return "miss"
	end
	return if err < 0.038
		then "perfect"
		elseif err < 0.066 then "great"
		elseif err < 0.105 then "good"
		else "miss"
end
return T
