--!strict
-- The Codex: the alchemist's book, opened from the book button under the
-- coins (or the B key). Chapters are tabs along the top; pages come from
-- Shared/Codex/CodexPages.
--
-- Mobile first:
--   * phones (and any screen too small for a readable spread) show one page at
--     a time on a parchment panel, with big page buttons and swipe to turn;
--   * wider screens show the open book with two pages side by side.
-- Book and button art come from Shared/Codex/CodexArt. Until its image ids are
-- filled in, the same layout is drawn with plain coloured frames.
--
-- Read-only: the server sends a snapshot when the book opens (CodexService).

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CodexArt = require(ReplicatedStorage.Shared.Codex.CodexArt)
local CodexPages = require(ReplicatedStorage.Shared.Codex.CodexPages)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local CodexController = {}

local COLORS = {
	backdrop = Color3.fromRGB(36, 28, 40),
	leather = Color3.fromRGB(101, 70, 88),
	leatherDark = Color3.fromRGB(70, 48, 64),
	paper = Color3.fromRGB(242, 223, 194),
	paperDark = Color3.fromRGB(226, 203, 168),
	ink = Color3.fromRGB(83, 57, 47),
	inkSoft = Color3.fromRGB(128, 100, 84),
	cream = Color3.fromRGB(255, 240, 211),
	gold = Color3.fromRGB(198, 160, 106),
	sage = Color3.fromRGB(120, 136, 93),
	track = Color3.fromRGB(201, 181, 146),
	plum = Color3.fromRGB(60, 43, 58),
}
local FONT_TITLE = Enum.Font.Garamond
local FONT_BODY = Enum.Font.SourceSansSemibold
local FONT_NOTE = Enum.Font.SourceSansItalic

local DESIGN_SHORT_SIDE = 400 -- phone landscape height the HUD is drawn for
local MIN_SCALE, MAX_SCALE = 0.85, 1.6
local MIN_SPREAD_PAGE_WIDTH = 250 -- narrower than this, a spread is unreadable
local TOUCH_TARGET = 44 -- minimum tap size in pixels
local TOGGLE_ACTION = "LA_ToggleCodex"
local TURN_ACTION = "LA_TurnCodexPage"

local snap: CodexPages.Snapshot = CodexPages.emptySnapshot()
local chapters: { CodexPages.Chapter } = CodexPages.build(snap)
local chapterIndex = 1
local pageIndex = 1 -- first page on show (odd in spread mode)
local perView = 1
local isOpen = false

local stateRemote: RemoteEvent
local backdropGui: ScreenGui
local bookGui: ScreenGui
local buttonGui: ScreenGui
local content: Frame

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(className)
	for key, value in props do
		inst[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(parent: Instance, radius: UDim)
	make("UICorner", { CornerRadius = radius }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	make(
		"UIStroke",
		{ Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border },
		parent
	)
end

-- Put a Pack 01 skin on a frame/button if it is uploaded. Returns whether it did.
local function skin(gui: GuiObject, key: string, sliceScale: number): boolean
	local s = CodexArt.skin[key]
	local image = s and CodexArt.image(s.id)
	if not image then
		return false
	end
	local holder = if gui:IsA("ImageLabel") or gui:IsA("ImageButton")
		then gui
		else make(
			"ImageLabel",
			{ Name = "Skin", Size = UDim2.fromScale(1, 1), ZIndex = gui.ZIndex },
			gui
		)
	holder.BackgroundTransparency = 1
	holder.Image = image
	if s.slice then
		holder.ScaleType = Enum.ScaleType.Slice
		holder.SliceCenter = s.slice
		holder.SliceScale = sliceScale
	else
		holder.ScaleType = Enum.ScaleType.Fit
	end
	gui.BackgroundTransparency = 1
	for _, child in gui:GetChildren() do
		if child:IsA("UIStroke") then
			child:Destroy()
		end
	end
	-- Children draw over their parent, so move a button's text above the skin.
	if holder ~= gui and gui:IsA("TextButton") and gui.Text ~= "" then
		make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = if gui.AutomaticSize == Enum.AutomaticSize.X
				then UDim2.fromScale(0, 1)
				else UDim2.fromScale(1, 1),
			AutomaticSize = gui.AutomaticSize,
			Text = gui.Text,
			Font = gui.Font,
			TextSize = gui.TextSize,
			TextColor3 = gui.TextColor3,
			ZIndex = gui.ZIndex + 1,
		}, gui)
		gui.Text = ""
	end
	return true
