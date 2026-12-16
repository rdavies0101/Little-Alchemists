--!strict
-- Brewing HUD. Mobile-first: designed at phone-landscape size (~400 px short
-- side) with large touch targets, then scaled up for tablets/desktop. Renders
-- server snapshots only; every button just calls back into the controller.

local TweenService = game:GetService("TweenService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local _PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local UiArt = require(ReplicatedStorage.Shared.Ui.UiArt)
local EnchantedImages = require(ReplicatedStorage.Shared.Ui.EnchantedImageIds)
local PotionArtwork = require(ReplicatedStorage.Shared.Ui.PotionArtwork)
local prepIcons = {
	chop = EnchantedImages.IconChop,
	crush = EnchantedImages.IconCrush,
	steep = EnchantedImages.IconSteep,
	infuse = EnchantedImages.IconSteep,
	pluck = EnchantedImages.IconPluck,
	pick = EnchantedImages.IconPluck,
}

local Feedback = require(script.Parent.Parent.Ui.Feedback)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)
local Skin = require(script.Parent.Parent.Ui.Skin)

local PluckPanel = require(ReplicatedStorage.Shared.Brewing.SprigPanel)
local ChopLane = require(script.Parent.ChopLane)
local HeatDial = require(script.Parent.HeatDial)
local InfuseGauge = require(script.Parent.InfuseGauge)
local RecipePicker = require(script.Parent.RecipePicker)

export type Callbacks = {
	onSelectRecipe: (recipeId: string) -> (),
	onCloseRecipeMenu: () -> (),
	onPick: (ingredientId: string) -> (),
	onCloseCupboard: () -> (),
	onDial: (value: number) -> (),
	onBack: () -> (),
	onChop: () -> (),
	onTrace: (any, any) -> (),
	onPluck: (number, number) -> (),
	onCycleStir: () -> (),
	onCycleView: () -> (),
	onToggleSound: () -> (),
	onToggleVibration: () -> (),
}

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

-- primary: the purple main-action art; silent: no click sound (rhythm taps
-- make their own).
type ButtonStyle = { primary: boolean?, silent: boolean? }

local function button(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	onActivated: () -> (),
	style: ButtonStyle?
): TextButton
	local primary = style ~= nil and style.primary == true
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
	b.Activated:Connect(function()
		if b.Active then
			if not (style and style.silent) then
				Feedback.play("UIButton")
			end
			onActivated()
		end
	end)
	b.Parent = parent
	Skin.button(b, if primary then "Primary" else "Secondary")
	local art = if primary then Skin.of(b) else nil
	if art then
		-- Light text only once the purple art has really loaded; until then (or if
		-- it never does) the button is flat cream and needs dark text.
		local function sync()
			b.TextColor3 = if art.Parent and art.IsLoaded then COLORS.cream else COLORS.ink
		end
		sync()
		art:GetPropertyChangedSignal("IsLoaded"):Connect(sync)
		art.AncestryChanged:Connect(sync)
	end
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
local TOGGLE_H = 48 -- full thumb-size touch target
local TOGGLES_W = 112 + 64 + 64 + 8
local TRACK_W = 156

