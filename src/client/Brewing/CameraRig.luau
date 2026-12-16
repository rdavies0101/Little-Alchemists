--!strict
-- Brewing camera. Uses the real camp models in every mode. While walking around
-- the camp the view is switchable (Config.Camera.Views) so we can compare:
--   Follow   - angled third person that trails the character, fixed direction
--   Overhead - the whole wedge from above
--   Free     - the normal Roblox camera
-- Stirring / preparing always uses a close view of the real cauldron/station.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local CameraRig = {}

type Saved = { cameraType: Enum.CameraType, fov: number, subject: Instance? }

local MOVE = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RENDER_NAME = "BrewingFollowCamera"

local saved: Saved? = nil
local tween: RBXScriptConnection? = nil
local following = false
local returnFrame: CFrame? = nil
local returnFocus: CFrame? = nil
local returnOrigin: Vector3? = nil
local view: string = Config.Camera.DefaultView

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

local function characterRoot(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function rememberView(camera: Camera)
	if view ~= "Free" or returnFrame or camera.CameraType == Enum.CameraType.Scriptable then
		return
	end
	returnFrame = camera.CFrame
	returnFocus = camera.Focus
	local root = characterRoot()
	returnOrigin = if root then root.Position else nil
end

local function forgetView()
	returnFrame, returnFocus, returnOrigin = nil, nil, nil
end

local function humanoid(): Humanoid?
	local character = Players.LocalPlayer.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function stopFollow()
	if following then
		RunService:UnbindFromRenderStep(RENDER_NAME)
		following = false
	end
end

local function stopTween()
	if tween then
		tween:Disconnect()
		tween = nil
	end
end

-- Use elapsed time so the camera always reaches its destination after a frame stall.
local function glide(
	camera: Camera,
	goal: CFrame,
	focus: CFrame,
	fov: number,
	info: TweenInfo,
	done: (() -> ())?
)
	stopTween()
	local from, startFocus, startFov = camera.CFrame, camera.Focus, camera.FieldOfView
	local started = os.clock()
	tween = RunService.Heartbeat:Connect(function()
		local t = math.clamp((os.clock() - started) / info.Time, 0, 1)
		local a = TweenService:GetValue(t, info.EasingStyle, info.EasingDirection)
		if camera == Workspace.CurrentCamera then
			camera.CFrame = from:Lerp(goal, a)
			camera.Focus = startFocus:Lerp(focus, a)
			camera.FieldOfView = startFov + (fov - startFov) * a
		end
		if t >= 1 then
			stopTween()
			if done then
				done()
			end
		end
	end)
end

local function restoreDefaultCamera()
	local camera = Workspace.CurrentCamera
	local s = saved
	if not camera then
		return
	end
	camera.FieldOfView = if s then s.fov else 70
	camera.CameraType = if s and s.cameraType ~= Enum.CameraType.Scriptable
		then s.cameraType
		else Enum.CameraType.Custom
	local subject = if s and s.subject and s.subject.Parent then s.subject else humanoid()
	if subject and (subject:IsA("Humanoid") or subject:IsA("BasePart")) then
		camera.CameraSubject = subject
	end
end

local function tweenTo(goal: CFrame, fov: number, focus: Vector3)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	stopTween()
	camera.CameraType = Enum.CameraType.Scriptable
	glide(camera, goal, CFrame.new(focus), fov, MOVE, nil)
end

-- Camp orientation: +Z points away from the hub (template convention).
local function outwardOf(camp: Model): Vector3
	return camp:GetPivot():VectorToWorldSpace(Vector3.new(0, 0, 1))
end

local function followGoal(camp: Model, rootPosition: Vector3): CFrame
	local cfg = Config.Camera.Follow
	local outward = outwardOf(camp)
	local pitch = math.rad(cfg.PitchDegrees)
	local target = rootPosition + Vector3.new(0, 1.5, 0)
	-- Behind the player on the outer side, looking in towards the cauldron/tower.
	local position = target
		+ outward * (math.cos(pitch) * cfg.Distance)
		+ Vector3.yAxis * (math.sin(pitch) * cfg.Distance)
	return CFrame.lookAt(position, target)
end

local function startFollow(camp: Model)
	local camera = Workspace.CurrentCamera
	local root = characterRoot()
	if not camera or not root then
		return
	end
	stopFollow()
	stopTween()
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = Config.Camera.Follow.FieldOfView
	camera.CFrame = followGoal(camp, root.Position)
	following = true
	RunService:BindToRenderStep(
		RENDER_NAME,
		Enum.RenderPriority.Camera.Value + 1,
		function(dt: number)
			local r = characterRoot()
			local cam = Workspace.CurrentCamera
			if not r or not cam or not camp.Parent then
				return
			end
			local alpha = 1 - math.exp(-Config.Camera.Follow.Smoothing * dt)
			cam.CFrame = cam.CFrame:Lerp(followGoal(camp, r.Position), alpha)
		end
	)
end

-- Returns the world point a stir/grind gesture should centre on.
function CameraRig.focusFor(camp: Model, mode: Types.Mode, station: Types.PrepKind?): BasePart?
	if mode == "stir" then
		return part(camp, { "Equipment", "Cauldron", "StirCameraFocus" })
	elseif mode == "prep" then
		local stationName = if station == "chop" or station == "pluck"
			then "ChoppingStation"
			else "GrindingStation"
		return part(camp, { "Equipment", stationName, "CameraFocus" })
	end
	return nil
end

function CameraRig.view(): string
	return view
end

function CameraRig.setView(newView: string)
	view = newView
end

-- True while the player is working in their own camp (the town camera stays out).
function CameraRig.inCamp(): boolean
	return saved ~= nil
end

function CameraRig.enter()
	local camera = Workspace.CurrentCamera
	if saved or not camera then
		return
	end
	saved =
		{ cameraType = camera.CameraType, fov = camera.FieldOfView, subject = camera.CameraSubject }
end

-- Match CampEffectsController's hover centre, leaving room for the cork and bob.
function CameraRig.reveal(camp: Model): boolean
	local camera = Workspace.CurrentCamera
	local anchor = CameraRig.focusFor(camp, "stir", nil)
	if not camera or not anchor then
		return false
	end
	rememberView(camera)
	stopFollow()
	local target = anchor.Position + Vector3.yAxis * 4.75
	local outward = outwardOf(camp)
	local side = camp:GetPivot().RightVector
	local root = characterRoot()
	if root and (root.Position - target):Dot(side) > 0 then
		side = -side
	end
	local direction = (outward * 0.64 + side * 0.77).Unit
	local distance = 8.4
		/ math.clamp(camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y), 0.6, 1)
	local eye = target + direction * distance + Vector3.yAxis * 2.1
	tweenTo(CFrame.lookAt(eye, target), 40, target)
	return true
