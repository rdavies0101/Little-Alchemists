-- Personal ingredient trails. Only the server chooses paths, progress and rewards.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Ingredients = require(Shared.Brewing.Ingredients)
local Inventory = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local Limit = require(script.Parent.Parent.Lib.RateLimiter)
local Paths = require(script.Parent.Parent.Lib.WildRoads)
local Gathering = require(Shared.Config).Gathering
local Service = {}
local remote
local random = Random.new()
local states = {}
local pool = { common = {}, uncommon = {}, rare = {} }
local bands = { "common", "uncommon", "rare" }
for _, item in Ingredients.list do
	local list = pool[Ingredients.rarityById[item.id]]
	if list then
		table.insert(list, item.id)
	end
end
local function roll(id, forced)
	local max = (#Paths[id] - 1) / 4
	local chance = random:NextNumber()
	local tier = forced
		or (if max >= 5 and chance < 0.16 then 3 elseif max >= 3 and chance < 0.49 then 2 else 1)
	return {
		id = id,
		tier = tier,
		steps = random:NextInteger(tier * 2 - 1, math.min(max, tier * 2)),
		ready = 0,
	}
end
local function newState()
	local s = { spots = {}, sequence = 0 }
	-- Keep openings spread along the roads, with a different mix per visitor.
	local start = random:NextInteger(1, #Paths)
	for j = 1, #Paths do
		local id = (start + j) % #Paths + 1
		local p = Paths[id][1]
		local free = true
		for _, other in s.spots do
			if (Paths[other.id][1] - p).Magnitude < 115 then
				free = false
				break
			end
		end
		if free then
			table.insert(s.spots, roll(id))
		end
	end
	return s
end
local function position(player)
	local c = player.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if h and h.Health > 0 and root then
		return root.Position
	end
end
local function near(p, q, reach)
	local d = p - q
	return math.abs(d.Y) < 6 and d.X * d.X + d.Z * d.Z <= reach * reach
end
local function sync(player, s, p, now, force)
	if s.active then
		return
	end
	local seen, keys = {}, {}
	for _, spot in s.spots do
		local start = Paths[spot.id][1]
		if spot.ready <= now and (p - start).Magnitude < 122 then
			table.insert(seen, { start, spot.tier })
			table.insert(keys, spot.id .. "." .. spot.tier)
		end
	end
	local key = table.concat(keys, ",")
	if force or key ~= s.sent then
		remote:FireClient(player, "lights", seen)
		s.sent = key
	end
end
local function clear(player, s, now, delay)
	local a = s.active
	local spot = roll(a.spot.id)
	spot.ready = now + delay
	s.spots[a.slot] = spot
	s.active = nil
	s.sent = nil
	remote:FireClient(player, "clear")
end
local function show(player, a, still)
	local path = Paths[a.spot.id]
	local points = {}
	local last = 1 + 4 * a.step
	for i = if still then last else last - 4, last do
		table.insert(points, path[i])
	end
	remote:FireClient(
		player,
		"move",
		points,
		a.spot.tier,
		a.step,
		a.spot.steps,
		a.ingredient,
		a.token,
		math.max(0, a.arrival - os.clock())
	)
end
local function advance(player, a, now)
	a.step += 1
	if a.step == a.spot.steps then
		local list = pool[bands[a.spot.tier]]
		a.ingredient = list[random:NextInteger(1, #list)]
	end
	local path = Paths[a.spot.id]
	local dist = 0
	for j = 4 * a.step - 2, 4 * a.step + 1 do
		dist += (path[j] - path[j - 1]).Magnitude
	end
	a.arrival = now + dist / 17
	a.expires = now + 90
	show(player, a, false)
end
local function update(player, s, now)
	local p = position(player)
	local a = s.active
	if a then
		local goal = Paths[a.spot.id][1 + 4 * a.step]
		if not p or now > a.expires or (p - goal).Magnitude > 150 then
			clear(player, s, now, 25)
		elseif not a.ingredient and now >= a.arrival and near(p, goal, 7) then
			advance(player, a, now)
		end
		return
	end
	if not p then
		return
	end
	if p.X * p.X + (p.Z + 20) ^ 2 < 380 ^ 2 and s.sent == "" then
		return
	end
	local day = Inventory.economyDay(player)
	if not day or day.gathered >= Gathering.MaxPerDay then
		if s.sent ~= "" then
			remote:FireClient(player, "clear")
			s.sent = ""
		end
		return
	end
	sync(player, s, p, now, false)
	for slot, spot in s.spots do
		if now >= spot.ready and near(p, Paths[spot.id][1], 7) then
			s.sequence += 1
			a = { slot = slot, spot = spot, step = 0, token = s.sequence }
			s.active = a
			advance(player, a, now)
			break
		end
	end
end
local function collect(player, s, token, now)
	local a = s.active
	if not a or token ~= a.token or not a.ingredient or now < a.arrival or now > a.expires then
		return
	end
	local p = position(player)
	if not p or not near(p, Paths[a.spot.id][1 + 4 * a.step], 9) then
		return
	end
	local day = Inventory.economyDay(player)
	if not day then
		return
	end
	local room = Gathering.MaxPerDay - day.gathered
	if room <= 0 then
		clear(player, s, now, 30)
		Inventory.toast(player, "Gathering finished for today. Come back tomorrow!", "info")
		return
	end
	local id = a.ingredient
	local amount = Inventory.add(player, id, math.min(2, room))
	if amount < 1 then
		Inventory.toast(player, "No room for " .. Inventory.name(id) .. ".", "info")
		return
	end
	day.gathered += amount
	clear(player, s, now, 180)
	Inventory.toast(
		player,
		"+" .. amount .. " " .. Inventory.name(id) .. "  ·  Wild find!",
		"good"
	)
end
function Service.init()
	remote = Network.get("WildTrail")
	remote.OnServerEvent:Connect(function(player, verb, token)
		if not Limit.allow(player, "wildTrail", 3, 4) then
			return
		end
		local s = states[player]
		if not s then
			return
		end
		if verb == "gather" then
			collect(player, s, token, os.clock())
		elseif verb == "hello" then
			if s.active then
				show(player, s.active, true)
			else
				s.sent = nil
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		states[p] = nil
	end)
end
function Service.start()
	while task.wait(0.2) do
		for _, p in Players:GetPlayers() do
			if Inventory.isLoaded(p) then
				if not states[p] then
					states[p] = newState()
				end
				update(p, states[p], os.clock())
			end
		end
	end
end
return Service
