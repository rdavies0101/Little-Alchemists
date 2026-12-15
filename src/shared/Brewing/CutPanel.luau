local input = game:GetService("UserInputService")
local Trace = require(script.Parent.CutTrace)
local Visuals = require(script.Parent.ChopVisuals)
local Panel = {}
Panel.__index = Panel
local cream = Color3.fromRGB(255, 237, 188)
local gold = Color3.fromRGB(240, 184, 89)
local plum = Color3.fromRGB(55, 33, 73)
local function frame(kind, parent, name, pos, size, color)
	local f = Instance.new(kind)
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end
local function rounded(f, r, border)
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, r)
	if border then
		local s = Instance.new("UIStroke")
		s.Parent = f
		s.Color = gold
		s.Thickness = 2
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end
end
local function label(root, name, y)
	local l =
		frame("TextLabel", root, name, UDim2.fromScale(0.5, y), UDim2.fromScale(0.98, 0.088), plum)
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = cream
	l.TextScaled = true
	Instance.new("UITextSizeConstraint", l).MaxTextSize = 19
	rounded(l, 12, true)
	return l
end
function Panel.new(gui, send, back)
	return setmetatable({ gui = gui, send = send, back = back }, Panel)
end
function Panel:hide()
	local r = self.round
	if not r or r.closing then
		return
	end
	self.round = nil
	for _, c in r.links do
		c:Disconnect()
	end
	r.v:Destroy()
	r.screen:Destroy()