end

local function resumeFree(camera: Camera)
	stopTween()
	local cf, focus, origin = returnFrame, returnFocus, returnOrigin
	if not cf or not focus then
		restoreDefaultCamera()
		return
	end
	local root = characterRoot()
	local offset = if root and origin then root.Position - origin else Vector3.zero
	local s = saved
	glide(
		camera,
		cf + offset,
		focus + offset,
		if s then s.fov else 70,
		TweenInfo.new(0.32, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		function()
			forgetView()
			restoreDefaultCamera()
		end
	)
end

function CameraRig.aim(camp: Model, mode: Types.Mode, station: Types.PrepKind?)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	stopFollow()
	local outward = outwardOf(camp)
	local focus = CameraRig.focusFor(camp, mode, station)

	if focus and (mode == "stir" or mode == "prep") then
		rememberView(camera)
		local target = focus.Position
		if view == "Overhead" then
			-- Straight down; tower at the top of the screen like the overhead view.
			tweenTo(
				CFrame.lookAt(target + Vector3.new(0, 11, 0), target, -outward),
				Config.Camera.Station.FieldOfView,
				target
			)
		else
			local cfg = Config.Camera.Station
			local position = target + outward * cfg.Back + Vector3.yAxis * cfg.Height
			tweenTo(CFrame.lookAt(position, target), cfg.FieldOfView, target)
		end
		return
	end

	if view == "Free" then
		resumeFree(camera)
	elseif view == "Overhead" then
		local scale = Config.Camps.ArenaScale
		local cf = camp:GetPivot()
		local target = cf:PointToWorldSpace(Vector3.new(0, 0, 19 * scale))
		local size = camera.ViewportSize
		local aspect = size.X / math.max(1, size.Y)
		local fov = Config.Camera.Overhead.FieldOfView
		local distance = math.max(
			64,
			44 / math.max(0.5, aspect) / math.tan(math.rad(fov / 2)) / 1.8
		) * scale
		local position = target + Vector3.new(0, distance, 0) + outward * (distance * 0.24)
		tweenTo(CFrame.lookAt(position, target, -outward), fov, target)
	else
		startFollow(camp)
	end
end

function CameraRig.exit()
	forgetView()
	stopFollow()
	stopTween()
	restoreDefaultCamera()
	saved = nil
end

return CameraRig
