--!strict
local Brewing = game.ReplicatedStorage.Shared.Brewing
local PrepVisuals = require(Brewing.PrepVisuals)
local PluckRules = require(Brewing.PluckRules)
local PlantAssets = Brewing:WaitForChild("PluckPlantAssets")

local PluckPanel = {}
PluckPanel.__index = PluckPanel

type Leaf = {
	button: TextButton,
	body: ViewportFrame,
	pending: boolean,
	animating: boolean,
	removed: boolean,
}
export type Panel = typeof(setmetatable(
	{} :: {
		frame: Frame,
		title: TextLabel,
		status: TextLabel,
		bed: Frame,
		roundId: number?,
		leaves: { Leaf },
		onPick: (number, number) -> (),
	},
	PluckPanel
))

local function corners(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, value: string, top: number): TextLabel
	local item = Instance.new("TextLabel")
	item.BackgroundTransparency = 1
	item.TextColor3 = Color3.fromRGB(251, 231, 192)
	item.Font = Enum.Font.Garamond
	item.TextSize = 21
	item.Text = value
	item.Size = UDim2.new(1, -20, 0, 27)
	item.Position = UDim2.fromOffset(10, top)
	item.Parent = parent
	return item
end

function PluckPanel.new(parent: ScreenGui, callback: (number, number) -> ()): Panel
	local frame = Instance.new("Frame")
	frame.Name = "PluckPanel"
	frame.Visible = false
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.55)
	frame.Size = UDim2.new(0.82, 0, 0.49, 0)
	frame.BackgroundColor3 = Color3.fromRGB(49, 35, 44)
	frame.ZIndex = 8
	frame.Parent = parent
	corners(frame, 16)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(470, 345)
	limit.Parent = frame
	local trim = Instance.new("UIStroke")
	trim.Color = Color3.fromRGB(172, 133, 76)
	trim.Thickness = 2
	trim.Parent = frame
	local title = label(frame, "Pick the healthy leaves", 7)
	local status = label(frame, "", 35)
	status.TextSize = 17
	local bed = Instance.new("Frame")
	bed.Name = "Leaves"
	bed.BackgroundTransparency = 1
	bed.Size = UDim2.new(1, -22, 1, -67)
	bed.Position = UDim2.fromOffset(11, 65)
	bed.Parent = frame
	return setmetatable({
		frame = frame,
		title = title,
		status = status,
		bed = bed,
		leaves = {},
		roundId = nil,
		onPick = callback,
	}, PluckPanel)
end

local function leafView(button: TextButton, source: Model): (ViewportFrame, Model)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "LeafArt"
	viewport.Size = UDim2.fromScale(0.94, 0.96)
	viewport.AnchorPoint = Vector2.new(0.5, 0.5)
	viewport.Position = UDim2.fromScale(0.5, 0.5)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(189, 182, 165)
	viewport.LightColor = Color3.fromRGB(255, 241, 209)
	viewport.LightDirection = Vector3.new(-1, -2, -1)
	viewport.Parent = button
	local model = source:Clone()
	model:PivotTo(CFrame.Angles(0, math.rad(-29), 0))
	model.Parent = viewport
	local bounds, size = model:GetBoundingBox()
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	local elevation = math.max(size.X, size.Z) * 2.34
	camera.CFrame = CFrame.lookAt(
		bounds.Position + Vector3.new(0, elevation, 0),
		bounds.Position,
		-Vector3.zAxis
	)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	return viewport, model
end

function PluckPanel.render(self: Panel, round: PluckRules.Round?)
	if not round then
		if self.roundId ~= nil then
			self.roundId = nil
			local animating = false
			for _, leaf in self.leaves do
				leaf.button.Interactable = false
				leaf.button.Selectable = false
				animating = animating or leaf.animating
			end
			local closingLeaf = self.leaves[1]
			local function hide()
				if self.roundId == nil and self.leaves[1] == closingLeaf then
					self.frame.Visible = false
					self.bed:ClearAllChildren()
					table.clear(self.leaves)
				end
			end
			if animating then
				task.delay(0.42, hide)
			else
				hide()
			end
		end
		return
	end
	self.frame.Visible = true
	self.status.Text =
		`{round.collected} / {round.goal} healthy   ·   {round.mistakes} damaged picked`
	if self.roundId ~= round.id then
		self.roundId = round.id
		local plant = (round.ingredientId and PlantAssets:FindFirstChild(round.ingredientId))
			or PlantAssets:FindFirstChild("sunbloom")
		assert(plant, "Missing plucking plant art")
		self.title.Text = `Pick the healthy {plant:GetAttribute("DisplayName")} leaves`
		self.bed:ClearAllChildren()
		table.clear(self.leaves)
		local grid = Instance.new("UIGridLayout")
		local columns = if #round.leaves <= 9 then 3 else 4
		grid.CellPadding = UDim2.fromScale(0.015, 0.025)
		grid.CellSize =
			UDim2.fromScale(1 / columns - 0.015, 1 / math.ceil(#round.leaves / columns) - 0.025)
		grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = self.bed
		for index, condition in round.leaves do
			local hit = Instance.new("TextButton")
			hit.Name = "Leaf" .. index
			hit.Text = ""
			hit.BackgroundTransparency = 0.12
			hit.BackgroundColor3 = Color3.fromRGB(208, 179, 132)
			hit.BorderSizePixel = 0
			hit.LayoutOrder = index
			hit.Parent = self.bed
			corners(hit, 8)
			local source = plant:FindFirstChild(condition) or plant:FindFirstChild("healthy")
			assert(source and source:IsA("Model"), "Missing plucking leaf model")
			local blade, model = leafView(hit, source)
			local rest = model:GetPivot()
			local leaf =
				{ button = hit, body = blade, pending = false, animating = false, removed = false }
			PrepVisuals.StartIdleSway(model, { rest = rest, degrees = 2, phase = index * 0.7 })
			self.leaves[index] = leaf
			hit.Activated:Connect(function()
				if self.roundId ~= round.id or leaf.pending or not hit.Interactable then
					return
				end
				leaf.pending = true
				leaf.animating = true
				local function finished()
					leaf.animating = false
					if leaf.removed then
						blade.Visible = false
					end
				end
				if condition == "healthy" then
					PrepVisuals.PlayPluck(
						model,
						{ rest = rest, duration = 0.38, onFinished = finished }
					)
				else
					PrepVisuals.PlayBadPull(model, { rest = rest, onFinished = finished })
				end
				self.onPick(round.id, index)
				task.delay(0.6, function()
					leaf.pending = false
					if self.roundId == round.id and not leaf.removed and model.Parent then
						PrepVisuals.StartIdleSway(
							model,
							{ rest = rest, degrees = 2, phase = index * 0.7 }
						)
					end
				end)
			end)
		end
	end
	for index in round.leaves do
		local leaf = self.leaves[index]
		local removed = round.picked[index] == true
		leaf.removed = removed
		leaf.body.Visible = not removed or leaf.animating
		leaf.button.BackgroundTransparency = if removed then 0.83 else 0.12
		leaf.button.Interactable = not removed
		leaf.button.Selectable = not removed
	end
end

return PluckPanel
