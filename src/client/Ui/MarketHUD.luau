local RS = game:GetService("ReplicatedStorage")
local Tween = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Art = require(RS.Shared.Ui.EnchantedImageIds)
local Feedback = require(script.Parent.Feedback)
local off = UDim2.fromOffset
local function make(kind, parent, name, x, y, w, h, z)
	local o = Instance.new(kind)
	o.Name = name
	o.Position = off(x, y)
	o.Size = off(w, h)
	o.BackgroundTransparency = 1
	o.BorderSizePixel = 0
	o.ZIndex = z or 1
	o.Parent = parent
	return o
end
local function img(p, k, x, y, w, h, z)
	local o = make("ImageLabel", p, k, x, y, w, h, z)
	o.Image = Art[k] or ""
	return o
end
local function label(p, n, x, y, w, h, size, dark)
	local t = make("TextLabel", p, n, x, y, w, h, 6)
	t.Font = Enum.Font.FredokaOne
	t.TextSize = size
	t.TextColor3 = dark and Color3.fromRGB(62, 36, 78) or Color3.fromRGB(255, 242, 199)
	t.TextStrokeTransparency = dark and 1 or 0.65
	t.Text = ""
	return t
end
local function panel(p, x, y, w, h)
	local b = img(p, "PanelPurple", x, y, w, h)
	b.ScaleType = Enum.ScaleType.Slice
	b.SliceCenter = Rect.new(36, 36, 252, 252)
	b.SliceScale = 0.4
	return b
end
local function button(p, n, x, y, w, h, fn)
	local b = make("TextButton", p, n, x, y, w, h, 8)
	b.Text = ""
	b.Activated:Connect(function()
		Feedback.play("UIButton")
		fn()
	end)
	return b
end
local function scale(p)
	local s = Instance.new("UIScale")
	s.Parent = p
	return s
end
local function scroll(p, n, x, y, w, h)
	local s = make("ScrollingFrame", p, n, x, y, w, h, 3)
	s.ScrollBarThickness = 3
	s.ScrollBarImageColor3 = Color3.fromRGB(255, 210, 111)
	s.CanvasSize = off(0, 0)
	s.ClipsDescendants = true
	return s
