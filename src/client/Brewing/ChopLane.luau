--!strict
-- Chopping rhythm lane. Notes slide along a straight lane from the right to the
-- blade on the left; tap (the lane, the Chop button or Space) as each one
-- crosses the blade. The note times come from the shared PrepRules pattern and
-- the server's chop start, so this draws exactly what the server grades. Taps
-- are graded here too, only for instant feedback: the server's grades (in the
-- snapshot) replace the local ones as they arrive.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local _Config = require(ReplicatedStorage.Shared.Config)
local PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)
local UiArt = require(ReplicatedStorage.Shared.Ui.UiArt)

local Feedback = require(script.Parent.Parent.Ui.Feedback)
local Skin = require(script.Parent.Parent.Ui.Skin)

local WIDTH, HEIGHT = 440, 96
local TRACK_Y, TRACK_H = 30, 62
local BLADE_X = 70
local NOTE = 48 -- note size; big enough to follow on a phone
local FAR_X = WIDTH - NOTE / 2 - 6

local COLORS = {
	track = Color3.fromRGB(37, 29, 36),
	gold = Color3.fromRGB(200, 155, 83),
	cream = Color3.fromRGB(251, 231, 192),
	white = Color3.fromRGB(255, 248, 232),
	perfect = Color3.fromRGB(255, 214, 92),
	great = Color3.fromRGB(143, 196, 94),
	good = Color3.fromRGB(110, 170, 230),
	miss = Color3.fromRGB(235, 96, 80),
}

