--!nonstrict
-- The notice board's town map. Opens when the server says so (the player used
-- a notice board). Every sub-district name is a button on the map: tapping one
-- opens that district's delivery request, if there is one, with the customer
-- and the potion they want. Accepting tracks the request (gold pin on the
-- map). The server owns the requests and the hand-in.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Assets = require(script.Parent.Parent.Ui.DeliveryRequestAssets)
local Popup = require(script.Parent.Parent.Ui.DeliveryRequestPopup)
local Layout = require(script.Parent.Parent.Ui.NoticeboardLayout)

local player = Players.LocalPlayer

local RequestMapController = {}

local CFG = Config.Requests

local action
local gui
local overlay
local mapFrame
local toastLabel
local statusLabel
local buttons = {}
local view = nil
local toastToken = 0

local function toast(text)
	toastToken += 1
	local mine = toastToken
	toastLabel.Text = text
	toastLabel.TextTransparency = 1
	toastLabel.Visible = true
	TweenService:Create(toastLabel, TweenInfo.new(0.2), { TextTransparency = 0 }):Play()
	task.delay(3.5, function()
		if toastToken == mine then
			toastLabel.Visible = false
		end
	end)
end

local function closeMap()
	Popup.Close(overlay)
	overlay.Visible = false
end

local function districtOf(id)
	if view then
		for _, d in view.districts do
			if d.id == id then
				return d
			end
		end
	end
	return nil
end

