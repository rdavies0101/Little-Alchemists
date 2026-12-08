--!strict
-- Cosmetic camp renderer for every camp near the camera: fire follows heat,
-- liquid takes the last ingredient's colour, the spoon turns at the measured
-- stir speed, stirring too fast sloshes and froths the potion, too slow leaves
-- it flat and dull, and milestones flash. Reads only replicated camp attributes and cue events; never
-- decides anything. Audio is not wired yet (no uploaded sound ids).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)

type FlameInfo = { part: BasePart, cframe: CFrame, size: Vector3, transparency: number }

type CampFx = {
	model: Model,
	flames: { FlameInfo },
	liquid: { BasePart },
	liquidBase: { CFrame },
	currentColor: Color3?,
	spoon: Model?,
	spoonBase: CFrame,
	spoonCenter: Vector3,
	light: PointLight?,
	spoonAngle: number,
	nudge: number,
	lastNudge: number,
	clock: number,
	liquidColor: Color3?,
}

local CampEffectsController = {}

local RENDER_DISTANCE = 140
local FOAM = Color3.fromRGB(255, 250, 240)
local DULL = Color3.fromRGB(70, 60, 70)
local FLASH_TWEEN = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local camps: { [Model]: CampFx } = {}

local function find(root: Instance, path: { string }): Instance?
	local node: Instance? = root
	for _, name in path do
		node = node and node:FindFirstChild(name)
	end
	return node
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

	local spoonModel = if spoon and spoon:IsA("Model") then spoon else nil
	camps[model] = {
		model = model,
		flames = flames,
		liquid = liquid,
		spoon = spoonModel,
		spoonBase = if spoonModel then spoonModel:GetPivot() else CFrame.identity,
		spoonCenter = if focus and focus:IsA("BasePart")
			then focus.Position
			else model:GetPivot().Position,
		light = light,
		spoonAngle = 0,
		nudge = 0,
		lastNudge = 0,
		clock = 0,
		liquidColor = nil,
		liquidBase = liquidBase,
		currentColor = nil,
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

local function update(fx: CampFx, dt: number)
	local model = fx.model
	fx.clock += dt
	local heat = math.clamp(numberAttr(model, "Heat") / 100, 0, 1)
	local speed = numberAttr(model, "StirSpeed") -- turns per second
	local warning = model:GetAttribute("Warning")
	local brewing = model:GetAttribute("Brewing") == true

	for i, flame in fx.flames do
		local flicker = 0.85 + 0.15 * math.sin(fx.clock * 9 + i * 1.7)
		local s = (0.35 + 0.95 * heat) * flicker
		flame.part.Size = flame.size * s
		flame.part.CFrame = flame.cframe * CFrame.new(0, (s - 1) * flame.size.Y * 0.5, 0)
		flame.part.Transparency = if heat < 0.02 then 1 else flame.transparency
	end

	-- Liquid: colour of the last ingredient, frothing white when stirred too
	-- fast and dulling when stirred too slowly. Sloshes more the faster it goes.
	local color = model:GetAttribute("LiquidColor")
	if typeof(color) == "Color3" then
		fx.liquidColor = color
	end
	local base = fx.liquidColor or Color3.fromRGB(133, 86, 179)
	local target = if brewing and warning == "fast"
		then base:Lerp(FOAM, 0.45)
		elseif brewing and warning == "slow" then base:Lerp(DULL, 0.35)
		else base
	local current = fx.currentColor or base
	current = current:Lerp(target, 1 - math.exp(-6 * dt))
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

	local spoon = fx.spoon
	if spoon then
		-- While the local player is circling, the spoon follows their finger only;
		-- otherwise it turns on its own at a speed set by the stir meter.
		if os.clock() - fx.lastNudge < 0.3 then
			fx.spoonAngle += fx.nudge
		else
			-- Same direction the local finger produces (see Circle.luau).
			fx.spoonAngle -= speed * 2 * math.pi * dt
		end
		fx.nudge = 0
		local pivot = CFrame.new(fx.spoonCenter)
		spoon:PivotTo(pivot * CFrame.Angles(0, fx.spoonAngle, 0) * pivot:Inverse() * fx.spoonBase)
	end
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
		if name == "Complete" then
			flash(model, 1)
		elseif name == "Step" or name == "Add" or name == "Prepared" then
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