local function round(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local ChopLane = {}
ChopLane.__index = ChopLane

type Fields = {
	root: Frame,
	track: TextButton,
	noteLayer: Frame,
	notes: { Frame },
	rings: { UIStroke },
	clockOffset: number,
	lastSync: number,
	popup: TextLabel,
	popupArt: ImageLabel,
	popupScale: UIScale,
	counter: TextLabel,
	ready: TextLabel,
	start: number,
	pattern: string,
	timeScale: number,
	times: { number },
	server: { string },
	localResults: { string },
	connection: RBXScriptConnection?,
}
export type ChopLane = typeof(setmetatable({} :: Fields, ChopLane))

-- parent: the HUD ScreenGui; scales: the HUD's scale list (so the lane grows
-- with the rest of the HUD); onTap: send a chop to the server.
function ChopLane.new(parent: Instance, scales: { UIScale }, onTap: () -> ()): ChopLane
	local root = Instance.new("Frame")
	root.Name = "ChopLane"
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.Position = UDim2.new(0.5, 0, 1, -80)
	root.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = root
	table.insert(scales, scale)

	-- The whole lane is a tap target (big for thumbs), as is the Chop button.
	local track = Instance.new("TextButton")
	track.Name = "Track"
	track.Text = ""
	track.AutoButtonColor = false
	track.Position = UDim2.fromOffset(0, TRACK_Y)
	track.Size = UDim2.fromOffset(WIDTH, TRACK_H)
	track.BackgroundColor3 = COLORS.track
	track.BackgroundTransparency = 0.1
	track.BorderSizePixel = 0
	track.Parent = root
	round(track, 14)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.gold
	stroke.Thickness = 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = track
	Skin.backdrop(track, "LA_Chop_Board")

	-- The straight line the notes travel along.
	local rail = Instance.new("Frame")
	rail.Name = "Rail"
	rail.AnchorPoint = Vector2.new(0, 0.5)
	rail.Position = UDim2.new(0, BLADE_X, 0.5, 0)
	rail.Size = UDim2.new(1, -BLADE_X - 10, 0, 4)
	rail.BackgroundColor3 = COLORS.cream
	rail.BackgroundTransparency = 0.7
	rail.BorderSizePixel = 0
	rail.Parent = track

	-- The blade: hit zone ring plus a bright line.
	local zone = Instance.new("Frame")
	zone.Name = "HitZone"
	zone.AnchorPoint = Vector2.new(0.5, 0.5)
	zone.Position = UDim2.new(0, BLADE_X, 0.5, 0)
	zone.Size = UDim2.fromOffset(NOTE + 12, NOTE + 12)
	zone.BackgroundTransparency = 1
	zone.Parent = track
	round(zone, (NOTE + 12) // 2)
	local zoneStroke = Instance.new("UIStroke")
	zoneStroke.Color = COLORS.perfect
	zoneStroke.Thickness = 3
	zoneStroke.Parent = zone
	if Skin.backdrop(zone, "LA_Chop_HitGlow") then
		zone.Size = UDim2.fromOffset(NOTE + 24, NOTE + 24)
	end
	-- Notes live in their own clipped layer so none can show outside the lane.
	local noteLayer = Instance.new("Frame")
	noteLayer.Name = "Notes"
	noteLayer.Size = UDim2.fromScale(1, 1)
	noteLayer.BackgroundTransparency = 1
	noteLayer.ClipsDescendants = true
	noteLayer.ZIndex = 2
	noteLayer.Active = false
	noteLayer.Parent = track
	local blade = Instance.new("Frame")
	blade.Name = "Blade"
	blade.AnchorPoint = Vector2.new(0.5, 0.5)
	blade.Position = UDim2.new(0, BLADE_X, 0.5, 0)
	blade.Size = UDim2.fromOffset(5, TRACK_H + 14)
	blade.BackgroundColor3 = COLORS.white
	blade.BorderSizePixel = 0
	blade.ZIndex = 3
	blade.Parent = track
	round(blade, 2)
	local bladeArt: ImageLabel? = nil
	if bladeArt then
		bladeArt.AnchorPoint = Vector2.new(0.5, 0.5)
		bladeArt.Position = UDim2.new(0, BLADE_X, 0.5, 0)
		bladeArt.ZIndex = 3
		blade.Visible = false
	end

	local popup = Instance.new("TextLabel")
	popup.Name = "Grade"
	popup.AnchorPoint = Vector2.new(0.5, 1)
	popup.Position = UDim2.fromOffset(BLADE_X + 30, TRACK_Y)
	popup.Size = UDim2.fromOffset(160, 30)
	popup.BackgroundTransparency = 1
	popup.Font = Enum.Font.FredokaOne
	popup.TextSize = 26
	popup.TextColor3 = COLORS.perfect
	popup.TextStrokeTransparency = 0.2
	popup.TextTransparency = 1
	popup.TextStrokeColor3 = Color3.new(0, 0, 0)
	popup.Text = ""
	popup.Parent = root
	local popupScale = Instance.new("UIScale")
	popupScale.Parent = popup
	-- Lettered grade art (Grade_Perfect...) replaces the text once uploaded.
	local popupArt = Instance.new("ImageLabel")
	popupArt.Name = "Art"
	popupArt.AnchorPoint = Vector2.new(0.5, 0.5)
	popupArt.Position = UDim2.fromScale(0.5, 0.5)
	popupArt.Size = UDim2.fromOffset(150, 46)
	popupArt.BackgroundTransparency = 1
	popupArt.ScaleType = Enum.ScaleType.Fit
	popupArt.ImageTransparency = 1
	popupArt.Parent = popup

	local counter = Instance.new("TextLabel")
	counter.Name = "Counter"
	counter.AnchorPoint = Vector2.new(1, 1)
	counter.Position = UDim2.fromOffset(WIDTH - 6, TRACK_Y - 2)
	counter.Size = UDim2.fromOffset(160, 24)
	counter.BackgroundTransparency = 1
	counter.Font = Enum.Font.FredokaOne
	counter.TextSize = 18
	counter.TextXAlignment = Enum.TextXAlignment.Right
	counter.TextColor3 = COLORS.white
	counter.TextStrokeTransparency = 0.3
	counter.Text = ""
	counter.Parent = root

	local ready = Instance.new("TextLabel")
	ready.Name = "Ready"
	ready.Size = UDim2.fromScale(1, 1)
	ready.BackgroundTransparency = 1
	ready.Font = Enum.Font.FredokaOne
	ready.TextSize = 22
	ready.TextColor3 = COLORS.white
	ready.TextStrokeTransparency = 0.3
	ready.Text = "Ready..."
	ready.ZIndex = 4
	ready.Parent = track

	local self = setmetatable({
		root = root,
		track = track,
		noteLayer = noteLayer,
		notes = {},
		rings = {},
		clockOffset = 0,
		lastSync = 0,
		popup = popup,
		popupArt = popupArt,
		popupScale = popupScale,
		counter = counter,
		ready = ready,
		start = 0,
		pattern = "",
		timeScale = 1,
		times = {},
		server = {},
		localResults = {},
		connection = nil,
	}, ChopLane)

	-- Fire on press, not release: a rhythm tap must land when the finger lands.
	track.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			onTap()
		end
	end)
	return self
