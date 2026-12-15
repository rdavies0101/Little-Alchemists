--!strict
-- Steeping gauge for the infusing jar (set and collect). Shown twice: a small
-- panel on the HUD (left side) and a billboard over the jar itself, so you can
-- keep an eye on it from across the camp while doing something else. The
-- gauge uses the server clock and the recipe's authoritative pull windows.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PrepRules = require(ReplicatedStorage.Shared.Brewing.PrepRules)

local Feedback = require(script.Parent.Parent.Ui.Feedback)
local Skin = require(script.Parent.Parent.Ui.Skin)

local WHITE = Color3.fromRGB(255, 248, 232)
local GOLD = Color3.fromRGB(255, 214, 92)
local RED = Color3.fromRGB(229, 139, 117)
local GREEN = Color3.fromRGB(115, 190, 99)
local TRACK_END = 1.55

type Gauge = {
	root: Frame,
	marker: Frame,
	title: TextLabel,
	grade: TextLabel,
	gold: Frame,
	great: Frame,
	good: Frame,
}

local function build(parent: Instance, width: number): Gauge
	local root = Instance.new("Frame")
	root.Name = "SteepGauge"
	root.Size = UDim2.fromOffset(width, 64)
	root.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	root.BackgroundTransparency = 0.1
	root.BorderSizePixel = 0
	root.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = root
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(200, 155, 83)
	stroke.Thickness = 2
	stroke.Parent = root
	Skin.backdrop(root, "Panel_Leather")

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(10, 3)
	title.Size = UDim2.new(1, -90, 0, 22)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.TextSize = 16
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = WHITE
	title.TextScaled = true
	title.Parent = root
	local grade = Instance.new("TextLabel")
	grade.AnchorPoint = Vector2.new(1, 0)
	grade.Position = UDim2.new(1, -10, 0, 3)
	grade.Size = UDim2.fromOffset(80, 22)
	grade.BackgroundTransparency = 1
	grade.Font = Enum.Font.FredokaOne
	grade.TextSize = 16
	grade.TextXAlignment = Enum.TextXAlignment.Right
	grade.TextColor3 = WHITE
	grade.Parent = root

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromOffset(10, 30)
	track.Size = UDim2.new(1, -20, 0, 22)
	track.BackgroundColor3 = Color3.fromRGB(37, 29, 36)
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.Parent = root
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 6)
	trackCorner.Parent = track
	local function band(name: string, color: Color3, z: number): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.ZIndex = z
		f.Parent = track
		return f
	end
	local good = band("GoodWindow", WHITE, 1)
	local great = band("GreatWindow", GREEN, 2)
	local gold = band("GoldWindow", GOLD, 3)

	local marker = Instance.new("Frame")
	marker.Name = "Marker"
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Size = UDim2.new(0, 5, 1, 10)
	marker.BackgroundColor3 = WHITE
	marker.BorderSizePixel = 0
	marker.ZIndex = 4
	marker.Parent = root
	-- The marker sits on the root so it can overhang the track.
	marker.Position = UDim2.fromOffset(10, 41)
	return {
		root = root,
		marker = marker,
		title = title,
		grade = grade,
		gold = gold,
		great = great,
		good = good,
	}
end

local InfuseGauge = {}
InfuseGauge.__index = InfuseGauge

type Fields = {
	holder: Frame,
	panel: Gauge,
	billboard: BillboardGui,
	world: Gauge,
	start: number,
	seconds: number,
	goldStart: number,
	goldEnd: number,
	name: string,
	lastGrade: string,
	connection: RBXScriptConnection?,
}
export type InfuseGauge = typeof(setmetatable({} :: Fields, InfuseGauge))

