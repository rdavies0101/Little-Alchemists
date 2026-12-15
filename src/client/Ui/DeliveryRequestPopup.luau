--!nonstrict
-- The delivery request card (from the Delivery Request Kit). Client only.
-- Popup.Open(host, order, onAccept) shows a customer, the potion they want,
-- the rewards and an accept button inside `host`. The server decides
-- everything; accepting only tracks the request.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")

local Assets = require(script.Parent.DeliveryRequestAssets)
local Layout = require(script.Parent.DeliveryRequestLayout)

local Popup = {}
local active = setmetatable({}, { __mode = "k" })
local INK = Color3.fromRGB(70, 31, 68)
local CREAM = Color3.fromRGB(255, 239, 207)
-- Customer rarity text colours: common, uncommon, rare.
local RARITY_COLORS =
	{ Color3.fromRGB(235, 225, 205), Color3.fromRGB(130, 220, 140), Color3.fromRGB(215, 140, 255) }
local W, H = 960, 620

local function place(obj, key)
	local b = assert(Layout[key], key)
	obj.Position = UDim2.fromScale(b[1] / W, b[2] / H)
	obj.Size = UDim2.fromScale(b[3] / W, b[4] / H)
end

-- The customer: a clone of a shared portrait model, shown in a ViewportFrame.
local function customerView(parent, portrait)
	if not portrait or not portrait:IsA("Model") then
		return false
	end
	local clone = portrait:Clone()
	if not clone:FindFirstChildWhichIsA("BasePart", true) then
		clone:Destroy()
		return false
	end
	for _, v in clone:GetDescendants() do
		if v:IsA("BasePart") then
			v.Anchored = true
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
		end
	end
	local vp = Instance.new("ViewportFrame")
	vp.Name = "CustomerModel"
	vp.BackgroundTransparency = 1
	vp.ZIndex = parent.ZIndex + 3
	vp.Ambient = Color3.fromRGB(185, 177, 168)
	vp.LightColor = Color3.fromRGB(255, 233, 207)
	vp.LightDirection = Vector3.new(-1, -1, -1)
	place(vp, "customer")
	vp.Parent = parent
	local world = Instance.new("WorldModel")
	world.Parent = vp
	clone.Parent = world
	-- Rare looks may not be downloaded yet: stream them in without blocking the card.
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ clone })
		end)
	end)
	clone:PivotTo(CFrame.new())
	local cf, size = clone:GetBoundingBox()
	local cam = Instance.new("Camera")
	cam.FieldOfView = 32
	cam.Parent = vp
	vp.CurrentCamera = cam
	local aspect = 298 / 447
	local tan = math.tan(math.rad(cam.FieldOfView / 2))
	local distance = math.max(size.Y / (2 * tan), size.X / (2 * tan * aspect)) * 1.18 + size.Z / 2
	-- Portraits face -Z, so the camera stands on the -Z side.
	cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(0, size.Y * 0.02, -distance), cf.Position)
	return true
end

-- A simple flask in the potion's colour (until recipes have icons).
local function flask(parent, colour, z)
	local holder = Instance.new("Frame")
	holder.Name = "Flask"
	holder.BackgroundTransparency = 1
	holder.ZIndex = z
	place(holder, "potion")
	holder.Parent = parent
	local function box(name, x, y, w, h, color, radius)
		local f = Instance.new("Frame")
		f.Name = name
		f.AnchorPoint = Vector2.new(0.5, 0)
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromScale(w, h)
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.ZIndex = z
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(radius, 0)
		c.Parent = f
		f.Parent = holder
		return f
	end
	box("Cork", 0.5, 0.04, 0.2, 0.14, Color3.fromRGB(176, 128, 82), 0.2)
	box("Neck", 0.5, 0.16, 0.22, 0.22, Color3.fromRGB(230, 240, 245), 0.12)
	local body = box("Body", 0.5, 0.3, 0.8, 0.66, Color3.fromRGB(230, 240, 245), 0.5)
	local liquid = Instance.new("Frame")
	liquid.Name = "Liquid"
	liquid.AnchorPoint = Vector2.new(0.5, 0.5)
	liquid.Position = UDim2.fromScale(0.5, 0.58)
	liquid.Size = UDim2.fromScale(0.86, 0.8)
	liquid.BackgroundColor3 = colour
	liquid.BorderSizePixel = 0
	liquid.ZIndex = z + 1
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = liquid
	liquid.Parent = body
end

function Popup.Close(host)
	if active[host] then
		active[host]:Destroy()
		active[host] = nil
	end
end

