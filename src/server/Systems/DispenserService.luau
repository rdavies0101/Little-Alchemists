--!strict
-- Communal potion dispensers, one per potion (Config.Dispensers.Placements).
-- Everyone uses the same dispenser; each player takes from and sees only their
-- own stock (the client relabels the prompts for itself). The server checks
-- the player is standing at the dispenser before moving any potion.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)

local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local DispenserService = {}

local MAX_VERTICAL_REACH = 6

type Dispenser = { recipeId: string, model: Model, marker: BasePart }

local dispensers: { Dispenser } = {}

local function part(
	parent: Instance,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A simple grey-box dispenser: plinth, wooden cabinet, a big bottle in the
-- potion's colour on top and a name sign. Built facing -Z of `base`.
local function build(recipeId: string, base: CFrame, parent: Instance): Dispenser
	local recipe = Recipes.byId[recipeId]
	local color = BrewRules.finishedColor(recipe)
	local model = Instance.new("Model")
	model.Name = `Dispenser_{recipeId}`
	model:SetAttribute("RecipeId", recipeId)

	local wood = Color3.fromRGB(122, 86, 56)
	part(
		model,
		"Plinth",
		Enum.PartType.Block,
		Vector3.new(6, 0.6, 4),
		base * CFrame.new(0, 0.3, 0),
		Color3.fromRGB(150, 146, 140),
		Enum.Material.Slate
	)
	part(
		model,
		"Cabinet",
		Enum.PartType.Block,
		Vector3.new(5, 3.6, 3),
		base * CFrame.new(0, 2.4, 0),
		wood,
		Enum.Material.WoodPlanks
	)
	part(
		model,
		"Tray",
		Enum.PartType.Block,
		Vector3.new(4.2, 0.4, 1.2),
		base * CFrame.new(0, 1.4, -1.9),
		wood,
		Enum.Material.Wood
	)
	part(
		model,
		"Tap",
		Enum.PartType.Cylinder,
		Vector3.new(0.9, 0.5, 0.5),
		base * CFrame.new(0, 3, -1.8) * CFrame.Angles(0, math.pi / 2, 0),
		Color3.fromRGB(190, 160, 90),
		Enum.Material.Metal
	)
	local bottle = part(
		model,
		"Bottle",
		Enum.PartType.Ball,
		Vector3.new(3.2, 3.2, 3.2),
		base * CFrame.new(0, 5.6, 0),
		color,
		Enum.Material.Glass
	)
	bottle.Transparency = 0.15
	part(
		model,
		"Neck",
		Enum.PartType.Cylinder,
		Vector3.new(1.4, 1.2, 1.2),
		base * CFrame.new(0, 7.6, 0) * CFrame.Angles(0, 0, math.pi / 2),
		color,
		Enum.Material.Glass
	)
	part(
		model,
		"Cork",
		Enum.PartType.Cylinder,
		Vector3.new(0.6, 1, 1),
		base * CFrame.new(0, 8.5, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(170, 130, 90),
		Enum.Material.Wood
	)
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Brightness = 1.2
	glow.Range = 10
	glow.Parent = bottle

	local marker = Instance.new("Part")
	marker.Name = "Interact"
	marker.Size = Vector3.new(0.5, 0.5, 0.5)
	marker.CFrame = base * CFrame.new(0, 2.6, -2)
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Parent = model

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(170, 30)
	sign.StudsOffset = Vector3.new(0, 7.6, 0)
	sign.MaxDistance = 90
	sign.Adornee = marker
	sign.Parent = model
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextSize = 22
	text.Text = recipe.name
	text.TextColor3 = Color3.fromRGB(255, 248, 232)
	text.TextStrokeTransparency = 0.3
	text.Parent = sign

	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model.Parent = parent
	return { recipeId = recipeId, model = model, marker = marker }
end

local function isNear(player: Player, marker: BasePart): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false
	end
	local delta = root.Position - marker.Position
	return Vector2.new(delta.X, delta.Z).Magnitude <= Config.Dispensers.InteractRange
		and math.abs(delta.Y) <= MAX_VERTICAL_REACH
end

local function allowed(player: Player, dispenser: Dispenser): boolean
	local cfg = Config.Dispensers
	return player.Parent == Players
		and RateLimiter.allow(player, "dispenser", cfg.ActionsPerSecond, cfg.ActionBurst)
		and isNear(player, dispenser.marker)
end

local function addPrompts(dispenser: Dispenser)
	local recipe = Recipes.byId[dispenser.recipeId]
	local take = Instance.new("ProximityPrompt")
	take.Name = "Take"
	take.ObjectText = recipe.name
	take.ActionText = "Take potion"
	take.KeyboardKeyCode = Enum.KeyCode.E
	take.MaxActivationDistance = Config.Dispensers.InteractRange
	take.RequiresLineOfSight = false
	take.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	take.Parent = dispenser.marker
	take.Triggered:Connect(function(player: Player)
		if allowed(player, dispenser) then
			PotionService.pickup(player, dispenser.recipeId)
		end
	end)

	local putBack = Instance.new("ProximityPrompt")
	putBack.Name = "PutBack"
	putBack.ObjectText = recipe.name
	putBack.ActionText = "Put one back"
	putBack.KeyboardKeyCode = Enum.KeyCode.R
	putBack.GamepadKeyCode = Enum.KeyCode.ButtonY
	putBack.UIOffset = Vector2.new(0, 70)
	putBack.MaxActivationDistance = Config.Dispensers.InteractRange
	putBack.RequiresLineOfSight = false
	putBack.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	-- Enabled here; each client hides it locally unless it carries this potion.
	putBack.Parent = dispenser.marker
	putBack.Triggered:Connect(function(player: Player)
		if allowed(player, dispenser) then
			PotionService.putBack(player, dispenser.recipeId)
		end
	end)
end

function DispenserService.start()
	local folder = Instance.new("Folder")
	folder.Name = "Dispensers"
	local hub = Config.Camps.HubCenter
	for _, placement in Config.Dispensers.Placements do
		if not Recipes.byId[placement.recipeId] then
			warn(`[DispenserService] unknown recipe {placement.recipeId} in Config.Dispensers`)
			continue
		end
		local position = hub + placement.offset
		-- Face away from the hub centre (the front, -Z of the model, looks outward).
		local outward = Vector3.new(placement.offset.X, 0, placement.offset.Z)
		local base = if outward.Magnitude > 0.01
			then CFrame.lookAt(position, position + outward.Unit)
			else CFrame.new(position)
		local dispenser = build(placement.recipeId, base, folder)
		addPrompts(dispenser)
		table.insert(dispensers, dispenser)
	end
	folder.Parent = workspace
end

return DispenserService
