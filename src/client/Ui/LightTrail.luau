--!nonstrict
-- A trail of small glowing lights on the ground from the player to a target,
-- following a walkable path (PathfindingService) and drifting towards the
-- target so it reads as "this way". Client-only and cheap: a fixed pool of
-- neon beads, one path request every few seconds. Falls back to a straight
-- line when no path is found.

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local BEADS = 18
local SPACING = 5 -- studs between beads
local REPATH_SECONDS = 2.5
local REPATH_DISTANCE = 18 -- or when the player has moved this far since the last path
local LIGHT = Color3.fromRGB(255, 214, 120)

local LightTrail = {}
LightTrail.__index = LightTrail

local function bead(parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = "TrailBead"
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * 0.9
	p.Material = Enum.Material.Neon
	p.Color = LIGHT
	p.Anchored = true
	p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
	p.CastShadow = false
	p.Transparency = 1
	p.Parent = parent
	return p
end

function LightTrail.new()
	local folder = Instance.new("Folder")
	folder.Name = "LightTrail"
	folder.Parent = Workspace
	local self = setmetatable({
		folder = folder,
		beads = {},
		target = nil :: Vector3?,
		points = {} :: { Vector3 },
		pathFrom = nil :: Vector3?,
		pathAt = 0,
		pathing = false,
		connection = nil,
	}, LightTrail)
	for _ = 1, BEADS do
		table.insert(self.beads, bead(folder))
	end
	self.connection = RunService.Heartbeat:Connect(function()
		self:_step()
	end)
	return self
end

local function feet(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return nil
	end
	return root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
end

-- Aim the trail at a world position (nil hides it).
function LightTrail:setTarget(position: Vector3?)
	if position == self.target then
		return
	end
	self.target = position
	self.points = {}
	self.pathFrom = nil
	self.pathAt = 0
	if not position then
		self:_hide()
	end
end

function LightTrail:_hide()
	for _, b in self.beads do
		b.Transparency = 1
	end
end

function LightTrail:_repath(from: Vector3, to: Vector3)
	self.pathing = true
	self.pathFrom = from
	self.pathAt = os.clock()
	task.spawn(function()
		local points: { Vector3 } = {}
		local ok = pcall(function()
			local path = PathfindingService:CreatePath({
				AgentRadius = 2,
				AgentHeight = 5,
				AgentCanJump = false,
			})
			path:ComputeAsync(from, to)
			if path.Status == Enum.PathStatus.Success then
				for _, waypoint in path:GetWaypoints() do
					table.insert(points, waypoint.Position)
				end
			end
		end)
		if self.folder.Parent and self.target == to then
			self.points = if ok and #points >= 2 then points else {}
		end
		self.pathing = false
	end)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

function LightTrail:_step()
	local target = self.target
	local from = feet()
	if not target or not from then
		return
	end
	local character = player.Character
	rayParams.FilterDescendantsInstances = { self.folder, character }
	-- Keep a fresh path.
	if
		not self.pathing
		and (
			os.clock() - self.pathAt > REPATH_SECONDS
			or (self.pathFrom and (self.pathFrom - from).Magnitude > REPATH_DISTANCE)
		)
	then
		self:_repath(from, target)
	end
	-- The polyline: the player, then the path's waypoints that are still ahead,
	-- ending at the target. Without a path, a straight line.
	local line = { from }
	if #self.points >= 2 then
		local nearest, nearestGap = 1, math.huge
		for i, point in self.points do
			local gap = (point - from).Magnitude
			if gap < nearestGap then
				nearest, nearestGap = i, gap
			end
		end
		for i = math.min(nearest + 1, #self.points), #self.points do
			table.insert(line, self.points[i])
		end
	end
	table.insert(line, target)
	local straight = #self.points < 2
	-- Walk along it, dropping a bead every SPACING studs; the whole row drifts
	-- towards the target.
	local drift = (os.clock() * 7) % SPACING
	local wanted = drift
	local segment, travelled = 1, 0
	for i, b in self.beads do
		local position: Vector3? = nil
		while segment < #line do
			local a, c = line[segment], line[segment + 1]
			local length = (c - a).Magnitude
			if wanted <= travelled + length then
				position = a:Lerp(c, if length > 0 then (wanted - travelled) / length else 0)
				break
			end
			travelled += length
			segment += 1
		end
		if not position then
			b.Transparency = 1
		else
			if straight then
				local hit = Workspace:Raycast(
					position + Vector3.new(0, 20, 0),
					Vector3.new(0, -60, 0),
					rayParams
				)
				if hit then
					position = Vector3.new(position.X, hit.Position.Y, position.Z)
				end
			end
			local bob = 0.25 * math.sin(os.clock() * 4 + i)
			b.Position = position + Vector3.new(0, 0.7 + bob, 0)
			-- Fade in near the player and out at the far end.
			local fade = math.clamp((i - 1) / 2, 0, 1) * math.clamp((BEADS - i) / 4, 0, 1)
			b.Transparency = 0.7 - 0.55 * fade
		end
		wanted += SPACING
	end
end

function LightTrail:destroy()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
	self.folder:Destroy()
end

return LightTrail
