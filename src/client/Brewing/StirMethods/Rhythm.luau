--!strict
-- Rhythm fallback: a needle swings across a bar; tap (anywhere on the big
-- button, or Space / click) while it is inside the sweet spot. Good taps send a
-- small burst of strokes, misses send nothing and briefly lock input. Useful on
-- small screens or for players who find circling awkward.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

local HIT_COOLDOWN = 0.2
local MISS_LOCK = 0.45
local GOOD = Color3.fromRGB(143, 196, 94)
local BAD = Color3.fromRGB(235, 96, 80)
local FLASH = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local Rhythm = {
	id = "Rhythm",
	label = "Tap",
}

function Rhythm.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local clock = 0
	local lockedUntil = 0

	-- Widget sits above the bottom-centre thumb area; scaled like the HUD.
	local root = Instance.new("Frame")
	root.Name = "RhythmWidget"
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.Position = UDim2.new(0.5, 0, 1, -10)
	root.Size = UDim2.fromOffset(320, 170)
	root.BackgroundTransparency = 1
	root.Parent = ctx.layer
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local camera = workspace.CurrentCamera
	if camera then
		local s = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
		scale.Scale = math.clamp(s / 400, 0.85, 1.6)
	end

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Size = UDim2.fromOffset(300, 30)
	bar.Position = UDim2.fromOffset(10, 0)
	bar.BackgroundColor3 = Color3.fromRGB(37, 29, 36)
	bar.BorderSizePixel = 0
	bar.Parent = root
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 10)
	barCorner.Parent = bar
	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.fromRGB(200, 155, 83)
	barStroke.Thickness = 2
	barStroke.Parent = bar

	local sweet = Config.Input.RhythmSweetSpot
	local zone = Instance.new("Frame")
	zone.Name = "SweetSpot"
	zone.AnchorPoint = Vector2.new(0.5, 0)
	zone.Position = UDim2.fromScale(0.5, 0)
	zone.Size = UDim2.fromScale(sweet, 1)
	zone.BackgroundColor3 = GOOD
	zone.BackgroundTransparency = 0.35
	zone.BorderSizePixel = 0
	zone.Parent = bar

	local needle = Instance.new("Frame")
	needle.Name = "Needle"
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Size = UDim2.new(0, 6, 1, 14)
	needle.Position = UDim2.fromScale(0, 0.5)
	needle.BackgroundColor3 = Color3.fromRGB(255, 248, 232)
	needle.BorderSizePixel = 0
	needle.Parent = bar

	local tap = Instance.new("TextButton")
	tap.Name = "Tap"
	tap.Text = "Stir!"
	tap.Font = Enum.Font.FredokaOne
	tap.TextSize = 34
	tap.TextColor3 = Color3.fromRGB(65, 39, 35)
	tap.BackgroundColor3 = Color3.fromRGB(251, 231, 192)
	tap.AnchorPoint = Vector2.new(0.5, 0)
	tap.Position = UDim2.new(0.5, 0, 0, 44)
	tap.Size = UDim2.fromOffset(220, 110)
	tap.BorderSizePixel = 0
	tap.Parent = root
	local tapCorner = Instance.new("UICorner")
	tapCorner.CornerRadius = UDim.new(0, 18)
	tapCorner.Parent = tap

	local function needlePosition(): number
		local period = math.max(Config.Input.RhythmPeriodSeconds, 0.2)
		return (math.sin(clock * 2 * math.pi / period) + 1) / 2
	end

	local function flash(color: Color3)
		bar.BackgroundColor3 = color
		TweenService:Create(bar, FLASH, { BackgroundColor3 = Color3.fromRGB(37, 29, 36) }):Play()
	end

	local function attempt()
		local now = os.clock()
		if now < lockedUntil then
			return
		end
		if math.abs(needlePosition() - 0.5) <= sweet / 2 then
			lockedUntil = now + HIT_COOLDOWN
			flash(GOOD)
			ctx.onStrokes(Config.Input.RhythmStrokesPerHit)
			ctx.onSpin(math.pi / 2)
		else
			lockedUntil = now + MISS_LOCK
			flash(BAD)
		end
	end

	table.insert(connections, tap.Activated:Connect(attempt))
	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
				attempt()
			end
		end)
	)
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			clock += dt
			needle.Position = UDim2.fromScale(needlePosition(), 0.5)
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		root:Destroy()
	end
end

return Rhythm