-- order: { id, districtName, seed, potionName, potionColor, message, ingredientText, ingredientColor, recipeText, rerollCost, onReroll, gold, xp, actionText }
function Popup.Open(host, order, onAccept)
	Popup.Close(host)
	local overlay = Instance.new("Frame")
	overlay.Name = "DeliveryRequestOverlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.fromRGB(38, 19, 42)
	overlay.BackgroundTransparency = 0.76
	overlay.Active = true
	overlay.ZIndex = 100
	overlay.Parent = host
	active[host] = overlay
	local card = Instance.new("Frame")
	card.Name = "RequestCard"
	card.BackgroundTransparency = 1
	card.Active = true
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.ZIndex = 101
	card.Parent = overlay
	local function resize()
		local a = overlay.AbsoluteSize
		local w = math.min(a.X * 0.94, a.Y * 0.94 * W / H, 780)
		card.Size = UDim2.fromOffset(w, w * H / W)
	end
	local conn = overlay:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	resize()
	overlay.Destroying:Connect(function()
		conn:Disconnect()
		if active[host] == overlay then
			active[host] = nil
		end
	end)
	local function image(key, asset, z, button, fit)
		local obj = Instance.new(if button then "ImageButton" else "ImageLabel")
		obj.Name = key
		obj.BackgroundTransparency = 1
		obj.Image = asset
		obj.ZIndex = card.ZIndex + z
		obj.ScaleType = if fit then Enum.ScaleType.Fit else Enum.ScaleType.Stretch
		place(obj, key)
		obj.Parent = card
		return obj
	end
	local function label(key, value, z, color, max, wrap)
		local obj = Instance.new("TextLabel")
		obj.Name = key
		obj.BackgroundTransparency = 1
		obj.Text = tostring(value or "")
		obj.TextColor3 = color or INK
		obj.TextScaled = true
		obj.TextWrapped = wrap or false
		obj.ZIndex = card.ZIndex + z
		obj.Font = Enum.Font.Garamond
		place(obj, key)
		obj.Parent = card
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MinTextSize = 1
		constraint.MaxTextSize = max or 30
		constraint.Parent = obj
		return obj
	end
	image("panel", Assets.Panel_Background, 1)
	image("header", Assets.Header_DeliveryRequest, 2, false, true)
	local close = image("close", Assets.Button_Close, 6, true, true)
	close.Activated:Connect(function()
		Popup.Close(host)
	end)
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local portraits = gui and gui:WaitForChild("RequestPortraits", 3)
	local portrait = portraits and portraits:WaitForChild(tostring(order.seed), 3)
	customerView(card, portrait)
	image("location", Assets.Location_Plate_Blank, 2)
	image("locationIcon", Assets.Icon_Location, 3, false, true)
	label("locationText", order.districtName, 4, CREAM, 34, true)
	image("potionSlot", Assets.Potion_Slot_Empty, 2)
	flask(card, order.potionColor or Color3.fromRGB(190, 120, 220), card.ZIndex + 3)
	label("potionName", order.potionName, 4, INK, 24, true)
	label("message", order.message, 4, INK, 30, true)
	local tint = RARITY_COLORS[order.rarity or 1] or RARITY_COLORS[1]
	local tag = label("rarity", order.rarityText or "", 8, tint, 20, true)
	tag.Font = Enum.Font.FredokaOne
	tag.BackgroundTransparency = 0.25
	tag.BackgroundColor3 = Color3.fromRGB(44, 33, 52)
	local tagCorner = Instance.new("UICorner")
	tagCorner.CornerRadius = UDim.new(0, 8)
	tagCorner.Parent = tag
	if order.recipeText then
		label("recipe", order.recipeText, 4, Color3.fromRGB(120, 60, 160), 24, true)
	end
	if order.ingredientText then
		label("ingredient", order.ingredientText, 4, order.ingredientColor or INK, 26, true)
	end
	image("rewards", Assets.Rewards_Strip_Blank, 2)
	image("rewardsLabel", Assets.Rewards_Label_Blank, 3)
	label("rewardsLabel", "Rewards", 4, CREAM, 26)
	image("goldChip", Assets.Reward_Chip_Blank, 3)
	image("xpChip", Assets.Reward_Chip_Blank, 3)
	image("goldIcon", Assets.Icon_Gold, 4, false, true)
	image("xpIcon", Assets.Icon_XP, 4, false, true)
	label("goldText", `+{order.gold or 0}`, 5, INK, 28)
	label("xpText", `+{order.xp or 0} XP`, 5, INK, 28)
	if order.rerollCost and order.onReroll then
		local reroll = image("reroll", Assets.Button_Primary_Blank, 5, true)
		label("rerollText", `Reroll {order.rerollCost}`, 6, CREAM, 18, true)
		reroll.Activated:Connect(function()
			order.onReroll(order.id)
			Popup.Close(host)
		end)
	end
	local accept = image("primary", Assets.Button_Primary_Blank, 5, true)
	label("primaryText", order.actionText or "Accept Order", 6, CREAM, 29)
	local busy = false
	accept.Activated:Connect(function()
		if busy then
			return
		end
		busy = true
		local ok, result = pcall(function()
			if onAccept then
				return onAccept(order.id, order)
			end
			return false
		end)
		if ok and result ~= false then
			Popup.Close(host)
		else
			busy = false
			if not ok then
				warn(result)
			end
		end
	end)
	-- Show the card once its pictures are in (at most two seconds), so it is
	-- never seen half drawn.
	local pictures = {}
	for _, child in card:GetChildren() do
		if child:IsA("ImageLabel") or child:IsA("ImageButton") then
			table.insert(pictures, child)
		end
	end
	card.Visible = false
	local function reveal()
		if card.Parent then
			card.Visible = true
		end
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(pictures)
		end)
		reveal()
	end)
	task.delay(2, reveal)
	return overlay
end

return Popup
