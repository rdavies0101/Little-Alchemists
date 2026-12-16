--!strict
-- Granny's delivery: the second half of the guided first order. Once a new
-- player has collected their first potion, Granny's request is put on the
-- board in the district nearest their camp. The player is guided to the notice
-- board, accepts it (a light trail leads to her), and hands the potion in
-- through the ordinary district delivery prompt. Rewards and the hand-in are
-- RequestService's job; this module only tracks which step the player is on
-- and tells their client. Steps are not saved: a player who leaves mid-way
-- simply finds Granny's request still on the board.

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)

local DataService = require(script.Parent.DataService)
local DeliveryService = require(script.Parent.DeliveryService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local RequestService = require(script.Parent.RequestService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local GRANNY = Config.FirstOrder

type Run = {
	districtId: string,
	districtName: string,
	spot: Vector3,
	stage: string, -- "board" (go and take her order) | "deliver" (take it to her)
	pathing: boolean, -- a route request is running
	pathAt: number, -- os.clock() of the last route request
	pathFrom: Vector3?, -- where the player stood for it
	pathTo: Vector3?, -- the target it was for
}

-- The trail follows a route the server computes (the maze's colliders live here,
-- and the client cannot be trusted to have them streamed in). Recomputed every
-- few seconds, or sooner when the player has walked well off the last route.
local PATH_SECONDS = 4
local PATH_MOVED = 14
local PATH_MAX_POINTS = 400
-- Nudges tried around the target if it sits off the walkable ground.
local TARGET_NUDGES = {
	Vector3.zero,
	Vector3.new(5, 0, 0),
	Vector3.new(-5, 0, 0),
	Vector3.new(0, 0, 5),
	Vector3.new(0, 0, -5),
	Vector3.new(10, 0, 0),
	Vector3.new(-10, 0, 0),
	Vector3.new(0, 0, 10),
	Vector3.new(0, 0, -10),
}

local GrannyService = {}

local runs: { [Player]: Run } = {}
local remote: RemoteEvent

local function send(player: Player, run: Run?, stage: string?)
	remote:FireClient(player, {
		stage = stage or (if run then run.stage else "none"),
		board = DeliveryService.boardPosition(),
		districtId = if run then run.districtId else nil,
		districtName = if run then run.districtName else nil,
		spot = if run then run.spot else nil,
		ingredient = Ingredients.byId[GRANNY.Ingredient].name,
		ingredientCount = GRANNY.IngredientCount,
	})
end

local function targetOf(run: Run): Vector3
	return if run.stage == "board" then DeliveryService.boardPosition() else run.spot
end

local function feetOf(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid then
		return nil
	end
	return root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
end

-- Walkable waypoints from `from` to `to`, or nil when no route exists.
local function route(from: Vector3, to: Vector3): { Vector3 }?
	local ground = Workspace:Raycast(to + Vector3.new(0, 30, 0), Vector3.new(0, -80, 0))
	local goal = if ground then ground.Position else to
	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 6,
	})
	for _, nudge in TARGET_NUDGES do
		local ok = pcall(function()
			path:ComputeAsync(from, goal + nudge)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local points: { Vector3 } = {}
			for _, waypoint in path:GetWaypoints() do
				table.insert(points, waypoint.Position)
			end
			if #points > PATH_MAX_POINTS then
				-- Keep every n-th point, and the last.
				local thinned: { Vector3 } = {}
				local every = math.ceil(#points / PATH_MAX_POINTS)
				for i = 1, #points, every do
					table.insert(thinned, points[i])
				end
				table.insert(thinned, points[#points])
				points = thinned
			end
			if #points >= 2 then
				return points
			end
		end
	end
	return nil
end

-- Compute and send a route for one run, if it is due.
local function updateRoute(player: Player, run: Run)
	if run.pathing then
		return
	end
	local from = feetOf(player)
	if not from then
		return
	end
	local to = targetOf(run)
	local due = os.clock() - run.pathAt >= PATH_SECONDS
	local moved = run.pathFrom ~= nil and (run.pathFrom - from).Magnitude >= PATH_MOVED
	local changed = run.pathTo == nil or (run.pathTo - to).Magnitude > 1
	if not (changed or (due and moved)) then
		return
	end
	run.pathing = true
	run.pathAt = os.clock()
	run.pathFrom = from
	run.pathTo = to
	task.spawn(function()
		local ok, points = pcall(route, from, to)
		run.pathing = false
		if runs[player] ~= run or player.Parent ~= Players then
			return
		end
		if not ok then
			warn(`[Granny] route failed: {points}`)
			return
		end
		if points then
			print(`[Granny] route for {player.Name}: {#points} points to {to}`)
		else
			warn(`[Granny] no walkable route for {player.Name} to {to}`)
		end
		remote:FireClient(player, {
			stage = "path",
			points = if points then points else {},
			to = to,
		})
	end)
end

-- Start Granny's delivery for this player: `from` is where their camp is.
function GrannyService.begin(player: Player, from: Vector3)
	if runs[player] then
		return
	end
	RequestService.ensureGrannyPortrait(player)
	local order = RequestService.giveGranny(player, from)
	if not order then
		-- No delivery spots in this place: do not strand the player, just pay out.
		DataService.addCoins(player, GRANNY.Gold)
		InventoryService.add(player, GRANNY.Ingredient, GRANNY.IngredientCount)
		InventoryService.toast(player, `Granny thanks you!  +{GRANNY.Gold} gold`, "good")
		return
	end
	local run: Run = {
		districtId = order.districtId,
		districtName = order.districtName,
		spot = order.spot,
		stage = "board",
		pathing = false,
		pathAt = 0,
	}
	runs[player] = run
	print(`[Granny] {player.Name}: order in {order.districtName}, spot {order.spot}`)
	send(player, run)
end

function GrannyService.start()
	while true do
		task.wait(1)
		for player, run in runs do
			updateRoute(player, run)
		end
	end
end

function GrannyService.init()
	remote = Network.get("GrannyState")
	Players.PlayerRemoving:Connect(function(player: Player)
		runs[player] = nil
	end)
	RequestService.onTracked(function(player: Player, districtId: string)
		local run = runs[player]
		if run and run.districtId == districtId and run.stage == "board" then
			run.stage = "deliver"
			print(`[Granny] {player.Name}: accepted, stage deliver`)
			send(player, run)
		end
	end)
	RequestService.onDelivered(function(player: Player, districtId: string)
		local run = runs[player]
		if run and run.districtId == districtId then
			runs[player] = nil
			RequestService.ensureGrannyPortrait(player)
			send(player, nil, "done")
		end
	end)
	-- A client that (re)starts its guide asks where it stands.
	remote.OnServerEvent:Connect(function(player: Player, what: unknown)
		if not RateLimiter.allow(player, "GrannyState", 1, 2) then
			return
		end
		local run = runs[player]
		if what == "portrait" then
			-- The client could not find her model: build it again.
			if run then
				RequestService.ensureGrannyPortrait(player)
				print(`[Granny] rebuilt portrait for {player.Name}`)
			end
			return
		end
		if run and DataService.get(player) then
			send(player, run)
		end
	end)
end

return GrannyService
