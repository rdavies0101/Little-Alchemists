local Workspace = game:GetService("Workspace")
local CustomerLooks = require(script.Parent.Server.Lib.CustomerLooks)

local residents = Workspace:FindFirstChild("LA_TownResidents")
if not residents then
	return
end

CustomerLooks.refresh()
local random = Random.new()
for _, preview in residents:GetDescendants() do
	if
		not preview:IsA("Model")
		or not preview:GetAttribute("ResidentRole")
		or preview:GetAttribute("VisualVariant")
	then
		continue
	end

	local bounds, size = preview:GetBoundingBox()
	local pivot = preview:GetPivot()
	local feet = Vector3.new(bounds.X, bounds.Y - size.Y / 2, bounds.Z)
	local facing = CFrame.new(feet) * pivot.Rotation

	local resident = Instance.new("Model")
	resident.Name = preview.Name
	resident.WorldPivot = facing
	for name, value in preview:GetAttributes() do
		resident:SetAttribute(name, value)
	end

	local height = CustomerLooks.mount(
		resident,
		facing,
		random:NextInteger(1, 2147483647),
		random:NextNumber(4.8, 5.3)
	)
	if not height then
		resident:Destroy()
		continue
	end

	if resident:GetAttribute("WalkStart") then
		resident.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		resident:AddTag("TownRoadWalker")
	end
	resident.Parent = preview.Parent
	preview:Destroy()
end
