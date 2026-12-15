-- Personal wild lights. All effects are local and non-colliding.
local Shared = game:GetService("ReplicatedStorage").Shared
local Net = require(Shared.Net)
local Art = require(Shared.Ui.UiArt)
local Ingredients = require(Shared.Brewing.Ingredients)
local Run = game:GetService("RunService")
local palette =
	{ Color3.fromRGB(255, 254, 236), Color3.fromRGB(59, 172, 255), Color3.fromRGB(186, 92, 255) }
local labels = { "Common", "Uncommon", "Rare" }
local plum = Color3.fromRGB(46, 26, 66)
local folder = Instance.new("Folder")
folder.Name = "WildLights"
local active
local lights = {}
local Service = {}
local remote
local function clear()
	active = nil
	table.clear(lights)
	folder:ClearAllChildren()
end
local function text(parent, name, size, y)
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.Size = UDim2.new(1, 0, 0, size + 7)
	t.AnchorPoint = Vector2.new(0.5, 0.5)
	t.Position = UDim2.new(0.5, 0, 0.5, y)
	t.Font = Enum.Font.GothamBold
	t.TextSize = size
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeColor3 = plum
	t.TextStrokeTransparency = 0.12
	t.Parent = parent
	return t
end
local function spawnLight(p, tier)
	local color = palette[tier]
	local core = Instance.new("Part")
	core.Name = "WildSpark"
	core.Shape = Enum.PartType.Ball
	core.Size = Vector3.one * 0.57
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CastShadow = false
	core.Material = Enum.Material.Neon
	core.Color = color
	core.Position = p + Vector3.yAxis * 2.6
	core.Parent = folder
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 0.68
	e.LightInfluence = 0
	e.Rate = 13
	e.Lifetime = NumberRange.new(0.55, 1.12)
	e.Speed = NumberRange.new(0.8, 2.6)
	e.SpreadAngle = Vector2.new(125, 125)
	e.Rotation = NumberRange.new(-60, 60)
	e.RotSpeed = NumberRange.new(-95, 95)
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.28, 0.95),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Parent = core
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(214, 112)
	gui.MaxDistance = 98
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Parent = core
	local star = text(gui, "Star", 34, 0)
	star.Text = "✦"
	star.TextColor3 = color
	local item = { part = core, p = p, star = star, gui = gui, emitter = e, phase = p.X * 0.13 }
	table.insert(lights, item)
	return item
end
local function reveal(a)
	local item = Ingredients.byId[a.id]
	if not item then
		return
	end
	a.part.Name = "WildFind"
	a.emitter.Rate = 12
	a.emitter:Emit(24)
	a.caption.Text = item.name
	a.caption.Position = UDim2.new(0.5, 0, 0.5, -36)
	a.star.TextSize = 42
	local asset = Art.ingredient(a.id)
	if asset and asset ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.Size = UDim2.fromOffset(46, 46)
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		icon.BackgroundColor3 = plum
		icon.BackgroundTransparency = 0.12
		icon.Image = asset
		icon.Parent = a.gui
		Instance.new("UICorner", icon).CornerRadius = UDim.new(1, 0)
		local rim = Instance.new("UIStroke")
		rim.Parent = icon
		rim.Color = a.part.Color
		rim.Thickness = 2
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Gather"
	prompt.ActionText = "Gather"
	prompt.ObjectText = item.name
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.HoldDuration = 0.25
	prompt.Triggered:Connect(function()
		if active == a then
			remote:FireServer("gather", a.token)
		end
	end)
	prompt.Parent = a.part
end
local function move(path, tier, step, total, id, token, duration)
	if not active or active.token ~= token then
		clear()
		active = spawnLight(path[1], tier)
		active.token = token
		active.gui.MaxDistance = 155
		active.gui.AlwaysOnTop = true
		active.caption = text(active.gui, "Next", 15, -33)
	end
	local a = active
	a.caption.Text = labels[tier] .. "  ·  Follow  " .. step .. "/" .. total
	a.path = path
	a.id = id
	a.start = os.clock()
	a.duration = duration
	a.emitter.Rate = 43
	a.emitter:Emit(10)
end
local function draw()
	local time = os.clock()
	for _, a in lights do
		local y = 2.55 + 0.26 * math.sin(time * 3 + a.phase)
		if a.path then
			local t = math.clamp((time - a.start) / math.max(0.01, a.duration), 0, 1)
			local path = a.path
			if t >= 1 or #path == 1 then
				a.p = path[#path]
				a.path = nil
				a.emitter.Rate = 16
				if a.id then
					reveal(a)
				end
			else
				local z = (t * t * (3 - 2 * t)) * (#path - 1)
				local i = math.min(#path - 1, 1 + math.floor(z))
				a.p = path[i]:Lerp(path[i + 1], z - i + 1)
				y += math.sin(t * math.pi) * 1.25
			end
		end
		a.part.Position = a.p + Vector3.yAxis * y
		a.star.Rotation = 14 * math.sin(time * 2 + a.phase)
	end
end
function Service.start()
	folder.Parent = workspace
	remote = Net.waitFor("WildTrail")
	remote.OnClientEvent:Connect(function(verb, ...)
		if verb == "lights" then
			clear()
			for _, data in (...) do
				spawnLight(data[1], data[2])
			end
		elseif verb == "move" then
			move(...)
		elseif verb == "clear" then
			clear()
		end
	end)
	Run.Heartbeat:Connect(draw)
	remote:FireServer("hello")
end
return Service
