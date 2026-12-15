--!strict
-- The heat dial on the cauldron screen. Drag on the dial (left/up turns it down,
-- right/down turns it up) to set where the pot warms to while the fire is on;
-- the fire button under it is the same switch as the one at the cauldron's foot.
-- The server owns the heat: this only sends the wanted setpoint (0-100).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Types = require(ReplicatedStorage.Shared.Types)

local COLORS = {
	cream = Color3.fromRGB(251, 231, 192),
	ink = Color3.fromRGB(65, 39, 35),
	plum = Color3.fromRGB(60, 43, 58),
	plumDark = Color3.fromRGB(37, 29, 36),
	gold = Color3.fromRGB(200, 155, 83),
	heat = Color3.fromRGB(240, 147, 69),
	white = Color3.fromRGB(255, 248, 232),
	cold = Color3.fromRGB(110, 170, 230),
	off = Color3.fromRGB(150, 128, 120),
}
local FONT = Enum.Font.FredokaOne
local DIAL_SIZE = 140
local SWEEP = 135 -- degrees either side of straight up
local DRAG_FULL = 200 -- pixels of drag for the whole 0-100 range
local SEND_EVERY = 0.12 -- seconds between sends while dragging

type Fields = {
	frame: Frame,
	value: number,
	dragging: InputObject?,
	lastSent: number,
	spinner: Frame,
	readout: TextLabel,
	fireButton: TextButton,
	ring: UIStroke,
	onDial: (number) -> (),
}

local HeatDial = {}
HeatDial.__index = HeatDial

export type HeatDial = typeof(setmetatable({} :: Fields, HeatDial))

