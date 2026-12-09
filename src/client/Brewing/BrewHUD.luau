--!strict
-- Brewing HUD. Mobile-first: designed at phone-landscape size (~400 px short
-- side) with large touch targets, then scaled up for tablets/desktop. Renders
-- server snapshots only; every button just calls back into the controller.

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Fuels = require(ReplicatedStorage.Shared.Brewing.Fuels)
local Types = require(ReplicatedStorage.Shared.Types)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)

export type Callbacks = {
	onSelectRecipe: (recipeId: string) -> (),
	onPick: (ingredientId: string) -> (),
	onCloseCupboard: () -> (),
	onPickLog: (fuelId: string) -> (),
	onCloseWood: () -> (),
	onBack: () -> (),
	onChop: () -> (),
	onCycleStir: () -> (),
	onCycleView: () -> (),
	onLeave: () -> (),
	onStay: () -> (),
}

-- needs: ingredientId -> count the recipe takes from the cupboard.
export type RecipeChoice = { id: string, name: string, steps: number, needs: { [string]: number } }

local COLORS = {
	cream = Color3.fromRGB(251, 231, 192),
	ink = Color3.fromRGB(65, 39, 35),
	plum = Color3.fromRGB(60, 43, 58),
	plumDark = Color3.fromRGB(37, 29, 36),
	gold = Color3.fromRGB(200, 155, 83),
	purple = Color3.fromRGB(169, 116, 214),
	green = Color3.fromRGB(143, 196, 94),
	heat = Color3.fromRGB(240, 147, 69),
	stir = Color3.fromRGB(110, 170, 230),
	white = Color3.fromRGB(255, 248, 232),
	muted = Color3.fromRGB(150, 128, 120),
	warn = Color3.fromRGB(235, 96, 80),
}

local TITLE_FONT = Enum.Font.FredokaOne
local BODY_FONT = Enum.Font.GothamMedium
local DESIGN_SHORT_SIDE = 400 -- phone landscape height the layout is drawn for
local MIN_SCALE, MAX_SCALE = 0.85, 1.6
local POP = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SETTLE = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Small typed builders ----------------------------------------------------------

local function corner(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: GuiObject, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function frame(
	parent: Instance,
	name: string,
	size: UDim2,
	color: Color3?,
	transparency: number?
): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color or COLORS.plum
	f.BackgroundTransparency = if color then (transparency or 0) else 1
	f.Parent = parent
	return f
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	textSize: number,
	color: Color3?,
	bold: boolean?
): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Text = text
	l.Size = size
	l.BackgroundTransparency = 1
	l.Font = if bold then TITLE_FONT else BODY_FONT
	l.TextSize = textSize
	l.TextColor3 = color or COLORS.white
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function button(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	onActivated: () -> ()
): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = text
	b.Size = size
	b.BackgroundColor3 = COLORS.cream
	b.TextColor3 = COLORS.ink
	b.Font = TITLE_FONT
	b.TextSize = 20
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	corner(b, 12)
	stroke(b, COLORS.gold, 2)
	local scale = Instance.new("UIScale")
	scale.Parent = b
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, POP, { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, SETTLE, { Scale = 1 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, SETTLE, { Scale = 1 }):Play()
	end)
	b.Activated:Connect(onActivated)
	b.Parent = parent
	return b
end

-- A group anchored to a screen point, scaled as one unit.
local function group(
	parent: Instance,
	name: string,
	anchor: Vector2,
	position: UDim2,
	size: UDim2
): (Frame, UIScale)
	local f = frame(parent, name, size)
	f.AnchorPoint = anchor
	f.Position = position
	local s = Instance.new("UIScale")
	s.Parent = f
	return f, s
end

local function listLayout(
	parent: Instance,
	direction: Enum.FillDirection,
	padding: number
): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = direction
	l.Padding = UDim.new(0, padding)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.HorizontalAlignment = Enum.HorizontalAlignment.Center
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Parent = parent
	return l
end

-- Meters ----------------------------------------------------------------------------

type Meter = {
	frame: Frame,
	fill: Frame,
	zone: Frame,
	marker: Frame,
	status: TextLabel,
	zoneStroke: UIStroke,
}

local METER_W = 176
local TRACK_W = 156

