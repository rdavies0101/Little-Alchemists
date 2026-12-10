--!strict
-- Cosmetic animation for the central hub tower (port of the art pack's
-- HubAnimation.client.lua): the crystal, its two orbit rings and three shards
-- turn slowly about the hub's vertical axis and bob gently. Client-only, about
-- 30 updates a second, and only while the camera is within MAX_DISTANCE.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HubAnimationController = {}

local TAG = "CentralHub"
local MAX_DISTANCE = 450
local STEP = 1 / 30

type Item = { part: BasePart, base: CFrame, speed: number, bob: number, phase: number }

-- name, turn speed (radians a second), bob height (studs), bob phase
local SPECS: { { any } } = {
	{ "FX_Crystal", 0.30, 0.55, 0 },
	{ "FX_OrbitRing1", 0.25, 0.55, 0 },
	{ "FX_OrbitRing2", -0.19, 0.55, 0 },
	{ "FX_Shard1", 0.20, 0.7, 2.1 },
	{ "FX_Shard2", 0.20, 0.7, 4.2 },
	{ "FX_Shard3", 0.20, 0.7, 6.3 },
}

local running: RBXScriptConnection? = nil

local function animate(hub: Instance)
	if running or not hub:IsA("Model") then
		return
	end
	local center = hub:GetAttribute("Center")
	if typeof(center) ~= "Vector3" then
		return
	end
	-- The hub is a persistent model, but give its parts a moment to arrive.
	local deadline = os.clock() + 10
	while not hub:FindFirstChild("FX_Crystal", true) and os.clock() < deadline do
		task.wait(0.25)
	end
	local items: { Item } = {}
	for _, spec in SPECS do
		local p = hub:FindFirstChild(spec[1] :: string, true)
		if p and p:IsA("BasePart") then
			table.insert(items, {
				part = p,
				base = p.CFrame,
				speed = spec[2] :: number,
				bob = spec[3] :: number,
				phase = spec[4] :: number,
			})
		end
	end
	if #items == 0 then
		return
	end
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	local elapsed, sinceUpdate = 0, 0
	running = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		sinceUpdate += dt
		if sinceUpdate < STEP then
			return
		end
		sinceUpdate = 0
		local camera = Workspace.CurrentCamera
		if not camera or (camera.CFrame.Position - center).Magnitude > MAX_DISTANCE then
			return
		end
		table.clear(parts)
		table.clear(cframes)
		for _, item in items do
			if item.part.Parent then
				-- Turn about the hub's vertical axis through the part's own height.
				local pivot = Vector3.new(center.X, item.base.Position.Y, center.Z)
				local lift = math.sin(elapsed * 1.2 + item.phase) * item.bob
				table.insert(parts, item.part)
				table.insert(
					cframes,
					CFrame.new(pivot + Vector3.new(0, lift, 0))
						* CFrame.Angles(0, elapsed * item.speed, 0)
						* CFrame.new(-pivot)
						* item.base
				)
			end
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end)
	hub.Destroying:Connect(function()
		if running then
			running:Disconnect()
			running = nil
		end
	end)
end

function HubAnimationController.start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(hub: Instance)
		task.spawn(animate, hub)
	end)
	for _, hub in CollectionService:GetTagged(TAG) do
		task.spawn(animate, hub)
	end
end

return HubAnimationController
