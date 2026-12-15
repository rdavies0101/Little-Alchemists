--!strict
-- Dev-only phone-testing overlay: FPS / frame time, ping, active touches and
-- the current brewing gesture. Hidden behind a faint "dbg" button that only
-- exists in Studio, for the place owner, or for Config.Debug.AllowedUserIds.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local DebugState = require(script.Parent.Parent.Brewing.DebugState)

local DebugOverlayController = {}

local REFRESH = 0.25

local function allowed(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if
		Config.Debug.AllowPlaceOwner
		and game.CreatorType == Enum.CreatorType.User
		and game.CreatorId == player.UserId
	then
		return true
	end
	return table.find(Config.Debug.AllowedUserIds, player.UserId) ~= nil
end

function DebugOverlayController.start()
	local player = Players.LocalPlayer
	if not allowed(player) then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "DebugOverlay"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local toggle = Instance.new("TextButton")
	toggle.Name = "Toggle"
	toggle.Text = "dbg"
	toggle.Font = Enum.Font.Code
	toggle.TextSize = 14
	toggle.TextColor3 = Color3.new(1, 1, 1)
	toggle.TextTransparency = 0.6
	toggle.BackgroundColor3 = Color3.new(0, 0, 0)
	toggle.BackgroundTransparency = 0.85
	toggle.Size = UDim2.fromOffset(44, 44) -- still a comfortable touch target
	toggle.Position = UDim2.fromOffset(4, 4)
	toggle.Visible = false
	toggle.Parent = gui

	local panel = Instance.new("TextLabel")
	panel.Name = "Panel"
	panel.Visible = false
	panel.Font = Enum.Font.Code
	panel.TextSize = 14
	panel.TextColor3 = Color3.fromRGB(230, 255, 210)
	panel.TextXAlignment = Enum.TextXAlignment.Left
	panel.TextYAlignment = Enum.TextYAlignment.Top
	panel.BackgroundColor3 = Color3.new(0, 0, 0)
	panel.BackgroundTransparency = 0.35
	panel.Size = UDim2.fromOffset(300, 190)
	panel.Position = UDim2.fromOffset(52, 4)
	panel.Active = false
	panel.Parent = gui
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingTop = UDim.new(0, 4)
	padding.Parent = panel

	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.F8 then
			panel.Visible = not panel.Visible
		end
	end)

	toggle.Activated:Connect(function()
		panel.Visible = not panel.Visible
	end)

	-- Touch tracking sees every touch, including ones the UI consumed.
	local touches: { [InputObject]: Vector3 } = {}
	local lastTouch = "-"
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.Touch then
			touches[input] = input.Position
			lastTouch =
				`begin {math.floor(input.Position.X)},{math.floor(input.Position.Y)}{if processed
					then " (ui)"
					else ""}`
		end
	end)
	UserInputService.TouchMoved:Connect(function(input: InputObject)
		touches[input] = input.Position
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			touches[input] = nil
			lastTouch = "ended"
		end
	end)

	local frames, frameTime, worst, elapsed = 0, 0, 0, 0
	RunService.RenderStepped:Connect(function(dt: number)
		frames += 1
		frameTime += dt
		worst = math.max(worst, dt)
		elapsed += dt
		if elapsed < REFRESH or not panel.Visible then
			if elapsed >= REFRESH then
				frames, frameTime, worst, elapsed = 0, 0, 0, 0
			end
			return
		end
		local count = 0
		for _ in touches do
			count += 1
		end
		local avg = frameTime / math.max(frames, 1)
		local pingMs = math.floor(player:GetNetworkPing() * 2000 + 0.5)
		panel.Text = table.concat({
			`FPS {math.floor(1 / math.max(avg, 1e-4) + 0.5)}  avg {string.format(
				"%.1f",
				avg * 1000
			)}ms  worst {string.format("%.1f", worst * 1000)}ms`,
			`ping ~{pingMs}ms (round trip)`,
			`touches {count}  {lastTouch}`,
			`mode {DebugState.mode}  gesture {DebugState.gesture}`,
			`strokes/s {DebugState.strokesPerSecond()}  total {DebugState.strokesSent}`,
			`circle r {string.format("%.1f", DebugState.circleRadius)} studs  resets {DebugState.circleResets}`,
			`stir speed local {string.format("%.2f", DebugState.predictedStir)}  server {string.format(
				"%.2f",
				DebugState.serverStir
			)} turns/s`,
			`chops {DebugState.chopsSent}`,
			`touch {UserInputService.TouchEnabled}  kb {UserInputService.KeyboardEnabled}`,
		}, "\n")
		frames, frameTime, worst, elapsed = 0, 0, 0, 0
	end)

	gui.Parent = player:WaitForChild("PlayerGui")
end

return DebugOverlayController
