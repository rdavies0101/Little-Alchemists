local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage.Shared
local Recipes = require(Shared.Brewing.Recipes)
local Effects = require(Shared.Brewing.Effects)
local Ingredients = require(Shared.Brewing.Ingredients)
local Art = require(Shared.Codex.CodexArt)
local Artwork = require(Shared.Ui.PotionArtwork)
local Images = require(Shared.Ui.EnchantedImageIds)
local Skin = require(script.Parent.Parent.Ui.Skin)

local Picker = {}
Picker.__index = Picker

local ink = Color3.fromRGB(70, 43, 42)
local paper = Color3.fromRGB(242, 223, 194)
local leather = Color3.fromRGB(78, 51, 73)
local gold = Color3.fromRGB(198, 160, 106)
local cream = Color3.fromRGB(255, 244, 222)
local titleFont = Enum.Font.Garamond
local bodyFont = Enum.Font.SourceSansSemibold
local recipeGroups = {}
for _, recipe in Recipes.list do
	local group = recipeGroups[recipe.effect]
	if not group then
		group = {}
		recipeGroups[recipe.effect] = group
	end
	table.insert(group, recipe)
end
for _, group in recipeGroups do
	table.sort(group, function(a, b)
		return a.tier < b.tier
	end)
end

local function make(class, parent, props)
	local item = Instance.new(class)
	for key, value in props do
		item[key] = value
	end
	item.Parent = parent
	return item
end