end

local function viewportSize(): Vector2
	local camera = Workspace.CurrentCamera
	return if camera then camera.ViewportSize else Vector2.new(800, 400)
end

local function uiScale(): number
	local size = viewportSize()
	return math.clamp(math.min(size.X, size.Y) / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
end

-- Page drawing ---------------------------------------------------------------

local function textLabel(
	parent: Instance,
	text: string,
	font: Enum.Font,
	size: number,
	color: Color3,
	order: number
): TextLabel
	return make("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = text,
		Font = font,
		TextSize = size,
		TextColor3 = color,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = order,
	}, parent)
end

local function dot(parent: Instance, color: Color3, size: number, order: number?): Frame
	local d = make("Frame", {
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		LayoutOrder = order or 0,
	}, parent)
	corner(d, UDim.new(1, 0))
	stroke(d, COLORS.gold, 1)
	return d
end

local function drawPage(parent: Frame, page: CodexPages.Page?)
	if not page then
		return
	end
	local width = parent.AbsoluteSize.X
	local body = math.clamp(math.floor(width / 18), 14, 22)
	local title = math.floor(body * 1.6)

	local scroll = make("ScrollingFrame", {
		Name = "Page",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = COLORS.gold,
		ElasticBehavior = Enum.ElasticBehavior.Never,
	}, parent)
	make("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, scroll)
	make(
		"UIListLayout",
		{ Padding = UDim.new(0, math.floor(body * 0.45)), SortOrder = Enum.SortOrder.LayoutOrder },
		scroll
	)

	-- Title, with the potion/ingredient colour beside it.
	local head = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, scroll)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, head)
	if page.color then
		dot(head, page.color, math.floor(title * 0.7), 1)
	end
	local titleLabel = textLabel(head, page.title, FONT_TITLE, title, COLORS.ink, 2)
	titleLabel.Size = UDim2.new(1, if page.color then -math.floor(title * 0.7) - 8 else 0, 0, 0)

	if page.subtitle then
		textLabel(scroll, page.subtitle, FONT_NOTE, body, COLORS.inkSoft, 2)
	end

	-- Divider (celestial ornament when uploaded, a thin rule otherwise).
	local divider = make("Frame", {
		Size = UDim2.new(1, 0, 0, math.floor(body * 0.9)),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
	}, scroll)
	local ornament = CodexArt.image(CodexArt.skin.Divider_Celestial.id)
	if ornament then
		make("ImageLabel", {
			Image = ornament,
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			Size = UDim2.fromScale(0.8, 1),
			Position = UDim2.fromScale(0.1, 0),
		}, divider)
	else
		make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(0.7, 0, 0, 1),
			BackgroundColor3 = COLORS.gold,
			BorderSizePixel = 0,
		}, divider)
	end

	if page.progress then
		local track = make("Frame", {
			Size = UDim2.new(1, 0, 0, math.floor(body * 0.7)),
			BackgroundColor3 = COLORS.track,
			BorderSizePixel = 0,
			LayoutOrder = 4,
		}, scroll)
		corner(track, UDim.new(1, 0))
		local fill = make("Frame", {
			Size = UDim2.fromScale(math.clamp(page.progress.value, 0, 1), 1),
			BackgroundColor3 = COLORS.sage,
			BorderSizePixel = 0,
		}, track)
		corner(fill, UDim.new(1, 0))
		textLabel(scroll, page.progress.text, FONT_BODY, body - 2, COLORS.inkSoft, 5)
	end

	for i, row in page.rows do
		local order = 10 + i
		if row.heading then
			local line = make("Frame", {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = order,
			}, scroll)
			make("UIPadding", { PaddingTop = UDim.new(0, math.floor(body * 0.4)) }, line)
			make("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				Padding = UDim.new(0, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}, line)
			if row.color then
				dot(line, row.color, math.floor(body * 0.8), 1)
			end
			local label =
				textLabel(line, row.label, FONT_TITLE, math.floor(body * 1.15), COLORS.ink, 2)
			label.Size = UDim2.new(1, if row.color then -math.floor(body * 0.8) - 6 else 0, 0, 0)
		else
			local line = make("Frame", {
				Size = UDim2.new(1, 0, 0, math.floor(body * 1.7)),
				BackgroundTransparency = 1,
				LayoutOrder = order,
			}, scroll)
			local indent = 0
			if row.color then
				indent = math.floor(body * 0.7) + 6
				local d = dot(line, row.color, math.floor(body * 0.7))
				d.AnchorPoint = Vector2.new(0, 0.5)
				d.Position = UDim2.fromScale(0, 0.5)
			end
			local hasValue = row.value ~= nil
			make("TextLabel", {
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(indent, 0),
				Size = UDim2.new(if hasValue then 0.55 else 1, -indent, 1, 0),
				Text = row.label,
				Font = FONT_BODY,
				TextSize = body,
				TextColor3 = COLORS.ink,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, line)
			if hasValue then
				make("TextLabel", {
					BackgroundTransparency = 1,
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.fromScale(1, 0),
					Size = UDim2.fromScale(0.45, 1),
					Text = row.value,
					Font = FONT_TITLE,
					TextSize = math.floor(body * 1.1),
					TextColor3 = COLORS.ink,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Right,
				}, line)
			end
			make("Frame", {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = COLORS.gold,
				BackgroundTransparency = 0.5,
				BorderSizePixel = 0,
			}, line)
		end
	end

	if page.note then
		local note = textLabel(scroll, page.note, FONT_NOTE, body - 2, COLORS.inkSoft, 1000)
		make("UIPadding", { PaddingTop = UDim.new(0, math.floor(body * 0.6)) }, note)
	end
end

-- Layout ---------------------------------------------------------------------

local relayout: () -> ()

local function pageCount(): number
	local chapter = chapters[chapterIndex]
	return if chapter then #chapter.pages else 0
end

local function turn(direction: number)
	local count = pageCount()
	local nextIndex = pageIndex + direction * perView
	if nextIndex < 1 or nextIndex > count then
		return
	end
	pageIndex = nextIndex
	relayout()
end

local function selectChapter(index: number)
	if chapterIndex == index then
		return
	end
	chapterIndex = index
	pageIndex = 1
	relayout()
end

local function pageButton(
	parent: Instance,
	text: string,
	enabled: boolean,
	onTap: () -> ()
): TextButton
	local b = make("TextButton", {
		Size = UDim2.fromOffset(TOUCH_TARGET, TOUCH_TARGET),
		BackgroundColor3 = if enabled then COLORS.leather else COLORS.paperDark,
		AutoButtonColor = enabled,
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		TextColor3 = if enabled then COLORS.cream else COLORS.inkSoft,
		Active = enabled,
	}, parent)
	corner(b, UDim.new(1, 0))
	stroke(b, COLORS.gold, 2)
	if enabled then
		skin(b, "Round_Button", 1)
		b.Activated:Connect(onTap)
	end
	return b
end

-- Prev button, "Page x of y", next button, in one row.
local function navRow(parent: Instance, position: UDim2, size: UDim2)
	local count = pageCount()
	if count <= perView then
		return
	end
	local row = make(
		"Frame",
		{ Position = position, Size = size, BackgroundTransparency = 1, ZIndex = 80 },
		parent
	)
	local prev = pageButton(row, "‹", pageIndex > 1, function()
		turn(-1)
	end)
	prev.AnchorPoint = Vector2.new(0, 0.5)
	prev.Position = UDim2.fromScale(0, 0.5)
	local nextB = pageButton(row, "›", pageIndex + perView <= count, function()
		turn(1)
	end)
	nextB.AnchorPoint = Vector2.new(1, 0.5)
	nextB.Position = UDim2.fromScale(1, 0.5)
	local last = math.min(pageIndex + perView - 1, count)
	local text = if last > pageIndex
		then `Pages {pageIndex}-{last} of {count}`
		else `Page {pageIndex} of {count}`
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -2 * TOUCH_TARGET - 8, 1, 0),
		BackgroundTransparency = 1,
		Text = text,
		Font = FONT_NOTE,
		TextSize = 16,
		TextColor3 = COLORS.inkSoft,
	}, row)
