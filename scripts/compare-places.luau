--!nocheck
-- Read-only: compares two place files and prints what is only in one of them.
-- Usage: lune run scripts/compare-places.luau <old.rbxl> <new.rbxl>
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local a = roblox.deserializePlace(fs.readFile(process.args[1]))
local b = roblox.deserializePlace(fs.readFile(process.args[2]))

local function hash(s)
	local x = 5381
	for i = 1, #s do
		x = (x * 33 + string.byte(s, i)) % 4294967291
	end
	return x
end

local function index(root)
	local counts = {} -- path (depth <= 3) -> descendants
	local scripts = {} -- path -> source hash
	local structure = {} -- path -> class, for non-part instances
	local partLike = { BasePart = true, Decal = true, Texture = true, SurfaceAppearance = true, WeldConstraint = true, Attachment = true, Weld = true, SpecialMesh = true, Highlight = true }
	for _, inst in root:GetDescendants() do
		local names = {}
		local node = inst
		while node and node ~= root do
			table.insert(names, 1, node.Name)
			node = node.Parent
		end
		local path = table.concat(names, "/")
		for depth = 1, math.min(3, #names) do
			local key = table.concat(names, "/", 1, depth)
			counts[key] = (counts[key] or 0) + 1
		end
		if inst:IsA("LuaSourceContainer") then
			scripts[path] = hash(inst.Source)
		end
		local skip = false
		for cls in partLike do
			if inst:IsA(cls) then
				skip = true
				break
			end
		end
		if not skip then
			structure[path] = inst.ClassName
		end
	end
	return counts, scripts, structure
end

local ca, sa, ta = index(a)
local cb, sb, tb = index(b)

local function section(title, lines)
	table.sort(lines)
	print(`\n=== {title}: {#lines}`)
	for i, line in lines do
		if i > 150 then
			print(`... and {#lines - 150} more`)
			break
		end
		print(line)
	end
end

local lines = {}
for key, n in ca do
	if cb[key] ~= n then
		table.insert(lines, `{key}: {n} -> {cb[key] or 0}`)
	end
end
for key, n in cb do
	if ca[key] == nil then
		table.insert(lines, `{key}: 0 -> {n}`)
	end
end
section("Descendant counts that differ (depth <= 3)", lines)

lines = {}
for path in sa do
	if sb[path] == nil then
		table.insert(lines, path)
	end
end
section("Scripts only in OLD (lost)", lines)
lines = {}
for path in sb do
	if sa[path] == nil then
		table.insert(lines, path)
	end
end
section("Scripts only in NEW (added)", lines)
lines = {}
for path, h in sa do
	if sb[path] ~= nil and sb[path] ~= h then
		table.insert(lines, path)
	end
end
section("Scripts changed", lines)

lines = {}
for path, cls in ta do
	if tb[path] == nil then
		table.insert(lines, `{cls} {path}`)
	end
end
section("Non-part instances only in OLD (lost)", lines)
lines = {}
for path, cls in tb do
	if ta[path] == nil then
		table.insert(lines, `{cls} {path}`)
	end
end
section("Non-part instances only in NEW (added)", lines)