local function openRequest(id)
	local d = districtOf(id)
	if not d then
		return
	end
	local request = d.request
	if not request then
		if d.nextIn > 0 then
			toast(`{d.name}: a new request will arrive in about {math.ceil(d.nextIn)}s`)
		else
			toast(`{d.name}: no request right now`)
		end
		return
	end
	local tracking = d.tracked
	-- The server builds this customer's portrait only now, in our own PlayerGui.
	action:FireServer("portrait", d.id)
	Popup.Open(overlay, {
		id = d.id,
		districtName = d.name,
		seed = request.seed,
		potionName = `{request.count} x {request.potionName}`,
		potionColor = request.color,
		message = `{request.message}\n({request.wish})`,
		rarity = request.rarity,
		rarityText = if request.customerRole
			then `{request.rarityName} customer: {request.customerRole}{if request.customerHome
						~= ""
					and request.customerHome
				then ` (lives at {request.customerHome})`
				else ""}`
			else `{request.rarityName} customer`,
		ingredientText = if request.ingredientName and (request.ingredientCount or 0) > 0
			then `Bonus: {request.ingredientCount} x {request.ingredientName}`
			else nil,
		ingredientColor = request.ingredientColor,
		recipeText = if request.recipeName then `Teaches: {request.recipeName}` else nil,
		rerollCost = request.rerollCost,
		onReroll = function(districtId)
			action:FireServer("reroll", districtId)
		end,
		gold = request.gold,
		xp = request.xp,
		actionText = if tracking then "Stop tracking" else "Accept Order",
	}, function(districtId)
		action:FireServer(if tracking then "untrack" else "track", districtId)
		return true
	end)
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "RequestMap"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.Parent = player:WaitForChild("PlayerGui")

	overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.fromRGB(20, 14, 28)
	overlay.BackgroundTransparency = 0.35
	overlay.Active = true
	overlay.Visible = false
	overlay.Parent = gui

	-- Tap outside the map to leave, whatever has or hasn't loaded.
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundTransparency = 1
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.ZIndex = 1
	backdrop.Parent = overlay
	backdrop.Activated:Connect(closeMap)

	-- A plain text Close that never depends on a picture loading.
	local plain = Instance.new("TextButton")
	plain.Name = "CloseText"
	plain.AnchorPoint = Vector2.new(1, 0)
	plain.Position = UDim2.new(1, -16, 0, 16)
	plain.Size = UDim2.fromOffset(120, 44)
	plain.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	plain.Font = Enum.Font.FredokaOne
	plain.TextSize = 22
	plain.TextColor3 = Color3.fromRGB(255, 239, 207)
	plain.Text = "Close"
	plain.ZIndex = 50
	local plainCorner = Instance.new("UICorner")
	plainCorner.CornerRadius = UDim.new(0, 10)
	plainCorner.Parent = plain
	plain.Parent = overlay
	plain.Activated:Connect(closeMap)

	statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Status"
	statusLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	statusLabel.Position = UDim2.fromScale(0.5, 0.5)
	statusLabel.Size = UDim2.fromOffset(420, 40)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.FredokaOne
	statusLabel.TextSize = 24
	statusLabel.TextColor3 = Color3.fromRGB(255, 239, 207)
	statusLabel.Text = "Loading the town map..."
	statusLabel.ZIndex = 4
	statusLabel.Parent = overlay

	local frame = Instance.new("Frame")
	frame.Name = "MapFrame"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(0.92, 0.92)
	frame.BackgroundTransparency = 1
	frame.Active = true -- taps on the map must not fall through to the backdrop
	frame.Parent = overlay
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1
	ratio.DominantAxis = Enum.DominantAxis.Height
	ratio.Parent = frame

	mapFrame = Instance.new("ImageLabel")
	mapFrame.Name = "Map"
	mapFrame.Size = UDim2.fromScale(1, 1)
	mapFrame.BackgroundColor3 = Color3.fromRGB(92, 66, 50)
	mapFrame.BackgroundTransparency = 0
	mapFrame.ZIndex = 3
	mapFrame.Active = true
	mapFrame.Image = Layout.Background
	mapFrame.ScaleType = Enum.ScaleType.Fit
	mapFrame.Parent = frame

	local close = Instance.new("ImageButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.fromScale(0.995, 0.005)
	close.Size = UDim2.fromScale(0.075, 0.075)
	close.BackgroundTransparency = 1
	close.Image = Assets.Button_Close
	close.ZIndex = 60
	close.Parent = mapFrame
	close.Activated:Connect(closeMap)

	toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "Toast"
	toastLabel.AnchorPoint = Vector2.new(0.5, 1)
	toastLabel.Position = UDim2.fromScale(0.5, 0.9)
	toastLabel.Size = UDim2.fromScale(0.6, 0.06)
	toastLabel.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	toastLabel.BackgroundTransparency = 0.2
	toastLabel.Font = Enum.Font.FredokaOne
	toastLabel.TextScaled = true
	toastLabel.TextColor3 = Color3.fromRGB(251, 231, 192)
	toastLabel.Visible = false
	toastLabel.ZIndex = 200
	local tcorner = Instance.new("UICorner")
	tcorner.CornerRadius = UDim.new(0, 10)
	tcorner.Parent = toastLabel
	toastLabel.Parent = gui
end

local function addButton(id, entry)
	local plate = Instance.new("ImageButton")
	plate.Name = id
	plate.AnchorPoint = Vector2.new(0.5, 0.5)
	plate.Position = UDim2.fromScale(entry.x, entry.y)
	plate.Size = UDim2.fromScale(entry.w, entry.h)
	plate.BackgroundTransparency = 1
	plate.Image = entry.image
	plate.ScaleType = Enum.ScaleType.Stretch
	plate.ZIndex = 6
	plate.Parent = mapFrame
	-- Shown only if the pictures do not load: the district's name as text.
	local fallback = Instance.new("TextLabel")
	fallback.Name = "Fallback"
	fallback.Size = UDim2.fromScale(1, 1)
	fallback.BackgroundColor3 = Color3.fromRGB(60, 43, 58)
	fallback.BackgroundTransparency = 0.1
	fallback.Font = Enum.Font.FredokaOne
	fallback.TextScaled = true
	fallback.TextColor3 = Color3.fromRGB(255, 239, 207)
	fallback.Text = string.gsub(id, "_", " ")
	fallback.Visible = false
	fallback.ZIndex = 7
	fallback.Parent = plate
	local marker = Instance.new("ImageLabel")
	marker.Name = "Marker"
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Position = UDim2.fromScale(entry.mx, entry.my)
	marker.Size = UDim2.fromScale(Layout.MarkerSize, Layout.MarkerSize)
	marker.BackgroundTransparency = 1
	marker.ZIndex = 9
	marker.Visible = false
	marker.Parent = mapFrame
	plate.Activated:Connect(function()
		openRequest(id)
	end)
	buttons[id] = { plate = plate, marker = marker, fallback = fallback }
end

local function render()
	if not view then
		return
	end
	for id, entry in buttons do
		local d = districtOf(id)
		local has = d ~= nil and d.request ~= nil
		entry.marker.Visible = has
		entry.marker.Image = if d and d.tracked
			then Assets.Delivery_Alert_Marker
			else Assets.Delivery_Marker
		entry.plate.ImageTransparency = if has then 0 else 0.35
		if d then
			entry.fallback.Text = d.name
		end
	end
	-- Keep an open request card in step with the server (done, or tracked).
	local open = overlay:FindFirstChild("DeliveryRequestOverlay")
	if open then
		open:Destroy()
	end
end

local function onState(kind, payload)
	if kind == "state" then
		view = payload
		-- Show the board first, so a problem drawing it never leaves the screen
		-- dark with nothing to tap: Close always works.
		if payload.open then
			overlay.Visible = true
		end
		local ok, err = pcall(render)
		if not ok then
			warn("[RequestMap] could not draw the board: " .. tostring(err))
			statusLabel.Text = "The board could not be drawn. Tap Close and try again."
			statusLabel.Visible = true
		end
	elseif kind == "toast" and typeof(payload) == "string" then
		toast(payload)
	end
end

function RequestMapController.start()
	if not CFG.Enabled then
		return
	end
	build()
	for id, entry in Layout.Districts do
		addButton(id, entry)
	end
	task.spawn(function()
		-- ImageLabel.IsLoaded is not reliable while the board is hidden, so go by
		-- the fetch status the preload itself reports.
		local fetched = false
		local failed = false
		pcall(function()
			ContentProvider:PreloadAsync({ Layout.Background }, function(_, status)
				if status == Enum.AssetFetchStatus.Success then
					fetched = true
				else
					failed = true
				end
			end)
		end)
		if fetched or not failed then
			statusLabel.Visible = false
		else
			warn("[RequestMap] the notice board picture did not load: " .. Layout.Background)
			statusLabel.Text = "The map picture did not load. Names are shown instead."
			for _, entry in buttons do
				entry.fallback.Visible = true
			end
		end
	end)
	-- Load every picture of the card and the map up front, so the card never
	-- opens half drawn while its pictures are still downloading.
	task.spawn(function()
		local ids = {}
		for _, id in Assets do
			table.insert(ids, id)
		end
		for _, entry in Layout.Districts do
			table.insert(ids, entry.image)
		end
		pcall(function()
			ContentProvider:PreloadAsync(ids, function(id, status)
				if status ~= Enum.AssetFetchStatus.Success then
					warn(`[RequestMap] picture did not load: {id} ({status.Name})`)
					-- A district's name picture that fails shows its name as text,
					-- so the button is never an invisible tap area.
					for districtId, entry in Layout.Districts do
						if entry.image == id and buttons[districtId] then
							buttons[districtId].fallback.Visible = true
						end
					end
				end
			end)
		end)
	end)
	action = Net.waitFor("RequestAction")
	Net.waitFor("RequestState").OnClientEvent:Connect(onState)
	action:FireServer("hello")
end

return RequestMapController
