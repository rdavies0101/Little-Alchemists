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
	{ "ServerStorage", {}, "Assets" },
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
	if old then
		old:Destroy()
	end
	source:Clone().Parent = parent
	print(`Replaced {service}.{table.concat(path, ".")}{if #path > 0 then "." else ""}{name}`)
end

fs.writeFile(outPath, roblox.serializePlace(base))
print(`Wrote {outPath}`)
