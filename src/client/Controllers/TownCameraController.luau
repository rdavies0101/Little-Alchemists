--!strict
-- The camera out in the town: high and steep, looking down from behind the
-- player (Config.Camera.Town). It rides on top of Roblox's own camera: the
-- default controller still turns the view when the player drags, and this only
-- replaces pitch and distance after it each frame. It stays out of the camp
-- (CameraRig owns that) and of anything else that takes the camera over
-- (minigames and panels set it Scriptable).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CameraRig = require(script.Parent.Parent.Brewing.CameraRig)

local CFG = Config.Camera.Town
local BIND = "TownCamera"

local TownCameraController = {}

local player = Players.LocalPlayer

local function step()
	local camera = Workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom or CameraRig.inCamp() then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return
	end
	-- Keep whichever way the default camera is facing (the player's drag turns it).
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.05 then
		return
	end
	flat = flat.Unit
	local pitch = math.rad(CFG.PitchDegrees)
	local focus = root.Position + Vector3.new(0, CFG.FocusHeight, 0)
	local eye = focus
		- flat * (math.cos(pitch) * CFG.Distance)
		+ Vector3.new(0, math.sin(pitch) * CFG.Distance, 0)
	camera.CFrame = CFrame.lookAt(eye, focus)
	camera.Focus = CFrame.new(focus)
	if camera.FieldOfView ~= CFG.FieldOfView then
		camera.FieldOfView = CFG.FieldOfView
	end
end

function TownCameraController.start()
	if not CFG.Enabled then
		return
	end
	-- After the default camera scripts (they run at the Camera priority).
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, step)
end

return TownCameraController
