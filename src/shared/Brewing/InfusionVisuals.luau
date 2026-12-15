-- Little Alchemists / batch 02. Client-side visual effects only; no score or input logic.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local M = {}
local active = setmetatable({}, { __mode = "k" })
local function valid(o)
	return typeof(o) == "Instance" and o.Parent ~= nil and (o:IsA("BasePart") or o:IsA("Model"))
end
local function invoke(fn, ...)
	if fn then
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("InfusionVisuals: " .. tostring(err))
		end
	end
end
local function ease(t)
	return t * t * (3 - 2 * t)
end
function M.Stop(o, restore)
	if active[o] then
		active[o](restore ~= false)
	end
end
local function motion(o, opt, defaultDuration, update, finishRestore)
	assert(valid(o), "Use an independent, parented visual Model or BasePart")
	opt = opt or {}
	M.Stop(o)
	local rest = opt.rest or o:GetPivot()
	local elapsed = 0
	local duration = math.max(0.03, opt.duration or defaultDuration)
	local stopped = false
	local connection
	local function stop(restore)
		if stopped then
			return
		end
		stopped = true
		if connection then
			connection:Disconnect()
		end
		if active[o] == stop then
			active[o] = nil
		end
		if restore ~= false and valid(o) then
			o:PivotTo(rest)
		end
	end
	active[o] = stop
	connection = RunService.Heartbeat:Connect(function(dt)
		if not valid(o) then
			stop(false)
			return
		end
		elapsed += dt
		local t = math.clamp(elapsed / duration, 0, 1)
		update(t, rest, o)
		if not stopped and t >= 1 then
			stop(finishRestore ~= false)
			invoke(opt.onFinished, o)
		end
	end)
	return stop
end
-- contact CFrame at the pestle tip; caller supplies exact bowl contact. No scoring here.
function M.PlayPound(pestle, opt)
	opt = opt or {}
	local fired = false
	local contact = opt.contact
	return motion(pestle, opt, 0.38, function(t, rest, o)
		local down = contact or rest
		local up = down * CFrame.new(0, opt.lift or 0.65, 0)
		if t < 0.32 then
			o:PivotTo(rest:Lerp(up, ease(t / 0.32)))
		elseif t < 0.55 then
			o:PivotTo(up:Lerp(down, ease((t - 0.32) / 0.23)))
		else
			if not fired then
				fired = true
				o:PivotTo(down)
				invoke(opt.onContact, o)
				if not valid(o) then
					return
				end
			end
			o:PivotTo(down:Lerp(rest, ease((t - 0.55) / 0.45)))
		end
	end, true)
end
-- One continuous circular grind. Only visual; radius chosen to fit bowl interior.
function M.PlayGrind(pestle, opt)
	opt = opt or {}
	local r = math.clamp(opt.radius or 0.20, 0, 0.28)
	return motion(pestle, opt, 0.85, function(t, b, o)
		local a = t * math.pi * 2 * (opt.turns or 1)
		local envelope = math.sin(math.pi * t)
		o:PivotTo(
			b
				* CFrame.new(
					math.cos(a) * r * envelope,
					0.025 * envelope,
					math.sin(a) * r * envelope
				)
				* CFrame.Angles(
					math.rad(9) * math.sin(a) * envelope,
					0,
					math.rad(9) * math.cos(a) * envelope
				)
		)
	end, true)
end
function M.PlayToolShake(o, opt)
	opt = opt or {}
	return motion(o, opt, 0.26, function(t, b, obj)
		obj:PivotTo(b * CFrame.Angles(0, 0, math.rad(8) * math.sin(t * math.pi * 5) * (1 - t)))
	end, true)
end
-- Spoon pivot at tip. Set rest just under liquid surface; tool moves in vessel-local XZ plane.
function M.PlayStir(spoon, opt)
	opt = opt or {}
	local r = math.clamp(opt.radius or 0.30, 0, 0.42)
	return motion(spoon, opt, 1.1, function(t, b, o)
		local a = t * math.pi * 2 * (opt.turns or 1)
		local e = math.sin(math.pi * t)
		o:PivotTo(
			b
				* CFrame.new(r * math.cos(a) * e, 0, r * math.sin(a) * e)
				* CFrame.Angles(math.rad(8) * math.sin(a) * e, 0, math.rad(8) * math.cos(a) * e)
		)
	end, true)
