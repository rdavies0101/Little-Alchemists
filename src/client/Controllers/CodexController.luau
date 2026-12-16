--!strict
-- The Codex opens from the top-right book button or the B key.
-- Chapters are tabs along the top and pages come from
-- Shared/Codex/CodexPages.
--
-- Mobile first:
--   * phones (and any screen too small for a readable spread) show one page at
--     a time on a parchment panel, with big page buttons and swipe to turn;
--   * wider screens show the open book with two pages side by side.
-- Book and button art come from Shared/Codex/CodexArt. Until its image ids are
-- filled in, the same layout is drawn with plain coloured frames.
--
-- The server owns the Codex record and validates all skill purchases.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local CodexArt = require(ReplicatedStorage.Shared.Codex.CodexArt)
local CodexPages = require(ReplicatedStorage.Shared.Codex.CodexPages)
local PotionArtwork = require(ReplicatedStorage.Shared.Ui.PotionArtwork)
local EnchantedImages = require(ReplicatedStorage.Shared.Ui.EnchantedImageIds)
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
	inkSoft = Color3.fromRGB(102, 72, 60),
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
local MIN_SPREAD_PAGE_WIDTH = 300 -- narrower than this, a spread is unreadable
local TOUCH_TARGET = 44 -- minimum tap size in pixels
local TOGGLE_ACTION = "LA_ToggleCodex"
local TURN_ACTION = "LA_TurnCodexPage"

local snap: CodexPages.Snapshot = CodexPages.emptySnapshot()
local chapters: { CodexPages.Chapter } = CodexPages.build(snap)
local chapterIndex = 1
local pageIndex = 1 -- first page on show (odd in spread mode)
local indexOpen = false
local perView = 1
local isOpen = false
local openRequest = 0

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

