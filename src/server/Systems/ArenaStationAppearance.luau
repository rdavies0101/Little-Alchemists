-- Station meshes use one authored unit per stud, with pivots at their tool or vessel datum.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Appearance = {}

local function template(name)
	local folder = ReplicatedStorage.Shared.Brewing:FindFirstChild("ArenaStationModels")
	local model = folder and folder:FindFirstChild(name)
	return if model and model:IsA("Model") then model else nil
end

local function mount(parent, assetName, name, target, scale)
	local source = template(assetName)
	if not source then
		return nil
	end
	local model = source:Clone()
	model.Name = name
	if scale then
		model:ScaleTo(scale)
	end
	model:PivotTo(target)
	model.Parent = parent
	return model
end

local function hide(part)
	if part:IsA("BasePart") then
		part.Transparency = 1
	elseif part:IsA("Model") then
		for _, descendant in part:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Transparency = 1
			end
		end
	end
end

function Appearance.fitPreparation(equipment)
	local chopping = equipment:FindFirstChild("ChoppingStation")
	if chopping and template("ChoppingBoard") and template("HerbalKnife") then
		local board = chopping:FindFirstChild("ChoppingBoard")
		local socket = chopping:FindFirstChild("IngredientSocket")
		local knife = chopping:FindFirstChild("Knife")
		if
			board
			and board:IsA("BasePart")
			and socket
			and socket:IsA("BasePart")
			and knife
			and knife:IsA("Model")
		then
			local boardBase = board.Position - Vector3.new(0.25, board.Size.Y / 2, 0)
			mount(chopping, "ChoppingBoard", "ArenaChoppingBoard", CFrame.new(boardBase))
			hide(board)
			for _, child in chopping:GetChildren() do
				if child.Name == "DisplayLeaf" then
					hide(child)
				end
			end
			socket.Position =
				Vector3.new(socket.Position.X, boardBase.Y + 0.258 - 0.15, socket.Position.Z)
			local rest = CFrame.new(boardBase + Vector3.new(-0.66, 0.27, 0.59))
				* CFrame.Angles(0, -0.23, 0)
			knife.Name = "LegacyKnife"
			hide(knife)
			mount(chopping, "HerbalKnife", "Knife", rest, 0.86)
		end
	end

	local grinding = equipment:FindFirstChild("GrindingStation")
	if grinding and template("StoneMortar") and template("StonePestle") then
		local base = grinding:FindFirstChild("MortarBase")
		local tableTop = grinding:FindFirstChild("TableTop")
		local socket = grinding:FindFirstChild("IngredientSocket")
		local oldPestle = grinding:FindFirstChild("Pestle")
		if
			base
			and base:IsA("BasePart")
			and tableTop
			and tableTop:IsA("BasePart")
			and socket
			and socket:IsA("BasePart")
			and oldPestle
			and oldPestle:IsA("Model")
		then
			local scale = 0.85
			local floor = tableTop.Position.Y + tableTop.Size.Y / 2
			local center = Vector3.new(socket.Position.X, floor, socket.Position.Z)
			mount(grinding, "StoneMortar", "ArenaStoneMortar", CFrame.new(center), scale)
			for _, child in grinding:GetChildren() do
				if
					child.Name == "MortarBase"
					or child.Name == "MortarWall"
					or child.Name == "GroundIngredient"
				then
					hide(child)
				end
			end
			socket.Position = center + Vector3.new(0, 0.25 * scale - 0.15, 0)
			oldPestle.Name = "LegacyPestle"
			hide(oldPestle)
			mount(
				grinding,
				"StonePestle",
				"Pestle",
				CFrame.new(center + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, -0.36),
				0.87
			)
		end
	end
end

function Appearance.addPlanter(parent, target)
	return mount(parent, "PluckingPot", "ArenaPluckingPlanter", target, 0.72)
end

function Appearance.fitInfuser(jar)
	if
		not template("SteepingStand")
		or not template("InfusionVessel_Frame")
		or not template("InfusionVessel_Glass")
		or not template("InfusionVessel_Lid")
	then
		return
	end
	local stool = jar:FindFirstChild("Stool")
	local liquid = jar:FindFirstChild("Liquid")
	if not stool or not stool:IsA("BasePart") or not liquid or not liquid:IsA("BasePart") then
		return
	end
	local origin = stool.Position + Vector3.new(0, stool.Size.X / 2, 0)
	for _, child in jar:GetChildren() do
		if child.Name == "Glass" or child.Name == "Lid" or child.Name == "SteepingJarTrim" then
			hide(child)
		end
	end
	mount(jar, "SteepingStand", "ArenaSteepingStand", CFrame.new(origin))
	local vessel = CFrame.new(origin + Vector3.new(0, 0.21, 0))
	mount(jar, "InfusionVessel_Frame", "ArenaVesselFrame", vessel)
	mount(jar, "InfusionVessel_Glass", "ArenaVesselGlass", vessel)
	mount(jar, "InfusionVessel_Lid", "ArenaVesselLid", CFrame.new(origin + Vector3.new(0, 2.2, 0)))
	liquid.Size = Vector3.new(1.07, 1.48, 1.48)
	liquid.CFrame = CFrame.new(origin + Vector3.new(0, 0.985, 0)) * CFrame.Angles(0, 0, math.pi / 2)
end

return Appearance
