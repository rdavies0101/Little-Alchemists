local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Brewing = game.ReplicatedStorage.Shared.Brewing
local Prep = require(Brewing.PrepVisuals)
local Infusion = require(Brewing.InfusionVisuals)
local PrepRules = require(Brewing.PrepRules)

local Motion = {}
local palettes = {
	sunbloom = {
		Color3.fromRGB(169, 206, 192),
		Color3.fromRGB(179, 193, 129),
		Color3.fromRGB(189, 179, 66),
		Color3.fromRGB(116, 82, 31),
	},
	frostmint = {
		Color3.fromRGB(163, 210, 208),
		Color3.fromRGB(153, 207, 202),
		Color3.fromRGB(143, 204, 195),
		Color3.fromRGB(62, 105, 95),
	},
	mendleaf = {
		Color3.fromRGB(165, 208, 198),
		Color3.fromRGB(162, 202, 157),
		Color3.fromRGB(160, 195, 116),
		Color3.fromRGB(83, 104, 46),
	},
	hushpetal = {
		Color3.fromRGB(163, 200, 205),
		Color3.fromRGB(154, 167, 187),
		Color3.fromRGB(144, 133, 169),
		Color3.fromRGB(81, 56, 92),
	},
	fourleafclover = {
		Color3.fromRGB(160, 208, 196),
		Color3.fromRGB(143, 200, 146),
		Color3.fromRGB(125, 191, 96),
		Color3.fromRGB(57, 99, 43),
	},
	honeybell = {
		Color3.fromRGB(169, 205, 192),
		Color3.fromRGB(182, 186, 130),
		Color3.fromRGB(195, 167, 69),
		Color3.fromRGB(129, 72, 28),
	},
	moonlotus = {
		Color3.fromRGB(163, 207, 210),
		Color3.fromRGB(154, 194, 209),
		Color3.fromRGB(145, 181, 209),
		Color3.fromRGB(65, 88, 126),
	},
}
local steep

local function equipment(camp, name)
	local folder = camp and camp:FindFirstChild("Equipment")
	return folder and folder:FindFirstChild(name)
end

