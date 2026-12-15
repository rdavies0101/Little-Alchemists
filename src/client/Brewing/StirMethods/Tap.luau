--!strict
-- Tap fallback: each tap on the big button (or Space / A) counts as a fraction
-- of a turn (Config.Input.TapTurnsPerTap), so the tapping PACE sets the stirring
-- speed. No timing window to hit: tap steadily and watch the speed gauge.
-- Works for any stir pattern, as an accessibility option.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

local POP = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SETTLE = TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local Tap = {
	id = "Tap",
	label = "Tap",
	patterns = nil,
}

function Tap.start(ctx: Context): () -> ()
	local connections: { RBXScriptConnection } = {}
	local turnsPerTap = Config.Input.TapTurnsPerTap
	local strokesPerTap = math.max(1, math.floor(Config.Brewing.StrokesPerTurn * turnsPerTap + 0.5))

	local root = Instance.new("Frame")
	root.Name = "TapWidget"
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.Position = UDim2.new(0.5, 0, 1, -10)
	root.Size = UDim2.fromOffset(260, 150)
	root.BackgroundTransparency = 1
	root.Parent = ctx.layer
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local camera = Workspace.CurrentCamera
	if camera then
		local s = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
		scale.Scale = math.clamp(s / 400, 0.85, 1.6)
	end

	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.Size = UDim2.fromOffset(260, 28)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.FredokaOne
	hint.TextSize = 18
	hint.TextColor3 = Color3.fromRGB(255, 248, 232)
	hint.TextStrokeTransparency = 0.3
	hint.Text = "Tap at a steady pace"
	hint.Parent = root

	local tap = Instance.new("TextButton")
	tap.Name = "Tap"
	tap.Text = "Stir!"
	tap.Font = Enum.Font.FredokaOne
	tap.TextSize = 34
	tap.TextColor3 = Color3.fromRGB(65, 39, 35)
	tap.BackgroundColor3 = Color3.fromRGB(251, 231, 192)
	tap.AnchorPoint = Vector2.new(0.5, 0)
	tap.Position = UDim2.new(0.5, 0, 0, 34)
	tap.Size = UDim2.fromOffset(240, 110)
	tap.BorderSizePixel = 0
	tap.Parent = root
	local tapCorner = Instance.new("UICorner")
	tapCorner.CornerRadius = UDim.new(0, 18)
	tapCorner.Parent = tap
	local tapScale = Instance.new("UIScale")
	tapScale.Parent = tap

	local compress = TweenService:Create(tapScale, POP, { Scale = 0.93 })
	local release = TweenService:Create(tapScale, SETTLE, { Scale = 1 })
	table.insert(
		connections,
		compress.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				release:Play()
			end
		end)
	)
	local function press()
		ctx.onStrokes(strokesPerTap)
		ctx.onSpin(-2 * math.pi * turnsPerTap)
		release:Cancel()
		compress:Cancel()
		compress:Play()
	end

	table.insert(connections, tap.Activated:Connect(press))
	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
				press()
			end
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		compress:Destroy()
		release:Destroy()
		root:Destroy()
	end
end

return Tap