end

local function rectFrame(parent: Instance, rect: Rect, z: number, name: string): Frame
	local canvas = CodexArt.CANVAS
	return make("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(rect.Min.X / canvas.X, rect.Min.Y / canvas.Y),
		Size = UDim2.fromScale(rect.Width / canvas.X, rect.Height / canvas.Y),
		ZIndex = z,
	}, parent)
end

-- The open book: art layers when uploaded, plain frames in the same places otherwise.
local function drawSpread(area: Frame, bookSize: Vector2)
	local canvas = CodexArt.CANVAS
	local book = make("Frame", {
		Name = "Book",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(bookSize.X, bookSize.Y),
		BackgroundTransparency = 1,
	}, area)
	if CodexArt.bookReady() then
		for name, l in CodexArt.book do
			make("ImageLabel", {
				Name = name,
				Image = CodexArt.image(l.id),
				BackgroundTransparency = 1,
				ScaleType = Enum.ScaleType.Stretch,
				Position = UDim2.fromScale(l.pos.X / canvas.X, l.pos.Y / canvas.Y),
				Size = UDim2.fromScale(l.size.X / canvas.X, l.size.Y / canvas.Y),
				ZIndex = l.z,
			}, book)
		end
	else
		local binding = rectFrame(book, Rect.new(0, 32, 1600, 948), 10, "Binding")
		binding.BackgroundTransparency = 0
		binding.BackgroundColor3 = COLORS.leather
		corner(binding, UDim.new(0.03, 0))
		stroke(binding, COLORS.gold, 2)
		for _, rect in { CodexArt.LEFT_PAGE, CodexArt.RIGHT_PAGE } do
			local p = rectFrame(book, rect, 30, "Page")
			p.BackgroundTransparency = 0
			p.BackgroundColor3 = COLORS.paper
			corner(p, UDim.new(0.02, 0))
		end
		local seam = rectFrame(book, Rect.new(798, 40, 802, 920), 41, "Seam")
		seam.BackgroundTransparency = 0
		seam.BackgroundColor3 = COLORS.paperDark
	end
	local chapter = chapters[chapterIndex]
	local left = rectFrame(book, CodexArt.LEFT_CONTENT, 70, "LeftContent")
	local right = rectFrame(book, CodexArt.RIGHT_CONTENT, 70, "RightContent")
	drawPage(left, chapter and chapter.pages[pageIndex])
	drawPage(right, chapter and chapter.pages[pageIndex + 1])
	-- Page buttons along the bottom edge of the pages (below the content rects).
	navRow(
		book,
		UDim2.fromScale(218 / canvas.X, 844 / canvas.Y),
		UDim2.fromScale(1164 / canvas.X, 64 / canvas.Y)
	)