local skills: any = nil
local skillPending = 0
local relayout: (boolean?) -> ()
local branchColors: { [string]: Color3 } = {
	Alchemy = Color3.fromHex("65438C"),
	Efficiency = Color3.fromHex("96402E"),
	Merchant = Color3.fromHex("20605C"),
}
local branchOrder = { "Alchemy", "Efficiency", "Merchant" }
local branches = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)
local function drawSkills(scroll: ScrollingFrame, which: string, body: number)
	local state = skills
	if not state or not state.ready then
		textLabel(scroll, "Loading your guild record…", FONT_BODY, body, COLORS.ink, 5)
		return
	end
	local xp = if state.needed == 0 then "Master" else `{state.progress} / {state.needed} XP`
	textLabel(scroll, `Level {state.level}   ·   {xp}`, FONT_BODY, body + 1, COLORS.plum, 5)
	local track = make("Frame", {
		BackgroundColor3 = COLORS.paperDark,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 8),
		LayoutOrder = 6,
	}, scroll)
	corner(track, UDim.new(1, 0))
	local fill = make("Frame", {
		BackgroundColor3 = Color3.fromHex("8651A5"),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(if state.needed == 0 then 1 else state.progress / state.needed, 1),
	}, track)
	corner(fill, UDim.new(1, 0))
	textLabel(
		scroll,
		`{state.points} skill point{if state.points == 1 then "" else "s"}   ·   {state.coins} gold`,
		FONT_BODY,
		body,
		COLORS.ink,
		7
	)
	if state.message then
		textLabel(scroll, state.message, FONT_BODY, body, COLORS.plum, 8)
	end
	local function action(parent: Instance, name: string, label: string, col: Color3, order: number)
		local b = make("TextButton", {
			Name = name,
			BackgroundColor3 = col,
			Text = label,
			Font = FONT_BODY,
			TextColor3 = COLORS.cream,
			TextSize = body,
			TextWrapped = true,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 46),
			LayoutOrder = order,
		}, parent)
		corner(b, UDim.new(0, 9))
		stroke(b, COLORS.gold, 1.5)
		return b
	end
	if which == "Overview" then
		textLabel(
			scroll,
			"Choose a path. Each rank costs one point and gold.",
			FONT_NOTE,
			body,
			COLORS.inkSoft,
			9
		)
		for j, branch in branchOrder do
			local ranks = 0
			local cap = 0
			local nodes = {}
			for _, row in state.upgrades do
				if branches.byId[row.id].branch == branch then
					ranks += row.level
					cap += row.maxLevel
					table.insert(nodes, row)
				end
			end
			local b = action(scroll, branch, "", branchColors[branch], 10 + j)
			b.Size = UDim2.new(1, 0, 0, 72)
			make("TextLabel", {
				Text = `{branch}   ·   {ranks}/{cap}    ›`,
				BackgroundTransparency = 1,
				Font = FONT_TITLE,
				TextSize = 23,
				TextColor3 = COLORS.cream,
				Size = UDim2.new(1, 0, 0, 36),
			}, b)
			make("Frame", {
				Size = UDim2.new(0.66, 0, 0, 2),
				Position = UDim2.new(0.17, 0, 0, 50),
				BackgroundColor3 = COLORS.gold,
				BorderSizePixel = 0,
			}, b)
			for k, row in nodes do
				local bead = make("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Size = UDim2.fromOffset(19, 19),
					Rotation = 45,
					Position = UDim2.new(0.17 + (k - 1) * 0.33, 0, 0, 51),
					BorderSizePixel = 0,
					BackgroundColor3 = if row.level > 0
						then COLORS.gold
						elseif row.locked then COLORS.plum
						else COLORS.cream,
				}, b)
				stroke(bead, COLORS.gold, 1)
				make("TextLabel", {
					Rotation = -45,
					Text = if row.locked then "" else tostring(row.level),
					TextSize = 15,
					Font = FONT_BODY,
					TextColor3 = COLORS.plum,
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 1),
				}, bead)
			end
			b.Activated:Connect(function()
				pageIndex = j + 1
				indexOpen = false
				relayout()
			end)
		end
		if state.testTools then
			textLabel(
				scroll,
				"Studio only  ·  Unsaved session",
				FONT_NOTE,
				body,
				COLORS.inkSoft,
				101
			)
			local grant = action(scroll, "TestLevel", "+1 level and 500 gold", COLORS.leather, 102)
			grant.Activated:Connect(function()
				Net.waitFor("UpgradeAction"):FireServer("testLevel")
			end)
			local reset = action(scroll, "TestReset", "Refund test ranks", COLORS.leather, 103)
			reset.Activated:Connect(function()
				Net.waitFor("UpgradeAction"):FireServer("testReset")
			end)
		end
		local rules = require(ReplicatedStorage.Shared.Config).Upgrades.XP
		textLabel(
			scroll,
			`Collect a batch for {rules.Batch} XP. Quality 100 earns {rules.Perfect} extra XP. Each customer sale earns {rules.Sale} XP.`,
			FONT_BODY,
			body,
			COLORS.ink,
			99
		)
		textLabel(
			scroll,
			`Camp progress  ·  {snap.brewed} doses collected. Established at 24 and Master at 75.`,
			FONT_NOTE,
			body,
			COLORS.inkSoft,
			100
		)
		return
	end
	local k = 0
	for _, row in state.upgrades do
		if branches.byId[row.id].branch ~= which then
			continue
		end
		k += 1
		local slot = 10 + k * 10
		if k > 1 then
			local link = make("Frame", {
				Size = UDim2.new(1, 0, 0, 16),
				LayoutOrder = slot - 1,
				BackgroundTransparency = 1,
			}, scroll)
			local node = make("Frame", {
				Size = UDim2.fromOffset(10, 10),
				Rotation = 45,
				Position = UDim2.new(0.5, -5, 0.5, -5),
				BorderSizePixel = 0,
				BackgroundColor3 = if row.locked then COLORS.gold else branchColors[which],
			}, link)
			stroke(node, COLORS.gold, 1)
		end
		textLabel(
			scroll,
			`{row.name}   {row.level}/{row.maxLevel}`,
			FONT_TITLE,
			body + 4,
			branchColors[which],
			slot
		)
		textLabel(scroll, row.blurb, FONT_BODY, body, COLORS.ink, slot + 1)
		textLabel(
			scroll,
			if row.nextText then `{row.now}  →  {row.nextText}` else row.now,
			FONT_BODY,
			body - 1,
			COLORS.inkSoft,
			slot + 2
		)
		local reason = if not row.cost
			then "Mastered"
			elseif row.locked then row.locked
			elseif state.points < 1 then `Need 1 point  ·  {row.cost} gold`
			elseif state.coins < row.cost then `Need {row.cost - state.coins} more gold`
			else nil
		local b = action(
			scroll,
			row.id,
			reason or `Learn  ·  1 point + {row.cost} gold`,
			if reason then COLORS.leatherDark else branchColors[which],
			slot + 3
		)
		b.AutoButtonColor = not reason
		if not reason then
			b.Activated:Connect(function()
				if os.clock() < skillPending then
					return
				end
				skillPending = os.clock() + 0.45
				Net.waitFor("UpgradeAction"):FireServer("buy", row.id, row.level)
			end)
		end
	end
	local back = action(scroll, "Branches", "View all paths", COLORS.plum, 90)
	back.Activated:Connect(function()
		pageIndex = 1
		relayout()
	end)
