--!strict
-- Loads art at join so it is already on screen when a minigame starts: every
-- uploaded UI image, and the chopping meshes (CutMeshes) that the cutting
-- board shows. Without this the first chop of an ingredient drew its mesh a
-- few seconds late, sometimes after the minigame was over.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiArt = require(ReplicatedStorage.Shared.Ui.UiArt)

local PreloadController = {}

local BATCH = 40

local function preload(items: { any })
	for i = 1, #items, BATCH do
		local batch = table.move(items, i, math.min(i + BATCH - 1, #items), 1, {})
		pcall(function()
			ContentProvider:PreloadAsync(batch)
		end)
	end
end

function PreloadController.start()
	-- UI images load on their own thread so the (slow) meshes never hold them
	-- up: the steeping gauge and crushing pad art are small and needed first.
	task.spawn(function()
		local images: { any } = {}
		for _, id in UiArt.allIds() do
			local image = Instance.new("ImageLabel")
			image.Image = id
			table.insert(images, image)
		end
		preload(images)
		for _, image in images do
			image:Destroy()
		end
	end)

	local brewing = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Brewing")
	local meshes = brewing:WaitForChild("CutMeshes", 30)
	if meshes then
		local items: { any } = {}
		for _, d in meshes:GetDescendants() do
			if d:IsA("MeshPart") or d:IsA("SpecialMesh") or d:IsA("Decal") then
				table.insert(items, d)
			end
		end
		preload(items)
	end
end

return PreloadController
