--!strict
-- Figure-of-8 gesture: two touching loops either side of the potion (along the
-- player's screen left/right). Loop one side one way, cross the middle, loop
-- the other side the opposite way. Strokes only count when
--   * you are looping (45 degrees round a lobe = one stroke),
--   * the loop goes the opposite way to your last loop on the other side, and
--   * you crossed to this side within Config.Input.Figure8SwitchWindow seconds,
-- so circling a single side, or two loops the same way, earns nothing.
-- The finger is projected onto the potion's surface, so the camera angle
-- doesn't matter.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local Visual = require(script.Parent.StirringVisuals)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

local STROKE_ANGLE = 2 * math.pi / Config.Brewing.StrokesPerTurn

local Figure8 = {
	id = "Figure8",
	label = "Figure 8",
	patterns = { "figure8" } :: { Types.StirPattern },
}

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

-- Horizontal axes matching the screen: right, and "up the screen" on the plane.
local function planeAxes(camera: Camera): (Vector3, Vector3)
	local rv = camera.CFrame.RightVector
	local right = Vector3.new(rv.X, 0, rv.Z)
	right = if right.Magnitude > 1e-3 then right.Unit else Vector3.new(1, 0, 0)
	return right, Vector3.new(0, 1, 0):Cross(right)
end

local function makeRing(parent: Frame, name: string, symbol: string): Frame
	local ring = Instance.new("Frame")
	ring.Name = name
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundTransparency = 1
	ring.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 236, 183)
	stroke.Thickness = 3
	stroke.Transparency = 1
	stroke.Parent = ring
	local arrow = Instance.new("TextLabel")
	arrow.Name = "Arrow"
	arrow.Size = UDim2.fromScale(1, 1)
	arrow.BackgroundTransparency = 1
	arrow.Font = Enum.Font.FredokaOne
	arrow.TextSize = 30
	arrow.TextColor3 = Color3.fromRGB(255, 248, 232)
	arrow.TextStrokeTransparency = 0.3
	arrow.Text = symbol
	arrow.Parent = ring
	return ring
end

function Figure8.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local lobeRadius = Config.Input.Figure8LobeRadiusStuds
	local finger: InputObject? = nil

	-- Opposite spin arrows: left loop anticlockwise, right loop clockwise.
	local points = {}
	for _, side in { -1, 1 } do
		for i = (if side == -1 then 0 else 1), 32 do
			local a = i * math.pi / 16
			table.insert(points, Vector2.new(side * (1 - math.cos(a)), math.sin(a)) * lobeRadius)
		end
	end
	local visual = Visual.new(ctx, "figure8", points)
	local left = makeRing(ctx.layer, "Figure8Left", "↺")
	local right = makeRing(ctx.layer, "Figure8Right", "↻")
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Size = UDim2.fromOffset(300, 30)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.FredokaOne
	hint.TextSize = 20
	hint.TextColor3 = Color3.fromRGB(255, 248, 232)
	hint.TextStrokeTransparency = 0.3
	hint.Text = "Figure of 8: loop one side, then the other way round"
	hint.Parent = ctx.layer

	-- Gesture state.
	local lobe = 0 -- -1 left, 1 right, 0 not on the shape yet
	local previous: number? = nil
	local accumulated = 0
	local lastSwitch = 0
	local lastDirection: { [number]: number } = {}

	local function reset()
		previous = nil
		accumulated = 0
	end

	local function restart()
		reset()
		lobe = 0
		lastDirection = {}
		lastSwitch = os.clock()
	end

	local function touchToViewport(input: InputObject): Vector2
		return Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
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
		local rightAxis, upAxis = planeAxes(camera)
		local offset = hit - centre
		local u = offset:Dot(rightAxis)
		local v = offset:Dot(upAxis)

		-- Which loop the finger is on, with a small dead zone around the middle.
		local hysteresis = Config.Input.Figure8Hysteresis
		local newLobe = lobe
		if u > hysteresis then
			newLobe = 1
		elseif u < -hysteresis then
			newLobe = -1
		elseif lobe == 0 then
			newLobe = if u >= 0 then 1 else -1
		end
		if newLobe ~= lobe then
			if lobe ~= 0 then
				lastSwitch = os.clock()
			end
			lobe = newLobe
			reset()
		end

		local dx = u - lobe * lobeRadius
		local radius = math.sqrt(dx * dx + v * v)
		if radius < Config.Input.CircleMinRadiusStuds then
			return
		end
		if radius > lobeRadius * 2.4 then
			reset()
			return
		end
		visual:move(Vector2.new(u, v))
		local angle = math.atan2(v, dx)
		local last = previous
		previous = angle
		if not last then
			return
		end
		local diff = (angle - last + math.pi) % (2 * math.pi) - math.pi
		if math.abs(diff) > Config.Input.CircleMaxStep then
			accumulated = 0
			return
		end
		accumulated += diff
		ctx.onSpin(-diff)
		while math.abs(accumulated) >= STROKE_ANGLE do
			local direction = math.sign(accumulated)
			accumulated -= direction * STROKE_ANGLE
			local other = lastDirection[-lobe]
			lastDirection[lobe] = direction
			local crossedRecently = os.clock() - lastSwitch <= Config.Input.Figure8SwitchWindow
			if crossedRecently and (other == nil or other == -direction) then
				ctx.onStrokes(1)
			end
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
				restart()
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
				restart()
			end
		end)
	)
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			local camera = Workspace.CurrentCamera
			if not camera or not ctx.focus.Parent then
				return
			end
			local layerPos = ctx.layer.AbsolutePosition
			local inset = GuiService:GetGuiInset()
			local rightAxis, upAxis = planeAxes(camera)
			visual:step(dt, camera, rightAxis, upAxis)
			local centre = ctx.focus.Position
			local function place(ring: Frame, world: Vector3): number
				local c = camera:WorldToViewportPoint(world)
				local e = camera:WorldToViewportPoint(world + rightAxis * lobeRadius)
				local radius = (Vector2.new(e.X, e.Y) - Vector2.new(c.X, c.Y)).Magnitude
				ring.Size = UDim2.fromOffset(radius * 2, radius * 2)
				ring.Position = UDim2.fromOffset(c.X - layerPos.X, c.Y - inset.Y - layerPos.Y)
				return radius
			end
			local radiusL = place(left, centre - rightAxis * lobeRadius)
			place(right, centre + rightAxis * lobeRadius)
			local base = camera:WorldToViewportPoint(centre)
			hint.Position =
				UDim2.fromOffset(base.X - layerPos.X, base.Y - inset.Y - layerPos.Y + radiusL + 8)
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		visual:destroy()
		left:Destroy()
		right:Destroy()
		hint:Destroy()
	end
end

return Figure8
