--!strict
-- Cosmetic camp renderer for every camp near the camera. Reads only replicated
-- camp attributes and cue events; never decides anything. Audio is not wired
-- yet (no uploaded sound ids).
--
-- What you see:
--   fire      flames follow the fire level, hidden until it is lit
--   potion    colour shifts slowly towards the brew's colour; a swirl of lights
--             follows the spoon, bubbles and steam grow with heat
--   pace      sparkles when stirred at the right speed, froth and splashes when
--             too fast, a dull flat surface when too slow
--   finished  a potion bottle floats in the cauldron until collected

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local UiArt = require(ReplicatedStorage.Shared.Ui.UiArt)

type FlameInfo = { part: BasePart, cframe: CFrame, size: Vector3, transparency: number }

type BottlePart = { part: BasePart, offset: CFrame }

type CampFx = {
	model: Model,
	flames: { FlameInfo },
	liquid: { BasePart },
	liquidBase: { CFrame },
	spoon: Model?,
	spoonBase: CFrame,
	spoonCenter: Vector3,
	surfacePosition: Vector3,
	light: PointLight?,
	spoonAngle: number,
	pendingAngle: number,
	nudge: number,
	lastNudge: number,
	clock: number,
	liquidColor: Color3?,
	currentColor: Color3?,
	emitterColor: Color3?,
	folder: Folder,
	orbs: { BasePart },
	bubbles: ParticleEmitter,
	steam: ParticleEmitter,
	sparkle: ParticleEmitter,
	splash: ParticleEmitter,
	bottle: { BottlePart },
	bottleLight: PointLight?,
}

local CampEffectsController = {}

local RENDER_DISTANCE = 140
local COLOR_RATE = 2.2 -- how quickly the liquid eases to its target colour (per second)
local FOAM = Color3.fromRGB(255, 250, 240)
local DULL = Color3.fromRGB(70, 60, 70)
local FLASH_TWEEN = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLES = "rbxasset://textures/particles/sparkles_main.dds"
-- Pack03 steam wisp once uploaded (UiArt), else Roblox's built-in smoke.
local STEAM = (UiArt.get("Steam_Wisp_1") or { id = SMOKE }).id
local ORB_COUNT = 9
local BASE_COLOR = Color3.fromRGB(133, 86, 179)

local camps: { [Model]: CampFx } = {}