local function meter(parent: Instance, title: string, accent: Color3, order: number): Meter
	local f = frame(parent, title, UDim2.fromOffset(METER_W, 58), COLORS.plum, 0.08)
	f.LayoutOrder = order
	corner(f, 12)
	stroke(f, COLORS.gold, 1.5)
	local t = label(f, "Title", title, UDim2.fromOffset(100, 24), 17, accent, true)
	t.Position = UDim2.fromOffset(10, 4)
	t.TextXAlignment = Enum.TextXAlignment.Left
	local status = label(f, "Status", "", UDim2.fromOffset(84, 24), 14, COLORS.white, true)
	status.Position = UDim2.fromOffset(METER_W - 94, 4)
	status.TextXAlignment = Enum.TextXAlignment.Right
	local track = frame(f, "Track", UDim2.fromOffset(TRACK_W, 16), COLORS.plumDark)
	track.Position = UDim2.fromOffset(10, 32)
	corner(track, 6)
	local zone = frame(track, "Target", UDim2.fromOffset(10, 16), COLORS.green, 0.55)
	local zoneStroke = stroke(zone, COLORS.green, 2)
	local fill = frame(track, "Fill", UDim2.fromOffset(0, 16), accent, 0.15)
	corner(fill, 6)
	local marker = frame(track, "Marker", UDim2.fromOffset(4, 26), COLORS.white)
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Position = UDim2.fromOffset(0, 8)
	corner(marker, 2)
	return {
		frame = f,
		fill = fill,
		zone = zone,
		marker = marker,
		status = status,
		zoneStroke = zoneStroke,
	}
end

type MeterLabels = { low: string, good: string, high: string, idle: string? }
local HEAT_LABELS: MeterLabels = { low = "LOW", good = "GOOD", high = "TOO HOT", idle = "UNLIT" }
local STIR_LABELS: MeterLabels =
	{ low = "TOO SLOW", good = "GOOD", high = "TOO FAST", idle = "STIR!" }

-- `value` and `range` are in the meter's own units; `max` is the top of the bar.
local function updateMeter(
	m: Meter,
	value: number,
	range: Types.Range,
	max: number,
	labels: MeterLabels,
	idle: boolean?
)
	local k = 100 / math.max(max, 1e-6)
	local v = math.clamp(value * k, 0, 100)
	local lo, hi = math.clamp(range[1] * k, 0, 100), math.clamp(range[2] * k, 0, 100)
	m.fill.Size = UDim2.fromOffset(TRACK_W * v / 100, 16)
	m.zone.Position = UDim2.fromOffset(TRACK_W * lo / 100, 0)
	m.zone.Size = UDim2.fromOffset(math.max(2, TRACK_W * (hi - lo) / 100), 16)
	m.marker.Position = UDim2.fromOffset(TRACK_W * v / 100, 8)
	local ideal = v >= lo and v <= hi
	m.status.Text = if idle and labels.idle
		then labels.idle
		elseif v < lo then labels.low
		elseif v > hi then labels.high
		else labels.good
	m.status.TextColor3 = if ideal then COLORS.green else COLORS.warn
	m.zoneStroke.Transparency = if ideal then 0 else 0.5
end

-- Recipe cards --------------------------------------------------------------------

type Card = { frame: Frame, swatch: Frame, name: TextLabel, action: TextLabel, outline: UIStroke }

local function card(parent: Instance, order: number): Card
	local f = frame(parent, `Card{order}`, UDim2.fromOffset(108, 38), COLORS.cream, 0)
	f.LayoutOrder = order
	corner(f, 8)
	local outline = stroke(f, COLORS.gold, 2)
	local swatch = frame(f, "Swatch", UDim2.fromOffset(22, 22), COLORS.purple, 0)
	swatch.Position = UDim2.fromOffset(6, 8)
	corner(swatch, 11)
	local name = label(f, "Name", "", UDim2.fromOffset(74, 18), 14, COLORS.ink, true)
	name.Position = UDim2.fromOffset(31, 2)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextScaled = true
	local action = label(f, "Action", "", UDim2.fromOffset(74, 14), 11, COLORS.ink, false)
	action.Position = UDim2.fromOffset(31, 21)
	action.TextXAlignment = Enum.TextXAlignment.Left
	return { frame = f, swatch = swatch, name = name, action = action, outline = outline }
end