end

local confirmRecipe: string? = nil
local pendingRecipe: string? = nil
local function recipeButton(scroll: ScrollingFrame, id: string, body: number)
	local r = Recipes.byId[id]
	if not r then
		return
	end
	local status, cost = Recipes.quote(snap.learned, id, snap.coins)
	local previous = Recipes.previous[id]
	local caption = ""
	local color = COLORS.leatherDark
	local enabled = false
	if not snap.ready then
		caption = "Loading recipes…"
	elseif status == "owned" then
		caption = if Recipes.prices[id] == 0
			then "Starter recipe"
			elseif snap.receiptId == id and snap.receipt == "Recipe learned!" then "Recipe learned!"
			else "Learned"
		color = Color3.fromHex("39634E")
	elseif status == "locked" then
		caption = "Learn " .. Recipes.byId[previous].name .. " first  ›"
		enabled = true
	elseif pendingRecipe then
		caption = "Checking purchase…"
	elseif status == "poor" then
		caption = `Need {cost - snap.coins} more gold`
	else
		enabled = true
		color = if confirmRecipe == id then Color3.fromHex("386149") else Color3.fromHex("593671")
		caption = if confirmRecipe == id
			then `Confirm  ·  {cost} gold`
			else `Buy recipe  ·  {cost} gold`
	end
	if snap.ready then
		local line = if status == "owned"
			then `Your gold  ·  {snap.coins}`
			else `Price {cost}   ·   Your gold {snap.coins}`
		textLabel(scroll, line, FONT_BODY, body, COLORS.ink, 4)
	end
	local b = make("TextButton", {
		Name = "RecipeAction",
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = 5,
		BorderSizePixel = 0,
		BackgroundColor3 = color,
		Text = caption,
		TextWrapped = true,
		TextSize = math.min(body, 18),
		Font = FONT_BODY,
		TextColor3 = COLORS.cream,
		AutoButtonColor = enabled,
		Selectable = enabled,
	}, scroll)
	corner(b, UDim.new(0, 10))
	stroke(b, COLORS.gold, 1.6)
	if enabled then
		b.Activated:Connect(function()
			if not b.Parent or pendingRecipe then
				return
			end
			if status == "locked" then
				for i, entry in chapters[chapterIndex].pages do
					if entry.recipeId == previous then
						pageIndex = i
						confirmRecipe = nil
						relayout()
						return
					end
				end
			elseif confirmRecipe ~= id then
				confirmRecipe = id
				relayout(true)
			else
				confirmRecipe = nil
				pendingRecipe = id
				stateRemote:FireServer("buyRecipe", id, cost)
				relayout(true)
				task.delay(4, function()
					if pendingRecipe == id then
						pendingRecipe = nil
						if isOpen then
							stateRemote:FireServer("open")
							relayout(true)
						end
					end
				end)
			end
		end)
	end
	if confirmRecipe == id and status == "available" then
		local cancel = make("TextButton", {
			Name = "CancelRecipe",
			Text = "Cancel",
			Size = UDim2.new(1, 0, 0, 44),
			LayoutOrder = 6,
			Font = FONT_BODY,
			TextSize = body,
			TextColor3 = COLORS.plum,
			BackgroundColor3 = COLORS.paperDark,
			BorderSizePixel = 0,
		}, scroll)
		corner(cancel, UDim.new(0, 8))
		cancel.Activated:Connect(function()
			confirmRecipe = nil
			relayout(true)
		end)
	elseif snap.receiptId == id and snap.receipt and status ~= "owned" then
		textLabel(scroll, snap.receipt, FONT_NOTE, body, COLORS.inkSoft, 6)
	end
