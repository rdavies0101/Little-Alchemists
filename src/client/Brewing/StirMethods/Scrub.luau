--!strict
-- Scrub gesture for grinding: drag a finger (or hold the mouse button) side to
-- side over the mortar. Each sweep that reverses direction after enough travel
-- counts as one stroke, so grinding is a different motion from circling the
-- cauldron. Mostly-vertical or circular movement does not count.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

local Scrub = {
	id = "Scrub",
	label = "Scrub",
	patterns = {},
}

function Scrub.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local finger: InputObject? = nil
	local mouseDown = false
	local dragging = false
	-- Last turning point and the current sweep direction (0 = none yet).
	local anchor = Vector2.zero
	local direction = 0

	local guide = Instance.new("Frame")
	guide.Name = "ScrubGuide"
	guide.AnchorPoint = Vector2.new(0.5, 0.5)
	guide.BackgroundColor3 = Color3.fromRGB(255, 236, 183)
	guide.BackgroundTransparency = 0.75
	guide.Parent = ctx.layer
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = guide
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 236, 183)
	stroke.Thickness = 3
	stroke.Transparency = 0.3
	stroke.Parent = guide
	local arrows = Instance.new("TextLabel")
	arrows.Size = UDim2.fromScale(1, 1)
	arrows.BackgroundTransparency = 1
	arrows.Font = Enum.Font.FredokaOne
	arrows.TextSize = 30
	arrows.TextColor3 = Color3.fromRGB(255, 248, 232)
	arrows.TextStrokeTransparency = 0.3
	arrows.Text = "◀  ▶"
	arrows.Parent = guide
	local hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Position = UDim2.new(0.5, 0, 1, 8)
	hint.Size = UDim2.fromOffset(260, 30)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.FredokaOne
	hint.TextSize = 20
	hint.TextColor3 = Color3.fromRGB(255, 248, 232)
	hint.TextStrokeTransparency = 0.3
	hint.Text = "Scrub side to side"
	hint.Parent = guide

	local function minSwipe(): number
		local camera = Workspace.CurrentCamera
		local size = if camera then camera.ViewportSize else Vector2.new(800, 400)
		return math.min(size.X, size.Y) * Config.Input.ScrubMinSwipeFraction
	end

	local function begin(point: Vector2)
		dragging = true
		anchor = point
		direction = 0
	end

	local function move(point: Vector2)
		if not dragging then
			return
		end
		local delta = point - anchor
		local threshold = minSwipe()
		if direction ~= 0 and math.sign(delta.X) == direction then
			-- Still travelling the same way: slide the turning point along.
			anchor = point
			return
		end
		if math.abs(delta.X) < threshold then
			return
		end
		-- A real reversal (or the first sweep). Only mostly-horizontal counts.
		local newDirection = math.sign(delta.X)
		local straight = math.abs(delta.Y) <= math.abs(delta.X) * Config.Input.ScrubMaxSlope
		direction = newDirection
		anchor = point
		if straight then
			ctx.onStrokes(1)
			ctx.onSpin(newDirection * 0.5)
		end
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed then
				return
			end
			if input.UserInputType == Enum.UserInputType.Touch and not finger then
				finger = input
				begin(Vector2.new(input.Position.X, input.Position.Y))
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not finger then
				mouseDown = true
				begin(UserInputService:GetMouseLocation())
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			if input == finger then
				move(Vector2.new(input.Position.X, input.Position.Y))
			elseif mouseDown and input.UserInputType == Enum.UserInputType.MouseMovement then
				move(UserInputService:GetMouseLocation())
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input == finger then
				finger = nil
				dragging = false
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
				mouseDown = false
				dragging = false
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
			local p = camera:WorldToViewportPoint(ctx.focus.Position)
			local layerPos = ctx.layer.AbsolutePosition
			local inset = GuiService:GetGuiInset()
			local width = minSwipe() * 2.4
			guide.Size = UDim2.fromOffset(width, width * 0.42)
			guide.Position = UDim2.fromOffset(p.X - layerPos.X, p.Y - inset.Y - layerPos.Y)
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		guide:Destroy()
	end
end

return Scrub
