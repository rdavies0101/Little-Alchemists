--!strict
-- Crushing at the mortar: hold and drag the pestle along a pattern (spiral in
-- to the centre, zigzag, ...). Unlike stirring, speed doesn't matter: the
-- pestle only moves forward while your finger stays on the line, and the
-- closer you keep to it the better the grade. Leaving the line wobbles the
-- pestle and costs accuracy.
--
-- Reports go to the server as { d = fraction of the path covered, a = accuracy
-- of that stretch 0-1 }; the server caps the pace and keeps the score.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)

local Feedback = require(script.Parent.Parent.Ui.Feedback)
local Skin = require(script.Parent.Parent.Ui.Skin)

export type Report = { d: number, a: number }

local COLORS = {
	bowl = Color3.fromRGB(96, 88, 92),
	bowlEdge = Color3.fromRGB(200, 155, 83),
	todo = Color3.fromRGB(251, 231, 192),
	done = Color3.fromRGB(255, 214, 92),
	pestle = Color3.fromRGB(255, 248, 232),
	off = Color3.fromRGB(235, 96, 80),
	white = Color3.fromRGB(255, 248, 232),
}
local DOT_SPACING = 8
-- Dots overlap into a thick ribbon so the path is easy to see on a phone.
local DOT, DOT_DONE = 12, 15
local PESTLE = 56
local REPORT_INTERVAL = 0.15

local CrushPad = {}