end

local function drawPage(parent: Frame, page: CodexPages.Page?)
	if not page then
		return
	end
	local width = parent.AbsoluteSize.X
	local body = math.clamp(math.floor(width / 22), 17, 21)
	local title = math.floor(body * 1.6)

	local scroll = make("ScrollingFrame", {
		Name = "Page",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Active = true,
		ScrollingEnabled = true,
		VerticalScrollBarInset = Enum.ScrollBarInset.Always,
		ScrollBarThickness = 7,
		ScrollBarImageColor3 = COLORS.gold,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
	}, parent)
	make("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, scroll)
	make(
		"UIListLayout",
		{ Padding = UDim.new(0, math.floor(body * 0.28)), SortOrder = Enum.SortOrder.LayoutOrder },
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
	local markerWidth = 0
	local data = page.recipeId and PotionArtwork.fromRecipe(page.recipeId, nil)
	if data and PotionArtwork.icon(EnchantedImages, data.typeId) then
		markerWidth = math.floor(title * 1.8)
		local iconRoot = make("Frame", {
			Name = "RecipeIllustration",
			Size = UDim2.fromOffset(markerWidth, markerWidth),
			BackgroundTransparency = 1,
			LayoutOrder = 1,
			ZIndex = head.ZIndex,
		}, head)
		PotionArtwork.mount(iconRoot, { assets = EnchantedImages, data = data })
	elseif page.color then
		markerWidth = math.floor(title * 0.7)
		dot(head, page.color, markerWidth, 1)
	end
	local titleLabel = textLabel(head, page.title, FONT_TITLE, title, COLORS.ink, 2)
	titleLabel.Size = UDim2.new(1, if markerWidth > 0 then -markerWidth - 8 else 0, 0, 0)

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

	if page.recipeId then
		recipeButton(scroll, page.recipeId, body)
	end
	if page.districtId then
		local districtId = page.districtId
		local mapButton = make("TextButton", {
			Name = "ShowOnMap",
			Size = UDim2.new(1, 0, 0, 48),
			LayoutOrder = 5,
			BorderSizePixel = 0,
			BackgroundColor3 = Color3.fromHex("593671"),
			Text = "Show on map",
			TextSize = math.min(body, 18),
			Font = FONT_BODY,
			TextColor3 = COLORS.cream,
		}, scroll)
		corner(mapButton, UDim.new(0, 10))
		stroke(mapButton, COLORS.gold, 1.6)
		mapButton.Activated:Connect(function()
			local action = Net.waitFor("RequestAction")
			CodexController.close()
			-- The server opens the town map; the gold pin marks the tracked district.
			action:FireServer("map", districtId)
		end)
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
			local indent = if row.color then 22 else 8
			local room = math.max(110, math.floor(width) - 34 - indent)
			local function metric(value: string, w: number)
				return game:GetService("TextService")
					:GetTextSize(value, body, FONT_BODY, Vector2.new(w, 4096))
			end
			local value = row.value or ""
			local vw = metric(value, 2200).X + 6
			local stacked = value ~= "" and metric(row.label, 2200).X + vw + 18 > room
			local lw = if stacked or value == "" then room else room - vw - 12
			local lh = math.max(body + 4, metric(row.label, lw).Y + 5)
			local vh = if stacked then metric(value, room).Y + 6 else 0
			local line = make("Frame", {
				Name = "Entry",
				Size = UDim2.new(1, 0, 0, lh + vh + 10),
				BackgroundColor3 = COLORS.paperDark,
				BackgroundTransparency = if i % 2 == 0 then 0.65 else 0.93,
				BorderSizePixel = 0,
				LayoutOrder = order,
			}, scroll)
			corner(line, UDim.new(0, 6))
			if row.color then
				dot(line, row.color, 10).Position = UDim2.fromOffset(6, lh / 2)
			end
			local key = textLabel(line, row.label, FONT_BODY, body, COLORS.ink, 1)
			key.AutomaticSize = Enum.AutomaticSize.None
			key.Position = UDim2.fromOffset(indent, 4)
			key.Size = UDim2.fromOffset(lw, lh)
			if value ~= "" then
				local val = textLabel(line, value, FONT_BODY, body, COLORS.plum, 2)
				val.AutomaticSize = Enum.AutomaticSize.None
				val.TextXAlignment = if stacked
					then Enum.TextXAlignment.Left
					else Enum.TextXAlignment.Right
				val.Position = UDim2.fromOffset(
					if stacked then indent else indent + lw + 12,
					if stacked then 4 + lh else 4
				)
				val.Size =
					UDim2.fromOffset(if stacked then room else vw, if stacked then vh else lh)
			end
		end
	end

	if page.skill then
		drawSkills(scroll, page.skill, body)
	end
	if page.note then
		local note = textLabel(scroll, page.note, FONT_NOTE, body - 2, COLORS.inkSoft, 1000)
		make("UIPadding", { PaddingTop = UDim.new(0, math.floor(body * 0.6)) }, note)
	end
end

-- Layout ---------------------------------------------------------------------

local function pageCount(): number
	local chapter = chapters[chapterIndex]
	return if chapter then #chapter.pages else 0
end

local function turn(direction: number)
	local count = pageCount()
	if indexOpen then
		return
	end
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
	indexOpen = false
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
	local _text = if last > pageIndex
		then `Pages {pageIndex}-{last} of {count}`
		else `Page {pageIndex} of {count}`
	local jump = make("TextButton", {
		Name = "Index",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -102, 0, 44),
		BackgroundColor3 = COLORS.leather,
		Text = "Index  ·  " .. pageIndex .. " / " .. count,
		Font = FONT_BODY,
		TextSize = 17,
		TextColor3 = COLORS.cream,
		BorderSizePixel = 0,
	}, row)
	corner(jump, UDim.new(0, 11))
	stroke(jump, COLORS.gold, 1)
	jump.Activated:Connect(function()
		indexOpen = true
		relayout()
	end)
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

-- Keep the book's cover, fittings and illustrations in the one-page layout.
local function drawSingle(area: Frame, areaWidth: number)
	local width = math.min(areaWidth, 720)
	local panel = make("Frame", {
		Name = "CompactBook",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, width, 1, 0),
		BackgroundColor3 = COLORS.leather,
		BorderSizePixel = 0,
	}, area)
	corner(panel, UDim.new(0, 12))
	stroke(panel, COLORS.gold, 2)
	skin(panel, "Panel_Leather", 0.55)

	local paper = make("Frame", {
		Name = "Parchment",
		Position = UDim2.fromOffset(8, 7),
		Size = UDim2.new(1, -16, 1, -16),
		BackgroundColor3 = COLORS.paper,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, panel)
	corner(paper, UDim.new(0, 8))
	stroke(paper, COLORS.paperDark, 1)
	skin(paper, "Panel_Parchment", 0.5)

	local function detail(key: string, anchor: Vector2, position: UDim2, size: Vector2)
		local image = CodexArt.image(CodexArt.book[key].id)
		if image then
			make("ImageLabel", {
				Name = key,
				Image = image,
				AnchorPoint = anchor,
				Position = position,
				Size = UDim2.fromOffset(size.X, size.Y),
				ScaleType = Enum.ScaleType.Fit,
				BackgroundTransparency = 1,
				ZIndex = 3,
			}, panel)
		end
	end

	local fitting = math.clamp(math.floor(width * 0.075), 20, 38)
	detail("BrassCorner_TL", Vector2.zero, UDim2.fromOffset(0, 0), Vector2.new(fitting, fitting))
	detail("BrassCorner_TR", Vector2.xAxis, UDim2.fromScale(1, 0), Vector2.new(fitting, fitting))
	detail("BrassCorner_BL", Vector2.yAxis, UDim2.fromScale(0, 1), Vector2.new(fitting, fitting))
	detail("BrassCorner_BR", Vector2.one, UDim2.fromScale(1, 1), Vector2.new(fitting, fitting))
	local botanical = math.clamp(math.floor(width * 0.065), 17, 33)
	detail(
		"Botanical_Lower_Left",
		Vector2.yAxis,
		UDim2.new(0, 10, 1, -50),
		Vector2.new(botanical, botanical * 1.85)
	)
	detail(
		"Botanical_Lower_Right",
		Vector2.one,
		UDim2.new(1, -10, 1, -50),
		Vector2.new(botanical, botanical * 1.85)
	)
	detail("Ribbon_Bookmark", Vector2.new(0.5, 1), UDim2.new(0.79, 0, 1, 5), Vector2.new(19, 38))

	local inset = if areaWidth < 410 then 22 else 34
	local inner = make("Frame", {
		Position = UDim2.fromOffset(inset, 16),
		Size = UDim2.new(
			1,
			-2 * inset,
			1,
			-28 - (if pageCount() > 1 then TOUCH_TARGET + 11 else 8)
		),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}, panel)
	local chapter = chapters[chapterIndex]
	drawPage(inner, chapter and chapter.pages[pageIndex])
	navRow(
		panel,
		UDim2.new(0, inset, 1, -TOUCH_TARGET - 11),
		UDim2.new(1, -2 * inset, 0, TOUCH_TARGET)
	)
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
		Active = true,
		ScrollingEnabled = true,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = COLORS.gold,
		HorizontalScrollBarInset = Enum.ScrollBarInset.Always,
	}, bar)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	local textSize = math.clamp(math.floor(height * 0.37), 17, 22)
	local x = 0
	for i, chapter in chapters do
		local selected = i == chapterIndex
		local tabW = math.max(
			72,
			game:GetService("TextService")
				:GetTextSize(chapter.title, textSize, FONT_TITLE, Vector2.new(1000, 100)).X + 30
		)
		local b = make("TextButton", {
			Name = chapter.id,
			Size = UDim2.new(0, tabW, 1, -5),
			BackgroundColor3 = if selected then COLORS.leather else COLORS.paper,
			Text = chapter.title,
			Font = FONT_TITLE,
			TextSize = textSize,
			TextColor3 = if selected then COLORS.cream else COLORS.ink,
			LayoutOrder = i,
			ZIndex = 2,
		}, tabs)
		corner(b, UDim.new(0, 8))
		-- Selection is shown by colour and a thicker border, not colour alone.
		stroke(b, COLORS.gold, if selected then 3 else 1)
		skin(b, if selected then "Tab_Active" else "Tab_Inactive", 0.4)
		b.Activated:Connect(function()
			if selected and pageCount() > 1 then
				indexOpen = not indexOpen
				relayout()
			else
				selectChapter(i)
			end
		end)
		if selected then
			local at = x
			task.defer(function()
				if tabs.Parent then
					tabs.CanvasPosition =
						Vector2.new(math.max(0, at - (tabs.AbsoluteSize.X - tabW) / 2), 0)
				end
			end)
		end
		x += tabW + 6
	end