end

-- One parchment page: phones, and anything too small for a readable spread.
local function drawSingle(area: Frame)
	local width = math.min(area.AbsoluteSize.X, 560)
	local panel = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, width, 1, 0),
		BackgroundColor3 = COLORS.paper,
		BorderSizePixel = 0,
	}, area)
	corner(panel, UDim.new(0, 12))
	stroke(panel, COLORS.gold, 2)
	skin(panel, "Panel_Parchment", 0.5)
	local inner = make("Frame", {
		Position = UDim2.fromOffset(20, 14),
		Size = UDim2.new(1, -40, 1, -14 - 12 - TOUCH_TARGET - 10),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}, panel)
	local chapter = chapters[chapterIndex]
	drawPage(inner, chapter and chapter.pages[pageIndex])
	navRow(panel, UDim2.new(0, 14, 1, -TOUCH_TARGET - 10), UDim2.new(1, -28, 0, TOUCH_TARGET))
end

local function drawTabs(bar: Frame, height: number)
	local tabs = make("ScrollingFrame", {
		Name = "Tabs",
		Size = UDim2.new(1, -height - 8, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
	}, bar)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	local textSize = math.clamp(math.floor(height * 0.4), 16, 24)
	for i, chapter in chapters do
		local selected = i == chapterIndex
		local b = make("TextButton", {
			Name = chapter.id,
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = if selected then COLORS.leather else COLORS.paper,
			Text = chapter.title,
			Font = FONT_TITLE,
			TextSize = textSize,
			TextColor3 = if selected then COLORS.cream else COLORS.ink,
			LayoutOrder = i,
			ZIndex = 2,
		}, tabs)
		make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }, b)
		corner(b, UDim.new(0, 8))
		-- Selection is shown by colour and a thicker border, not colour alone.
		stroke(b, COLORS.gold, if selected then 3 else 1)
		skin(b, if selected then "Tab_Active" else "Tab_Inactive", 0.4)
		b.Activated:Connect(function()
			selectChapter(i)
		end)
	end