-- Start crushing. layer: the HUD's full-screen gesture layer; scales: the
-- HUD's UIScale list. Returns a stop function.
function CrushPad.start(
	layer: Frame,
	scales: { UIScale },
	patternId: string,
	onReport: (Report) -> (),
	controlScale: number?,
	onMotion: ((boolean, boolean, number) -> ())?
): () -> ()
	local tune = Config.Prep
	local size = tune.CrushPadSize
	local half = size / 2
	local control = controlScale or 1
	local onLine = tune.CrushOnLine * control
	local tolerance = tune.CrushTolerance * control
	local connections: { RBXScriptConnection } = {}

	-- Path in pad pixels, with the distance along it at each point.
	local points: { Vector2 } = {}
	local along: { number } = {}
	for i, p in PrepRules.crushPath(patternId) do
		points[i] = Vector2.new(half + p.X * half * 0.92, half + p.Y * half * 0.92)
		along[i] = if i == 1 then 0 else along[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	local total = along[#along]

	local function pointAt(s: number): Vector2
		s = math.clamp(s, 0, total)
		for i = 2, #points do
			if along[i] >= s then
				local seg = along[i] - along[i - 1]
				local f = if seg > 0 then (s - along[i - 1]) / seg else 0
				return points[i - 1]:Lerp(points[i], f)
			end
		end
		return points[#points]
	end

	-- Closest point on the path to `p` between distances lo and hi.
	local function closest(p: Vector2, lo: number, hi: number): (number, number)
		local bestS, bestD = lo, math.huge
		for i = 2, #points do
			if along[i] >= lo and along[i - 1] <= hi then
				local a, b = points[i - 1], points[i]
				local ab = b - a
				local len2 = ab:Dot(ab)
				local f = if len2 > 0 then math.clamp((p - a):Dot(ab) / len2, 0, 1) else 0
				local s = math.clamp(along[i - 1] + f * (along[i] - along[i - 1]), lo, hi)
				local d = (pointAt(s) - p).Magnitude
				if d < bestD then
					bestS, bestD = s, d
				end
			end
		end
		return bestS, bestD
	end

	-- UI: the mortar bowl, the dotted line, the pestle.
	local root = Instance.new("Frame")
	root.Name = "CrushPad"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(size, size)
	root.BackgroundColor3 = COLORS.bowl
	root.BackgroundTransparency = 0.35
	root.BorderSizePixel = 0
	root.Parent = layer
	local scale = Instance.new("UIScale")
	scale.Parent = root
	-- Match the HUD's current scale and follow it.
	local reference = scales[1]
	if reference then
		scale.Scale = reference.Scale
		table.insert(
			connections,
			reference:GetPropertyChangedSignal("Scale"):Connect(function()
				scale.Scale = reference.Scale
			end)
		)
	end
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = root
	local edge = Instance.new("UIStroke")
	edge.Color = COLORS.bowlEdge
	edge.Thickness = 4
	edge.Parent = root
	Skin.backdrop(root, "LA_Crush_Mortar")

	local dots: { { frame: Frame, s: number } } = {}
	local count = math.max(2, math.floor(total / DOT_SPACING))
	for i = 0, count do
		local s = total * i / count
		local p = pointAt(s)
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromOffset(p.X, p.Y)
		dot.Size = UDim2.fromOffset(DOT * control, DOT * control)
		dot.BackgroundColor3 = COLORS.todo
		dot.BackgroundTransparency = 0.25
		dot.BorderSizePixel = 0
		dot.Parent = root
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = dot
		Skin.tintedFill(dot, "LA_Crush_RibbonDot")
		table.insert(dots, { frame = dot, s = s })
	end
	-- Finish flag at the end of the line.
	local finish = Instance.new("Frame")
	finish.AnchorPoint = Vector2.new(0.5, 0.5)
	finish.Position = UDim2.fromOffset(points[#points].X, points[#points].Y)
	finish.Size = UDim2.fromOffset(18, 18)
	finish.BackgroundColor3 = COLORS.done
	finish.BorderSizePixel = 0
	finish.Parent = root
	local finishCorner = Instance.new("UICorner")
	finishCorner.CornerRadius = UDim.new(0.5, 0)
	finishCorner.Parent = finish
	if Skin.backdrop(finish, "LA_Crush_FinishMarker") then
		finish.Size = UDim2.fromOffset(26, 26)
	end

	local pestle = Instance.new("Frame")
	pestle.Name = "Pestle"
	pestle.AnchorPoint = Vector2.new(0.5, 0.5)
	pestle.Size = UDim2.fromOffset(PESTLE, PESTLE)
	pestle.BackgroundColor3 = COLORS.pestle
	pestle.BackgroundTransparency = 0.1
	pestle.BorderSizePixel = 0
	pestle.ZIndex = 3
	pestle.Parent = root
	local pestleCorner = Instance.new("UICorner")
	pestleCorner.CornerRadius = UDim.new(0.5, 0)
	pestleCorner.Parent = pestle
	local pestleRing = Instance.new("UIStroke")
	pestleRing.Color = COLORS.bowlEdge
	pestleRing.Thickness = 3
	pestleRing.Parent = pestle
	local pestleArt = Skin.backdrop(pestle, "LA_Crush_Pestle")

	local caption = Instance.new("TextLabel")
	caption.AnchorPoint = Vector2.new(0.5, 0)
	caption.Position = UDim2.new(0.5, 0, 1, 8)
	caption.Size = UDim2.fromOffset(320, 28)
	caption.BackgroundTransparency = 1
	caption.Font = Enum.Font.FredokaOne
	caption.TextSize = 20
	caption.TextColor3 = COLORS.white
	caption.TextStrokeTransparency = 0.3
	caption.Text = "Hold and drag the pestle along the line"
	caption.Parent = root

	-- State.
	local s = 0 -- how far along the path the pestle is (pad pixels)
	local started = os.clock()
	local finger: InputObject? = nil
	local mouseDown = false
	local lastPoint: Vector2? = nil
	local offLine = false
	local wobble = 0
	-- Accumulated since the last report (fractions of the path).
	local pendingD, pendingW, pendingSlip = 0, 0, 0
	local sentD = 0
	local totalD, totalW = 0, 0

	local function toPad(screen: Vector3): Vector2
		local k = root.AbsoluteSize.X / size
		local p = Vector2.new(screen.X, screen.Y) - root.AbsolutePosition
		return p / math.max(k, 1e-6)
	end

	local function move(p: Vector2)
		local moved = if lastPoint then (p - lastPoint).Magnitude else 0
		lastPoint = p
		-- The pestle may not run ahead of the fastest pace the server accepts.
		local cap = total * (os.clock() - started) / tune.CrushMinSeconds
		local hi = math.min(s + tune.CrushLookAhead, total, math.max(s, cap))
		local nextS, distance = closest(p, math.max(0, s - 6), hi)
		if distance > tolerance then
			-- Off the line: no progress, and the slip costs accuracy.
			offLine = true
			pendingSlip += 0.5 * moved / total
			return
		end
		offLine = false
		if nextS > s then
			local ds = (nextS - s) / total
			local weight = if distance <= onLine
				then 1
				else 1
					- 0.8
						* (distance - onLine)
						/ (tolerance - onLine)
			pendingD += ds
			pendingW += ds * weight
			totalD += ds
			totalW += ds * weight
			s = nextS
		end
	end

	local function flush(final: boolean)
		if pendingD <= 0 then
			return
		end
		local d = pendingD
		if final then
			-- Round off so the server sees the whole path covered.
			d = math.max(d, 1 - sentD + 0.002)
		end
		local a = pendingW / math.max(pendingD + pendingSlip, 1e-6)
		onReport({ d = math.min(d, 0.5), a = math.clamp(a, 0, 1) })
		sentD += d
		pendingD, pendingW, pendingSlip = 0, 0, 0
	end

	local function held(): boolean
		return finger ~= nil or mouseDown
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch and not finger then
				finger = input
				lastPoint = toPad(input.Position)
				move(lastPoint :: Vector2)
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not finger then
				mouseDown = true
				lastPoint = toPad(input.Position)
				move(lastPoint :: Vector2)
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			local mouseDrag = mouseDown and input.UserInputType == Enum.UserInputType.MouseMovement
			if input == finger or mouseDrag then
				move(toPad(input.Position))
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input == finger then
				finger = nil
				offLine = false
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
				mouseDown = false
				offLine = false
			end
		end)
	)

	local lastReport = 0
	local done = false
	local grind = Feedback.loop("CrushLoop")
	local wasOff = false
	local lastS = 0
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			-- Pestle and the covered part of the line.
			local at = pointAt(s)
			wobble = if offLine and held() then wobble + dt * 40 else 0
			local shake = if offLine and held()
				then Vector2.new(math.sin(wobble) * 4, 0)
				else Vector2.zero
			pestle.Position = UDim2.fromOffset(at.X + shake.X, at.Y)
			local slipping = offLine and held()
			if pestleArt then
				pestleArt.ImageColor3 = if slipping then COLORS.off else Color3.new(1, 1, 1)
			else
				pestle.BackgroundColor3 = if slipping then COLORS.off else COLORS.pestle
			end
			-- Grinding sound follows how fast the pestle moves along the line.
			local speed = (s - lastS) / math.max(dt, 1e-3) / math.max(total, 1)
			lastS = s
			if onMotion then onMotion(held() and not done, slipping and not done, speed) end
			grind.set(
				if held() and not done then math.clamp(speed * 2, 0, 1) else 0,
				0.9 + speed * 0.3
			)
			if slipping and not wasOff then
				Feedback.play("CrushOffPath")
			end
			wasOff = slipping
			for _, dot in dots do
				local covered = dot.s <= s + 0.5
				dot.frame.BackgroundColor3 = if covered then COLORS.done else COLORS.todo
				dot.frame.Size = if covered
					then UDim2.fromOffset(DOT_DONE, DOT_DONE)
					else UDim2.fromOffset(DOT, DOT)
			end
			if totalD > 0.02 then
				local grade = PrepRules.scoreGrade(totalW / totalD)
				caption.Text = if offLine and held()
					then "Back onto the line!"
					else `{math.floor(s / total * 100)}%  ·  {PrepRules.GRADE_LABEL[grade]}`
			end
			if done then
				return
			end
			if s >= total - 1 then
				done = true
				flush(true)
				grind.set(0, 1)
				Feedback.play("CrushFinish")
				return
			end
			local now = os.clock()
			if now - lastReport >= REPORT_INTERVAL then
				lastReport = now
				flush(false)
			end
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		grind.stop()
		root:Destroy()
	end
end

return CrushPad
