--!strict
-- The intro tour: a small card at the bottom of the screen (so the camp stays
-- visible), one idea per step, with Back / Next and an always-there Skip.
-- Shows once for a new player, then lives behind a "?" button for replays.
-- Steps come from Shared/Intro/IntroSteps.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IntroSteps = require(ReplicatedStorage.Shared.Intro.IntroSteps)
local Net = require(ReplicatedStorage.Shared.Net)
local ScreenScale = require(script.Parent.Parent.Ui.ScreenScale)
local GrannyPortrait = require(script.Parent.Parent.Ui.GrannyPortrait)

local player = Players.LocalPlayer

local IntroController = {}

local COLORS = {
	paper = Color3.fromRGB(242, 223, 194),
	ink = Color3.fromRGB(83, 57, 47),
	inkSoft = Color3.fromRGB(128, 100, 84),
	gold = Color3.fromRGB(198, 160, 106),
	sage = Color3.fromRGB(120, 136, 93),
	plum = Color3.fromRGB(60, 43, 58),
	cream = Color3.fromRGB(255, 240, 211),
}
local TOUCH_TARGET = 44

local remote: RemoteEvent
local cardGui: ScreenGui
local helpGui: ScreenGui
local card: Frame
local iconLabel: TextLabel
local titleLabel: TextLabel
local bodyLabel: TextLabel
local dotsLabel: TextLabel
local backButton: TextButton
local nextButton: TextButton
local grannyBox: Frame
local index = 1
-- A new player gets just Granny's message, then the guided first order takes
-- over; the "?" button replays the tour (without Granny's greeting).
local firstStep = 1
local lastStep = #IntroSteps
local isOpen = false
local reportedDone = false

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

local function button(text: string, color: Color3, textColor: Color3, parent: Instance): TextButton
	local b: TextButton = make("TextButton", {
		Text = text,
		Font = Enum.Font.SourceSansBold,
		TextSize = 20,
		TextColor3 = textColor,
		BackgroundColor3 = color,
		AutoButtonColor = true,
		Size = UDim2.fromOffset(96, TOUCH_TARGET),
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, b)
	return b
end

local function render()
	local step = IntroSteps[index]
	local withGranny = step.granny == true
	grannyBox.Visible = withGranny
	-- Granny peeks over the left edge of the box, so the text moves right for her.
	local left = if withGranny then 104 else 70
	iconLabel.Visible = not withGranny
	iconLabel.Text = step.icon
	titleLabel.Position = UDim2.fromOffset(left, 8)
	titleLabel.Size = UDim2.new(1, -left - 80, 0, 30)
	bodyLabel.Position = UDim2.fromOffset(left, 38)
	bodyLabel.Size = UDim2.new(1, -left - 12, 0, 64)
	titleLabel.Text = step.title
	bodyLabel.Text = string.gsub(step.body, "{name}", player.DisplayName)
	local dots = {}
	for i = firstStep, lastStep do
		table.insert(dots, if i == index then "●" else "○")
	end
	dotsLabel.Text = if lastStep == firstStep then "" else table.concat(dots, " ")
	backButton.Visible = index > firstStep
	nextButton.Text = if lastStep == firstStep
		then "Let's brew!"
		elseif index == lastStep then "Got it!"
		else "Next"
end

local function close()
	isOpen = false
	cardGui.Enabled = false
	helpGui.Enabled = true
	-- Finishing and skipping both count: the tour never auto-shows again.
	if not reportedDone then
		reportedDone = true
		remote:FireServer("done")
	end
end

local function open(onlyOpening: boolean?)
	firstStep = if onlyOpening then 1 else 2
	index = firstStep
	lastStep = if onlyOpening then 1 else #IntroSteps
	isOpen = true
	render()
	cardGui.Enabled = true
	helpGui.Enabled = false
end

local function build()
	local playerGui = player:WaitForChild("PlayerGui")

	cardGui = make("ScreenGui", {
		Name = "IntroGui",
		ResetOnSpawn = false,
		DisplayOrder = 40,
		IgnoreGuiInset = false,
		Enabled = false,
	}, playerGui)
	local scale = make("UIScale", {}, cardGui)

	card = make("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(460, 150),
		BackgroundColor3 = COLORS.paper,
	}, cardGui)
	make("UICorner", { CornerRadius = UDim.new(0, 14) }, card)
	make(
		"UIStroke",
		{ Color = COLORS.gold, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border },
		card
	)
	make("UISizeConstraint", { MaxSize = Vector2.new(560, 200) }, card)

	-- Granny's face, standing on the left edge of the box and rising above it.
	grannyBox = make("Frame", {
		Name = "GrannyBox",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -8),
		Size = UDim2.fromOffset(88, 164),
		BackgroundColor3 = COLORS.cream,
		Visible = false,
		ZIndex = 2,
	}, card)
	make("UICorner", { CornerRadius = UDim.new(0, 14) }, grannyBox)
	make(
		"UIStroke",
		{ Color = COLORS.gold, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border },
		grannyBox
	)
	local grannyFace = GrannyPortrait.attach(grannyBox, function()
		make("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			TextSize = 56,
			Text = "👵",
		}, grannyBox)
	end)
	grannyFace.ZIndex = 3

	iconLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.fromOffset(56, 56),
		TextSize = 40,
		Text = "",
	}, card)
	titleLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(70, 8),
		Size = UDim2.new(1, -150, 0, 30),
		Font = Enum.Font.Garamond,
		TextSize = 26,
		TextColor3 = COLORS.ink,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, card)
	bodyLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(70, 38),
		Size = UDim2.new(1, -82, 0, 64),
		Font = Enum.Font.SourceSansSemibold,
		TextSize = 17,
		TextWrapped = true,
		TextColor3 = COLORS.ink,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
	}, card)
	dotsLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 108),
		Size = UDim2.fromOffset(120, 30),
		Font = Enum.Font.SourceSans,
		TextSize = 14,
		TextColor3 = COLORS.inkSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, card)

	local skip = button("Skip", COLORS.paper, COLORS.inkSoft, card)
	skip.Size = UDim2.fromOffset(64, 30)
	skip.Position = UDim2.new(1, -74, 0, 6)
	skip.TextSize = 16
	skip.Activated:Connect(close)

	nextButton = button("Next", COLORS.sage, COLORS.cream, card)
	nextButton.AnchorPoint = Vector2.new(1, 1)
	nextButton.Position = UDim2.new(1, -10, 1, -8)
	nextButton.Activated:Connect(function()
		if index >= lastStep then
			close()
		else
			index += 1
			render()
		end
	end)

	backButton = button("Back", COLORS.gold, COLORS.plum, card)
	backButton.AnchorPoint = Vector2.new(1, 1)
	backButton.Position = UDim2.new(1, -116, 1, -8)
	backButton.Activated:Connect(function()
		index = math.max(1, index - 1)
		render()
	end)

	-- Replay button: small "?" below the codex button.
	helpGui = make("ScreenGui", {
		Name = "IntroHelpGui",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		Enabled = false,
	}, playerGui)
	local helpScale = make("UIScale", {}, helpGui)
	local help = button("?", COLORS.gold, COLORS.plum, helpGui)
	help.Size = UDim2.fromOffset(TOUCH_TARGET, TOUCH_TARGET)
	help.Position = UDim2.fromOffset(8, 150)
	help.TextSize = 26
	help.Activated:Connect(function()
		open(false)
	end)

	ScreenScale.bind({ scale, helpScale })
end

function IntroController.init()
	remote = Net.waitFor("IntroState")
	build()
end

function IntroController.start()
	remote.OnClientEvent:Connect(function(state: any)
		if typeof(state) ~= "table" or isOpen then
			return
		end
		if state.done == true then
			reportedDone = true
			helpGui.Enabled = true
		else
			open(true)
		end
	end)
end

return IntroController
