--!strict
-- Creates every remote from the shared list, in one folder. Other systems call
-- Network.get(); creation is lazy and idempotent so init order does not matter.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local Network = {}

local folder: Folder? = nil
local remotes: { [string]: RemoteEvent } = {}

local function ensure(): Folder
	if folder then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = Net.FOLDER_NAME
	for _, name in Net.NAMES do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = created
		remotes[name] = remote
	end
	created.Parent = ReplicatedStorage
	folder = created
	return created
end

function Network.get(name: Net.RemoteName): RemoteEvent
	ensure()
	local remote = remotes[name]
	assert(remote, `unknown remote {name}`)
	return remote
end

function Network.init()
	ensure()
end

return Network