local function meter(
	parent: Instance,
	title: string,
	accent: Color3,
	order: number,
	iconKey: string
): Meter
	local f = frame(parent, title, UDim2.fromOffset(METER_W, 58), COLORS.plum, 0.08)
	f.LayoutOrder = order
	corner(f, 12)
	stroke(f, COLORS.gold, 1.5)
	Skin.backdrop(f, "Panel_Leather")
	local t = label(f, "Title", title, UDim2.fromOffset(100, 24), 17, accent, true)
	t.Position = UDim2.fromOffset(10, 4)
	-- Flame / swirl icon ahead of the title once uploaded.
	local icon = Skin.icon(f, iconKey, UDim2.fromOffset(22, 22))
	if icon then
		icon.Position = UDim2.fromOffset(8, 5)
		t.Position = UDim2.fromOffset(34, 4)
		t.Text = string.split(title, " ")[1] -- "Stir speed" -> "Stir", room for status
	end
	t.TextXAlignment = Enum.TextXAlignment.Left
	local status = label(f, "Status", "", UDim2.fromOffset(84, 24), 14, COLORS.white, true)
	status.Position = UDim2.fromOffset(METER_W - 94, 4)
	status.TextXAlignment = Enum.TextXAlignment.Right
	local track = frame(f, "Track", UDim2.fromOffset(TRACK_W, 16), COLORS.plumDark)
	track.Position = UDim2.fromOffset(10, 32)
	corner(track, 6)
	Skin.backdrop(track, "LA_Gauge_Track")
	local zone = frame(track, "Target", UDim2.fromOffset(10, 16), COLORS.green, 0.55)
	local zoneStroke = stroke(zone, COLORS.green, 2)
	local fill = frame(track, "Fill", UDim2.fromOffset(0, 16), accent, 0.15)
	corner(fill, 6)
	Skin.tintedFill(fill)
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
local HEAT_LABELS: MeterLabels = { low = "LOW", good = "GOOD", high = "TOO HOT", idle = "SET HEAT" }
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

type Card = {
	frame: Frame,
	swatch: Frame,
	icon: ImageLabel?,
	iconFor: string,
	name: TextLabel,
	action: TextLabel,
	outline: UIStroke,
}

local CARD_W, CARD_H = 112, 44

local function card(parent: Instance, order: number): Card
	local f = frame(parent, `Card{order}`, UDim2.fromOffset(CARD_W, CARD_H), COLORS.cream, 0)
	f.LayoutOrder = order
	corner(f, 8)
	local outline = stroke(f, COLORS.gold, 2)
	Skin.backdrop(f, "Card_Default")
	local swatch = frame(f, "Swatch", UDim2.fromOffset(28, 28), COLORS.purple, 0)
	swatch.Position = UDim2.fromOffset(6, 8)
	corner(swatch, 14)
	local name = label(f, "Name", "", UDim2.fromOffset(74, 20), 15, COLORS.ink, true)
	name.Position = UDim2.fromOffset(36, 3)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextScaled = true
	local nameLimit = Instance.new("UITextSizeConstraint")
	nameLimit.MaxTextSize = 15
	nameLimit.MinTextSize = 12
	nameLimit.Parent = name
	local action = label(f, "Action", "", UDim2.fromOffset(74, 18), 13, COLORS.ink, false)
	action.Position = UDim2.fromOffset(36, 23)
	action.TextXAlignment = Enum.TextXAlignment.Left
	return {
		frame = f,
		swatch = swatch,
		icon = nil,
		iconFor = "",
		name = name,
		action = action,
		outline = outline,
	}
end

-- Bottom-centre tray of big tiles (cupboard).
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
	Skin.backdrop(panel, "Panel_Leather")
	local titleLabel =
		label(panel, "Title", title, UDim2.fromOffset(300, 30), 20, COLORS.cream, true)
	titleLabel.Position = UDim2.fromOffset(14, 6)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	local close = button(panel, "Close", "X", UDim2.fromOffset(52, 44), onClose)
	close.Position = UDim2.fromOffset(440 - 60, 6)
	local glyph = Skin.icon(close, "Glyph_Close", UDim2.fromOffset(26, 26))
	if glyph then
		glyph.AnchorPoint = Vector2.new(0.5, 0.5)
		glyph.Position = UDim2.fromScale(0.5, 0.5)
		glyph.ImageColor3 = COLORS.ink
		close.Text = ""
	end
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