local function find(root: Instance, path: { string }): Instance?
	local node: Instance? = root
	for _, name in path do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function newPart(parent: Instance, name: string, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function newEmitter(parent: BasePart, texture: string): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.Rate = 0
	e.Enabled = true
	e.Parent = parent
	return e
end

local function track(model: Model)
	if camps[model] then
		return
	end
	local fire = find(model, { "Equipment", "Cauldron", "Fire" })
	local liquidModel = find(model, { "Equipment", "Cauldron", "Liquid" })
	local spoon = find(model, { "Equipment", "Cauldron", "Spoon" })
	local focus = find(model, { "Equipment", "Cauldron", "StirCameraFocus" })
	local surface = liquidModel and liquidModel:FindFirstChild("LiquidSurface")

	local flames: { FlameInfo } = {}
	if fire then
		for _, p in fire:GetDescendants() do
			if p:IsA("BasePart") and string.sub(p.Name, 1, 5) == "Flame" then
				table.insert(
					flames,
					{ part = p, cframe = p.CFrame, size = p.Size, transparency = p.Transparency }
				)
			end
		end
	end
	local liquid: { BasePart } = {}
	if liquidModel then
		for _, p in liquidModel:GetDescendants() do
			if p:IsA("BasePart") and p.Transparency < 0.9 then
				table.insert(liquid, p)
			end
		end
	end
	local liquidBase: { CFrame } = {}
	for i, p in liquid do
		liquidBase[i] = p.CFrame
	end
	local light: PointLight? = nil
	if surface and surface:IsA("BasePart") then
		local l = Instance.new("PointLight")
		l.Name = "PotionGlow"
		l.Range = 8
		l.Brightness = 0
		l.Shadows = false
		l.Color = surface.Color
		l.Parent = surface
		light = l
	end

	local spoonCenter = if focus and focus:IsA("BasePart")
		then focus.Position
		else model:GetPivot().Position
	local surfacePosition = if surface and surface:IsA("BasePart")
		then surface.Position + Vector3.new(0, 0.05, 0)
		else spoonCenter

	-- Local-only effect objects live in their own folder in the camp.
	local folder = Instance.new("Folder")
	folder.Name = "LA_LocalEffects"
	folder.Parent = model

	local anchor = newPart(folder, "FxAnchor", Vector3.new(3.4, 0.1, 3.4))
	anchor.Transparency = 1
	anchor.Position = surfacePosition

	local images = require(ReplicatedStorage.Shared.Ui.StirringImages)
	local bubbles = newEmitter(anchor, images.LiquidBubble)
	bubbles.Size = NumberSequence.new(0.22, 0.05)
	bubbles.Lifetime = NumberRange.new(0.5, 1)
	bubbles.Speed = NumberRange.new(1, 2.2)
	bubbles.SpreadAngle = Vector2.new(25, 25)
	bubbles.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	bubbles.LightEmission = 0.25

	local steam = newEmitter(anchor, STEAM)
	steam.Size = NumberSequence.new(0.8, 2.4)
	steam.Lifetime = NumberRange.new(1.2, 2)
	steam.Speed = NumberRange.new(2, 3.5)
	steam.SpreadAngle = Vector2.new(15, 15)
	steam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	steam.Color = ColorSequence.new(Color3.fromRGB(235, 228, 245))

	local sparkle = newEmitter(anchor, images.StirSpark)
	sparkle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.4, 0.4),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Speed = NumberRange.new(2, 4)
	sparkle.SpreadAngle = Vector2.new(35, 35)
	sparkle.LightEmission = 1
	sparkle.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})

	local splash = newEmitter(anchor, SMOKE)
	splash.Size = NumberSequence.new(0.3, 0.12)
	splash.Lifetime = NumberRange.new(0.4, 0.7)
	splash.Speed = NumberRange.new(5, 8)
	splash.SpreadAngle = Vector2.new(50, 50)
	splash.Acceleration = Vector3.new(0, -25, 0)
	splash.Color = ColorSequence.new(FOAM)
	splash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})

	local orbs: { BasePart } = {}
	for _ = 1, ORB_COUNT do
		local orb = newPart(folder, "Swirl", Vector3.new(0.17, 0.17, 0.17))
		orb.Shape = Enum.PartType.Ball
		orb.Material = Enum.Material.Neon
		orb.Transparency = 1
		table.insert(orbs, orb)
	end

	local spoonModel = if spoon and spoon:IsA("Model") then spoon else nil
	camps[model] = {
		model = model,
		flames = flames,
		liquid = liquid,
		liquidBase = liquidBase,
		spoon = spoonModel,
		spoonBase = if spoonModel then spoonModel:GetPivot() else CFrame.identity,
		spoonCenter = spoonCenter,
		surfacePosition = surfacePosition,
		light = light,
		spoonAngle = 0,
		pendingAngle = 0,
		nudge = 0,
		lastNudge = 0,
		clock = 0,
		liquidColor = nil,
		currentColor = nil,
		emitterColor = nil,
		folder = folder,
		orbs = orbs,
		bubbles = bubbles,
		steam = steam,
		sparkle = sparkle,
		splash = splash,
		bottle = {},
		bottleLight = nil,
	}
end

local function untrack(model: Instance)
	if model:IsA("Model") then
		camps[model] = nil
	end
end

local function numberAttr(model: Model, name: string): number
	local v = model:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end

-- Potion bottle floating in the pot while a finished potion waits at the cauldron. --

local function buildBottle(fx: CampFx)
	local function add(part: Part, offset: CFrame)
		local entry: BottlePart = { part = part, offset = offset }
		table.insert(fx.bottle, entry)
	end
	local body = newPart(fx.folder, "BottleBody", Vector3.new(1.7, 1.7, 1.7))
	body.Shape = Enum.PartType.Ball
	body.Material = Enum.Material.Glass
	body.Transparency = 0.2
	add(body, CFrame.identity)

	local neck = newPart(fx.folder, "BottleNeck", Vector3.new(0.9, 0.6, 0.6))
	neck.Shape = Enum.PartType.Cylinder
	neck.Material = Enum.Material.Glass
	neck.Transparency = 0.2
	add(neck, CFrame.new(0, 1.1, 0) * CFrame.Angles(0, 0, math.pi / 2))

	local cork = newPart(fx.folder, "BottleCork", Vector3.new(0.5, 0.4, 0.5))
	cork.Material = Enum.Material.Wood
	cork.Color = Color3.fromRGB(150, 105, 62)
	add(cork, CFrame.new(0, 1.7, 0))

	local glow = Instance.new("PointLight")
	glow.Range = 9
	glow.Brightness = 1.5
	glow.Shadows = false
	glow.Parent = body
	fx.bottleLight = glow

	local sparks = newEmitter(body, SPARKLES)
	sparks.Rate = 6
	sparks.Size = NumberSequence.new(0.3, 0)
	sparks.Lifetime = NumberRange.new(0.8, 1.3)
	sparks.Speed = NumberRange.new(1, 2)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.LightEmission = 1