local function text(parent, name, value, size, position, color, font, textSize)
	return make("TextLabel", parent, {
		Name = name,
		Text = value,
		Size = size,
		Position = position,
		BackgroundTransparency = 1,
		TextColor3 = color,
		Font = font,
		TextSize = textSize,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
end

local function skin(parent, key)
	local source = Art.skin[key]
	local id = Art.image(source.id)
	if not id then
		return
	end
	local image = make("ImageLabel", parent, {
		Name = key,
		BackgroundTransparency = 1,
		Image = id,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
	})
	if source.slice then
		image.ScaleType = Enum.ScaleType.Slice
		image.SliceCenter = source.slice
		image.SliceScale = 0.45
	else
		image.ScaleType = Enum.ScaleType.Fit
	end
end

local function requirements(recipe, have)
	local needed, order = {}, {}
	for _, step in recipe.steps do
		local id = step.ingredientId
		if not needed[id] then
			table.insert(order, id)
		end
		needed[id] = (needed[id] or 0) + 1
	end
	local spans = {}
	for _, id in order do
		local ingredient = Ingredients.byId[id]
		local name = ingredient and ingredient.name or id
		local count = needed[id]
		local available = (have[id] or 0) >= count
		spans[#spans + 1] = string.format(
			'<font color="%s">%s%s</font>',
			if available then "#FFFFFF" else "#AAAAAA",
			name,
			if count > 1 then " ×" .. count else ""
		)
	end
	return table.concat(spans, "  ·  ")
end

function Picker:_showPreview(row, recipes)
	self.previewRow = row
	self.previewRecipes = recipes
	for i, line in self.previewLines do
		local recipe = recipes[i]
		line.Visible = recipe ~= nil
		if recipe then
			line.Text = Effects.tierName(recipe.tier) .. "   " .. requirements(recipe, self.have)
		end
	end
	local y = 6
	for _, line in self.previewLines do
		if line.Visible then
			local bounds = game:GetService("TextService"):GetTextSize(
				line.Text:gsub("<.->", ""),
				16,
				bodyFont,
				Vector2.new(math.max(110, self.root.AbsoluteSize.X - 74), 1000)
			)
			local h = math.max(30, bounds.Y + 9)
			line.Position = UDim2.fromOffset(10, y)
			line.Size = UDim2.new(1, -20, 0, h)
			y += h
		end
	end
	self.preview.Size = UDim2.new(1, -28, 0, y + 6)
	self.preview.Visible = true
end

function Picker:_hidePreview(row)
	if row and row ~= self.previewRow then
		return
	end
	self.previewRow = nil
	self.previewRecipes = nil
	self.preview.Visible = false
end

function Picker:_bindRow(row, recipes, activate)
	local held = false
	row.MouseEnter:Connect(function()
		if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			self:_showPreview(row, recipes)
		end
	end)
	row.MouseLeave:Connect(function()
		self:_hidePreview(row)
	end)
	row.SelectionGained:Connect(function()
		self:_showPreview(row, recipes)
	end)
	row.SelectionLost:Connect(function()
		self:_hidePreview(row)
	end)
	row.InputBegan:Connect(function(input)
		held = false
		if input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local touch = { input = input, start = input.Position, row = row }
		self.touch = touch
		task.delay(0.42, function()
			if
				self.touch == touch
				and row.Parent
				and self.root.Visible
				and (input.Position - touch.start).Magnitude < 12
			then
				held = true
				self:_showPreview(row, recipes)
			end
		end)
	end)
	row.Activated:Connect(function()
		if not held then
			activate()
		end
	end)
end

function Picker:_row(id, name, description, color, effectId, tier)
	local row = make("TextButton", self.list, {
		Name = id,
		Text = "",
		AutoButtonColor = true,
		BackgroundColor3 = paper,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 52),
		Selectable = true,
		LayoutOrder = self.nextRow,
	})
	self.nextRow += 1
	make("UICorner", row, { CornerRadius = UDim.new(0, 8) })
	skin(row, "Card_Default")
	local badge = make("Frame", row, {
		Name = "PotionColour",
		Size = UDim2.fromOffset(12, 12),
		Position = UDim2.new(0, 12, 0.5, -6),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	})
	make("UICorner", badge, { CornerRadius = UDim.new(1, 0) })
	local x = 32
	if Artwork.icon(Images, effectId) then
		badge.Visible = false
		Artwork.mount(row, {
			assets = Images,
			requestOnly = tier == nil,
			size = UDim2.fromOffset(42, 48),
			position = UDim2.new(0, 26, 0.5, 0),
			data = { typeId = effectId, tier = tier },
		})
		x = 53
	end
	local title = text(
		row,
		"Name",
		name,
		UDim2.new(1, -x - 16, 0, if description then 28 else 52),
		UDim2.fromOffset(x, 0),
		ink,
		titleFont,
		24
	)
	title.TextScaled = true
	make("UITextSizeConstraint", title, { MaxTextSize = 24, MinTextSize = 14 })
	if description then
		local desc = text(
			row,
			"Tier",
			description,
			UDim2.new(1, -x - 16, 0, 20),
			UDim2.fromOffset(x, 27),
			ink,
			bodyFont,
			16
		)
		desc.TextScaled = true
		make("UITextSizeConstraint", desc, { MaxTextSize = 16, MinTextSize = 12 })
	end
	return row
end

local function canMake(recipe, have)
	local need = {}
	for _, step in recipe.steps do
		local id = step.ingredientId
		need[id] = (need[id] or 0) + 1
		if (have[id] or 0) < need[id] then
			return false
		end
	end
	return true
end
local function muted(row)
	row.AutoButtonColor = false
	row.BackgroundColor3 = Color3.fromRGB(176, 173, 170)
	for _, v in row:GetDescendants() do
		if v:IsA("ImageLabel") then
			v.ImageColor3 = Color3.fromRGB(172, 178, 186)
			if v.Name == "PotionType" then
				v.ImageTransparency = 0.5
			end
		elseif v:IsA("TextLabel") then
			v.TextColor3 = Color3.fromRGB(73, 70, 78)
		end
	end
end
function Picker:_draw()
	self.touch = nil
	self:_hidePreview()
	for _, row in self.list:GetChildren() do
		if row:IsA("GuiButton") then
			row:Destroy()
		end
	end
	self.list.CanvasPosition = Vector2.zero
	self.nextRow = 1
	self.back.Visible = self.effect ~= nil
	self.fitHeader()
	self.header.Text = if self.effect then Effects.name(self.effect) else "Potions"
	self.filter.Text = self.onlyReady and "✓ Can brew" or "Can brew"
	self.filter.BackgroundColor3 = self.onlyReady and Color3.fromRGB(53, 103, 78) or leather
	self.empty.Visible = false
	for _, effect in Effects.list do
		if self.effect and self.effect ~= effect.id then
			continue
		end
		local visible = {}
		local any = false
		for _, recipe in recipeGroups[effect.id] or {} do
			if not self.unlocked[recipe.id] then
				continue
			end
			local ready = canMake(recipe, self.have)
			if self.onlyReady and not ready then
				continue
			end
			any = any or ready
			table.insert(visible, recipe)
			if self.effect then
				local description = Effects.rarityName(recipe.tier)
					.. (ready and "" or "  ·  Missing ingredients")
				local row = self:_row(
					recipe.id,
					recipe.name,
					description,
					recipe.color,
					recipe.effect,
					recipe.tier
				)
				if not ready then
					muted(row)
				end
				self:_bindRow(row, { recipe }, function()
					if ready then
						self.onSelect(recipe.id)
					else
						self:_showPreview(row, { recipe })
					end
				end)
			end
		end
		if not self.effect and #visible > 0 then
			local row = self:_row(
				effect.id,
				effect.name,
				if any then nil else "Missing ingredients",
				effect.color,
				effect.id
			)
			if not any then
				muted(row)
			end
			self:_bindRow(row, visible, function()
				self.effect = effect.id
				self:_draw()
			end)
		end
	end
	if not self.guided and not self.onlyReady then
		local missing = false
		for _, entry in Recipes.list do
			if (not self.effect or self.effect == entry.effect) and not self.unlocked[entry.id] then
				missing = true
				break
			end
		end
		if missing then
			local b = make("TextButton", self.list, {
				Name = "FindRecipes",
				Size = UDim2.new(1, 0, 0, 48),
				LayoutOrder = self.nextRow,
				BackgroundColor3 = leather,
				TextColor3 = cream,
				TextSize = 18,
				Font = bodyFont,
				Text = "Learn recipes in Codex  ›",
				BorderSizePixel = 0,
			})
			make("UICorner", b, { CornerRadius = UDim.new(0, 9) })
			b.Activated:Connect(function()
				local target = nil
				if self.effect then
					for _, entry in recipeGroups[self.effect] or {} do
						if not self.unlocked[entry.id] then
							target = entry.id
							break
						end
					end
				end
				require(script.Parent.Parent.Controllers.CodexController).openRecipes(target)
			end)
			self.nextRow += 1
		end
	end
	self.empty.Visible = self.nextRow == 1
	self.empty.Text = if self.onlyReady
		then "No potions ready. Turn off Can brew to see missing ingredients."
		else "Loading recipes…"
end

function Picker.new(playerGui, onSelect, onClose)
	local self = setmetatable(
		{ onSelect = onSelect, effect = nil, unlocked = {}, have = {}, connections = {} },
		Picker
	)
	local screen = make("ScreenGui", playerGui, {
		Name = "BrewingRecipeMenu",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 24,
		Enabled = false,
	})
	self.screen = screen
	make("Frame", screen, {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0.38,
		BackgroundColor3 = Color3.fromRGB(31, 24, 33),
		BorderSizePixel = 0,
		Active = true,
		ZIndex = 1,
	})
	local root = make("Frame", screen, {
		Name = "PotionPicker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -24, 1, -28),
		BackgroundColor3 = leather,
		BorderSizePixel = 0,
		ZIndex = 25,
		Visible = false,
		Active = true,
	})
	self.root = root
	make("UISizeConstraint", root, { MaxSize = Vector2.new(560, 540) })
	make("UICorner", root, { CornerRadius = UDim.new(0, 14) })
	make(
		"UIStroke",
		root,
		{ Color = gold, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }
	)
	if not Skin.backdrop(root, "EnchantedPanelPurple") then
		skin(root, "Panel_Leather")
	end
	local page = make("Frame", root, {
		Name = "Parchment",
		Position = UDim2.fromOffset(9, 53),
		Size = UDim2.new(1, -18, 1, -63),
		BackgroundColor3 = paper,
		BorderSizePixel = 0,
	})
	make("UICorner", page, { CornerRadius = UDim.new(0, 10) })
	if not Skin.backdrop(page, "EnchantedPanelCream") then
		skin(page, "Panel_Parchment")
	end
	for _, right in { false, true } do
		local layer = Art.book[if right then "BrassCorner_TR" else "BrassCorner_TL"]
		make("ImageLabel", root, {
			Name = if right then "BrassCornerRight" else "BrassCornerLeft",
			Image = Art.image(layer.id) or "",
			Size = UDim2.fromOffset(24, 24),
			AnchorPoint = Vector2.new(if right then 1 else 0, 0),
			Position = UDim2.fromScale(if right then 1 else 0, 0),
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
		})
	end

	self.header = text(
		root,
		"Heading",
		"",
		UDim2.new(1, -125, 0, 53),
		UDim2.fromOffset(24, 0),
		cream,
		titleFont,
		30
	)
	local function action(name, glyph, position)
		local b = make("TextButton", root, {
			Name = name,
			Text = "",
			Selectable = true,
			Position = position,
			Size = UDim2.fromOffset(44, 44),
			BackgroundColor3 = leather,
			BorderSizePixel = 0,
			ZIndex = 4,
		})
		make("UICorner", b, { CornerRadius = UDim.new(1, 0) })
		skin(b, "Round_Button")
		local mark = text(
			b,
			"Glyph",
			glyph,
			UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, 0),
			cream,
			bodyFont,
			27
		)
		mark.TextXAlignment = Enum.TextXAlignment.Center
		return b
	end
	self.back = action("PotionTypes", "‹", UDim2.fromOffset(12, 5))
	self.back.Activated:Connect(function()
		self.effect = nil
		self:_draw()
	end)
	local close = action("Close", "×", UDim2.new(1, -53, 0, 5))
	close.Activated:Connect(onClose)

	self.filter = make("TextButton", root, {
		Name = "CanBrew",
		Size = UDim2.fromOffset(112, 46),
		Position = UDim2.new(1, -173, 0, 4),
		TextColor3 = cream,
		Font = bodyFont,
		TextSize = 18,
		ZIndex = 4,
		BackgroundColor3 = leather,
	})
	make("UICorner", self.filter, { CornerRadius = UDim.new(0, 12) })
	make(
		"UIStroke",
		self.filter,
		{ Color = gold, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }
	)
	self.filter.Activated:Connect(function()
		self.onlyReady = not self.onlyReady
		self:_draw()
	end)
	self.fitHeader = function()
		local narrow = root.AbsoluteSize.X < 399
		self.header.Position = UDim2.fromOffset(if self.effect then 60 else 14, 0)
		self.header.Size = UDim2.new(
			1,
			if narrow then (self.effect and -121 or -78) else (self.effect and -240 or -196),
			0,
			53
		)
		self.filter.Position = if narrow then UDim2.fromOffset(12, 54) else UDim2.new(1, -173, 0, 4)
		self.filter.Size = if narrow then UDim2.new(1, -24, 0, 44) else UDim2.fromOffset(112, 46)
		local offset = if narrow then 103 else 53
		page.Position = UDim2.fromOffset(9, offset)
		page.Size = UDim2.new(1, -18, 1, -offset - 10)
	end
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(self.fitHeader)
	self.header.TextScaled = true
	make("UITextSizeConstraint", self.header, { MaxTextSize = 29, MinTextSize = 15 })
	self.empty = text(
		page,
		"Empty",
		"",
		UDim2.new(1, -40, 0, 74),
		UDim2.fromOffset(20, 16),
		ink,
		bodyFont,
		19
	)
	self.empty.TextWrapped = true
	self.empty.TextXAlignment = Enum.TextXAlignment.Center
	local list = make("ScrollingFrame", page, {
		Name = "PotionList",
		Position = UDim2.fromOffset(7, 6),
		Size = UDim2.new(1, -14, 1, -34),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = true,
		ScrollingEnabled = true,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 7,
		ScrollBarImageColor3 = leather,
		VerticalScrollBarInset = Enum.ScrollBarInset.Always,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
	})
	self.list = list
	make("UIListLayout", list, { Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder })
	make("UIPadding", list, { PaddingRight = UDim.new(0, 5), PaddingBottom = UDim.new(0, 6) })
	self.status = text(
		page,
		"Status",
		"",
		UDim2.new(1, -16, 0, 26),
		UDim2.new(0, 8, 1, -27),
		ink,
		bodyFont,
		15
	)
	self.status.TextXAlignment = Enum.TextXAlignment.Center
	self.status.TextScaled = true
	make("UITextSizeConstraint", self.status, { MaxTextSize = 15, MinTextSize = 12 })

	local preview = make("Frame", page, {
		Name = "IngredientPreview",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 14, 1, -31),
		Size = UDim2.new(1, -28, 0, 80),
		BackgroundColor3 = leather,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	})
	self.preview = preview
	make("UICorner", preview, { CornerRadius = UDim.new(0, 10) })
	make("UIStroke", preview, { Color = gold, Thickness = 1 })
	self.previewLines = {}
	for i = 1, 3 do
		local line = text(
			preview,
			"Tier" .. i,
			"",
			UDim2.new(1, -20, 0, 34),
			UDim2.fromOffset(10, 6 + (i - 1) * 34),
			cream,
			bodyFont,
			16
		)
		line.RichText = true
		line.TextWrapped = true
		line.TextTruncate = Enum.TextTruncate.None
		self.previewLines[i] = line
	end

	table.insert(
		self.connections,
		UserInputService.InputChanged:Connect(function(input)
			local touch = self.touch
			if
				touch
				and touch.input == input
				and (input.Position - touch.start).Magnitude >= 12
			then
				self.touch = nil
				self:_hidePreview(touch.row)
			end
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(input)
			local touch = self.touch
			if touch and touch.input == input then
				self.touch = nil
				self:_hidePreview(touch.row)
			end
		end)
	)
	self:_draw()
	return self