end
return {
	new = function(gui, shuffle)
		local pg = game.Players.LocalPlayer:WaitForChild("PlayerGui")
		local clock = make("Frame", gui, "MarketClock", 0, 0, 350, 161)
		clock.AnchorPoint = Vector2.new(1, 0)
		clock.Position = UDim2.new(1, -4, 0, 1)
		local cs = scale(clock)
		local strip = scroll(clock, "Satchel", 229, 149, 88, 282)
		strip.ScrollingDirection = Enum.ScrollingDirection.Y
		local cap = img(clock, "HeldSlotCap", 229, 431, 88, 24)
		local cap2 = cap:Clone()
		cap2.Parent = clock
		cap2.Visible = false
		img(clock, "ClockFaceHeldJoined", 196, 0, 154, 161, 5)
		for i, k in { "Morning", "Lunch", "Afternoon", "Night" } do
			local a = (i - 1) * math.pi / 2
			img(clock, k, 257 + 43 * math.sin(a), 61 - 43 * math.cos(a), 32, 32, 6)
		end
		local hand = img(clock, "ClockHand", 196, 0, 154, 154, 7)
		img(clock, "BannerBase", 12, 37, 220, 118, 1)
		img(clock, "FocusInset", 22, 78, 198, 66, 2)
		img(clock, "GoldButton", 38, 32, 130, 41, 3)
		img(clock, "Coin", 43, 36, 33, 33, 4)
		local money = label(clock, "Coins", 76, 32, 84, 41, 19, true)
		local time = label(clock, "Time", 30, 83, 165, 30, 25, false)
		local period = label(clock, "Period", 30, 111, 165, 23, 18, false)
		local function tickClock()
			local hour = RS:GetAttribute("MarketHour") or 8
			local minutes = math.floor(hour * 60) % 1440
			time.Text = string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
			local phase = hour < 6 and "Night"
				or hour < 12 and "Morning"
				or hour < 18 and "Afternoon"
				or "Night"
			period.Text = "Day " .. tostring(RS:GetAttribute("DayNumber") or 1) .. " · " .. phase
			local angle = (hour - 6) * 15
			local delta = (angle - hand.Rotation + 180) % 360 - 180
			if math.abs(delta) > 5 then
				hand.Rotation = angle
			else
				Tween:Create(
					hand,
					TweenInfo.new(0.98, Enum.EasingStyle.Linear),
					{ Rotation = hand.Rotation + delta }
				):Play()
			end
		end
		RS:GetAttributeChangedSignal("MarketHour"):Connect(tickClock)
		tickClock()
		for t, maxSize in { [money] = 20, [period] = 18 } do
			local con = Instance.new("UITextSizeConstraint")
			con.MaxTextSize = maxSize
			con.Parent = t
		end
		local function gold()
			money.Text = tostring(math.floor(pg:GetAttribute("MarketCoins") or 0))
		end
		pg:GetAttributeChangedSignal("MarketCoins"):Connect(gold)
		gold()
		local level = make("Frame", gui, "CampLevel", 0, 0, 214, 72)
		level.AnchorPoint = Vector2.new(0, 1)
		level.Position = UDim2.new(0, 4, 1, -2)
		local ls = scale(level)
		panel(level, 24, 6, 190, 60)
		img(level, "LevelShield", 0, 0, 62, 72, 3)
		local number = label(level, "Level", 1, 0, 60, 68, 26)
		local title = label(level, "Camp", 58, 10, 145, 26, 17)
		img(level, "ProgressTrack", 64, 37, 136, 18, 3)
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = 17
		limit.Parent = title
		local clip = make("Frame", level, "Progress", 68, 40, 0, 12, 4)
		clip.ClipsDescendants = true
		img(clip, "FillGold", 0, 0, 128, 12)
		local menu = make("Frame", gui, "Menu", 6, 60, 60, 60, 9)
		local ms = scale(menu)
		local drawer = make("Frame", menu, "Drawer", 32, 0, 0, 62)
		drawer.ClipsDescendants = true
		local base = panel(drawer, 0, 1, 244, 60)
		local row = scroll(base, "Shortcuts", 30, 3, 206, 54)
		row.ScrollingDirection = Enum.ScrollingDirection.X
		row.CanvasSize = off(204, 0)
		local open = false
		local popup = panel(menu, 0, 64, 292, 120)
		popup.Name = "Preferences"
		local dyes = scroll(popup, "RobeColours", 8, 112, 276, 134)
		dyes.ScrollingDirection = Enum.ScrollingDirection.Y
		dyes.CanvasSize = off(0, 132)
		local moveRemote = require(RS.Shared.Net).waitFor("MoveAction")
		local wearer = game.Players.LocalPlayer
		local shades = {
			Ruby = "CF3451",
			Tangerine = "EF742B",
			Honey = "F4C733",
			Jade = "27A676",
			Azure = "3385D6",
			Violet = "8652CB",
		}
		label(dyes, "Title", 4, 0, 250, 26, 16).Text = "Apprentice robe"
		for i, name in { "Ruby", "Tangerine", "Honey", "Jade", "Azure", "Violet" } do
			local swatch = button(
				dyes,
				name,
				(i - 1) % 3 * 90 + 2,
				29 + math.floor((i - 1) / 3) * 50,
				84,
				45,
				function()
					moveRemote:FireServer("robe", name)
				end
			)
			swatch.BackgroundTransparency = 0
			swatch.BackgroundColor3 = Color3.fromHex(shades[name])
			Instance.new("UICorner", swatch).CornerRadius = UDim.new(0, 11)
			local edge = Instance.new("UIStroke")
			edge.Parent = swatch
			edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			edge.Thickness = 2
			edge.Color = Color3.fromRGB(255, 225, 139)
			local caption = label(swatch, "Name", 0, 0, 84, 45, 15)
			local function syncDye()
				edge.Enabled = wearer:GetAttribute("RobeColour") == name
				caption.Text = (edge.Enabled and "✓ " or "") .. name
				caption.TextScaled = true
			end
			Instance.new("UITextSizeConstraint", caption).MaxTextSize = 15
			wearer:GetAttributeChangedSignal("RobeColour"):Connect(syncDye)
			syncDye()
		end
		popup.Visible = false
		local mode = ""
		local player = game.Players.LocalPlayer
		local tester = game:GetService("RunService"):IsStudio()
			or (game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId)
		local keys = { "Book", "Bag", "Settings" }
		local maxWidth = 244
		local shop = panel(menu, 0, 64, 306, 233)
		shop.Name = "FittingRoom"
		shop.Visible = false
		if tester then
			table.insert(keys, 2, "Shop")
			maxWidth = 312
			row.CanvasSize = off(272, 0)
			local move = require(RS.Shared.Net).waitFor("MoveAction")
			local shopTitle = label(shop, "Title", 8, 7, 243, 28, 18)
			shopTitle.Text = "Test shop  ·  This session"
			local list = scroll(shop, "Styles", 10, 38, 286, 182)
			list.ScrollingDirection = Enum.ScrollingDirection.Y
			list.CanvasSize = off(0, 390)
			for i, group in
				{
					{ "Brooms", "Classic", "Celestial", "Ember", "Herbalist" },
					{
						"Camp layouts",
						"Starter",
						"Established",
						"Master",
						"Auto",
						"Celestial",
						"Ember",
						"Herbalist",
					},
				}
			do
				local y = (i - 1) * 139
				label(list, "Group", 0, y, 280, 26, 16).Text = group[1]
				for j = 2, #group do
					local name = group[j]
					local choice = button(
						list,
						name,
						((j - 2) % 2) * 140,
						y + 26 + math.floor((j - 2) / 2) * 54,
						138,
						52,
						function()
							move:FireServer(i == 1 and "fitBroom" or "fitCamp", name)
						end
					)
					local bg = img(choice, "GoldButton", 2, 2, 134, 48)
					local caption = label(choice, "Style", 0, 0, 138, 52, 17, true)
					local attr = i == 1 and "BroomStyle" or "PreviewCamp"
					local function mark()
						local current = player:GetAttribute(attr)
							or (i == 1 and "Classic" or "Auto")
						bg.ImageColor3 = current == name and Color3.fromRGB(156, 255, 163)
							or Color3.new(1, 1, 1)
						caption.Text = (current == name and "✓ " or "") .. name
					end
					player:GetAttributeChangedSignal(attr):Connect(mark)
					mark()
				end
			end
		end
		table.insert(keys, 2, "Cloak")
		maxWidth += 68
		row.CanvasSize = off(#keys * 68, 0)
		local cloakDyes = panel(menu, 0, 64, 300, 186)
		cloakDyes.Name = "CloakDyes"
		cloakDyes.Visible = false
		local colours = {
			Ruby = Color3.fromHex("CF3451"),
			Tangerine = Color3.fromHex("EF742B"),
			Honey = Color3.fromHex("F4C733"),
			Jade = Color3.fromHex("27A676"),
			Azure = Color3.fromHex("3385D6"),
			Violet = Color3.fromHex("8652CB"),
		}
		for i, v in { "Ruby", "Tangerine", "Honey", "Jade", "Azure", "Violet", "Starstill" } do
			local final = i == 7
			local w = final and 282 or 92
			local b = button(
				cloakDyes,
				v,
				9 + ((i - 1) % 3) * 94,
				9 + math.floor((i - 1) / 3) * 56,
				w,
				54,
				function()
					-- The six dyes go through the robe service (the older
					-- CloakChoice script is switched off). Starstill has no look yet.
					if v ~= "Starstill" then
						moveRemote:FireServer("robe", v)
					end
				end
			)
			local bg = img(b, "GoldButton", 1, 1, w - 2, 52)
			bg.ImageColor3 = colours[v] or Color3.new(1, 1, 1)
			local choiceTitle = label(b, "Choice", 0, 0, w, 54, 15)
			choiceTitle.TextColor3 = Color3.new(1, 1, 1)
			choiceTitle.TextStrokeTransparency = 0.1
			local function mark()
				local locked = final and player:GetAttribute("StarstillUnlocked") ~= true
				choiceTitle.Text = (player:GetAttribute("RobeColour") == v and "V " or "")
					.. v
					.. (locked and "  �  Locked" or "")
				bg.ImageTransparency = locked and 0.65 or 0
			end
			player:GetAttributeChangedSignal("RobeColour"):Connect(mark)
			player:GetAttributeChangedSignal("StarstillUnlocked"):Connect(mark)
			mark()
		end
		local function expand(on)
			cloakDyes.Visible = false
			shop.Visible = false
			open = on
			clock.Visible = not pg:GetAttribute("ActiveBrew")
				and not (on and gui.AbsoluteSize.X < 620)
			gui.DisplayOrder = on and 19 or 9
			popup.Visible = false
			mode = ""
			Tween:Create(
				drawer,
				TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = off(on and (drawer:GetAttribute("Width") or 244) or 0, 62) }
			):Play()
		end
		local main = button(menu, "Main", 0, 0, 62, 62, function()
			expand(not open)
		end)
		img(main, "UtilityEmblem", 0, 0, 62, 62)

		local function addClose(parent)
			local b = button(parent, "Close", 0, 0, 46, 44, function()
				expand(false)
			end)
			b.Position = UDim2.new(1, -49, 0, 2)
			label(b, "Cross", 0, 0, 46, 44, 26).Text = "×"
		end
		addClose(popup)
		addClose(shop)
		local count = 0
		local capacity = 3
		local function option(i)
			local b = button(popup, "Option" .. i, 8, 8 + (i - 1) * 52, 208, 50, function() end)
			return b, label(b, "Label", 0, 0, 208, 46, 18)
		end
		local first, a = option(1)
		local second, b = option(2)
		local function refresh()
			cloakDyes.Visible = mode == "Settings"
			local height = math.min(252, (gui.AbsoluteSize.Y - 68) / ms.Scale - 68)
			popup.Size = off(292, mode == "Settings" and math.max(158, height) or 118)
			cloakDyes.Size = off(276, math.max(38, height - 120))
			if mode == "Bag" then
				a.Text = "Satchel  " .. count .. " / " .. capacity
				b.Text = count > 1 and "Shuffle potions" or "Close"
			else
				a.Text = Feedback.soundEnabled() and "Sound   On" or "Sound   Off"
				b.Text = Feedback.vibrationEnabled() and "Vibration   On" or "Vibration   Off"
			end
		end
		first.Activated:Connect(function()
			if mode == "Settings" then
				Feedback.setSound(not Feedback.soundEnabled())
				refresh()
			end
		end)
		second.Activated:Connect(function()
			if mode == "Settings" then
				Feedback.setVibration(not Feedback.vibrationEnabled())
				refresh()
			elseif count > 1 then
				shuffle()
				strip.CanvasPosition = Vector2.zero
			else
				expand(false)
			end
		end)
		for i, key in keys do
			local btn = button(row, key, (i - 1) * 68, 0, 66, 51, function()
				if key == "Book" then
					expand(false)
					require(script.Parent.Parent.Controllers.CodexController).toggle()
					return
				end
				mode = mode == key and "" or key
				popup.Visible = mode ~= "" and mode ~= "Shop" and mode ~= "Cloak"
				cloakDyes.Visible = mode == "Cloak"
				shop.Visible = mode == "Shop"
				refresh()
			end)
			if Art.NavNormal and Art.NavNormal ~= "" then
				local backing = img(btn, "NavNormal", 7, 0, 52, 51, 1)
				btn.MouseButton1Down:Connect(function()
					if Art.NavPressed and Art.NavPressed ~= "" then
						backing.Image = Art.NavPressed
					end
				end)
				local function reset()
					backing.Image = Art.NavNormal
				end
				btn.MouseButton1Up:Connect(reset)
				btn.MouseLeave:Connect(reset)
			end
			local keyArt = Art["Glyph" .. key]
			if key == "Shop" or key == "Cloak" then
				label(btn, key, 0, 0, 66, 51, 17).Text = key
			elseif keyArt and keyArt ~= "" then
				img(btn, "Glyph" .. key, 16, 8, 34, 34, 3)
			else
				img(btn, "Icon" .. key, 12, 5, 42, 42, 3)
			end
		end
		local function resize()
			local w, h = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
			if h < 1 then
				return
			end
			ls.Scale = math.clamp(math.min(w / 530, h / 695), 0.65, 1.02)
			ms.Scale = math.max(
				0.52,
				math.min(
					(w - 12) / 306,
					(h - 68) / 228,
					math.clamp(math.min(w / 800, h / 530), 0.9, 1.06)
				)
			)
			local width = math.clamp(w / ms.Scale - 95, 146, maxWidth)
			base.Size = off(width, 60)
			row.Size = off(width - 38, 54)
			drawer:SetAttribute("Width", width)
			if open then
				drawer.Size = off(width, 62)
			end
			refresh()
			local sh = math.clamp((h - 68) / ms.Scale - 68, 108, 330)
			shop.Size = off(306, sh)
			if tester then
				shop.Styles.Size = off(286, sh - 51)
			end
			local portrait = w < h
			local columns = capacity >= 4 and 2 or 1
			local rows = math.max(1, math.ceil(capacity / columns))
			local y = (w < 505 and 55 or 3)
			local avail = math.max(120, h - y - (portrait and 258 or 72 * ls.Scale + 14))
			cs.Scale = math.min((w - 12) / 350, avail / 271, math.clamp(h / 735, 0.55, 0.88))
			if w >= 505 then
				cs.Scale = math.min(cs.Scale, (w - 248) / 350)
			end
			clock.Position = UDim2.new(1, -4, 0, y)
			local visibleRows = math.clamp(math.floor((avail / cs.Scale - 177) / 94), 1, rows)
			local x = columns == 2 and 173 or 229
			strip.Position = off(x, 149)
			strip.Size = off(88 * columns, visibleRows * 94 + 4)
			strip.CanvasSize = off(0, rows * 94 + 4)
			strip.ScrollBarThickness = visibleRows < rows and 5 or 0
			cap.Position = off(x, 149 + visibleRows * 94)
			cap2.Visible = columns == 2
			cap2.Position = off(x + 88, 153 + visibleRows * 94)
			-- Bottom-left, clear of the touch thumbstick.
			local touch = UserInputService.TouchEnabled
			local leftPad = if touch and not portrait then math.clamp(w * 0.18, 120, 200) else 5
			level.Position = UDim2.new(0, leftPad, 1, if touch and portrait then -126 else -5)
			title.TextScaled = true
			money.TextScaled = true
			period.TextScaled = true
			menu:SetAttribute("Narrow", portrait)
			clock.Visible = not pg:GetAttribute("ActiveBrew") and not (open and w < 620)
		end
		gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
		task.defer(resize)
		local function sync()
			local visible = not pg:GetAttribute("ActiveBrew")
			menu.Visible = visible
			level.Visible = visible
			clock.Visible = visible and not (open and gui.AbsoluteSize.X < 620)
			if not visible then
				expand(false)
			end
		end
		pg:GetAttributeChangedSignal("ActiveBrew"):Connect(sync)
		sync()
		local Rules = require(RS.Shared.Upgrades.UpgradeRules)
		local function refreshXP()
			local lv, _, earned, needed = Rules.progress(player:GetAttribute("AlchemyXP") or 0, nil)
			local points = player:GetAttribute("SkillPoints") or 0
			number.Text = tostring(lv)
			title.Text = if points > 0
				then `Skills  ·  {points} pt{if points == 1 then "" else "s"}`
				elseif needed == 0 then "Master"
				else `{earned} / {needed} XP`
			clip.Size = off(if needed == 0 then 128 else math.round(128 * earned / needed), 12)
		end
		player:GetAttributeChangedSignal("AlchemyXP"):Connect(refreshXP)
		player:GetAttributeChangedSignal("SkillPoints"):Connect(refreshXP)
		refreshXP()
		local skillsButton = button(level, "OpenSkills", 0, 0, 214, 72, function()
			expand(false)
			require(script.Parent.Parent.Controllers.CodexController).openSkills()
		end)
		skillsButton.ZIndex = 10
		local api = { strip = strip }
		function api:update(snap)
			capacity = snap.capacity
			count = #snap.satchel
			refresh()
			resize()
		end
		return api
	end,
}