local TOP_W = CARD_W * 3 + 12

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
	soundToggle: TextButton,
	buzzToggle: TextButton,
	stirRange: Types.Range,
	carryLabel: TextLabel,
	carryGroup: Frame,
	cupboard: Frame,
	cupboardTiles: ScrollingFrame,
	heatDial: HeatDial.HeatDial,
	recipePicker: any,
	resultBox: Frame,
	resultLabel: TextLabel,
	resultArtwork: any,
	resultPadding: UIPadding,
	gestureLayer: Frame,
	prepBillboard: Frame,
	chopLane: ChopLane.ChopLane,
	cutPanel: any,
	pluckPanel: PluckPanel.Panel,
	infuseGauge: InfuseGauge.InfuseGauge,
	prepFill: Frame,
	prepLabel: TextLabel,
	connections: { RBXScriptConnection },
	lastStepKey: string,
	lastStockKey: string,
	lastProgress: number,
	lastRecipeId: string,
	lastCupboardOpen: boolean,
	lastResultKey: string,
	lastActiveStep: number,
	renderedOnce: boolean,
	unbindScale: () -> (),
}

export type BrewHUD = typeof(setmetatable({} :: HudFields, BrewHUD))

function BrewHUD.new(playerGui: PlayerGui, callbacks: Callbacks): BrewHUD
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
	topGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	topGui.DisplayOrder = 10
	topGui.Enabled = false
	local top, topScale = group(
		topGui,
		"Recipe",
		Vector2.new(0.5, 0),
		UDim2.new(0.5, 0, 0, 2),
		UDim2.fromOffset(TOP_W, 94)
	)
	local function fitRecipe()
		topScale.Scale =
			math.min(ScreenScale.value(), math.max(0.65, (topGui.AbsoluteSize.X - 14) / TOP_W))
	end

	local title = label(top, "Title", "", UDim2.fromOffset(TOP_W, 16), 14, COLORS.white, true)
	title.TextStrokeTransparency = 0.4
	local cardsRow = frame(top, "Cards", UDim2.fromOffset(TOP_W, CARD_H))
	cardsRow.Position = UDim2.fromOffset(0, 16)
	listLayout(cardsRow, Enum.FillDirection.Horizontal, 6)
	local cards: { Card } = {}
	for i = 1, 3 do
		cards[i] = card(cardsRow, i)
	end
	local progress = frame(top, "Progress", UDim2.fromOffset(TOP_W - 12, 10), COLORS.plumDark, 0.1)
	progress.Position = UDim2.fromOffset(6, 66)
	corner(progress, 5)
	stroke(progress, COLORS.gold, 1.5)
	Skin.backdrop(progress, "LA_Progress_Track")
	local progressFill = frame(progress, "Fill", UDim2.fromScale(0, 1), COLORS.purple, 0)
	corner(progressFill, 5)
	Skin.tintedFill(progressFill)
	local progressTicks = frame(progress, "Ticks", UDim2.fromScale(1, 1))
	local hint = label(top, "Hint", "", UDim2.fromOffset(TOP_W, 18), 15, COLORS.white, true)
	hint.Position = UDim2.fromOffset(0, 77)
	hint.TextStrokeTransparency = 0.3
	-- Long hints (steeping) shrink to fit the strip instead of being cut off.
	hint.TextScaled = true
	local hintLimit = Instance.new("UITextSizeConstraint")
	hintLimit.MaxTextSize = 15
	hintLimit.MinTextSize = 9
	hintLimit.Parent = hint

	-- Top-right, under the stir style button: heat and stir meters.
	local meters, metersScale = group(
		gui,
		"Meters",
		Vector2.new(1, 0),
		UDim2.new(1, -6, 0, 6),
		UDim2.fromOffset(METER_W, 124)
	)
	local function fitMeters()
		local w, _h = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
		local s = math.min(ScreenScale.value(), math.max(0.64, (w - 24) / (TOP_W + METER_W)))
		if w >= 480 then
			metersScale.Scale = s
			topScale.Scale = s
			top.Position =
				UDim2.fromOffset(math.floor(math.min(w / 2, w - 16 - (METER_W + TOP_W / 2) * s)), 2)
			meters.Position = UDim2.new(1, -6, 0, 6)
		else
			fitRecipe()
			top.Position = UDim2.new(0.5, 0, 0, 2)
			metersScale.Scale = math.clamp(w / 460, 0.68, 0.9)
			meters.Position = UDim2.new(1, -5, 0, math.ceil(94 * topScale.Scale) + 8)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitMeters)
	topGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitMeters)
	task.defer(fitMeters)
	listLayout(meters, Enum.FillDirection.Vertical, 6).VerticalAlignment =
		Enum.VerticalAlignment.Top
	local heat = meter(meters, "Heat", COLORS.heat, 1, "LA_Gauge_Heat")
	local stir = meter(meters, "Stir speed", COLORS.stir, 2, "LA_Gauge_Stir")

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
	-- Chop fires on press (InputBegan), not on release: rhythm taps must land
	-- when the finger lands.
	local chopButton = button(
		actions,
		"Chop",
		"Crush!",
		UDim2.fromOffset(200, 96),
		function() end,
		{ primary = true, silent = true }
	)
	chopButton.TextSize = 32
	chopButton.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			callbacks.onChop()
		end
	end)
	chopButton.LayoutOrder = 3

	-- Top-right: a row of small settings toggles (stir style, sound, vibration),
	-- away from the thumb zone but still a full 48 px touch target.
	local toggleGroup, toggleScale = group(
		gui,
		"Toggles",
		Vector2.new(1, 0),
		UDim2.new(1, -6, 0, 2),
		UDim2.fromOffset(TOGGLES_W, TOGGLE_H)
	)
	table.insert(scales, toggleScale)
	toggleGroup.Visible = false
	listLayout(toggleGroup, Enum.FillDirection.Horizontal, 4).HorizontalAlignment =
		Enum.HorizontalAlignment.Right
	local stirToggle = button(
		toggleGroup,
		"StirStyle",
		"Stir: Circle",
		UDim2.fromOffset(112, TOGGLE_H),
		callbacks.onCycleStir
	)
	stirToggle.TextSize = 15
	stirToggle.LayoutOrder = 1
	local soundToggle = button(
		toggleGroup,
		"Sound",
		"Sound",
		UDim2.fromOffset(64, TOGGLE_H),
		callbacks.onToggleSound
	)
	soundToggle.TextSize = 15
	soundToggle.LayoutOrder = 2
	local buzzToggle = button(
		toggleGroup,
		"Vibration",
		"Buzz",
		UDim2.fromOffset(64, TOGGLE_H),
		callbacks.onToggleVibration
	)
	buzzToggle.TextSize = 15
	buzzToggle.LayoutOrder = 3
	local viewToggle = button(
		toggleGroup,
		"View",
		"View: Free",
		UDim2.fromOffset(104, TOGGLE_H),
		callbacks.onCycleView
	)
	viewToggle.TextSize = 15
	viewToggle.LayoutOrder = 4
	-- The normal camera is the chosen view; the cycle button stays in the code
	-- (callbacks.onCycleView) but is hidden.
	viewToggle.Visible = false

	-- Chopping rhythm lane (bottom centre, above the prep progress bar).
	local chopLane = ChopLane.new(gui, scales, callbacks.onChop)
	-- Steeping gauge (left side, plus a billboard over the jar).
	local infuseGauge = InfuseGauge.new(gui, scales, playerGui)

	-- Bottom-centre: what you're holding.
	local carryGroup, carryScale = group(
		gui,
		"Carry",
		Vector2.new(0.5, 1),
		UDim2.new(0.5, 0, 1, -8),
		UDim2.fromOffset(420, 36)
	)
	local function fitCarry()
		carryScale.Scale =
			math.min(ScreenScale.value(), math.max(0.6, (gui.AbsoluteSize.X - 16) / 420))
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCarry)
	task.defer(fitCarry)
	local carryLabel =
		label(carryGroup, "Label", "", UDim2.fromOffset(420, 36), 20, COLORS.white, true)
	carryLabel.TextStrokeTransparency = 0.25

	-- Cupboard tray.
	local cupboard, cupboardTiles =
		tray(gui, "Cupboard", "Cupboard", callbacks.onCloseCupboard, scales)
	-- Heat dial (left side of the cauldron screen).
	local heatDial = HeatDial.new(gui, scales, callbacks.onDial)

	local recipePicker =
		RecipePicker.new(playerGui, callbacks.onSelectRecipe, callbacks.onCloseRecipeMenu)
	-- Collected-potion toast: a compact card, not a full-width bar. The art lives
	-- on a Frame and the text on a child label, because a skin image drawn as a
	-- child of a TextLabel covers that label's own text.
	local resultBox = frame(gui, "CollectedPotion", UDim2.fromOffset(320, 46))
	resultBox.AnchorPoint = Vector2.new(0.5, 0)
	resultBox.Position = UDim2.fromScale(0.5, 0.2)
	resultBox.BackgroundColor3 = COLORS.plum
	resultBox.BackgroundTransparency = 0.08
	resultBox.Visible = false
	corner(resultBox, 10)
	Skin.backdrop(resultBox, "EnchantedToast")
	local resultLabel = label(resultBox, "Text", "", UDim2.fromScale(1, 1), 16, COLORS.cream, true)
	resultLabel.BackgroundTransparency = 1
	resultLabel.TextWrapped = true
	resultLabel.TextScaled = false
	resultLabel.ZIndex = 2
	local resultScale = Instance.new("UIScale")
	resultScale.Parent = resultBox
	table.insert(scales, resultScale)
	local resultPadding = Instance.new("UIPadding")
	resultPadding.PaddingRight = UDim.new(0, 10)
	resultPadding.Parent = resultLabel
	local resultArtwork = PotionArtwork.mount(resultBox, {
		assets = EnchantedImages,
		size = UDim2.fromOffset(37, 40),
		position = UDim2.new(0, 26, 0.5, 0),
	})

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
	Skin.backdrop(prepBillboard, "Panel_Leather")
	local prepLabel =
		label(prepBillboard, "Label", "", UDim2.fromOffset(300, 26), 22, COLORS.white, true)
	prepLabel.Position = UDim2.fromOffset(0, 3)
	prepLabel.TextStrokeTransparency = 0.2
	local prepTrack = frame(prepBillboard, "Track", UDim2.fromOffset(276, 22), COLORS.plumDark, 0)
	prepTrack.Position = UDim2.fromOffset(12, 32)
	corner(prepTrack, 11)
	stroke(prepTrack, COLORS.gold, 1.5)
	Skin.backdrop(prepTrack, "LA_Progress_Track")
	local prepFill = frame(prepTrack, "Fill", UDim2.fromScale(0, 1), COLORS.green, 0)
	corner(prepFill, 11)
	Skin.tintedFill(prepFill)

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
		soundToggle = soundToggle,
		buzzToggle = buzzToggle,
		stirRange = { 0, 0 },
		carryLabel = carryLabel,
		carryGroup = carryGroup,
		cupboard = cupboard,
		cupboardTiles = cupboardTiles,
		heatDial = heatDial,
		recipePicker = recipePicker,
		resultBox = resultBox,
		resultLabel = resultLabel,
		resultArtwork = resultArtwork,
		resultPadding = resultPadding,
		gestureLayer = gestureLayer,
		prepBillboard = prepBillboard,
		chopLane = chopLane,
		cutPanel = require(ReplicatedStorage.Shared.Brewing.CutPanel).new(
			gui,
			callbacks.onTrace,
			callbacks.onBack
		),
		pluckPanel = PluckPanel.new(gui, callbacks.onPluck),
		infuseGauge = infuseGauge,
		prepFill = prepFill,
		prepLabel = prepLabel,
		connections = {},
		lastStepKey = "",
		lastStockKey = "",
		lastProgress = 0,
		lastRecipeId = "",
		lastCupboardOpen = false,
		lastResultKey = "",
		lastActiveStep = 0,
		renderedOnce = false,
		unbindScale = function() end,
	}, BrewHUD)

	self.unbindScale = ScreenScale.bind(scales)
	self:setFeedbackLabels(Feedback.soundEnabled(), Feedback.vibrationEnabled())
	return self
