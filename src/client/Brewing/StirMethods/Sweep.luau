--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local Visual = require(script.Parent.StirringVisuals)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local SweepRules = require(ReplicatedStorage.Shared.Brewing.SweepRules)

type Context = {
	focus: BasePart,
	layer: Frame,
	pattern: Types.StirPattern?,
	onStrokes: (number) -> (),
	onSpin: (number) -> (),
}

local StirSweep = {
	id = "Sweep",
	label = "Sweep",
	patterns = { "stir_zigzag", "stir_spiral", "stir_half", "stir_across" } :: { Types.StirPattern },
}

local function axes(camera: Camera): (Vector3, Vector3)
	local r = camera.CFrame.RightVector
	local horizontal = Vector3.new(r.X, 0, r.Z)
	local right = if horizontal.Magnitude > 0.001 then horizontal.Unit else Vector3.xAxis
	return right, Vector3.new(0, 1, 0):Cross(right)
end

local function spot(parent: Frame, name: string, size: number, color: Color3): Frame
	local dot = Instance.new("Frame")
	dot.Name = name
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(size, size)
	dot.BackgroundColor3 = color
	dot.BorderSizePixel = 0
	dot.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = dot
	return dot
end

function StirSweep.start(ctx: Context): () -> ()
	local path = assert(SweepRules.get(ctx.pattern or ""))
	local cycle = SweepRules.new()
	local connections: { RBXScriptConnection } = {}
	local finger: InputObject? = nil
	local scale = Config.Input.CircleGuideRadiusStuds
	local overlay = Instance.new("Frame")
	overlay.Name = "StirSweepGuide"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundTransparency = 1
	overlay.Parent = ctx.layer
	local points = {}
	for i, point in path.points do
		points[i] = point * scale
	end
	local visual = Visual.new(ctx, ctx.pattern, points)
	local target = spot(overlay, "NextPoint", 10, Color3.fromRGB(255, 195, 84))
	target.ZIndex = 2
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Size = UDim2.fromOffset(300, 28)
	hint.BackgroundTransparency = 1
	hint.Text = path.hint
	hint.Font = Enum.Font.FredokaOne
	hint.TextSize = 19
	hint.TextColor3 = Color3.fromRGB(255, 248, 231)
	hint.TextStrokeTransparency = 0.3
	hint.Parent = overlay

	local function sample(screenPoint: Vector2)
		local camera = Workspace.CurrentCamera
		if not camera or not ctx.focus.Parent then
			return
		end
		local centre = ctx.focus.Position
		local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
		if math.abs(ray.Direction.Y) < 0.0001 then
			return
		end
		local time = (centre.Y - ray.Origin.Y) / ray.Direction.Y
		if time <= 0 then
			return
		end
		local offset = ray.Origin + ray.Direction * time - centre
		local right, up = axes(camera)
		local count, spin = SweepRules.sample(
			path,
			cycle,
			Vector2.new(offset:Dot(right), offset:Dot(up)) / scale,
			Config.Brewing.StrokesPerTurn
		)
		if count > 0 then
			ctx.onStrokes(count)
		end
		if spin ~= 0 then
			visual:move(SweepRules.pointAt(path, cycle.distance) * scale)
			ctx.onSpin(spin)
		end
	end

	local function touchPoint(input: InputObject): Vector2
		return Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if not processed and not finger and input.UserInputType == Enum.UserInputType.Touch then
				finger = input
				sample(touchPoint(input))
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
			if input == finger then
				sample(touchPoint(input))
			elseif
				not finger
				and not processed
				and input.UserInputType == Enum.UserInputType.MouseMovement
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
			local centre = ctx.focus.Position
			local right, up = axes(camera)
			local inset = GuiService:GetGuiInset()
			local origin = ctx.layer.AbsolutePosition
			local function place(gui: GuiObject, p: Vector2)
				local world = centre + (right * p.X + up * p.Y) * scale
				local viewport = camera:WorldToViewportPoint(world)
				gui.Position =
					UDim2.fromOffset(viewport.X - origin.X, viewport.Y - origin.Y - inset.Y)
			end
			local nextDistance = cycle.distance + cycle.direction * path.length * 0.12
			if path.closed then
				nextDistance %= path.length
			end
			target.Visible = cycle.started
			place(target, SweepRules.pointAt(path, nextDistance))
			visual:step(dt, camera, right, up, SweepRules.pointAt(path, cycle.distance) * scale)
			place(hint, Vector2.new(0, -1.01))
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		visual:destroy()
		overlay:Destroy()
	end
end

return StirSweep