end

local function clearBottle(fx: CampFx)
	for _, entry in fx.bottle do
		entry.part:Destroy()
	end
	table.clear(fx.bottle)
	fx.bottleLight = nil
end

-- Height of the bottle's centre above the liquid surface (body radius is 0.85).
local BOTTLE_SINK = 0.45

local function updateBottle(fx: CampFx, ready: boolean, color: Color3)
	if ready and #fx.bottle == 0 then
		buildBottle(fx)
	elseif not ready and #fx.bottle > 0 then
		clearBottle(fx)
	end
	if #fx.bottle == 0 then
		return
	end
	-- Floats in the pot: the round body is half sunk in the liquid, with only a
	-- gentle bob and a slow turn, so it reads as sitting in the cauldron.
	local bob = math.sin(fx.clock * 2) * 0.06
	local base = CFrame.new(fx.surfacePosition + Vector3.new(0, BOTTLE_SINK + bob, 0))
		* CFrame.Angles(0, fx.clock * 0.6, math.sin(fx.clock * 1.5) * 0.04)
	for _, entry in fx.bottle do
		entry.part.CFrame = base * entry.offset
		if entry.part.Name == "BottleBody" or entry.part.Name == "BottleNeck" then
			entry.part.Color = color
		end
	end
	if fx.bottleLight then
		fx.bottleLight.Color = color
	end
end

-- Per-frame update ----------------------------------------------------------------