-- parent: the HUD ScreenGui; scales: the HUD's scale list; playerGui holds the
-- jar billboard so it shows even while the HUD is hidden.
function InfuseGauge.new(parent: Instance, scales: { UIScale }, playerGui: PlayerGui): InfuseGauge
	local holder = Instance.new("Frame")
	holder.Name = "Steeping"
	holder.AnchorPoint = Vector2.new(0, 0.5)
	holder.Position = UDim2.new(0, 8, 0.5, 30)
	holder.Size = UDim2.fromOffset(220, 64)
	holder.BackgroundTransparency = 1
	holder.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	table.insert(scales, scale)
	local panel = build(holder, 220)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "SteepGauge"
	billboard.Size = UDim2.fromOffset(200, 64)
	billboard.StudsOffset = Vector3.new(0, 5.6, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Enabled = false
	billboard.ResetOnSpawn = false
	billboard.Parent = playerGui
	local world = build(billboard, 200)

	holder.Visible = false
	return setmetatable({
		holder = holder,
		panel = panel,
		billboard = billboard,
		world = world,
		start = 0,
		seconds = Config.Prep.InfuseSeconds,
		goldStart = 0.76,
		goldEnd = 1,
		name = "",
		lastGrade = "",
		connection = nil,
	}, InfuseGauge)
end

local function draw(gauge: Gauge, name: string, fraction: number, grade: string)
	local f = math.clamp(fraction / TRACK_END, 0, 1)
	gauge.marker.Position = UDim2.new(f, 10 - 20 * f, 0, 41)
	gauge.title.Text = `Steeping {name}`
	gauge.grade.Text = PrepRules.GRADE_LABEL[grade] or grade
	gauge.grade.TextColor3 = if grade == "perfect"
		then GOLD
		elseif grade == "great" then GREEN
		elseif grade == "bitter" then RED
		else WHITE
end

-- Show the gauge for `name` steeping since server time `start` in the jar at
-- `jar` (its Interact marker). nil name hides it.
function InfuseGauge.set(
	self: InfuseGauge,
	name: string?,
	start: number,
	jar: BasePart?,
	showPanel: boolean,
	seconds: number?,
	goldStart: number?,
	goldEnd: number?
)
	local holder = self.holder
	if not name then
		if self.name ~= "" then
			Feedback.play("SteepCollect") -- pulled out of the jar
		end
		self.name = ""
		self.lastGrade = ""
		holder.Visible = false
		self.billboard.Enabled = false
		if self.connection then
			self.connection:Disconnect()
			self.connection = nil
		end
		return
	end
	holder.Visible = showPanel
	if jar then
		self.billboard.Adornee = jar
	end
	self.billboard.Enabled = jar ~= nil
	if self.name == "" then
		Feedback.play("SteepPour")
	end
	if self.start ~= start or self.goldStart ~= goldStart or self.goldEnd ~= goldEnd then
		self.lastGrade = ""
	end
	self.start = start
	self.seconds = seconds or Config.Prep.InfuseSeconds
	self.goldStart = goldStart or 0.76
	self.goldEnd = goldEnd or 1
	for _, gauge in { self.panel, self.world } do
		local bands = PrepRules.infuseBands(self.goldStart, self.goldEnd)
		for i, frame in { gauge.good, gauge.great, gauge.gold } do
			local band = bands[i]
			frame.Position = UDim2.fromScale(band.lo / TRACK_END, 0)
			frame.Size = UDim2.fromScale((band.hi - band.lo) / TRACK_END, 1)
		end
	end
	self.name = name
	if not self.connection then
		self.connection = RunService.RenderStepped:Connect(function()
			local fraction = (Workspace:GetServerTimeNow() - self.start) / self.seconds
			local grade = PrepRules.gradeInfuse(fraction, self.goldStart, self.goldEnd)
			draw(self.panel, self.name, fraction, grade)
			draw(self.world, self.name, fraction, grade)
			if grade == "perfect" and self.lastGrade ~= "perfect" then
				Feedback.play("SteepReady")
			end
			self.lastGrade = grade
		end)
	end
end

function InfuseGauge.destroy(self: InfuseGauge)
	self:set(nil, 0, nil, false)
	self.billboard:Destroy()
	self.holder:Destroy()
end

return InfuseGauge