end

-- A chop tap at synced server time `now`: instant local grade on the lane.
function BrewHUD.chopTap(self: BrewHUD, now: number)
	return self.chopLane:tap(now)
end

function BrewHUD.setVisible(self: BrewHUD, visible: boolean)
	self.gui.Enabled = visible
	self.topGui.Enabled = visible
	if not visible then
		self.recipePicker:render(false, {}, "")
		self.resultBox.Visible = false
		self.prepBillboard.Visible = false
		self.chopLane:hide()
		self.cutPanel:hide()
		self.pluckPanel:render(nil)
		self.infuseGauge:set(nil, 0, nil, false)
	end
end

function BrewHUD.setStirMethodLabel(self: BrewHUD, text: string)
	self.stirToggle.Text = `Stir: {text}`
end

function BrewHUD.setViewLabel(self: BrewHUD, text: string)
	self.viewToggle.Text = `View: {text}`
end

-- Sound / Buzz toggles: struck-through text when off, so it isn't colour-only.
function BrewHUD.setFeedbackLabels(self: BrewHUD, sound: boolean, vibration: boolean)
	self.soundToggle.Text = if sound then "Sound" else "<s>Sound</s>"
	self.soundToggle.RichText = true
	self.soundToggle.TextTransparency = if sound then 0 else 0.35
	self.buzzToggle.Text = if vibration then "Buzz" else "<s>Buzz</s>"
	self.buzzToggle.RichText = true
	self.buzzToggle.TextTransparency = if vibration then 0 else 0.35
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
			c.action.Text = if done
				then "Done"
				elseif active then step.action
				elseif step.prep == "infuse" then "Steep early"
				else "Later"
			c.swatch.BackgroundColor3 = step.color
			if c.iconFor ~= step.ingredient then
				if c.icon then
					c.icon:Destroy()
					c.icon = nil
				end
				c.iconFor = step.ingredient
				local id = UiArt.ingredient(step.ingredient) or prepIcons[string.lower(step.action)]
				if id then
					c.icon = Skin.icon(c.frame, id, UDim2.fromOffset(32, 32))
					local icon = c.icon
					if icon then
						icon.Position = UDim2.fromOffset(4, 6)
					end
				end
				c.swatch.Visible = c.icon == nil
			end
			local skinState = if done
				then "LA_Card_Done"
				elseif active then "Card_Selected"
				else "Card_Default"
			if not Skin.setState(c.frame, skinState) then
				c.frame.BackgroundTransparency = if done or active then 0 else 0.45
			end
			local cardSkin = Skin.of(c.frame)
			if cardSkin then
				cardSkin.ImageTransparency = if done or active then 0 else 0.4
			end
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

