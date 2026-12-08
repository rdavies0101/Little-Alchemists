--!strict
-- Overhead brewing camera. Uses the real camp models in every mode: a wide
-- overhead view of the whole wedge while running between stations, then a
-- close top-down view over the real cauldron or prep station.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local CameraRig = {}

type Saved = { cameraType: Enum.CameraType, fov: number, subject: Instance? }

local FOV = 44
local MOVE = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local saved: Saved? = nil
local tween: Tween? = nil

local function part(root: Instance, path: { string }): BasePart?
	local node: Instance? = root
	for _, name in path do
		node = node and node:FindFirstChild(name)
	end
	if node and node:IsA("BasePart") then
		return node
	end
	return nil
end

-- Camp orientation: +Z points away from the hub (template convention).
local function campFrame(camp: Model): CFrame
	return camp:GetPivot()
end

-- Returns the world point a stir/grind gesture should centre on.
function CameraRig.focusFor(camp: Model, mode: Types.Mode, station: Types.PrepKind?): BasePart?
	if mode == "stir" then
		return part(camp, { "Equipment", "Cauldron", "StirCameraFocus" })
	elseif mode == "prep" then
		local stationName = if station == "chop" then "ChoppingStation" else "GrindingStation"
		return part(camp, { "Equipment", stationName, "CameraFocus" })
	end
	return nil
end

function CameraRig.enter()
	local camera = Workspace.CurrentCamera
	if saved or not camera then
		return
	end
	saved =
		{ cameraType = camera.CameraType, fov = camera.FieldOfView, subject = camera.CameraSubject }
end

function CameraRig.aim(camp: Model, mode: Types.Mode, station: Types.PrepKind?)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local cf = campFrame(camp)
	local outward = cf:VectorToWorldSpace(Vector3.new(0, 0, 1))
	local target: Vector3
	local position: Vector3

	local focus = CameraRig.focusFor(camp, mode, station)
	if mode == "stir" and focus then
		target = focus.Position
		position = target + Vector3.new(0, 10.8, 0) - outward * 0.05
	elseif mode == "prep" and focus then
		target = focus.Position - outward * 0.7
		position = target + Vector3.new(0, 12, 0) - outward * 4
	else
		-- Whole wedge: centre of the camp floor, pulled back to fit the screen.
		target = cf:PointToWorldSpace(Vector3.new(0, 0, 19))
		local size = camera.ViewportSize
		local aspect = size.X / math.max(1, size.Y)
		local distance =
			math.max(64, 44 / math.max(0.5, aspect) / math.tan(math.rad(FOV / 2)) / 1.8)
		position = target + Vector3.new(0, distance, 0) - outward * (distance * 0.24)
	end

	if tween then
		tween:Cancel()
	end
	camera.CameraType = Enum.CameraType.Scriptable
	local goal = CFrame.lookAt(position, target, outward)
	local t = TweenService:Create(camera, MOVE, { CFrame = goal, FieldOfView = FOV })
	t:Play()
	tween = t
	camera.Focus = CFrame.new(target)
end

function CameraRig.exit(fallbackSubject: Instance?)
	if tween then
		tween:Cancel()
		tween = nil
	end
	local camera = Workspace.CurrentCamera
	local s = saved
	saved = nil
	if not camera then
		return
	end
	camera.FieldOfView = if s then s.fov else 70
	camera.CameraType = if s and s.cameraType ~= Enum.CameraType.Scriptable
		then s.cameraType
		else Enum.CameraType.Custom
	local subject = if s and s.subject and s.subject.Parent then s.subject else fallbackSubject
	if subject and (subject:IsA("Humanoid") or subject:IsA("BasePart")) then
		camera.CameraSubject = subject
	end
end

return CameraRig
