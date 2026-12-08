--!strict
-- Cosmetic camp renderer for every camp near the camera: fire follows heat,
-- liquid takes the last ingredient's colour, the spoon turns with stirring and
-- milestones flash. Reads only replicated camp attributes and cue events; never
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
local LIQUID_TWEEN = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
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
	local stir = math.clamp(numberAttr(model, "Stir") / 100, 0, 1)

	for i, flame in fx.flames do
		local flicker = 0.85 + 0.15 * math.sin(fx.clock * 9 + i * 1.7)
		local s = (0.35 + 0.95 * heat) * flicker
		flame.part.Size = flame.size * s
		flame.part.CFrame = flame.cframe * CFrame.new(0, (s - 1) * flame.size.Y * 0.5, 0)
		flame.part.Transparency = if heat < 0.02 then 1 else flame.transparency
	end

	local color = model:GetAttribute("LiquidColor")
	if typeof(color) == "Color3" and color ~= fx.liquidColor then
		fx.liquidColor = color
		for _, p in fx.liquid do
			TweenService:Create(p, LIQUID_TWEEN, { Color = color }):Play()
		end
		if fx.light then
			fx.light.Color = color
		end
	end
	if fx.light then
		local brewing = model:GetAttribute("Brewing") == true
		fx.light.Brightness = if brewing then 0.6 + 1.2 * heat else 0
	end

	local spoon = fx.spoon
	if spoon then
		-- While the local player is circling, the spoon follows their finger only;
		-- otherwise it turns on its own at a speed set by the stir meter.
		if os.clock() - fx.lastNudge < 0.3 then
			fx.spoonAngle += fx.nudge
		else
			fx.spoonAngle += stir * 5 * dt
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