end
function Panel:show(snap)
	local key = snap.chopPattern
	local start = snap.chopStart
	local r = self.round
	if r and r.start == start then
		r.results = snap.chopResults
		return
	end
	if r and r.closing then
		return
	end
	self:hide()
	r = { start = start, results = snap.chopResults, links = {} }
	self.round = r
	local screen = Instance.new("ScreenGui")
	r.screen = screen
	screen.Name = "PhysicalChopping"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 51
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screen.Parent = self.gui.Parent
	local bg =
		frame("Frame", screen, "Shade", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1), plum)
	bg.BackgroundTransparency = 0.42
	bg.Active = true
	local board = frame(
		"ViewportFrame",
		bg,
		"MapleBoard",
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromOffset(300, 300),
		Color3.fromRGB(173, 104, 57)
	)
	rounded(board, 18, true)
	board.Ambient = Color3.fromRGB(175, 161, 157)
	board.LightColor = Color3.fromRGB(255, 238, 212)
	board.LightDirection = Vector3.new(0.45, -1, 0.3)
	local cam = Instance.new("Camera")
	cam.Parent = board
	cam.CFrame = Visuals.CameraCFrame(CFrame.identity, Trace.height)
	cam.FieldOfView = math.deg(2 * math.atan(Trace.width / (2 * Trace.height)))
	board.CurrentCamera = cam
	for i = -2, 2 do
		local plank = Instance.new("Part")
		plank.Size = Vector3.new(0.787, 0.1, 4.1)
		plank.CFrame = CFrame.new(i * 0.79, -0.05, 0)
		plank.Color = if i % 2 == 0
			then Color3.fromRGB(195, 135, 82)
			else Color3.fromRGB(183, 120, 69)
		plank.Anchored = true
		plank.Parent = board
	end
	local layer = frame("Frame", bg, "Paths", board.Position, board.Size, plum)
	layer.BackgroundTransparency = 1
	layer.ZIndex = 2
	layer.Active = true
	local exit = frame(
		"TextButton",
		layer,
		"Back",
		UDim2.fromScale(0.93, 0.072),
		UDim2.fromScale(0.118, 0.118),
		plum
	)
	exit.Text = "×"
	exit.TextScaled = true
	exit.TextColor3 = cream
	exit.Font = Enum.Font.GothamBold
	exit.ZIndex = 12
	rounded(exit, 24, true)
	exit.Activated:Connect(self.back)
	local title = label(layer, "Instruction", -0.061)
	local status = label(layer, "Feedback", 1.061)
	local ink =
		frame("Frame", layer, "Swipe", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1), plum)
	ink.BackgroundTransparency = 1
	ink.ZIndex = 9
	local v = Visuals.new(
		key,
		script.Parent.CutMeshes:WaitForChild(key),
		CFrame.identity,
		board,
		layer,
		cam
	)
	r.v = v
	local function connect(event, fn)
		table.insert(r.links, event:Connect(fn))
	end
	local function redraw()
		local w = math.floor(math.min(bg.AbsoluteSize.X * 0.94, bg.AbsoluteSize.Y * 0.79, 520))
		board.Size = UDim2.fromOffset(w, w)
		layer.Size = board.Size
		v:_redrawScars()
		if r.ready then
			v:HideGuides()
			v:_draw(v.guide, v.step + 1, false)
		end
	end
	redraw()
	connect(bg:GetPropertyChangedSignal("AbsoluteSize"), redraw)
	local function prompt()
		if self.round ~= r then
			return
		end
		local i = v.step + 1
		local s = v.data.steps[i]
		if not s then
			return
		end
		title.Text = key .. "   •   " .. i .. " / " .. #v.data.steps .. "   " .. s.action
		v:HideGuides()
		v:_draw(v.guide, i, false)
		r.ready = true
	end
	status.Text = "Swipe along the gold line"
	prompt()
	local function point(obj)
		return (Vector2.new(obj.Position.X, obj.Position.Y) - layer.AbsolutePosition)
			/ layer.AbsoluteSize.X
	end
	local mouse = Enum.UserInputType.MouseButton1
	connect(layer.InputBegan, function(obj)
		if
			not r.ready
			or r.pointer
			or (obj.UserInputType ~= mouse and obj.UserInputType ~= Enum.UserInputType.Touch)
		then
			return
		end
		r.pointer = obj
		r.points = { point(obj) }
	end)
	local function add(obj)
		local p = point(obj)
		local a = r.points[#r.points]
		local d = (p - a) * layer.AbsoluteSize.X
		if d.Magnitude < 1.5 then
			return
		end
		if #r.points >= 96 then
			for i = 94, 2, -2 do
				table.remove(r.points, i)
			end
		end
		table.insert(r.points, p)
		local mid = (a + p) * 0.5
		local line = frame(
			"Frame",
			ink,
			"Stroke",
			UDim2.fromScale(mid.X, mid.Y),
			UDim2.fromOffset(d.Magnitude + 2, 5),
			cream
		)
		line.Rotation = math.deg(math.atan2(d.Y, d.X))
		rounded(line, 4)
	end
	connect(input.InputChanged, function(obj)
		if
			r.pointer
			and (
				obj == r.pointer
				or (
					r.pointer.UserInputType == mouse
					and obj.UserInputType == Enum.UserInputType.MouseMovement
				)
			)
		then
			add(obj)
		end
	end)
	connect(input.InputEnded, function(obj)
		if obj ~= r.pointer then
			return
		end
		add(obj)
		r.pointer = nil
		ink:ClearAllChildren()
		local i = v.step + 1
		local grade = Trace.grade(key, i, r.points)
		if not grade then
			status.Text = "Drag across the line to cut"
			return
		end
		r.ready = false
		self.send({ start = start, index = i, points = r.points }, grade)
		status.Text = if grade == "miss"
			then "Miss • keep going"
			else string.upper(grade:sub(1, 1)) .. grade:sub(2) .. "!"
		local _, phase = v:ApplyCut(i)
		if not phase then
			r.closing = true
			task.delay(0.38, function()
				if self.round == r then
					r.closing = false
					self:hide()
				end
			end)
		end
		task.delay(0.33, function()
			if self.round ~= r then
				return
			end
			if phase and phase ~= v.phase then
				v:SetPhase(phase, 0.25)
			end
			if self.round == r then
				prompt()
			end
		end)
	end)
end
return Panel