end

relayout = function()
	if not isOpen then
		return
	end
	content:ClearAllChildren()
	local size = content.AbsoluteSize
	local scale = uiScale()
	local margin = math.floor(8 * scale)
	local barHeight = math.max(TOUCH_TARGET, math.floor(40 * scale))

	local bar = make("Frame", {
		Name = "TopBar",
		Position = UDim2.fromOffset(margin, margin),
		Size = UDim2.new(1, -2 * margin, 0, barHeight),
		BackgroundTransparency = 1,
	}, content)
	drawTabs(bar, barHeight)
	local close = make("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(barHeight, barHeight),
		BackgroundColor3 = COLORS.leather,
		Text = "✕",
		Font = Enum.Font.GothamBold,
		TextSize = math.floor(barHeight * 0.45),
		TextColor3 = COLORS.cream,
	}, bar)
	corner(close, UDim.new(1, 0))
	stroke(close, COLORS.gold, 2)
	if skin(close, "Round_Button", 1) then
		local glyph = CodexArt.image(CodexArt.skin.Glyph_Close.id)
		if glyph then
			local label = close:FindFirstChild("Label")
			if label then
				label:Destroy()
			end
			make("ImageLabel", {
				Image = glyph,
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.5, 0.5),
				ZIndex = 3,
			}, close)
		end
	end
	close.Activated:Connect(function()
		CodexController.close()
	end)

	local top = margin + barHeight + margin
	local area = make("Frame", {
		Name = "Area",
		Position = UDim2.fromOffset(margin, top),
		Size = UDim2.new(1, -2 * margin, 1, -top - margin),
		BackgroundTransparency = 1,
	}, content)
	local areaSize = Vector2.new(size.X - 2 * margin, size.Y - top - margin)

	-- Biggest book that fits; a spread only if each page is still readable.
	local canvas = CodexArt.CANVAS
	local bookW = math.min(areaSize.X, areaSize.Y * canvas.X / canvas.Y)
	local pageW = bookW * CodexArt.LEFT_CONTENT.Width / canvas.X
	if pageW >= MIN_SPREAD_PAGE_WIDTH then
		perView = 2
		pageIndex -= (pageIndex - 1) % 2 -- spreads start on odd pages
		drawSpread(area, Vector2.new(bookW, bookW * canvas.Y / canvas.X))
	else
		perView = 1
		drawSingle(area)
	end
