-- Uses the unchanged Classic BroomMount and BroomRideMotion modules.
local Mount = require(script.Parent.BroomMount)
local Premium = {}
local specs = {
	Celestial = {
		Size = Vector3.new(2.31564975, 2.32880950, 7.80914879),
		Center = Vector3.new(0.00000000, -0.21942174, 0.44697666),
	},
	Herbalist = {
		Size = Vector3.new(2.26083314, 2.42376423, 7.80869818),
		Center = Vector3.new(-0.03280085, -0.18862700, 0.44675136),
	},
	Ember = {
		Size = Vector3.new(2.06899464, 2.32880950, 7.80914879),
		Center = Vector3.new(-0.01343352, -0.21942174, 0.44697666),
	},
}
function Premium.CreatePreviewRoot(mesh, theme)
	local spec = assert(specs[theme], "Unknown premium broom")
	assert(mesh:IsA("MeshPart"), "Pass a single imported premium MeshPart")
	assert(
		(mesh.Size - spec.Size).Magnitude < 0.15,
		"Check imported scale and axes against Manifest.json"
	)
	local root = Instance.new("Part")
	root.Name = "BroomMountRoot"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.CFrame = mesh.CFrame * CFrame.new(-spec.Center)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Parent = mesh.Parent
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	Mount.CreateTargets(root)
	root.TrailLeft.Position = Vector3.new(-0.37, -0.37, 4.05)
	root.TrailRight.Position = Vector3.new(0.37, -0.37, 4.05)
	return root
end
return Premium
