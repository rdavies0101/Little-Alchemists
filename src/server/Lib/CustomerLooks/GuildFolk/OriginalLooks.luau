local ServerStorage = game:GetService("ServerStorage")

local Looks = {}
local sources = {}
local last

function Looks.refresh()
	table.clear(sources)
	local folder = ServerStorage.Assets:FindFirstChild("CustomerModels")
	if not folder then
		return
	end
	for _, source in folder:GetChildren() do
		if source:IsA("Model") and source:FindFirstChildWhichIsA("BasePart", true) then
			table.insert(sources, source)
		end
	end
	table.sort(sources, function(a, b)
		return a.Name < b.Name
	end)
	last = nil
end

function Looks.mount(parent, floorCFrame, seed, preferredHeight)
	if #sources == 0 then
		return nil
	end
	local random = Random.new(seed)
	local index = random:NextInteger(1, #sources)
	if #sources > 1 and index == last then
		index = index % #sources + 1
	end
	last = index

	local template = sources[index]
	local visual = template:Clone()
	for _, child in visual:GetDescendants() do
		if child:IsA("BaseScript") or child:IsA("ProximityPrompt") or child:IsA("BillboardGui") then
			child:Destroy()
		elseif child:IsA("BasePart") then
			child.Anchored = true
			child.CanCollide = false
			child.CanTouch = false
			child.CanQuery = false
		end
	end
	local height = visual:GetExtentsSize().Y
	if height <= 0 then
		visual:Destroy()
		return nil
	end
	local targetHeight = preferredHeight or random:NextNumber(2.9, 3.45)
	visual:ScaleTo(visual:GetScale() * targetHeight / height)
	local box, size = visual:GetBoundingBox()
	local yaw = template:GetAttribute("ForwardYaw") or 180
	local target = floorCFrame * CFrame.new(0, size.Y * 0.5, 0) * CFrame.Angles(0, math.rad(yaw), 0)
	visual:PivotTo(target * box:Inverse() * visual:GetPivot())
	visual.Name = "Appearance"
	visual.Parent = parent
	parent:SetAttribute("VisualVariant", template.Name)
	return targetHeight
end

return Looks