-- Bottom-centre tray of big tiles (cupboard, woodpile).
local function tray(
	parent: Instance,
	name: string,
	title: string,
	onClose: () -> (),
	scales: { UIScale }
): (Frame, ScrollingFrame)
	local panel, panelScale = group(
		parent,
		name,
		Vector2.new(0.5, 1),
		UDim2.new(0.5, 0, 1, -8),
		UDim2.fromOffset(440, 176)
	)
	table.insert(scales, panelScale)
	panel.BackgroundTransparency = 0.05
	panel.BackgroundColor3 = COLORS.plum
	corner(panel, 14)
	stroke(panel, COLORS.gold, 2)
	local titleLabel =
		label(panel, "Title", title, UDim2.fromOffset(300, 30), 20, COLORS.cream, true)
	titleLabel.Position = UDim2.fromOffset(14, 6)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	local close = button(panel, "Close", "X", UDim2.fromOffset(52, 44), onClose)
	close.Position = UDim2.fromOffset(440 - 60, 6)
	local tiles = Instance.new("ScrollingFrame")
	tiles.Name = "Tiles"
	tiles.Size = UDim2.fromOffset(420, 120)
	tiles.Position = UDim2.fromOffset(10, 50)
	tiles.BackgroundTransparency = 1
	tiles.BorderSizePixel = 0
	tiles.ScrollingDirection = Enum.ScrollingDirection.X
	tiles.AutomaticCanvasSize = Enum.AutomaticSize.X
	tiles.CanvasSize = UDim2.new()
	tiles.ScrollBarThickness = 4
	tiles.Parent = panel
	listLayout(tiles, Enum.FillDirection.Horizontal, 10).HorizontalAlignment =
		Enum.HorizontalAlignment.Left
	return panel, tiles
end

-- HUD -------------------------------------------------------------------------------

local BrewHUD = {}
BrewHUD.__index = BrewHUD

type HudFields = {
	gui: ScreenGui,
	topGui: ScreenGui,
	scales: { UIScale },
	callbacks: Callbacks,
	top: Frame,
	title: TextLabel,
	cards: { Card },
	progressFill: Frame,
	progressTicks: Frame,
	hint: TextLabel,
	meters: Frame,
	heat: Meter,
	stir: Meter,
	actions: Frame,
	chopButton: TextButton,
	backButton: TextButton,
	stirToggle: TextButton,
	viewToggle: TextButton,
	stirRange: Types.Range,
	carryLabel: TextLabel,
	carryGroup: Frame,
	cupboard: Frame,
	cupboardTiles: ScrollingFrame,
	wood: Frame,
	recipePanel: Frame,
	recipeButtons: { [string]: TextButton },
	recipeChoices: { RecipeChoice },
	resultLabel: TextLabel,
	dosesLabel: TextLabel,
	gestureLayer: Frame,
	prepBillboard: Frame,
	chopBar: Frame,
	chopZone: Frame,
	chopMarker: Frame,
	confirm: Frame,
	chopStart: number,
	chopLockUntil: number,
	prepFill: Frame,
	prepLabel: TextLabel,
	connections: { RBXScriptConnection },
	lastStepKey: string,
	lastStockKey: string,
	lastProgress: number,
	lastRecipeId: string,
}

export type BrewHUD = typeof(setmetatable({} :: HudFields, BrewHUD))