end

-- Open / close -----------------------------------------------------------------

function CodexController.open()
	if isOpen then
		return
	end
	isOpen = true
	backdropGui.Enabled = true
	bookGui.Enabled = true
	buttonGui.Enabled = false
	relayout()
	stateRemote:FireServer("open")
end

function CodexController.close()
	if not isOpen then
		return
	end
	isOpen = false
	backdropGui.Enabled = false
	bookGui.Enabled = false
	buttonGui.Enabled = true
	content:ClearAllChildren()
end

function CodexController.toggle()
	if isOpen then
		CodexController.close()
	else
		CodexController.open()
	end
end

local function buildGuis()
	local playerGui = player:WaitForChild("PlayerGui")

	-- Dim the world behind the book and swallow taps so nothing behind is pressed.
	backdropGui = make("ScreenGui", {
		Name = "CodexBackdrop",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 30,
		Enabled = false,
	}, playerGui)
	local backdrop = make("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.backdrop,
		BackgroundTransparency = 0.15,
		AutoButtonColor = false,
		Text = "",
		Active = true,
	}, backdropGui)
	backdrop.Selectable = false

	bookGui = make("ScreenGui", {
		Name = "Codex",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		DisplayOrder = 31,
		Enabled = false,
	}, playerGui)
	content = make(
		"Frame",
		{ Name = "Content", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 },
		bookGui
	)
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		relayout()
	end)

	-- Book button under the coins pill (SellingController draws that at 8,8,
	-- 34 tall, with the same scale rule), so they grow together.
	buttonGui = make("ScreenGui", {
		Name = "CodexButton",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 11,
	}, playerGui)
	local anchor = make("Frame", {
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(112, 100),
		BackgroundTransparency = 1,
	}, buttonGui)
	local scale = make("UIScale", {}, anchor)
	local open = make("TextButton", {
		Name = "OpenCodex",
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.fromOffset(52, 52),
		BackgroundColor3 = COLORS.plum,
		BackgroundTransparency = 0.1,
		Text = "📖",
		TextSize = 26,
		Font = Enum.Font.GothamBold,
		TextColor3 = COLORS.cream,
	}, anchor)
	corner(open, UDim.new(1, 0))
	stroke(open, COLORS.gold, 2)
	open.Activated:Connect(CodexController.toggle)

	local function rescale()
		scale.Scale = uiScale()
	end
	rescale()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end
end

function CodexController.start()
	stateRemote = Net.waitFor("CodexState")
	buildGuis()

	stateRemote.OnClientEvent:Connect(function(newSnap: CodexPages.Snapshot)
		if typeof(newSnap) ~= "table" then
			return
		end
		snap = newSnap
		chapters = CodexPages.build(snap)
		chapterIndex = math.clamp(chapterIndex, 1, #chapters)
		relayout()
	end)

	-- Swipe left/right on touch screens turns the page.
	UserInputService.TouchSwipe:Connect(function(direction: Enum.SwipeDirection, touches: number)
		if not isOpen or touches ~= 1 then
			return
		end
		if direction == Enum.SwipeDirection.Left then
			turn(1)
		elseif direction == Enum.SwipeDirection.Right then
			turn(-1)
		end
	end)

	ContextActionService:BindAction(TOGGLE_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin then
			CodexController.toggle()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.B, Enum.KeyCode.ButtonSelect)
	ContextActionService:BindAction(TURN_ACTION, function(_, state, input)
		if not isOpen or state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		if input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.ButtonL1 then
			turn(-1)
		else
			turn(1)
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1)
end

return CodexController