function BrewHUD._renderStock(
	self: BrewHUD,
	stock: { Types.StockView },
	recipe: Types.RecipeView?,
	jar: string?
)
	local priority: { [string]: number } = {}
	local parts = { jar or "" }
	if recipe and not recipe.complete then
		for i, step in recipe.steps do
			if
				i >= recipe.activeStep
				and not (i == recipe.activeStep and recipe.added)
				and step.ingredient ~= jar
			then
				local rank = if step.prep == "infuse" then 0 else i
				priority[step.ingredient] = rank
				table.insert(parts, step.ingredient .. rank)
			end
		end
	end
	for _, s in stock do
		table.insert(parts, `{s.id}={s.count}`)
	end
	local key = table.concat(parts, ",")
	if key == self.lastStockKey then
		return
	end
	self.lastStockKey = key
	self.cupboardTiles.CanvasPosition = Vector2.zero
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
		local rank = priority[s.id]
		tile.LayoutOrder = if rank then rank else 100 + i
		Skin.setEnabled(tile, s.count > 0)
		if not Skin.isSkinned(tile) then
			tile.BackgroundTransparency = if s.count > 0 then 0 else 0.5
		end
		local iconId = UiArt.ingredient(s.id)
		local icon = if iconId then Skin.icon(tile, iconId, UDim2.fromOffset(56, 56)) else nil
		if icon then
			icon.AnchorPoint = Vector2.new(0.5, 0)
			icon.Position = UDim2.new(0.5, 0, 0, 4)
			icon.ImageTransparency = if s.count > 0 then 0 else 0.5
		else
			local art = frame(tile, "Art", UDim2.fromOffset(52, 52), s.color, 0)
			art.AnchorPoint = Vector2.new(0.5, 0)
			art.Position = UDim2.new(0.5, 0, 0, 8)
			corner(art, 26)
			stroke(art, COLORS.ink, 1.5)
		end
		local nameLabel =
			label(tile, "Name", s.name, UDim2.fromOffset(104, 22), 16, COLORS.ink, true)
		nameLabel.Position = UDim2.fromOffset(4, 62)
		local countLabel =
			label(tile, "Count", `×{s.count}`, UDim2.fromOffset(104, 20), 14, COLORS.ink, false)
		countLabel.Position = UDim2.fromOffset(4, 86)
		if rank then
			countLabel.Text = (
				if rank == 0
					then "Steep"
					elseif recipe and rank == recipe.activeStep then "Next"
					else "Needed"
			)
				.. "  ×"
				.. s.count
			stroke(tile, COLORS.gold, 2)
		end
	end
