--!strict
-- Server side of the movement buttons. Sprint is plain walk speed on the
-- client; the Blink spell (a short teleport forward) is decided here: the
-- client only asks, and the server checks cooldown, walls, ground and camp
-- bounds before moving the character.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local BrewingService = require(script.Parent.BrewingService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local MovementService = {}

local BLINK = Config.Movement.Blink
local STEP_BACK = 2 -- studs shorter per retry when a landing spot fails
local CHECK_HEIGHTS = { 0, 1.6 } -- wall rays from the root and near the head
local PUFF_COLOR = Color3.fromRGB(169, 116, 214)
local PUFF_FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local remote: RemoteEvent
local readyAt: { [Player]: number } = {} -- os.clock() when Blink can be cast again

local function rootAndHumanoid(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or humanoid.Sit then
		return nil, nil
	end
	if root and root:IsA("BasePart") then
		return root, humanoid
	end
	return nil, nil
end

local function puff(position: Vector3)
	local p = Instance.new("Part")
	p.Name = "BlinkPuff"
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(3, 3, 3)
	p.Position = position
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	p.Color = PUFF_COLOR
	p.Transparency = 0.3
	p.Parent = Workspace
	TweenService:Create(p, PUFF_FADE, { Size = Vector3.new(6, 6, 6), Transparency = 1 }):Play()
	task.delay(PUFF_FADE.Time + 0.1, function()
		p:Destroy()
	end)
end

-- Where a blink from root would land, or nil if nowhere safe.
local function landing(player: Player, root: BasePart, humanoid: Humanoid): Vector3?
	local look = root.CFrame.LookVector
	local forward = Vector3.new(look.X, 0, look.Z)
	if forward.Magnitude < 0.1 then
		return nil
	end
	forward = forward.Unit

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	params.RespectCanCollide = true

	-- Stop short of the first wall at either height.
	local reach = BLINK.Distance
	for _, h in CHECK_HEIGHTS do
		local hit = Workspace:Raycast(
			root.Position + Vector3.new(0, h, 0),
			forward * BLINK.Distance,
			params
		)
		if hit then
			reach = math.min(reach, hit.Distance - BLINK.WallMargin)
		end
	end

	-- Root height above the floor, so the character lands standing.
	local standHeight = humanoid.HipHeight + root.Size.Y / 2
	local distance = reach
	while distance >= BLINK.MinDistance do
		local probe = root.Position + forward * distance + Vector3.new(0, 2, 0)
		local ground =
			Workspace:Raycast(probe, Vector3.new(0, -(BLINK.MaxDrop + 2 + standHeight), 0), params)
		if ground then
			local destination = ground.Position + Vector3.new(0, standHeight, 0)
			if BrewingService.allowsMove(player, destination) then
				return destination
			end
		end
		distance -= STEP_BACK
	end
	return nil
end

local function blink(player: Player)
	local now = os.clock()
	if now < (readyAt[player] or 0) then
		return
	end
	local root, humanoid = rootAndHumanoid(player)
	if not root or not humanoid or not BrewingService.allowsMove(player, nil) then
		return
	end
	local destination = landing(player, root, humanoid)
	if not destination then
		remote:FireClient(player, "blinkFailed")
		return
	end
	local character = player.Character
	if not character then
		return
	end
	local from = root.Position
	character:PivotTo(CFrame.new(destination) * root.CFrame.Rotation)
	root.AssemblyLinearVelocity = Vector3.zero
	readyAt[player] = now + BLINK.Cooldown
	remote:FireClient(player, "blinkReady", Workspace:GetServerTimeNow() + BLINK.Cooldown)
	puff(from)
	puff(destination)
end

local function onAction(player: Player, verb: unknown)
	if typeof(verb) ~= "string" or not RateLimiter.allow(player, "move", 2, 3) then
		return
	end
	if verb == "blink" then
		blink(player)
	end
end

function MovementService.init()
	remote = Network.get("MoveAction")
	remote.OnServerEvent:Connect(onAction)
	Players.PlayerRemoving:Connect(function(player: Player)
		readyAt[player] = nil
	end)
end

return MovementService