function BrewHUD.new(playerGui: PlayerGui, callbacks: Callbacks, recipes: { RecipeChoice }): BrewHUD
	local gui = Instance.new("ScreenGui")
	gui.Name = "BrewingHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 10
	gui.Enabled = false

	local scales: { UIScale } = {}

	-- Top: slim recipe bar in its own ScreenGui so it can sit at the very top
	-- (only device insets, not the Roblox menu bar's safe area).
	local topGui = Instance.new("ScreenGui")
	topGui.Name = "BrewingHUDTop"
	topGui.ResetOnSpawn = false
	topGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	topGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	topGui.DisplayOrder = 10
	topGui.Enabled = false
	local top, topScale = group(
		topGui,
		"Recipe",
		Vector2.new(0.5, 0),
		UDim2.new(0.5, 0, 0, 2),
		UDim2.fromOffset(336, 86)
	)
	table.insert(scales, topScale)
	local title = label(top, "Title", "", UDim2.fromOffset(336, 16), 14, COLORS.white, true)
	title.TextStrokeTransparency = 0.4
	local cardsRow = frame(top, "Cards", UDim2.fromOffset(336, 38))
	cardsRow.Position = UDim2.fromOffset(0, 16)
	listLayout(cardsRow, Enum.FillDirection.Horizontal, 6)
	local cards: { Card } = {}
	for i = 1, 3 do
		cards[i] = card(cardsRow, i)
	end
	local progress = frame(top, "Progress", UDim2.fromOffset(324, 10), COLORS.plumDark, 0.1)
	progress.Position = UDim2.fromOffset(6, 58)
	corner(progress, 5)
	stroke(progress, COLORS.gold, 1.5)
	local progressFill = frame(progress, "Fill", UDim2.fromScale(0, 1), COLORS.purple, 0)
	corner(progressFill, 5)
	local progressTicks = frame(progress, "Ticks", UDim2.fromScale(1, 1))
	local hint = label(top, "Hint", "", UDim2.fromOffset(336, 18), 15, COLORS.white, true)
	hint.Position = UDim2.fromOffset(0, 69)
	hint.TextStrokeTransparency = 0.3

	-- Top-right, under the stir style button: heat and stir meters.
	local meters, metersScale = group(
		gui,
		"Meters",
		Vector2.new(1, 0),
		UDim2.new(1, -6, 0, 42),
		UDim2.fromOffset(METER_W, 124)
	)
	table.insert(scales, metersScale)
	listLayout(meters, Enum.FillDirection.Vertical, 6).VerticalAlignment =
		Enum.VerticalAlignment.Top
	local heat = meter(meters, "Heat", COLORS.heat, 1)
	local stir = meter(meters, "Stir speed", COLORS.stir, 2)

	-- Bottom-right: big thumb-zone actions.
	local actions, actionsScale = group(
		gui,
		"Actions",
		Vector2.new(1, 1),
		UDim2.new(1, -8, 1, -8),
		UDim2.fromOffset(200, 170)
	)
	table.insert(scales, actionsScale)
	listLayout(actions, Enum.FillDirection.Vertical, 8).VerticalAlignment =
		Enum.VerticalAlignment.Bottom
	local backButton =
		button(actions, "Back", "Step back", UDim2.fromOffset(180, 56), callbacks.onBack)
	backButton.LayoutOrder = 2
	local chopButton = button(actions, "Chop", "Chop!", UDim2.fromOffset(200, 96), callbacks.onChop)
	chopButton.TextSize = 32
	chopButton.LayoutOrder = 3

	-- Top-right: small stir style and camera view toggles, away from the thumb zone.
	local toggleGroup, toggleScale =
		group(gui, "Toggles", Vector2.new(1, 0), UDim2.new(1, -6, 0, 2), UDim2.fromOffset(104, 34))
	table.insert(scales, toggleScale)
	listLayout(toggleGroup, Enum.FillDirection.Vertical, 4).VerticalAlignment =
		Enum.VerticalAlignment.Top
	local stirToggle = button(
		toggleGroup,
		"StirStyle",
		"Stir: Circle",
		UDim2.fromOffset(104, 34),
		callbacks.onCycleStir
	)
	stirToggle.TextSize = 13
	stirToggle.LayoutOrder = 1
	local viewToggle =
		button(toggleGroup, "View", "View: Free", UDim2.fromOffset(104, 34), callbacks.onCycleView)
	viewToggle.TextSize = 13
	viewToggle.LayoutOrder = 2
	-- The normal camera is the chosen view; the cycle button stays in the code
	-- (callbacks.onCycleView) but is hidden.
	viewToggle.Visible = false

	-- Chop timing bar, beside the Chop button: the marker sweeps up each cycle;
	-- tap Chop while it is in the green zone.
	local chopBar, chopBarScale = group(
		gui,
		"ChopBar",
		Vector2.new(1, 1),
		UDim2.new(1, -216, 1, -8),
		UDim2.fromOffset(48, 176)
	)
	table.insert(scales, chopBarScale)
	chopBar.Visible = false
	local chopTrack = frame(chopBar, "Track", UDim2.fromOffset(40, 168), COLORS.plumDark, 0.05)
	chopTrack.Position = UDim2.fromOffset(4, 4)
	corner(chopTrack, 10)
	stroke(chopTrack, COLORS.gold, 2)
	local chopZone = frame(chopTrack, "Green", UDim2.fromScale(1, 0.24), COLORS.green, 0.35)
	chopZone.AnchorPoint = Vector2.new(0, 1)
	corner(chopZone, 6)
	stroke(chopZone, COLORS.green, 2)
	local chopMarker = frame(chopTrack, "Marker", UDim2.new(1, 8, 0, 6), COLORS.white)
	chopMarker.AnchorPoint = Vector2.new(0.5, 0.5)
	chopMarker.Position = UDim2.fromScale(0.5, 1)
	corner(chopMarker, 3)

	-- Leave-camp confirmation.
	local confirm, confirmScale = group(
		gui,
		"ConfirmLeave",
		Vector2.new(0.5, 0.5),
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromOffset(380, 170)
	)
	table.insert(scales, confirmScale)
	confirm.Visible = false
	confirm.BackgroundTransparency = 0.03
	confirm.BackgroundColor3 = COLORS.plum
	corner(confirm, 16)
	stroke(confirm, COLORS.gold, 2)
	local confirmText = label(
		confirm,
		"Text",
		"Leave your camp? Your brew will be abandoned.",
		UDim2.fromOffset(340, 70),
		20,
		COLORS.cream,
		true
	)
	confirmText.Position = UDim2.fromOffset(20, 12)
	confirmText.TextWrapped = true
	local stayButton = button(confirm, "Stay", "Stay", UDim2.fromOffset(160, 60), callbacks.onStay)
	stayButton.Position = UDim2.fromOffset(20, 96)
	local leaveButton =
		button(confirm, "Leave", "Leave & abandon", UDim2.fromOffset(170, 60), callbacks.onLeave)
	leaveButton.Position = UDim2.fromOffset(190, 96)
	leaveButton.TextSize = 18

	-- Bottom-centre: what you're holding.
	local carryGroup, carryScale = group(
		gui,
		"Carry",
		Vector2.new(0.5, 1),
		UDim2.new(0.5, 0, 1, -8),
		UDim2.fromOffset(420, 36)
	)
	table.insert(scales, carryScale)
	local carryLabel =
		label(carryGroup, "Label", "", UDim2.fromOffset(420, 36), 20, COLORS.white, true)
	carryLabel.TextStrokeTransparency = 0.25

	-- Cupboard and woodpile trays.
	local cupboard, cupboardTiles =
		tray(gui, "Cupboard", "Cupboard", callbacks.onCloseCupboard, scales)
	local wood, woodTiles = tray(gui, "Woodpile", "Woodpile", callbacks.onCloseWood, scales)
	for i, fuel in Fuels.list do
		local tile = button(woodTiles, fuel.id, "", UDim2.fromOffset(112, 112), function()
			callbacks.onPickLog(fuel.id)
		end)
		tile.LayoutOrder = i
		-- A log icon sized by the log (kindling small, big log large).
		local art = frame(
			tile,
			"Art",
			UDim2.fromOffset(34 + 26 * fuel.scale, 14 + 12 * fuel.scale),
			fuel.color,
			0
		)
		art.AnchorPoint = Vector2.new(0.5, 0.5)
		art.Position = UDim2.new(0.5, 0, 0, 30)
		corner(art, 7)
		stroke(art, COLORS.ink, 1.5)
		local nameLabel =
			label(tile, "Name", fuel.name, UDim2.fromOffset(104, 22), 16, COLORS.ink, true)
		nameLabel.Position = UDim2.fromOffset(4, 62)
		local blurb =
			label(tile, "Blurb", fuel.blurb, UDim2.fromOffset(104, 20), 12, COLORS.ink, false)
		blurb.Position = UDim2.fromOffset(4, 86)
	end

	-- Recipe chooser: centre modal.
	local recipePanel, recipeScale = group(
		gui,
		"RecipeChoice",
		Vector2.new(0.5, 0.5),
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromOffset(400, 96 + 70 * #recipes)
	)
	table.insert(scales, recipeScale)
	recipePanel.BackgroundTransparency = 0.04
	recipePanel.BackgroundColor3 = COLORS.plum
	corner(recipePanel, 16)
	stroke(recipePanel, COLORS.gold, 2)
	local pTitle = label(
		recipePanel,
		"Title",
		"Choose a brew",
		UDim2.fromOffset(400, 34),
		24,
		COLORS.cream,
		true
	)
	pTitle.Position = UDim2.fromOffset(0, 6)
	local resultLabel =
		label(recipePanel, "Result", "", UDim2.fromOffset(380, 22), 15, COLORS.green, true)
	resultLabel.Position = UDim2.fromOffset(10, 38)
	local recipeButtons: { [string]: TextButton } = {}
	for i, recipe in recipes do
		local stepsText = if recipe.steps == 1 then "1 ingredient" else `{recipe.steps} ingredients`
		local b = button(
			recipePanel,
			recipe.id,
			`{recipe.name}  ·  {stepsText}`,
			UDim2.fromOffset(372, 60),
			function()
				callbacks.onSelectRecipe(recipe.id)
			end
		)
		b.Position = UDim2.fromOffset(14, 64 + (i - 1) * 70)
		recipeButtons[recipe.id] = b
	end
	local dosesLabel =
		label(recipePanel, "Doses", "", UDim2.fromOffset(380, 22), 14, COLORS.cream, false)
	dosesLabel.Position = UDim2.fromOffset(10, 64 + 70 * #recipes)

	-- Full-screen layer that stir methods draw into (guide ring, rhythm bar).
	local gestureLayer = frame(gui, "Gesture", UDim2.fromScale(1, 1))

	-- Prep progress above the character's head (no detached panel).
	local prepBillboard, prepScale = group(
		gui,
		"PrepProgress",
		Vector2.new(0.5, 1),
		UDim2.new(0.5, 0, 1, -10),
		UDim2.fromOffset(300, 62)
	)
	table.insert(scales, prepScale)
	prepBillboard.Visible = false
	prepBillboard.BackgroundTransparency = 0.1
	prepBillboard.BackgroundColor3 = COLORS.plum
	corner(prepBillboard, 14)
	stroke(prepBillboard, COLORS.gold, 2)
	local prepLabel =
		label(prepBillboard, "Label", "", UDim2.fromOffset(300, 26), 22, COLORS.white, true)
	prepLabel.Position = UDim2.fromOffset(0, 3)
	prepLabel.TextStrokeTransparency = 0.2
	local prepTrack = frame(prepBillboard, "Track", UDim2.fromOffset(276, 22), COLORS.plumDark, 0)
	prepTrack.Position = UDim2.fromOffset(12, 32)
	corner(prepTrack, 11)
	stroke(prepTrack, COLORS.gold, 1.5)
	local prepFill = frame(prepTrack, "Fill", UDim2.fromScale(0, 1), COLORS.green, 0)
	corner(prepFill, 11)

	gui.Parent = playerGui
	topGui.Parent = playerGui

	local self = setmetatable({
		gui = gui,
		topGui = topGui,
		scales = scales,
		callbacks = callbacks,
		top = top,
		title = title,
		cards = cards,
		progressFill = progressFill,
		progressTicks = progressTicks,
		hint = hint,
		meters = meters,
		heat = heat,
		stir = stir,
		actions = actions,
		chopButton = chopButton,
		backButton = backButton,
		stirToggle = stirToggle,
		viewToggle = viewToggle,
		stirRange = { 0, 0 },
		carryLabel = carryLabel,
		carryGroup = carryGroup,
		cupboard = cupboard,
		cupboardTiles = cupboardTiles,
		wood = wood,
		recipePanel = recipePanel,
		recipeButtons = recipeButtons,
		recipeChoices = recipes,
		resultLabel = resultLabel,
		dosesLabel = dosesLabel,
		gestureLayer = gestureLayer,
		prepBillboard = prepBillboard,
		chopBar = chopBar,
		chopZone = chopZone,
		chopMarker = chopMarker,
		confirm = confirm,
		chopStart = 0,
		chopLockUntil = 0,
		prepFill = prepFill,
		prepLabel = prepLabel,
		connections = {},
		lastStepKey = "",
		lastStockKey = "",
		lastProgress = 0,
		lastRecipeId = "",
	}, BrewHUD)

	self:_watchViewport()
	self:_watchChop()
	return self
end

-- Scale every group from the screen's short side so touch targets stay large on
-- phones without becoming huge on desktop.
function BrewHUD._watchViewport(self: BrewHUD)
	local function apply()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local size = camera.ViewportSize
		local s = math.clamp(math.min(size.X, size.Y) / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
		for _, scale in self.scales do
			scale.Scale = s
		end
	end
	local function bindCamera()
		local camera = Workspace.CurrentCamera
		if camera then
			table.insert(
				self.connections,
				camera:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
			)
		end
		apply()
	end
	table.insert(
		self.connections,
		Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
	)
	bindCamera()
end

-- Every frame: slide the chop marker up the bar on the server's clock and show
-- when a mistimed tap has locked chopping.
function BrewHUD._watchChop(self: BrewHUD)
	local green = Config.Brewing.ChopGreen
	self.chopZone.Position = UDim2.fromScale(0, 1 - green[1])
	self.chopZone.Size = UDim2.fromScale(1, green[2] - green[1])
	table.insert(
		self.connections,
		RunService.RenderStepped:Connect(function()
			if not self.chopBar.Visible then
				return
			end
			local now = Workspace:GetServerTimeNow()
			local phase = ((now - self.chopStart) / Config.Brewing.ChopCycleSeconds) % 1
			self.chopMarker.Position = UDim2.fromScale(0.5, 1 - phase)
			local locked = now < self.chopLockUntil
			self.chopButton.Text = if locked then "Missed!" else "Chop!"
			self.chopButton.BackgroundTransparency = if locked then 0.55 else 0
			self.chopMarker.BackgroundColor3 = if locked then COLORS.warn else COLORS.white
		end)
	)
end

function BrewHUD.setVisible(self: BrewHUD, visible: boolean)
	self.gui.Enabled = visible
	self.topGui.Enabled = visible
	if not visible then
		self.prepBillboard.Visible = false
	end
end

function BrewHUD.setStirMethodLabel(self: BrewHUD, text: string)
	self.stirToggle.Text = `Stir: {text}`
end

function BrewHUD.setViewLabel(self: BrewHUD, text: string)
	self.viewToggle.Text = `View: {text}`
end

-- Client-predicted stir value, redrawn every frame while stirring so the meter
-- answers the finger immediately instead of waiting for the next snapshot.
function BrewHUD.showStir(self: BrewHUD, turnsPerSecond: number)
	updateMeter(
		self.stir,
		turnsPerSecond,
		self.stirRange,
		Config.Brewing.StirGaugeMax,
		STIR_LABELS,
		turnsPerSecond < Config.Brewing.StirIdleSpeed
	)
end

function BrewHUD._renderCards(self: BrewHUD, recipe: Types.RecipeView)
	-- The timer is live, so the title refreshes on every snapshot.
	self.title.Text =
		`{recipe.name}  ×{recipe.batch}  ·  {math.floor(recipe.elapsed)}s / par {recipe.par}s`
	local key = `{recipe.id}:{recipe.activeStep}:{recipe.complete}`
	if key == self.lastStepKey then
		return
	end
	self.lastStepKey = key
	for i, c in self.cards do
		local step = recipe.steps[i]
		c.frame.Visible = step ~= nil
		if step then
			local done = recipe.complete or i < recipe.activeStep
			local active = not recipe.complete and i == recipe.activeStep
			c.name.Text = step.name
			c.action.Text = if done then "Done" elseif active then step.action else "Locked"
			c.swatch.BackgroundColor3 = step.color
			c.frame.BackgroundTransparency = if done or active then 0 else 0.45
			c.outline.Color = if done
				then COLORS.green
				elseif active then COLORS.gold
				else COLORS.muted
			c.outline.Thickness = if active then 3.5 else 2
			if active then
				local scale = c.frame:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
				scale.Parent = c.frame
				scale.Scale = 1.12
				TweenService:Create(scale, SETTLE, { Scale = 1 }):Play()
			end
		end
	end
	-- Milestone ticks at each card boundary.
	self.progressTicks:ClearAllChildren()
	local count = #recipe.steps
	for i = 1, count - 1 do
		local tick = frame(self.progressTicks, "Tick", UDim2.new(0, 2, 1, 6), COLORS.cream, 0)
		tick.AnchorPoint = Vector2.new(0.5, 0.5)
		tick.Position = UDim2.fromScale(i / count, 0.5)
	end
end

function BrewHUD._renderStock(self: BrewHUD, stock: { Types.StockView })
	local parts = {}
	for _, s in stock do
		table.insert(parts, `{s.id}={s.count}`)
	end
	local key = table.concat(parts, ",")
	if key == self.lastStockKey then
		return
	end
	self.lastStockKey = key
	for _, child in self.cupboardTiles:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for i, s in stock do
		local tile = button(self.cupboardTiles, s.id, "", UDim2.fromOffset(112, 112), function()
			if s.count > 0 then
				self.callbacks.onPick(s.id)
			end
		end)
		tile.LayoutOrder = i
		tile.AutoButtonColor = s.count > 0
		tile.BackgroundTransparency = if s.count > 0 then 0 else 0.5
		local art = frame(tile, "Art", UDim2.fromOffset(52, 52), s.color, 0)
		art.AnchorPoint = Vector2.new(0.5, 0)
		art.Position = UDim2.new(0.5, 0, 0, 8)
		corner(art, 26)
		stroke(art, COLORS.ink, 1.5)
		local nameLabel =
			label(tile, "Name", s.name, UDim2.fromOffset(104, 22), 16, COLORS.ink, true)
		nameLabel.Position = UDim2.fromOffset(4, 62)
		local countLabel =
			label(tile, "Count", `×{s.count}`, UDim2.fromOffset(104, 20), 14, COLORS.ink, false)
		countLabel.Position = UDim2.fromOffset(4, 86)
	end
end

function BrewHUD.render(self: BrewHUD, snap: Types.BrewSnapshot)
	local recipe = snap.recipe
	local choosing = snap.canChooseRecipe and snap.mode == "arena"
	local cupboardOpen = snap.cupboardOpen and not choosing

	-- Recipe panel. Recipes the cupboard cannot cover say what they need
	-- (display only; the server checks again when one is chosen).
	self.recipePanel.Visible = choosing
	if choosing then
		local have: { [string]: number } = {}
		local names: { [string]: string } = {}
		for _, entry in snap.stock do
			have[entry.id] = entry.count
			names[entry.id] = entry.name
		end
		for _, choice in self.recipeChoices do
			local b = self.recipeButtons[choice.id]
			if b then
				local short: { string } = {}
				for id, n in choice.needs do
					if (have[id] or 0) < n then
						table.insert(short, names[id] or id)
					end
				end
				table.sort(short)
				local stepsText = if choice.steps == 1
					then "1 ingredient"
					else `{choice.steps} ingredients`
				b.Text = if #short == 0
					then `{choice.name}  ·  {stepsText}`
					else `{choice.name}  ·  need {table.concat(short, ", ")}`
				b.BackgroundTransparency = if #short == 0 then 0 else 0.45
			end
		end
	end
	local result = snap.lastResult
	self.resultLabel.Text = if result
		then `Brewed {result.name} ×{result.doses}  ·  {QualityStars.text(result.quality)}  ·  {result.seconds}s (par {result.parSeconds}s)`
		else "Ingredients come from your cupboard"
	self.dosesLabel.Text = `Potions brewed: {snap.totalDoses} doses`

	-- Recipe bar + meters. The bar stays up (showing the hint) while a finished
	-- potion waits to be collected.
	local brewing = recipe ~= nil and not recipe.complete
	local trayOpen = cupboardOpen or (snap.woodOpen and not choosing)
	self.top.Visible = brewing or snap.potionReady
	self.meters.Visible = brewing and not trayOpen
	self.hint.Text = snap.hint
	if recipe and (brewing or snap.potionReady) then
		self:_renderCards(recipe)
	end
	if recipe and brewing then
		updateMeter(self.heat, recipe.heat, recipe.heatRange, 100, HEAT_LABELS, not recipe.lit)
		-- Early warning: a log burning now will carry the heat past the band.
		if
			recipe.lit
			and recipe.heat <= recipe.heatRange[2]
			and recipe.heatForecast > recipe.heatRange[2]
		then
			self.heat.status.Text = "HEATING UP"
			self.heat.status.TextColor3 = COLORS.warn
		end
		self.stirRange = recipe.stirRange
		self:showStir(recipe.stirSpeed)
		local p = math.clamp(recipe.progress, 0, 1)
		TweenService:Create(self.progressFill, FADE, { Size = UDim2.fromScale(p, 1) }):Play()
		if p > self.lastProgress + 0.0001 and self.lastRecipeId == recipe.id then
			self.progressFill.BackgroundColor3 = COLORS.green
		else
			self.progressFill.BackgroundColor3 = COLORS.purple
		end
		self.lastProgress = p
		self.lastRecipeId = recipe.id
	elseif not recipe then
		self.lastStepKey = ""
		self.lastProgress = 0
	end

	-- Trays.
	self.cupboard.Visible = cupboardOpen
	if cupboardOpen then
		self:_renderStock(snap.stock)
	end
	self.wood.Visible = snap.woodOpen and not choosing

	-- Actions.
	local inPrep = snap.mode == "prep"
	self.actions.Visible = not trayOpen and not choosing
	self.chopButton.Visible = inPrep and snap.station == "chop"
	self.chopBar.Visible = inPrep and snap.station == "chop" and not trayOpen
	self.chopStart = snap.chopStart
	self.chopLockUntil = snap.chopLockUntil
	self.confirm.Visible = snap.confirmLeave
	self.backButton.Visible = snap.mode ~= "arena"
	self.carryLabel.Text = if snap.carrying
		then `Holding: {snap.carrying}  ·  drop it in the bin`
		else ""
	self.carryGroup.Visible = snap.carrying ~= nil and snap.mode == "arena" and not trayOpen

	-- Prep bar above the head.
	if inPrep then
		self.prepBillboard.Visible = true
		local percent = math.floor(math.clamp(snap.prepProgress, 0, 1) * 100 + 0.5)
		self.prepLabel.Text =
			`{if snap.station == "chop" then "Chopping" else "Grinding"}  {percent}%`
		TweenService:Create(
			self.prepFill,
			POP,
			{ Size = UDim2.fromScale(math.clamp(snap.prepProgress, 0, 1), 1) }
		):Play()
	else
		self.prepBillboard.Visible = false
		self.prepFill.Size = UDim2.fromScale(0, 1)
	end
end

function BrewHUD.destroy(self: BrewHUD)
	for _, connection in self.connections do
		connection:Disconnect()
	end
	self.gui:Destroy()
	self.topGui:Destroy()
end

return BrewHUD
