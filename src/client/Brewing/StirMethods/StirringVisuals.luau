-- Project the recognizer's cauldron-plane coordinates into the active camera.
local GuiService = game:GetService("GuiService")
local images = require(game.ReplicatedStorage.Shared.Ui.StirringImages)
local Visual = {}

local symbols = {
	circle = "PatternCircle",
	reverse = "PatternReverseCircle",
	oval = "PatternWideOval",
	figure8 = "PatternFigureEight",
	stir_half = "PatternHalfCircle",
	stir_across = "PatternHalfCircleAndCross",
	stir_zigzag = "PatternZigzag",
	stir_spiral = "PatternSpiral",
}

local function sprite(parent, name, asset, pixels, z)
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Size = UDim2.fromOffset(pixels, pixels)
	image.Image = asset
	image.ZIndex = z
	image.Active = false
	image.Parent = parent
	return image
end

function Visual.new(ctx, pattern, points)
	local root = Instance.new("Frame")
	root.Name = "StirringVisuals"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = ctx.layer
	local badge = sprite(root, "Pattern", images[symbols[pattern]], 36, 3)
	local cursor = sprite(root, "Cursor", images.StirCursor, 30, 6)
	local ripple = sprite(root, "Ripple", images.LiquidRipple, 36, 4)
	local swirl = sprite(root, "Swirl", images.LiquidSwirl, 70, 1)
	local trail = {}
	for i = 1, 6 do
		trail[i] = sprite(root, "Trail", images.StirSpark, 18 - i * 2, 5)
	end
	local lines = {}
	for i = 2, #points do
		local line = Instance.new("Frame")
		line.Name = "Guide"
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.BackgroundColor3 = Color3.fromRGB(255, 216, 138)
		line.BackgroundTransparency = 0.17
		line.BorderSizePixel = 0
		line.ZIndex = 2
		line.Parent = root
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = line
		lines[i] = line
	end
	local tail = {}
	local lastCamera, lastFocus, lastOffset, lastSize, lastFov
	local goal, current
	local idle, age, pulse, rotation, velocity = 2, 0, 1, 0, 0
	local view = {}
	function view:move(point)
		if idle > 0.22 then
			current = point
			table.clear(tail)
			pulse = 0
		end
		goal = point
		idle = 0
	end
	function view:step(dt, camera, right, up, nextPoint)
		local centre = ctx.focus.Position
		local offset = ctx.layer.AbsolutePosition + GuiService:GetGuiInset()
		local function project(point)
			local v = camera:WorldToViewportPoint(centre + right * point.X + up * point.Y)
			return Vector2.new(v.X, v.Y) - offset
		end
		local function position(p)
			return UDim2.fromOffset(p.X, p.Y)
		end
		if
			lastCamera ~= camera.CFrame
			or lastFocus ~= centre
			or lastOffset ~= offset
			or lastSize ~= camera.ViewportSize
			or lastFov ~= camera.FieldOfView
		then
			lastCamera, lastFocus, lastOffset = camera.CFrame, centre, offset
			lastSize, lastFov = camera.ViewportSize, camera.FieldOfView
			local a = project(points[1])
			local top, left = a.Y, a.X
			for i = 2, #points do
				local b = project(points[i])
				local d = b - a
				local line = lines[i]
				line.Size = UDim2.fromOffset(d.Magnitude + 1.6, 3)
				line.Position = position((a + b) / 2)
				line.Rotation = math.deg(math.atan2(d.Y, d.X))
				top, left = math.min(top, b.Y), math.min(left, b.X)
				a = b
			end
			badge.Position = UDim2.fromOffset(math.max(20, left - 15), math.max(20, top - 10))
			local origin = project(Vector2.zero)
			swirl.Position = position(origin)
			local radius = (project(Vector2.new(1, 0)) - origin).Magnitude
			local diameter = math.clamp(radius * 2, 36, 160)
			swirl.Size = UDim2.fromOffset(diameter, diameter)
		end
		age += dt
		idle += dt
		pulse = math.min(1, pulse + dt / 0.34)
		local visible = math.clamp(1 - (idle - 0.10) / 0.17, 0, 1)
		local turn = 0
		if current and goal then
			local previous = current
			current = current:Lerp(goal, 1 - math.exp(-45 * dt))
			turn = math.atan2(previous:Cross(current), previous:Dot(current))
			local previousTail = current
			for i, star in trail do
				local p = (tail[i] or previousTail):Lerp(previousTail, 1 - math.exp(-38 * dt))
				tail[i] = p
				star.Position = position(project(p))
				previousTail = p
			end
		end
		velocity += (math.clamp(turn / math.max(dt, 0.001), -8, 8) - velocity) * (1 - math.exp(
			-9 * dt
		))
		rotation -= velocity * dt * 32
		swirl.Rotation = rotation
		swirl.ImageTransparency = 1 - 0.32 * visible
		for i, star in trail do
			star.ImageTransparency = 1 - visible * (1 - i / 7)
		end
		local point = if current and visible > 0 then current else nextPoint or points[1]
		cursor.Position = position(project(point))
		local size = 28 + (1 - visible) * 3 * math.sin(age * 5)
		cursor.Size = UDim2.fromOffset(size, size)
		ripple.Position = cursor.Position
		local spread = 24 + 38 * (1 - (1 - pulse) ^ 2)
		ripple.Size = UDim2.fromOffset(spread, spread)
		ripple.ImageTransparency = 0.25 + 0.75 * pulse
	end
	function view:destroy()
		root:Destroy()
	end
	return view
end

return Visual