local function decoration(parent, name, size, cf, color, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Shape = shape or Enum.PartType.Block
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

function Motion.chop(camp, grade)
	local station = equipment(camp, "ChoppingStation")
	local knife = station and station:FindFirstChild("Knife")
	local socket = station and station:FindFirstChild("IngredientSocket")
	if not knife or not knife:IsA("Model") or not socket or not socket:IsA("BasePart") then
		return
	end
	Prep.Stop(knife)
	local rest = knife:GetPivot()
	local contact = CFrame.new(socket.Position + Vector3.new(0, 0.18, 0)) * rest.Rotation
	Prep.PlayChop(knife, {
		contact = contact,
		duration = 0.21,
		lift = grade == "miss" and 0.4 or 0.62,
		onContact = function()
			local quality = if grade == "perfect"
				then "Perfect"
				elseif grade == "miss" then "Miss"
				else "Good"
			local fx = Prep.EmitFeedback(station, socket.Position, quality)
			if grade ~= "miss" then
				local fragments = {}
				for i = 1, 3 do
					fragments[i] = decoration(
						fx,
						"Offcut",
						Vector3.new(0.075, 0.035, 0.08),
						CFrame.new(socket.Position + Vector3.new((i - 2) * 0.07, 0.16, 0)),
						Color3.fromRGB(166, 184, 105)
					)
				end
				Prep.PlayScatter(fragments, { duration = 0.19, distance = 0.24 })
			end
		end,
		onFinished = function()
			knife:PivotTo(rest)
		end,
	})
	return function()
		Prep.Stop(knife, false)
		if knife.Parent then
			knife:PivotTo(rest)
		end
	end
end

function Motion.crush(camp)
	local station = equipment(camp, "GrindingStation")
	local pestle = station and station:FindFirstChild("Pestle")
	local socket = station and station:FindFirstChild("IngredientSocket")
	if not pestle or not pestle:IsA("Model") or not socket or not socket:IsA("BasePart") then
		return nil, nil
	end
	local rest = pestle:GetPivot()
	local point = socket.Position + Vector3.new(0, 0.09, 0)
	local toward = socket.CFrame.RightVector
	local contact = if station:FindFirstChild("ArenaStoneMortar")
		then CFrame.fromMatrix(
			point + Vector3.new(0, 0.1, 0),
			(toward - Vector3.yAxis * 0.3).Unit,
			(Vector3.yAxis + toward * 0.3).Unit
		)
		else CFrame.fromMatrix(
			point + toward * 0.13 + Vector3.new(0, 0.43, 0),
			(toward * 0.3 + Vector3.yAxis).Unit,
			(-toward + Vector3.yAxis * 0.3).Unit
		)
	local wasHeld, wasOff, nextStroke = false, false, 0
	local function update(held, slipping, speed)
		if not pestle.Parent then
			return
		end
		local now = os.clock()
		if not held and wasHeld then
			Infusion.Stop(pestle, false)
			pestle:PivotTo(rest)
		elseif held and slipping and not wasOff then
			Infusion.PlayToolShake(pestle, { rest = pestle:GetPivot() })
			nextStroke = now + 0.26
		elseif held and not slipping and speed > 0.005 and now >= nextStroke then
			if not wasHeld or nextStroke == 0 then
				Infusion.PlayPound(pestle, {
					rest = contact,
					contact = contact,
					duration = 0.28,
					lift = 0.38,
					onContact = function()
						Infusion.EmitDust(station, point, { count = 6 })
					end,
				})
				nextStroke = now + 0.28
			else
				Infusion.PlayGrind(pestle, { rest = contact, duration = 0.34, radius = 0.15 })
				Infusion.EmitDust(station, point, { count = 3 })
				nextStroke = now + 0.34
			end
		end
		if not held then
			nextStroke = 0
		end
		wasHeld, wasOff = held, slipping
	end
	local function stop()
		Infusion.Stop(pestle, false)
		if pestle.Parent then
			pestle:PivotTo(rest)
		end
	end
	return update, stop
end

-- One pestle strike per crush tap, started from wherever the pestle is now, so
-- rapid taps flow into each other with no snapping back to rest in between.
-- The pestle reaches the mortar CRUSH_HIT seconds after the tap (the tap is
-- graded at the instant the finger lands), then eases back to rest.
local CRUSH_HIT, CRUSH_RETURN = 0.07, 0.28
local crushStates: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any

function Motion.crushTap(camp, grade)
	local station = equipment(camp, "GrindingStation")
	local pestle = station and station:FindFirstChild("Pestle")
	local socket = station and station:FindFirstChild("IngredientSocket")
	if not pestle or not pestle:IsA("Model") or not socket or not socket:IsA("BasePart") then
		return
	end
	local state = crushStates[pestle]
	if not state then
		state = { rest = pestle:GetPivot() }
		crushStates[pestle] = state
	end
	local point = socket.Position + Vector3.new(0, 0.09, 0)
	local toward = socket.CFrame.RightVector
	local contact = if station:FindFirstChild("ArenaStoneMortar")
		then CFrame.fromMatrix(
			point + Vector3.new(0, 0.1, 0),
			(toward - Vector3.yAxis * 0.3).Unit,
			(Vector3.yAxis + toward * 0.3).Unit
		)
		else CFrame.fromMatrix(
			point + toward * 0.13 + Vector3.new(0, 0.43, 0),
			(toward * 0.3 + Vector3.yAxis).Unit,
			(-toward + Vector3.yAxis * 0.3).Unit
		)
	local miss = grade == "miss"
	state.from = pestle:GetPivot()
	-- A miss only dips towards the mortar.
	state.target = if miss then state.from:Lerp(contact, 0.5) else contact
	state.t0 = os.clock()
	state.hit = false
	state.station, state.point, state.miss = station, point, miss
	if state.connection then
		return
	end
	state.connection = RunService.Heartbeat:Connect(function()
		if not pestle.Parent then
			state.connection:Disconnect()
			state.connection = nil
			return
		end
		local e = os.clock() - state.t0
		if e < CRUSH_HIT then
			local k = e / CRUSH_HIT
			pestle:PivotTo(state.from:Lerp(state.target, 1 - (1 - k) ^ 3))
			return
		end
		if not state.hit then
			state.hit = true
			pestle:PivotTo(state.target)
			if not state.miss then
				Infusion.EmitDust(state.station, state.point, { count = 5 })
			end
		end
		local k = (e - CRUSH_HIT) / CRUSH_RETURN
		if k >= 1 then
			pestle:PivotTo(state.rest)
			state.connection:Disconnect()
			state.connection = nil
			return
		end
		pestle:PivotTo(state.target:Lerp(state.rest, k * k * (3 - 2 * k)))
	end)
end

function Motion.clearSteep()
	local state = steep
	steep = nil
	if not state then
		return
	end
	if state.connection then
		state.connection:Disconnect()
	end
	if state.tint then
		state.tint:Cancel()
	end
	if state.liquid.Parent then
		state.liquid.LocalTransparencyModifier = state.oldModifier
	end
	for part, modifier in state.lidModifiers do
		if part.Parent then
			part.LocalTransparencyModifier = modifier
		end
	end
	state.root:Destroy()
end

function Motion.syncSteep(camp, snap)
	if not snap.infusing then
		local state = steep
		if state and state.connection then
			state.connection:Disconnect()
			state.connection = nil
			Infusion.Stop(state.herbs, false)
			Infusion.MoveBasket(state.basket, state.lifted, {
				duration = 0.42,
				onFinished = function()
					if steep == state then
						Motion.clearSteep()
					end
				end,
			})
		end
		return
	end
	if steep and steep.start == snap.infuseStart and steep.camp == camp then
		return
	end
	local jar = equipment(camp, "SteepingJar")
	local liquid = jar and jar:FindFirstChild("Liquid")
	if not liquid or not liquid:IsA("BasePart") then
		return
	end
	Motion.clearSteep()
	local root = Instance.new("Folder")
	root.Name = "LocalSteepingMotion"
	root.Parent = jar
	local surface = liquid.Position + Vector3.yAxis * (liquid.Size.X * 0.5)
	local immersed = CFrame.new(surface - Vector3.yAxis * 0.27)
	local lifted = CFrame.new(surface + Vector3.yAxis * 1.02)
	local colors = palettes[string.gsub(string.lower(snap.infusing), "%W", "")]
	local ingredientColor = snap.infuseColor or Color3.fromRGB(161, 189, 112)
	local assets = Brewing:FindFirstChild("ArenaStationModels")
	local basketAsset = assets and assets:FindFirstChild("InfusionBasket")
	local lid = jar and jar:FindFirstChild("ArenaVesselLid")
	local lidModifiers = {}
	if lid then
		for _, part in lid:GetDescendants() do
			if part:IsA("BasePart") then
				lidModifiers[part] = part.LocalTransparencyModifier
				part.LocalTransparencyModifier = 1
			end
		end
	end
	local basket
	if lid and basketAsset and basketAsset:IsA("Model") then
		basket = basketAsset:Clone()
		basket:ScaleTo(0.93)
		basket:PivotTo(lifted)
		immersed = CFrame.new(surface - Vector3.yAxis * 0.95)
	else
		basket = Instance.new("Model")
		local brass = Color3.fromRGB(191, 147, 78)
		decoration(
			basket,
			"Base",
			Vector3.new(0.055, 0.7, 0.7),
			lifted * CFrame.Angles(0, 0, math.pi / 2),
			brass,
			Enum.PartType.Cylinder
		)
		for i = 1, 8 do
			local angle = i * math.pi / 4
			decoration(
				basket,
				"Wire",
				Vector3.new(0.035, 0.31, 0.035),
				lifted * CFrame.new(math.cos(angle) * 0.32, 0.17, math.sin(angle) * 0.32),
				brass
			)
		end
		basket.WorldPivot = lifted
	end
	basket.Name = "SteepingBasket"
	basket.Parent = root
	local herbs = Instance.new("Model")
	herbs.Name = "SwirlingHerbs"
	for i = 1, 3 do
		local angle = i * 2 * math.pi / 3
		decoration(
			herbs,
			"Herb",
			Vector3.new(0.19, 0.036, 0.1),
			CFrame.new(surface + Vector3.new(math.cos(angle) * 0.35, 0.04, math.sin(angle) * 0.35))
				* CFrame.Angles(0, angle, 0),
			ingredientColor,
			Enum.PartType.Ball
		)
	end
	herbs.WorldPivot = CFrame.new(surface)
	herbs.Parent = root
	local visual = liquid:Clone()
	visual.Name = "LocalLiquid"
	visual.CanCollide = false
	visual.CanQuery = false
	visual.CanTouch = false
	visual.LocalTransparencyModifier = 0
	visual.Color = if colors then colors[1] else liquid.Color
	visual.Transparency = 0.36
	visual.Parent = root
	local oldModifier = liquid.LocalTransparencyModifier
	liquid.LocalTransparencyModifier = 1
	local state = {
		root = root,
		liquid = liquid,
		oldModifier = oldModifier,
		basket = basket,
		herbs = herbs,
		lifted = lifted,
		camp = camp,
		start = snap.infuseStart,
		lidModifiers = lidModifiers,
	}
	steep = state
	local seconds = math.max(snap.infuseSeconds or 1, 0.1)
	local goldStart, goldEnd = snap.infuseGoldStart or 0.76, snap.infuseGoldEnd or 1
	local nextEffect, stage = 0, 0
	Infusion.MoveBasket(basket, immersed)
	state.connection = RunService.Heartbeat:Connect(function()
		if not root:IsDescendantOf(Workspace) then
			Motion.clearSteep()
			return
		end
		local now = Workspace:GetServerTimeNow()
		local fraction = (now - state.start) / seconds
		local grade = PrepRules.gradeInfuse(fraction, goldStart, goldEnd)
		local stageIndex = if grade == "bitter" then 4 elseif grade == "perfect" then 3 else 2
		if stage ~= stageIndex then
			stage = stageIndex
			if state.tint then
				state.tint:Cancel()
			end
			local base = if colors then colors[stage] else ingredientColor
			if not colors and stage == 4 then
				base = base:Lerp(Color3.fromRGB(86, 52, 33), 0.62)
			end
			state.tint = Infusion.TweenLiquidColor(visual, base, 0.55)
		end
		if now >= nextEffect then
			nextEffect = now + 1.35
			Infusion.PlayHerbSwirl(herbs, { duration = 1.25 })
			Infusion.EmitBubbles(
				root,
				surface,
				{ count = if stage == 4 then 3 else 6, radius = 0.62 }
			)
		end
	end)
end

return Motion
