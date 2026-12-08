--!strict
-- Circle gesture: drag a finger (or move the mouse) in circles around the
-- potion. The finger is projected onto the potion's surface and angles are
-- measured in world space, so it behaves the same whatever the camera angle and
-- the spoon turns the same way as the finger. Either direction works.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local DebugState = require(script.Parent.Parent.DebugState)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

-- Angle of one stroke; the server turns strokes into turns per second.
local STROKE_ANGLE = 2 * math.pi / Config.Brewing.StrokesPerTurn

local Circle = {
	id = "Circle",
	label = "Circle",
	patterns = { "circle" },
}

-- Where a viewport-space point hits the horizontal plane through the potion.
local function projectToPlane(camera: Camera, viewportPoint: Vector2, planeY: number): Vector3?
	local ray = camera:ViewportPointToRay(viewportPoint.X, viewportPoint.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return nil
	end
	local t = (planeY - ray.Origin.Y) / ray.Direction.Y
	if t <= 0 then
		return nil
	end
	return ray.Origin + ray.Direction * t
end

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
	-- ViewportPointToRay and GetMouseLocation use full-viewport space.
	local function touchToViewport(input: InputObject): Vector2
		local inset = GuiService:GetGuiInset()
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end

	local function reset()
		if previous ~= nil then
			DebugState.circleResets += 1
		end
		previous = nil
		accumulated = 0
	end

	local function sample(viewportPoint: Vector2)
		local camera = Workspace.CurrentCamera
		if not camera or not ctx.focus.Parent then
			return
		end
		local centre = ctx.focus.Position
		local hit = projectToPlane(camera, viewportPoint, centre.Y)
		if not hit then
			return
		end
		local offset = Vector2.new(hit.X - centre.X, hit.Z - centre.Z)
		local radius = offset.Magnitude
		DebugState.circleRadius = radius
		if radius < Config.Input.CircleMinRadiusStuds then
			-- Too close to the centre to read an angle; wait without resetting.
			return
		end
		if radius > Config.Input.CircleMaxRadiusStuds then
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
		if math.abs(diff) > Config.Input.CircleMaxStep then
			accumulated = 0
			DebugState.circleResets += 1
			return
		end
		accumulated += diff
		-- Rotating a model by +a about Y decreases atan2(z, x) by a.
		ctx.onSpin(-diff)
		while math.abs(accumulated) >= STROKE_ANGLE do
			accumulated -= math.sign(accumulated) * STROKE_ANGLE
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
				previous = nil
				accumulated = 0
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
				previous = nil
				accumulated = 0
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
			-- Size the ring from a world radius so it matches what the gesture reads.
			local centre = ctx.focus.Position
			local edge = centre + camera.CFrame.RightVector * Config.Input.CircleGuideRadiusStuds
			local c = camera:WorldToViewportPoint(centre)
			local e = camera:WorldToViewportPoint(edge)
			local radius = (Vector2.new(e.X, e.Y) - Vector2.new(c.X, c.Y)).Magnitude
			local layerPos = ctx.layer.AbsolutePosition
			local inset = GuiService:GetGuiInset()
			ring.Size = UDim2.fromOffset(radius * 2, radius * 2)
			ring.Position = UDim2.fromOffset(c.X - layerPos.X, c.Y - inset.Y - layerPos.Y)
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