end
function M.PlayHerbSwirl(herbs, opt)
	opt = opt or {}
	return motion(herbs, opt, 1.1, function(t, b, o)
		local a = t * math.pi * 2 * (opt.turns or 1)
		o:PivotTo(b * CFrame.new(0, 0.035 * math.sin(a * 2), 0) * CFrame.Angles(0, a, 0))
	end, true)
end
-- target absolute CFrame; leaves basket at destination until caller moves it again.
function M.MoveBasket(basket, target, opt)
	opt = opt or {}
	return motion(basket, opt, 0.55, function(t, b, o)
		o:PivotTo(b:Lerp(target, ease(t)))
	end, false)
end
-- For independent liquid or preparation-stage clones. Keeps original material properties.
-- State names are supplied by gameplay, not inferred by this library.
function M.SetStage(stages, name)
	for key, obj in pairs(stages) do
		if valid(obj) then
			local parts = obj:IsA("BasePart") and { obj } or obj:GetDescendants()
			for _, part in ipairs(parts) do
				if part:IsA("BasePart") then
					if part:GetAttribute("PrepOriginalTransparency") == nil then
						part:SetAttribute("PrepOriginalTransparency", part.Transparency)
					end
					part.Transparency = key == name
							and part:GetAttribute("PrepOriginalTransparency")
						or 1
					part.CanCollide = false
					part.CanQuery = false
					part.CanTouch = false
				end
			end
		end
	end
end
-- Native liquid proxy only. Textured GLB inserts should use SetStage instead.
function M.TweenLiquidColor(part, color, duration)
	assert(valid(part) and part:IsA("BasePart"), "Use a native visual BasePart")
	local tween = TweenService:Create(
		part,
		TweenInfo.new(duration or 0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ Color = color }
	)
	tween:Play()
	return tween
end
local function effectPart(parent, p, size, color, material)
	local o = Instance.new("Part")
	o.Name = "PrepFX"
	o.Shape = Enum.PartType.Ball
	o.Size = Vector3.new(size, size, size)
	o.Anchored = true
	o.CanCollide = false
	o.CanQuery = false
	o.CanTouch = false
	o.CastShadow = false
	o.Material = material
	o.Color = color
	o.Position = p
	o.Parent = parent
	return o
end
-- Native geometry bubbles; no external asset IDs required. Surface position supplied by caller.
function M.EmitBubbles(parent, surface, opt)
	opt = opt or {}
	local root = Instance.new("Folder")
	root.Name = "InfusionBubbles"
	root.Parent = parent
	local rng = Random.new(opt.seed or 71)
	local n = math.clamp(opt.count or 7, 1, 16)
	local lifetime = opt.duration or 0.65
	for i = 1, n do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(0.05, opt.radius or 0.54)
		local v = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local size = rng:NextNumber(0.045, 0.095)
		local p = effectPart(
			root,
			surface + v - Vector3.new(0, rng:NextNumber(0.16, 0.70), 0),
			size,
			Color3.fromRGB(212, 242, 241),
			Enum.Material.Glass
		)
		p.Transparency = 0.30
		TweenService
			:Create(p, TweenInfo.new(lifetime * rng:NextNumber(0.55, 1), Enum.EasingStyle.Sine), {
				Position = surface + v + Vector3.new(0, 0.05, 0),
				Transparency = 1,
				Size = Vector3.new(size * 1.5, size * 1.5, size * 1.5),
			})
			:Play()
	end
	Debris:AddItem(root, lifetime + 0.12)
	return root
end
function M.EmitDust(parent, point, opt)
	opt = opt or {}
	local root = Instance.new("Folder")
	root.Name = "CrushingDust"
	root.Parent = parent
	local rng = Random.new(opt.seed or 42)
	for i = 1, math.clamp(opt.count or 8, 1, 16) do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(0.08, 0.26)
		local p = effectPart(
			root,
			point,
			0.055,
			opt.color or Color3.fromRGB(177, 163, 113),
			Enum.Material.SmoothPlastic
		)
		TweenService
			:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = point
					+ Vector3.new(r * math.cos(a), rng:NextNumber(0.13, 0.34), r * math.sin(a)),
				Transparency = 1,
				Size = Vector3.new(0.025, 0.025, 0.025),
			})
			:Play()
	end
	Debris:AddItem(root, 0.45)
	return root
end
return M