end

function BrewHUD.render(self: BrewHUD, snap: Types.BrewSnapshot)
	local recipe = snap.recipe
	local choosing = snap.recipeMenuOpen and snap.mode == "arena"
	local cupboardOpen = snap.cupboardOpen and not choosing
	self.recipePicker:render(choosing, snap.stock, snap.hint, snap.unlocked, snap.guide == "choose")
	local result = snap.lastResult
	local resultKey = if result
		then `{result.name}:{result.doses}:{result.quality}:{result.seconds}`
		else ""
	if resultKey ~= self.lastResultKey then
		self.lastResultKey = resultKey
		if result and self.renderedOnce then
			Feedback.play("PotionReveal")
			self.resultLabel.Text = if snap.guide == "serve"
				then "One bottle set aside for your customer"
				else `Collected {result.name} ×{result.doses}  ·  {QualityStars.text(
					result.quality
				)}`
			local data = result.recipeId
				and PotionArtwork.fromRecipe(result.recipeId, result.quality)
			self.resultArtwork:Set(data)
			local hasArt = data ~= nil and PotionArtwork.icon(EnchantedImages, data.typeId) ~= nil
			self.resultPadding.PaddingLeft = UDim.new(0, if hasArt then 54 else 10)
			self.resultBox.Visible = true
			task.delay(4, function()
				if self.resultBox.Parent and self.lastResultKey == resultKey then
					self.resultBox.Visible = false
				end
			end)
		else
			self.resultBox.Visible = false
		end
	end
	self.renderedOnce = true

	-- Recipe bar + meters. The bar stays up (showing the hint) while a finished
	-- potion waits to be collected.
	local brewing = recipe ~= nil and not recipe.complete
	local trayOpen = cupboardOpen
	if self.gui.Parent then
		self.gui.Parent:SetAttribute(
			"ActiveBrew",
			brewing or snap.potionReady or choosing or trayOpen or false
		)
	end
	self.top.Visible = brewing or snap.potionReady
	self.meters.Visible = brewing and not trayOpen and not (recipe ~= nil and recipe.brewing)
	self.hint.Text = if snap.guide == "chopping"
		then "Swipe along the gold line to cut."
		elseif snap.guide == "stirring" then "Trace the pattern. Keep your speed in the gold."
		elseif recipe and recipe.brewing then `Your potion is brewing... {math.ceil(
			recipe.brewLeft
		)}s`
		else snap.hint
	if recipe and (brewing or snap.potionReady) then
		self:_renderCards(recipe)
		-- An ingredient went in: plop.
		if recipe.id == self.lastRecipeId and recipe.activeStep > self.lastActiveStep then
			Feedback.play("IngredientPlop")
		end
		self.lastActiveStep = recipe.activeStep
	end
	if recipe and brewing then
		updateMeter(self.heat, recipe.heat, recipe.heatRange, 100, HEAT_LABELS, recipe.dial <= 0)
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
	if cupboardOpen ~= self.lastCupboardOpen then
		if cupboardOpen then
			self.cupboardTiles.CanvasPosition = Vector2.zero
		end
		Feedback.play(if cupboardOpen then "PanelOpen" else "PanelClose")
		self.lastCupboardOpen = cupboardOpen
	end
	self.cupboard.Visible = cupboardOpen
	if cupboardOpen then
		self:_renderStock(snap.stock, recipe, snap.jarId)
	end
	-- Heat dial: only on the cauldron (stir) screen, while there are steps to stir.
	self.heatDial:render(recipe, snap.mode == "stir" and recipe ~= nil and not recipe.brewing)

	-- Actions.
	local inPrep = snap.mode == "prep" and workspace:GetServerTimeNow() >= (snap.prepGo or 0)
	self.pluckPanel:render(if inPrep and not trayOpen then snap.pluckRound else nil)
	self.actions.Visible = (brewing or snap.potionReady) and not trayOpen and not choosing
	if inPrep and snap.station == "chop" and not trayOpen then
		self.cutPanel:show(snap)
	else
		self.cutPanel:hide()
	end
	self.chopButton.Visible = inPrep and snap.station == "grind"
	if inPrep and snap.station == "grind" and not trayOpen then
		-- Sit the lane just above the prep progress bar, whatever the HUD scale.
		local prepScale = self.prepBillboard:FindFirstChildOfClass("UIScale")
		local barHeight = math.ceil(62 * (if prepScale then prepScale.Scale else 1))
		self.chopLane.root.Position = UDim2.new(0.5, 0, 1, -(barHeight + 18))
		self.chopLane:show(snap.chopStart, snap.chopPattern, snap.chopResults, snap.chopTimeScale)
	else
		self.chopLane:hide()
	end
	-- Steeping jar gauge: on the HUD while walking about, over the jar always.
	local camp = snap.camp
	local equipment = camp and camp:FindFirstChild("Equipment")
	local jar = equipment and equipment:FindFirstChild("SteepingJar")
	local jarMarker = jar and jar:FindFirstChild("Interact")
	self.infuseGauge:set(
		snap.infusing,
		snap.infuseStart,
		if jarMarker and jarMarker:IsA("BasePart") then jarMarker else nil,
		snap.mode ~= "prep" and not trayOpen and not choosing,
		snap.infuseSeconds,
		snap.infuseGoldStart,
		snap.infuseGoldEnd
	)
	self.backButton.Visible = snap.mode ~= "arena"
	self.carryLabel.Text = if snap.carrying
		then `Holding: {snap.carrying}  ·  drop it in the bin`
		else ""
	self.carryGroup.Visible = snap.carrying ~= nil and snap.mode == "arena" and not trayOpen

	-- Prep bar above the head.
	if inPrep then
		self.prepBillboard.Visible = true
		local percent = math.floor(math.clamp(snap.prepProgress, 0, 1) * 100 + 0.5)
		self.prepLabel.Text = `{if snap.station == "chop"
			then "Chopping"
			elseif snap.station == "pluck" then "Plucking"
			else "Crushing"}  {percent}%`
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
	self.unbindScale()
	self.cutPanel:hide()
	self.chopLane:destroy()
	self.infuseGauge:destroy()
	self.recipePicker:destroy()
	self.gui:Destroy()
	self.topGui:Destroy()
end

return BrewHUD
