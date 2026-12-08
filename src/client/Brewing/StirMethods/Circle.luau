--!strict
-- Circle gesture: drag a finger (or move the mouse) in circles around the
-- potion on screen. Either direction works; jittery back-and-forth does not.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

local QUARTER = math.pi / 2
local MAX_STEP = 0.9 -- radians between samples; larger jumps reset the gesture

local Circle = {
	id = "Circle",
	label = "Circle",
}

function Circle.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local accumulated = 0
	local previous: number? = nil
	local finger: InputObject? = nil

	-- Guide ring drawn around the potion.
	local ring = Instance.new("Frame")
	ring.Name = "CircleGuide"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundTransparency = 1
	ring.Parent = ctx.layer
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(0.5, 0)
	ringCorner.Parent = ring
	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = Color3.fromRGB(255, 236, 183)
	ringStroke.Thickness = 3
	ringStroke.Transparency = 0.35
	ringStroke.Parent = ring
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Position = UDim2.new(0.5, 0, 1, 6)
	hint.Size = UDim2.fromOffset(260, 30)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.FredokaOne
	hint.TextSize = 20
	hint.TextColor3 = Color3.fromRGB(255, 248, 232)
	hint.TextStrokeTransparency = 0.3
	hint.Text = "Circle around the pot"
	hint.Parent = ring

	-- InputObject.Position for touch is in GUI space (below the top bar inset);
	-- WorldToViewportPoint and GetMouseLocation are in full-viewport space.
	local function touchToViewport(input: InputObject): Vector2
		local inset = GuiService:GetGuiInset()
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end

	local function reset()
		previous = nil
		accumulated = 0
	end

	local function sample(position: Vector2)
		local camera = Workspace.CurrentCamera
		if not camera or not ctx.focus.Parent then
			return
		end
		local centre, onScreen = camera:WorldToViewportPoint(ctx.focus.Position)
		if not onScreen then
			return
		end
		local offset = Vector2.new(position.X - centre.X, position.Y - centre.Y)
		local short = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
		if
			offset.Magnitude < short * Config.Input.CircleMinRadius
			or offset.Magnitude > short * Config.Input.CircleMaxRadius
		then
			reset()
			return
		end
		local angle = math.atan2(offset.Y, offset.X)
		local last = previous
		previous = angle
		if not last then
			return
		end
		local diff = (angle - last + math.pi) % (2 * math.pi) - math.pi
		if math.abs(diff) > MAX_STEP then
			accumulated = 0
			return
		end
		accumulated += diff
		ctx.onSpin(diff)
		if math.abs(accumulated) >= QUARTER then
			accumulated -= math.sign(accumulated) * QUARTER
			ctx.onStrokes(1)
		end
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed or finger then
				return
			end
			if input.UserInputType == Enum.UserInputType.Touch then
				finger = input
				reset()
				sample(touchToViewport(input))
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
			if input == finger then
				sample(touchToViewport(input))
			elseif
				input.UserInputType == Enum.UserInputType.MouseMovement
				and not processed
				and not finger
			then
				sample(UserInputService:GetMouseLocation())
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input == finger then
				finger = nil
				reset()
			end
		end)
	)
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function()
			local camera = Workspace.CurrentCamera
			if not camera or not ctx.focus.Parent then
				return
			end
			-- Viewport and GUI coordinates differ by the top inset; convert via the layer.
			local point = camera:WorldToViewportPoint(ctx.focus.Position)
			local layerPos = ctx.layer.AbsolutePosition
			local inset = GuiService:GetGuiInset()
			local short = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
			local diameter = short * Config.Input.CircleMaxRadius * 1.3
			ring.Size = UDim2.fromOffset(diameter, diameter)
			ring.Position = UDim2.fromOffset(point.X - layerPos.X, point.Y - inset.Y - layerPos.Y)
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		ring:Destroy()
	end
end

return Circle