end

function Picker:render(visible, stock, hint, unlocked, guided)
	self.guided = guided
	self.filter.Visible = not guided
	local wasVisible = self.root.Visible
	self.root.Visible = visible
	self.screen.Enabled = visible
	if not visible then
		self.touch = nil
		self:_hidePreview()
		return
	end
	self.unlocked = unlocked or {}
	local signature = {}
	table.clear(self.have)
	for _, entry in stock do
		self.have[entry.id] = entry.count
		table.insert(signature, entry.id .. ":" .. entry.count)
	end
	for _, r in Recipes.list do
		if self.unlocked[r.id] then
			table.insert(signature, r.id)
		end
	end
	local key = table.concat(signature, ",")
	if not wasVisible then
		self.effect = nil
	end
	if not wasVisible or key ~= self.key then
		self.key = key
		self:_draw()
	end
	if self.previewRow then
		self:_showPreview(self.previewRow, self.previewRecipes)
	end
	self.status.Text = if guided
		then "Choose Healing, then Healing I"
		elseif hint ~= "Interact with the cauldron to choose a potion" then hint
		elseif
			UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then "Hold a potion to see ingredients"
		else "Hover over a potion to see ingredients"
end

function Picker:destroy()
	for _, connection in self.connections do
		connection:Disconnect()
	end
	self.screen:Destroy()
end

return Picker