local function corner(parent: GuiObject, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

function HeatDial.new(
	parent: Instance,
	scales: { UIScale },
	onDial: (number) -> (),
	onFire: () -> ()
): HeatDial
	local root = Instance.new("Frame")
	root.Name = "HeatDial"
	root.AnchorPoint = Vector2.new(0, 0.5)
	root.Position = UDim2.new(0, 10, 0.55, 0)
	root.Size = UDim2.fromOffset(DIAL_SIZE + 20, DIAL_SIZE + 94)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = root
	table.insert(scales, scale)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromOffset(DIAL_SIZE + 20, 22)
	title.Font = FONT
	title.TextSize = 18
	title.Text = "HEAT DIAL"
	title.TextColor3 = COLORS.heat
	title.Parent = root

	local dial = Instance.new("Frame")
	dial.Name = "Dial"
	dial.Position = UDim2.fromOffset(10, 26)
	dial.Size = UDim2.fromOffset(DIAL_SIZE, DIAL_SIZE)
	dial.BackgroundColor3 = COLORS.plum
	dial.BackgroundTransparency = 0.05
	dial.BorderSizePixel = 0
	dial.Active = true
	corner(dial, UDim.new(1, 0))
	dial.Parent = root
	local ring = Instance.new("UIStroke")
	ring.Color = COLORS.gold
	ring.Thickness = 3
	ring.Parent = dial

	-- Tick marks around the sweep (cold at the left, hot at the right).
	for i = 0, 10 do
		local angle = -SWEEP + (2 * SWEEP) * i / 10
		local holder = Instance.new("Frame")
		holder.Name = `Tick{i}`
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.5)
		holder.Size = UDim2.fromScale(1, 1)
		holder.BackgroundTransparency = 1
		holder.Rotation = angle
		holder.Parent = dial
		local tick = Instance.new("Frame")
		tick.AnchorPoint = Vector2.new(0.5, 0)
		tick.Position = UDim2.new(0.5, 0, 0, 5)
		tick.Size = UDim2.fromOffset(if i % 5 == 0 then 4 else 2, if i % 5 == 0 then 12 else 8)
		tick.BackgroundColor3 = Color3.fromRGB(110, 170, 230):Lerp(COLORS.heat, i / 10)
		tick.BorderSizePixel = 0
		tick.Parent = holder
	end

	-- The spinner is full size and turns about the middle; the pointer is drawn
	-- near its top edge.
	local spinner = Instance.new("Frame")
	spinner.Name = "Spinner"
	spinner.AnchorPoint = Vector2.new(0.5, 0.5)
	spinner.Position = UDim2.fromScale(0.5, 0.5)
	spinner.Size = UDim2.fromScale(1, 1)
	spinner.BackgroundTransparency = 1
	spinner.Parent = dial
	local pointer = Instance.new("Frame")
	pointer.Name = "Pointer"
	pointer.AnchorPoint = Vector2.new(0.5, 0)
	pointer.Position = UDim2.new(0.5, 0, 0, 20)
	pointer.Size = UDim2.fromOffset(8, DIAL_SIZE / 2 - 22)
	pointer.BackgroundColor3 = COLORS.cream
	pointer.BorderSizePixel = 0
	corner(pointer, UDim.new(0, 4))
	pointer.Parent = spinner
	local hub = Instance.new("Frame")
	hub.Name = "Hub"
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	hub.Position = UDim2.fromScale(0.5, 0.5)
	hub.Size = UDim2.fromOffset(34, 34)
	hub.BackgroundColor3 = COLORS.gold
	hub.BorderSizePixel = 0
	corner(hub, UDim.new(1, 0))
	hub.Parent = dial

	local readout = Instance.new("TextLabel")
	readout.Name = "Readout"
	readout.BackgroundTransparency = 1
	readout.Position = UDim2.fromOffset(10, 26 + DIAL_SIZE - 40)
	readout.Size = UDim2.fromOffset(DIAL_SIZE, 22)
	readout.Font = FONT
	readout.TextSize = 18
	readout.TextColor3 = COLORS.white
	readout.Text = ""
	readout.Parent = root

	local fireButton = Instance.new("TextButton")
	fireButton.Name = "Fire"
	fireButton.Position = UDim2.fromOffset(10, 26 + DIAL_SIZE + 8)
	fireButton.Size = UDim2.fromOffset(DIAL_SIZE, 52)
	fireButton.BackgroundColor3 = COLORS.cream
	fireButton.TextColor3 = COLORS.ink
	fireButton.Font = FONT
	fireButton.TextSize = 20
	fireButton.Text = "Fire: OFF"
	fireButton.AutoButtonColor = true
	fireButton.BorderSizePixel = 0
	corner(fireButton, UDim.new(0, 12))
	local fireStroke = Instance.new("UIStroke")
	fireStroke.Color = COLORS.gold
	fireStroke.Thickness = 2
	fireStroke.Parent = fireButton
	fireButton.Activated:Connect(function()
		onFire()
	end)
	fireButton.Parent = root

	local self = setmetatable({
		frame = root,
		value = 0,
		dragging = nil :: InputObject?,
		lastSent = 0,
		spinner = spinner,
		readout = readout,
		fireButton = fireButton,
		ring = ring,
		onDial = onDial,
	}, HeatDial)

	local function setFromDrag(delta: Vector3)
		-- Right or down turns it up, left or up turns it down.
		local turn = (delta.X + delta.Y) / DRAG_FULL * 100
		self.value = math.clamp(self.value + turn, 0, 100)
		self:_showValue()
		if os.clock() - self.lastSent >= SEND_EVERY then
			self.lastSent = os.clock()
			onDial(self.value)
		end
	end

	dial.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			self.dragging = input
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local dragging = self.dragging
		if not dragging then
			return
		end
		if
			input == dragging
			or (
				dragging.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			)
		then
			setFromDrag(input.Delta)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if self.dragging and input == self.dragging then
			self.dragging = nil
			self.lastSent = os.clock()
			onDial(self.value)
		end
	end)
	return self
end

function HeatDial._showValue(self: HeatDial)
	self.spinner.Rotation = -SWEEP + (2 * SWEEP) * self.value / 100
	self.readout.Text = `{math.floor(self.value + 0.5)}°`
end

-- Show or hide the dial and sync it to the server's snapshot (unless the
-- player is turning it right now).
function HeatDial.render(self: HeatDial, recipe: Types.RecipeView?, show: boolean)
	self.frame.Visible = show and recipe ~= nil
	if not recipe then
		return
	end
	if not self.dragging then
		self.value = recipe.dial
		self:_showValue()
	end
	self.fireButton.Text = if recipe.lit then "Fire: ON" else "Fire: OFF"
	self.fireButton.BackgroundColor3 = if recipe.lit then COLORS.heat else COLORS.cream
	self.ring.Color = if recipe.lit then COLORS.heat else COLORS.off
end

return HeatDial
