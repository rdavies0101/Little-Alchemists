--!nocheck
-- Merges the repo's code and asset folders (built by Rojo) into a place
-- downloaded from Roblox, leaving everything else in it (the hand-built town,
-- terrain, lighting, ServerStorage kits) untouched.
--
-- Usage: lune run scripts/merge-into-place.luau <base.rbxl> <rojo-build.rbxl> <out.rbxl>
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local basePath, codePath, outPath = process.args[1], process.args[2], process.args[3]
assert(basePath and codePath and outPath, "usage: merge-into-place <base.rbxl> <rojo-build.rbxl> <out.rbxl>")

local base = roblox.deserializePlace(fs.readFile(basePath))
local code = roblox.deserializePlace(fs.readFile(codePath))

-- Containers owned by the repo: { service, path below it, name }.
local OWNED = {
	{ "ReplicatedStorage", {}, "Shared" },
	{ "ServerScriptService", {}, "Server" },
	-- Assets is edited in Studio too (customer looks, prep art, camp dressing...),
	-- so the repo only fills in what is missing instead of replacing the folder.
	{ "ServerStorage", {}, "Assets", "fill" },
	{ "StarterPlayer", { "StarterPlayerScripts" }, "Client" },
}

local function walk(root, path)
	local node = root
	for _, name in path do
		node = node:FindFirstChild(name)
		if not node then
			return nil
		end
	end
	return node
end

-- Copies the repo's tree into an existing one: same-named scripts get the new
-- Source, missing things are added, and anything only the place has is kept.
local function syncInto(existingParent, sourceParent)
	-- Scripts the repo no longer has are removed, otherwise a deleted service
	-- lives on in the place and crashes startup (it happened with WildTrail).
	-- Only scripts go: models and folders added in Studio are kept.
	for _, existing in existingParent:GetChildren() do
		if existing:IsA("LuaSourceContainer") and not sourceParent:FindFirstChild(existing.Name) then
			print(`Removed stale script {existing:GetFullName()}`)
			existing:Destroy()
		end
	end
	for _, child in sourceParent:GetChildren() do
		local existing = existingParent:FindFirstChild(child.Name)
		if existing and existing.ClassName == child.ClassName then
			if child:IsA("LuaSourceContainer") then
				existing.Source = child.Source
			end
			syncInto(existing, child)
		else
			if existing then
				existing:Destroy()
			end
			child:Clone().Parent = existingParent
		end
	end
end

for _, entry in OWNED do
	local service, path, name = entry[1], entry[2], entry[3]
	local source = walk(code:GetService(service), path)
	source = source and source:FindFirstChild(name)
	if not source then
		error(`Rojo build has no {service}.{name}`)
	end
	local parent = walk(base:GetService(service), path)
	if not parent then
		error(`Base place has no {service}/{table.concat(path, "/")}`)
	end
	local old = parent:FindFirstChild(name)
	if entry[4] == "fill" and old then
		-- Studio-side assets win: only add what the place does not have yet.
		for _, child in source:GetChildren() do
			if not old:FindFirstChild(child.Name) then
				child:Clone().Parent = old
				print(`Added missing {service}.{name}.{child.Name}`)
			end
		end
		continue
	end
	if old and old.ClassName == source.ClassName then
		-- Update in place: scripts get the repo's source, everything else already in
		-- the place (models, meshes and folders added in Studio) is kept.
		if source:IsA("LuaSourceContainer") then
			old.Source = source.Source
		end
		syncInto(old, source)
		print(`Updated {service}.{table.concat(path, ".")}{if #path > 0 then "." else ""}{name}`)
		continue
	end
	if old then
		old:Destroy()
	end
	source:Clone().Parent = parent
	print(`Added {service}.{table.concat(path, ".")}{if #path > 0 then "." else ""}{name}`)
end

fs.writeFile(outPath, roblox.serializePlace(base))
print(`Wrote {outPath}`)