end

local function drawIndex(area: Frame)
	local chapter = chapters[chapterIndex]
	local panel = make("Frame", {
		Name = "Directory",
		BackgroundColor3 = COLORS.paper,
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
	}, area)
	corner(panel, UDim.new(0, 10))
	skin(panel, "Panel_Parchment", 0.5)
	local list = make("ScrollingFrame", {
		Name = "Contents",
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -28, 1, -64),
		CanvasSize = UDim2.fromOffset(0, #chapter.pages * 50),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = COLORS.leather,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, panel)
	for i, p in chapter.pages do
		local active = i == pageIndex
		local badge = ""
		if p.recipeId and snap.ready then
			local status = Recipes.quote(snap.learned, p.recipeId, snap.coins)
			badge = if status == "owned"
				then "Known"
				elseif status == "locked" then "Locked"
				else `{Recipes.prices[p.recipeId]} gold`
		end
		local b = make("TextButton", {
			Name = "Entry" .. i,
			Text = "   " .. i .. "    " .. p.title,
			Font = FONT_BODY,
			TextSize = 18,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundColor3 = if active then COLORS.plum else COLORS.paperDark,
			TextColor3 = if active then COLORS.cream else COLORS.ink,
			BorderSizePixel = 0,
			Size = UDim2.new(1, -10, 0, 46),
			Position = UDim2.fromOffset(0, (i - 1) * 50),
		}, list)
		corner(b, UDim.new(0, 7))
		if badge ~= "" then
			b.TextScaled = true
			make("UITextSizeConstraint", { MinTextSize = 12, MaxTextSize = 18 }, b)
			make("UIPadding", { PaddingRight = UDim.new(0, 81) }, b)
			make("TextLabel", {
				Name = "Ownership",
				Text = badge,
				Size = UDim2.fromOffset(78, 44),
				Position = UDim2.new(1, 1, 0, 0),
				BackgroundTransparency = 1,
				TextSize = 16,
				Font = FONT_BODY,
				TextColor3 = if active
					then COLORS.cream
					elseif badge == "Known" then Color3.fromHex("23523D")
					else COLORS.plum,
			}, b)
		end
		b.Activated:Connect(function()
			pageIndex = i
			indexOpen = false
			relayout()
		end)
	end
	list.CanvasPosition = Vector2.new(0, math.max(0, (pageIndex - 2) * 50))
	local back = make("TextButton", {
		Text = "Return to page",
		Size = UDim2.new(1, -28, 0, 44),
		Position = UDim2.new(0, 14, 1, -51),
		TextColor3 = COLORS.cream,
		BackgroundColor3 = COLORS.leather,
		Font = FONT_BODY,
		TextSize = 18,
		BorderSizePixel = 0,
	}, panel)
	corner(back, UDim.new(0, 9))
	back.Activated:Connect(function()
		indexOpen = false
		relayout()
	end)
end

relayout = function(preserveScroll: boolean?)
	if not preserveScroll then
		confirmRecipe = nil
	end
	if not isOpen then
		return
	end
	local positions: { [string]: Vector2 } = {}
	if preserveScroll then
		for _, child in content:GetDescendants() do
			if child:IsA("ScrollingFrame") and child.Parent then
				positions[child.Parent.Name .. "/" .. child.Name] = child.CanvasPosition
			end
		end
	end
	content:ClearAllChildren()
	local size = content.AbsoluteSize
	local scale = uiScale()
	local margin = math.floor(8 * scale)
	local barHeight = math.max(50, math.floor(40 * scale))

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
	if indexOpen then
		drawIndex(area)
	elseif pageW >= MIN_SPREAD_PAGE_WIDTH then
		perView = 2
		pageIndex -= (pageIndex - 1) % 2 -- spreads start on odd pages
		drawSpread(area, Vector2.new(bookW, bookW * canvas.Y / canvas.X))
	else
		perView = 1
		drawSingle(area, areaSize.X)
	end
	if preserveScroll then
		for _, child in content:GetDescendants() do
			if child:IsA("ScrollingFrame") and child.Parent then
				local position = positions[child.Parent.Name .. "/" .. child.Name]
				if position then
					task.defer(function()
						if child.Parent then
							child.CanvasPosition = position
						end
					end)
				end
			end
		end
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
	openRequest += 1
	local request = openRequest
	stateRemote:FireServer("open")
	if not skills or not skills.ready then
		Net.waitFor("UpgradeAction"):FireServer("hello")
	end
	if not snap.ready then
		task.spawn(function()
			-- The first request can arrive before the player profile has loaded.
			for _ = 1, 12 do
				task.wait(2)
				if not isOpen or request ~= openRequest or snap.ready then
					return
				end
				stateRemote:FireServer("open")
			end
		end)
	end
end

function CodexController.openRecipes(targetId: string?)
	if not stateRemote then
		return
	end
	for j, ch in chapters do
		if ch.id == "recipes" then
			chapterIndex = j
			pageIndex = 1
			indexOpen = true
			if targetId then
				for i, entry in ch.pages do
					if entry.recipeId == targetId then
						pageIndex = i
						indexOpen = false
						break
					end
				end
			end
			if isOpen then
				relayout()
			else
				CodexController.open()
			end
			return
		end
	end
end

function CodexController.openSkills()
	if not stateRemote then
		return
	end
	chapterIndex = 2
	pageIndex = 1
	indexOpen = false
	if isOpen then
		relayout()
	else
		CodexController.open()
	end
	Net.waitFor("UpgradeAction"):FireServer("hello")
end

function CodexController.updateSkills(state: any)
	if typeof(state) ~= "table" then
		return
	end
	skills = state
	local changed = state.ready and snap.coins ~= state.coins
	if state.ready then
		snap.coins = state.coins
	end
	if changed and isOpen and chapters[chapterIndex].id == "recipes" then
		confirmRecipe = nil
		relayout(true)
	end
	if state.open then
		CodexController.openSkills()
	elseif isOpen and chapterIndex == 2 then
		relayout(true)
	end
end

function CodexController.close()
	if not isOpen then
		return
	end
	isOpen = false
	indexOpen = false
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
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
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

	-- Keep the Codex within the safe area, clear of the coins and brew cards.
	buttonGui = make("ScreenGui", {
		Name = "CodexButton",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 11,
	}, playerGui)
	local anchor = make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 10),
		Size = UDim2.fromOffset(54, 54),
		BackgroundTransparency = 1,
	}, buttonGui)
	anchor.Visible = false
	local scale = make("UIScale", {}, anchor)
	local open = make("TextButton", {
		Name = "OpenCodex",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.plum,
		Text = "",
		Selectable = true,
	}, anchor)
	corner(open, UDim.new(0, 12))
	stroke(open, COLORS.gold, 2)

	local cover = make("Frame", {
		Name = "BookIcon",
		Position = UDim2.fromOffset(10, 14),
		Size = UDim2.fromOffset(34, 27),
		BackgroundColor3 = COLORS.leather,
		BorderSizePixel = 0,
	}, open)
	local icons = require(game.ReplicatedStorage.Shared.Ui.EnchantedImageIds)
	if icons.IconBook then
		cover.Visible = false
		make("ImageLabel", {
			Name = "EnchantedBookIcon",
			Image = icons.IconBook,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(37, 37),
			ScaleType = Enum.ScaleType.Fit,
		}, open)
	end
	corner(cover, UDim.new(0, 4))
	stroke(cover, COLORS.gold, 1)
	for i = 0, 1 do
		local page = make("Frame", {
			Name = if i == 0 then "LeftPage" else "RightPage",
			Position = UDim2.fromOffset(2 + 15 * i, 2),
			Size = UDim2.fromOffset(14, 21),
			BackgroundColor3 = COLORS.paper,
			BorderSizePixel = 0,
			Rotation = if i == 0 then 4 else -4,
		}, cover)
		corner(page, UDim.new(0, 2))
		for line = 1, 3 do
			make("Frame", {
				Position = UDim2.fromOffset(3, 3 + line * 4),
				Size = UDim2.fromOffset(if line == 3 then 5 else 8, 1),
				BackgroundColor3 = COLORS.inkSoft,
				BorderSizePixel = 0,
			}, page)
		end
	end
	make("Frame", {
		Name = "Ribbon",
		Position = UDim2.fromOffset(19, 17),
		Size = UDim2.fromOffset(4, 13),
		BackgroundColor3 = Color3.fromRGB(157, 68, 89),
		BorderSizePixel = 0,
	}, cover)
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
		if newSnap.receiptId == pendingRecipe then
			pendingRecipe = nil
		end
		snap = newSnap
		chapters = CodexPages.build(snap)
		chapterIndex = math.clamp(chapterIndex, 1, #chapters)
		relayout(true)
	end)

	local finger: InputObject? = nil
	local origin = Vector3.zero
	UserInputService.TouchStarted:Connect(function(input)
		if not isOpen or indexOpen then
			return
		end
		local area = content:FindFirstChild("Area") :: Frame?
		if not area then
			return
		end
		local offset = input.Position.Y - area.AbsolutePosition.Y
		if offset < 0 or offset > area.AbsoluteSize.Y - 56 or finger then
			finger = nil
			return
		end
		finger = input
		origin = input.Position
	end)
	UserInputService.TouchEnded:Connect(function(input)
		if finger ~= input then
			return
		end
		finger = nil
		local d = input.Position - origin
		if
			isOpen
			and not indexOpen
			and math.abs(d.X) > 65
			and math.abs(d.X) > 2 * math.abs(d.Y)
		then
			turn(if d.X < 0 then 1 else -1)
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
