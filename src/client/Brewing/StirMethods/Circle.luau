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

local Visual = require(script.Parent.StirringVisuals)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local StirCycle = require(ReplicatedStorage.Shared.Brewing.StirCycle)
local DebugState = require(script.Parent.Parent.DebugState)

type Context = {
	focus: BasePart,
	layer: Frame,
	pattern: Types.StirPattern?,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

-- Angle of one stroke; the server turns strokes into turns per second.
local STROKE_ANGLE = 2 * math.pi / Config.Brewing.StrokesPerTurn

local Circle = {
	id = "Circle",
	label = "Circle",
	patterns = { "circle", "oval", "reverse" } :: { Types.StirPattern },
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
	local oval = ctx.pattern == "oval"
	local reverse = ctx.pattern == "reverse"
	local guided = oval or reverse
	local cycle = StirCycle.new()
	local guideRadius = Config.Input.CircleGuideRadiusStuds
	local semiMajor = guideRadius * 1.22
	local semiMinor = guideRadius * 0.72

	local function planeAxes(camera: Camera): (Vector3, Vector3)
		local r = camera.CFrame.RightVector
		local right = Vector3.new(r.X, 0, r.Z)
		right = if right.Magnitude > 1e-3 then right.Unit else Vector3.xAxis
		return right, Vector3.new(0, 1, 0):Cross(right)
	end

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
	hint.Text = if oval
		then "Keep a steady oval"
		elseif reverse then "Circle, then reverse each turn"
		else "Circle around the pot"
	hint.Parent = ring
	ringStroke.Enabled = false
	local points = {}
	for i = 0, 48 do
		local angle = i / 48 * math.pi * 2
		points[i + 1] = Vector2.new(
			math.cos(angle) * (if oval then semiMajor else guideRadius),
			math.sin(angle) * (if oval then semiMinor else guideRadius)
		)
	end
	local visual = Visual.new(ctx, ctx.pattern or "circle", points)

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
		if guided then
			local right, up = planeAxes(camera)
			local delta = hit - centre
			local x = delta:Dot(right)
			local y = delta:Dot(up)
			offset = if oval
				then Vector2.new(x * guideRadius / semiMajor, y * guideRadius / semiMinor)
				else Vector2.new(x, y)
			if
				math.abs(offset.Magnitude - guideRadius)
				> guideRadius * (if oval then 0.23 else 0.36)
			then
				previous = nil
				return
			end
		end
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
		local horizontal, vertical = planeAxes(camera)
		local relative = hit - centre
		visual:move(Vector2.new(relative:Dot(horizontal), relative:Dot(vertical)))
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
		if guided then
			local count, switched =
				StirCycle.advance(cycle, diff, Config.Brewing.StrokesPerTurn, reverse)
			ctx.onSpin(diff)
			if count > 0 then
				ctx.onStrokes(count)
			end
			if reverse and (switched or cycle.direction ~= 0) then
				hint.Text = if cycle.direction > 0
					then "↺  Keep a steady circle"
					else "↻  Keep a steady circle"
			end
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
		RunService.RenderStepped:Connect(function(dt: number)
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
			local right, up = planeAxes(camera)
			visual:step(dt, camera, right, up)
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		visual:destroy()
		ring:Destroy()
	end
end

return Circle
