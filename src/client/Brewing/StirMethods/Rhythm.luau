--!strict
-- Rhythm fallback: a needle sweeps across a bar at constant speed; tap the big
-- button (or Space / A) while it is in the green zone for a burst of strokes,
-- or in the lighter "near" zone for a smaller one. Misses send nothing and
-- briefly lock input. All widths and speeds are in Config.Input.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

type Context = {
	focus: BasePart,
	layer: Frame,
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (),
}

local HIT_COOLDOWN = 0.15
local GOOD = Color3.fromRGB(143, 196, 94)
local NEAR = Color3.fromRGB(214, 196, 94)
local BAD = Color3.fromRGB(235, 96, 80)
local TRACK = Color3.fromRGB(37, 29, 36)
local FLASH = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local Rhythm = {
	id = "Rhythm",
	label = "Tap",
}

-- Triangle wave 0 -> 1 -> 0: constant needle speed, so the time spent in the
-- zone is simply zoneWidth * period.
local function triangle(clock: number, period: number): number
	local phase = (clock / period) % 1
	return if phase < 0.5 then phase * 2 else 2 - phase * 2
end

local function zoneFrame(
	parent: Instance,
	name: string,
	width: number,
	color: Color3,
	transparency: number
): Frame
	local zone = Instance.new("Frame")
	zone.Name = name
	zone.AnchorPoint = Vector2.new(0.5, 0)
	zone.Position = UDim2.fromScale(0.5, 0)
	zone.Size = UDim2.fromScale(math.clamp(width, 0, 1), 1)
	zone.BackgroundColor3 = color
	zone.BackgroundTransparency = transparency
	zone.BorderSizePixel = 0
	zone.Parent = parent
	return zone
end

function Rhythm.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local clock = 0
	local lockedUntil = 0
	local cfg = Config.Input

	local root = Instance.new("Frame")
	root.Name = "RhythmWidget"
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.Position = UDim2.new(0.5, 0, 1, -10)
	root.Size = UDim2.fromOffset(320, 170)
	root.BackgroundTransparency = 1
	root.Parent = ctx.layer
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local camera = Workspace.CurrentCamera
	if camera then
		local s = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
		scale.Scale = math.clamp(s / 400, 0.85, 1.6)
	end

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Size = UDim2.fromOffset(300, 34)
	bar.Position = UDim2.fromOffset(10, 0)
	bar.BackgroundColor3 = TRACK
	bar.BorderSizePixel = 0
	bar.Parent = root
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 10)
	barCorner.Parent = bar
	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.fromRGB(200, 155, 83)
	barStroke.Thickness = 2
	barStroke.Parent = bar

	zoneFrame(bar, "NearSpot", cfg.RhythmNearSpot, NEAR, 0.65)
	zoneFrame(bar, "SweetSpot", cfg.RhythmSweetSpot, GOOD, 0.3)

	local needle = Instance.new("Frame")
	needle.Name = "Needle"
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Size = UDim2.new(0, 8, 1, 16)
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
	tap.Position = UDim2.new(0.5, 0, 0, 48)
	tap.Size = UDim2.fromOffset(240, 110)
	tap.BorderSizePixel = 0
	tap.Parent = root
	local tapCorner = Instance.new("UICorner")
	tapCorner.CornerRadius = UDim.new(0, 18)
	tapCorner.Parent = tap

	local function needlePosition(): number
		return triangle(clock, math.max(cfg.RhythmPeriodSeconds, 0.2))
	end

	local function flash(color: Color3)
		bar.BackgroundColor3 = color
		TweenService:Create(bar, FLASH, { BackgroundColor3 = TRACK }):Play()
	end

	local function attempt()
		local now = os.clock()
		if now < lockedUntil then
			return
		end
		local distance = math.abs(needlePosition() - 0.5)
		if distance <= cfg.RhythmSweetSpot / 2 then
			lockedUntil = now + HIT_COOLDOWN
			flash(GOOD)
			ctx.onStrokes(cfg.RhythmStrokesPerHit)
			ctx.onSpin(math.pi / 2)
		elseif distance <= cfg.RhythmNearSpot / 2 then
			lockedUntil = now + HIT_COOLDOWN
			flash(NEAR)
			ctx.onStrokes(cfg.RhythmStrokesPerNear)
			ctx.onSpin(math.pi / 4)
		else
			lockedUntil = now + cfg.RhythmMissLockSeconds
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