end

-- The grade to draw for note i: the server's once it has one, else ours.
function ChopLane._result(self: ChopLane, i: number): string
	local server = self.server[i]
	if server and server ~= "" then
		return server
	end
	return self.localResults[i] or ""
end

local GRADE_ART: { [string]: string } = {
	perfect = "LA_Grade_Perfect",
	great = "LA_Grade_Great",
	good = "LA_Grade_Good",
	miss = "LA_Grade_Miss",
}

function ChopLane._flash(self: ChopLane, grade: string, noteIndex: number)
	-- Accents and strike pitch stay tied to the phrase, even after a miss.
	if grade == "miss" then
		Feedback.play("ChopMiss")
	else
		local accent = PrepRules.chopAccent(self.pattern, noteIndex)
		local pitch = if accent then 1.04 else 0.92 + 0.035 * ((noteIndex - 1) % 3)
		local hit = `ChopHit{(noteIndex - 1) % 3 + 1}` -- rotate the three thunks
		Feedback.play(if grade == "perfect" then "ChopPerfect" else hit, pitch)
	end

	local art = UiArt.get(GRADE_ART[grade] or "")
	if art then
		self.popup.Text = ""
		self.popupArt.Image = art.id
		self.popupArt.ImageTransparency = 0
		TweenService:Create(
			self.popupArt,
			TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.35),
			{ ImageTransparency = 1 }
		):Play()
	else
		self.popup.Text = PrepRules.GRADE_LABEL[grade] or grade
	end
	self.popup.TextColor3 = (COLORS :: any)[grade] or COLORS.white
	self.popup.TextTransparency = 0
	self.popup.TextStrokeTransparency = 0.2
	self.popupScale.Scale = 1.35
	TweenService:Create(
		self.popupScale,
		TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()
	TweenService:Create(
		self.popup,
		TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.35),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
end

-- Show (or keep showing) the lane for a chop that started at server time
-- `start`. `results` is the server's grade per note ("" = not played yet).
function ChopLane.show(
	self: ChopLane,
	start: number,
	pattern: string,
	results: { string },
	timeScale: number
)
	if start ~= self.start or pattern ~= self.pattern or timeScale ~= self.timeScale then
		self.start = start
		self.pattern = pattern
		self.timeScale = timeScale
		self.times = PrepRules.chopNoteTimes(pattern, timeScale)
		self.localResults = table.create(#self.times, "")
		for _, note in self.notes do
			note:Destroy()
		end
		self.notes = {}
		self.rings = {}
		for i = 1, #self.times do
			local note = Instance.new("Frame")
			note.Name = `Note{i}`
			note.AnchorPoint = Vector2.new(0.5, 0.5)
			note.Size = UDim2.fromOffset(NOTE, NOTE)
			note.BackgroundColor3 = COLORS.cream
			note.BorderSizePixel = 0
			-- Parked off the lane until the draw loop places it: a new frame's default
			-- position is the lane's top-left corner, where it flashed as a stray disc.
			note.Position = UDim2.new(0, -100, 0.5, 0)
			note.Visible = false
			note.ZIndex = 2
			note.Parent = self.noteLayer
			round(note, NOTE // 2)
			local ring = Instance.new("UIStroke")
			local accent = PrepRules.chopAccent(pattern, i)
			ring.Color = if accent then Color3.fromRGB(255, 218, 149) else COLORS.gold
			ring.Thickness = if accent then 4 else 2
			ring.Parent = note
			self.rings[i] = ring
			Skin.backdrop(note, "LA_Chop_NoteRound")
			self.notes[i] = note
		end
	end
	-- Flash grades the server decided that we had not predicted (e.g. a note
	-- that slid past untapped).
	for i, grade in results do
		if grade ~= "" and (self.server[i] or "") == "" and self.localResults[i] == "" then
			self:_flash(grade, i)
		end
	end
	self.server = table.clone(results)
	if not self.root.Visible then
		self.root.Visible = true
		self.clockOffset = Workspace:GetServerTimeNow() - os.clock()
		self.lastSync = os.clock()
		self.connection = RunService.RenderStepped:Connect(function()
			self:_draw()
		end)
	end
end

function ChopLane.hide(self: ChopLane)
	self.root.Visible = false
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
	-- Keep start, pattern and local grades: if the lane is shown again for the
	-- same chop it carries on instead of rebuilding every note (that made
	-- played notes pop back for a moment).
end

-- A tap at synced server time `now`: grade it locally for instant feedback.
function ChopLane.tap(self: ChopLane, now: number)
	if not self.root.Visible then
		return
	end
	local t = now - self.start
	local pending: { string } = {}
	for i = 1, #self.times do
		pending[i] = self:_result(i)
	end
	local index = PrepRules.chopTarget(self.times, pending, t, self.timeScale, self.pattern)
	if not index then
		return
	end
	local grade = PrepRules.gradeChop(t - self.times[index], self.timeScale, self.pattern) or "miss"
	self.localResults[index] = grade
	self:_flash(grade, index)
	return grade
end

function ChopLane._draw(self: ChopLane)
	-- Drive the notes from the local clock plus a slowly corrected offset to
	-- server time, so a server-time re-sync never makes the notes jump.
	local clock = os.clock()
	if clock - self.lastSync >= 1 then
		self.lastSync = clock
		local target = Workspace:GetServerTimeNow() - clock
		self.clockOffset += (target - self.clockOffset) * 0.2
	end
	local t = clock + self.clockOffset - self.start
	local laneSeconds = PrepRules.chopTravelSeconds(self.pattern, self.timeScale)
	local missWindow = PrepRules.chopMissSeconds(self.pattern, self.timeScale)
	local played, good = 0, 0
	for i, note in self.notes do
		local result = self:_result(i)
		local ahead = self.times[i] - t -- seconds until it reaches the blade
		if result ~= "" then
			played += 1
			if result ~= "miss" then
				good += 1
			end
			note.Visible = false
		elseif ahead > laneSeconds or ahead < -missWindow then
			note.Visible = false
		else
			local x = BLADE_X + (FAR_X - BLADE_X) * (ahead / laneSeconds)
			note.Position = UDim2.new(0, x, 0.5, 0)
			note.Visible = true
			-- Notes are dim far away and brighten near the blade. They fade in
			-- at the far end and fade out after the blade instead of popping.
			local fade = math.clamp(ahead / laneSeconds, 0, 0.6)
			local appear = math.clamp((laneSeconds - ahead) / (laneSeconds * 0.12), 0, 1)
			local vanish = if ahead < 0 then math.clamp(-ahead / missWindow, 0, 1) else 0
			local transparency = fade + (1 - fade) * (1 - appear)
			transparency += (1 - transparency) * vanish
			local art = Skin.of(note)
			if art then
				art.ImageTransparency = transparency
			else
				note.BackgroundTransparency = transparency
			end
			local ring = self.rings[i]
			if ring then
				ring.Transparency = transparency
			end
		end
	end
	self.ready.Visible = #self.times > 0 and t < self.times[1] - laneSeconds * 0.6
	self.counter.Text = `{good} / {#self.times}`
	if played == #self.times and played > 0 then
		self.counter.Text = `{good} / {#self.times}  done`
	end
end

function ChopLane.destroy(self: ChopLane)
	self:hide()
	self.root:Destroy()
end

return ChopLane