local function update(fx: CampFx, dt: number)
	local model = fx.model
	fx.clock += dt
	local heat = math.clamp(numberAttr(model, "Heat") / 100, 0, 1)
	local flameLevel = math.clamp(numberAttr(model, "Flame"), 0, 1)
	local lit = model:GetAttribute("FireLit") == true
	local speed = numberAttr(model, "StirSpeed") -- turns per second
	local warning = model:GetAttribute("Warning")
	local brewing = model:GetAttribute("Brewing") == true
	local ready = model:GetAttribute("PotionReady") == true

	-- Fire: unlit until the first log; flame size follows the burning logs.
	for i, flame in fx.flames do
		local flicker = 0.85 + 0.15 * math.sin(fx.clock * 9 + i * 1.7)
		local s = (0.15 + 0.95 * flameLevel) * flicker
		flame.part.Size = flame.size * s
		flame.part.CFrame = flame.cframe * CFrame.new(0, (s - 1) * flame.size.Y * 0.5, 0)
		flame.part.Transparency = if not lit or flameLevel < 0.03 then 1 else flame.transparency
	end

	-- Liquid colour eases slowly towards the server's colour for the brew;
	-- froths white when stirred too fast, dulls when too slow.
	local color = model:GetAttribute("LiquidColor")
	if typeof(color) == "Color3" then
		fx.liquidColor = color
	end
	local base = fx.liquidColor or BASE_COLOR
	local target = if brewing and warning == "fast"
		then base:Lerp(FOAM, 0.45)
		elseif brewing and warning == "slow" then base:Lerp(DULL, 0.35)
		else base
	local current = (fx.currentColor or base):Lerp(target, 1 - math.exp(-COLOR_RATE * dt))
	fx.currentColor = current
	local slosh = if brewing and warning == "fast" then 0.12 elseif speed > 0.2 then 0.03 else 0
	for i, p in fx.liquid do
		p.Color = current
		local wobble = math.sin(fx.clock * 18 + i * 1.3) * slosh
		p.CFrame = fx.liquidBase[i]
			* CFrame.new(0, wobble, 0)
			* CFrame.Angles(wobble * 0.4, 0, wobble * 0.3)
	end
	if fx.light then
		fx.light.Color = current
		fx.light.Brightness = if brewing then 0.6 + 1.2 * heat else 0
	end

	-- Spoon: follows the local finger while circling, otherwise turns at the
	-- measured stir speed. (Same direction the finger produces; see Circle.luau.)
	local spoon = fx.spoon
	if os.clock() - fx.lastNudge < 0.3 then
		fx.pendingAngle += fx.nudge
		local step = fx.pendingAngle * (1 - math.exp(-28 * dt))
		fx.spoonAngle += step
		fx.pendingAngle -= step
	else
		fx.spoonAngle += fx.pendingAngle - speed * 2 * math.pi * dt
		fx.pendingAngle = 0
	end
	fx.nudge = 0
	if spoon then
		local pivot = CFrame.new(fx.spoonCenter)
		spoon:PivotTo(pivot * CFrame.Angles(0, fx.spoonAngle, 0) * pivot:Inverse() * fx.spoonBase)
	end

	-- Swirl of lights circling the pot, following the spoon.
	local stirring = brewing and (speed > 0.2 or os.clock() - fx.lastNudge < 0.3)
	local orbColor = current:Lerp(Color3.new(1, 1, 1), 0.45)
	for i, orb in fx.orbs do
		local spread = if warning == "fast" then 0.5 else 0.12
		local radius = 0.6 + 1.1 * ((i % 3) / 2) + math.sin(fx.clock * 7 + i) * spread
		local angle = (i / ORB_COUNT) * 2 * math.pi - fx.spoonAngle
		orb.Position = fx.surfacePosition
			+ Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		orb.Color = orbColor
		local goal = if stirring then 0.35 else 1
		orb.Transparency += (goal - orb.Transparency) * math.min(1, dt * 8)
	end

	-- Particles: bubbles and steam grow with heat, sparkles reward good pace,
	-- splashes punish stirring too fast.
	if fx.emitterColor == nil or (fx.emitterColor :: Color3) ~= orbColor then
		fx.emitterColor = orbColor
		fx.bubbles.Color = ColorSequence.new(orbColor)
		fx.sparkle.Color = ColorSequence.new(orbColor)
	end
	fx.bubbles.Rate = if brewing then 3 + 22 * heat + 8 * math.min(speed, 2) else 0
	fx.steam.Rate = if lit and heat > 0.3 then (heat - 0.3) * 24 else 0
	fx.sparkle.Rate = if brewing and warning == "" and speed > 0.2 then 14 else 0
	fx.splash.Rate = if brewing and warning == "fast" then 26 else 0

	updateBottle(fx, ready, current)
end

local function flash(model: Model, strength: number)
	local fx = camps[model]
	local light = fx and fx.light
	if not light then
		return
	end
	light.Brightness = 6 * strength
	light.Range = 14
	TweenService:Create(light, FLASH_TWEEN, { Brightness = 1, Range = 8 }):Play()
end

-- Local player's own gesture nudges their spoon for immediate feedback.
function CampEffectsController.nudge(model: Model, delta: number)
	local fx = camps[model]
	if fx then
		fx.nudge += delta
		fx.lastNudge = os.clock()
	end
end

function CampEffectsController.start()
	local folder = Workspace:WaitForChild("Camps")
	for _, child in folder:GetChildren() do
		if child:IsA("Model") then
			track(child)
		end
	end
	folder.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			-- Give the clone's descendants a moment to replicate.
			task.delay(0.5, function()
				if child.Parent then
					track(child)
				end
			end)
		end
	end)
	folder.ChildRemoved:Connect(untrack)

	Net.waitFor("BrewCue").OnClientEvent:Connect(function(model: unknown, name: unknown)
		if typeof(model) ~= "Instance" or not model:IsA("Model") or typeof(name) ~= "string" then
			return
		end
		if name == "Complete" or name == "Ignite" then
			flash(model, 1)
		elseif name == "Step" or name == "Add" or name == "Prepared" or name == "Fuel" then
			flash(model, 0.5)
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else Vector3.zero
		for model, fx in camps do
			if not model.Parent then
				camps[model] = nil
			elseif (fx.spoonCenter - eye).Magnitude <= RENDER_DISTANCE then
				update(fx, dt)
			end
		end
	end)
end

return CampEffectsController
