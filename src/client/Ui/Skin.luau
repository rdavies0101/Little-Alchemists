--!strict
-- Puts uploaded UI art behind existing frames and buttons. Every function is a
-- no-op while an image's id is still blank in UiArt, so screens keep their
-- flat coloured look until the art arrives, then switch over with no other
-- code change. Text always stays live on top (never baked into the art).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiArt = require(ReplicatedStorage.Shared.Ui.UiArt)

local SKIN_NAME = "Skin"
local MAX_SLICE_SCALE = 0.5
-- How long to wait for art to load before giving up and keeping the flat look.
local LOAD_TIMEOUT = 8

local Skin = {}

local function designHeight(gui: GuiObject): number
	local h = gui.Size.Y.Offset
	if h <= 0 then
		h = gui.AbsoluteSize.Y
	end
	return math.max(h, 1)
end

local function applyEntry(image: ImageLabel, entry: UiArt.Entry, height: number)
	image.Image = entry.id
	local slice = entry.slice
	if slice then
		image.ScaleType = Enum.ScaleType.Slice
		image.SliceCenter = slice
		-- Shrink the corners so both edges fit the element's height.
		-- The pack art is symmetric, so the bottom edge matches the top.
		image.SliceScale = math.min(MAX_SLICE_SCALE, (height - 4) / (2 * slice.Min.Y))
	else
		image.ScaleType = Enum.ScaleType.Fit
	end
end

-- The skin image behind `gui`, if it has one.
function Skin.of(gui: GuiObject): ImageLabel?
	local image = gui:FindFirstChild(SKIN_NAME)
	if image and image:IsA("ImageLabel") then
		return image
	end
	return nil
end

function Skin.isSkinned(gui: GuiObject): boolean
	return Skin.of(gui) ~= nil
end

-- Draw art `name` behind `gui` (a panel, card, tile...). Hides the flat
-- background and its outline. Returns the image, or nil if not uploaded.
function Skin.backdrop(gui: GuiObject, name: string): ImageLabel?
	local entry = UiArt.get(name)
	if not entry then
		return nil
	end
	local image: ImageLabel
	local existing = Skin.of(gui)
	if existing then
		image = existing
	else
		image = Instance.new("ImageLabel")
		image.Name = SKIN_NAME
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromScale(1, 1)
		image.ZIndex = 0 -- under the element's own children
		image.Parent = gui
	end
	applyEntry(image, entry, designHeight(gui))

	-- The flat look stays until the image has really loaded. If it never loads
	-- (not approved yet, bad id, no network) the image is removed and the flat
	-- look stays, so a screen is never left with no background at all.
	local function reveal()
		gui.BackgroundTransparency = 1
		for _, child in gui:GetChildren() do
			if child:IsA("UIStroke") then
				child.Enabled = false
			end
		end
	end
	if image.IsLoaded then
		reveal()
	else
		local settled = false
		image:GetPropertyChangedSignal("IsLoaded"):Connect(function()
			if image.IsLoaded and not settled then
				settled = true
				reveal()
			end
		end)
		task.delay(LOAD_TIMEOUT, function()
			if not settled then
				settled = true
				if image.IsLoaded then
					reveal()
				else
					image:Destroy()
				end
			end
		end)
	end
	return image
end

-- Swap a skinned element to another state's art (Card_Selected, ...).
-- Returns false when the element isn't skinned, so callers fall back to
-- their flat colours.
function Skin.setState(gui: GuiObject, name: string): boolean
	local image = Skin.of(gui)
	local entry = UiArt.get(name)
	if not image or not entry then
		return false
	end
	applyEntry(image, entry, designHeight(gui))
	return true
end

-- Button art with pressed and disabled states. kind: "Primary" | "Secondary".
function Skin.button(b: GuiButton, kind: string)
	if not Skin.backdrop(b, `Button_{kind}_Normal`) then
		return
	end
	b:SetAttribute("SkinKind", kind)
	b.AutoButtonColor = false
	b.MouseButton1Down:Connect(function()
		if b.Active then
			Skin.setState(b, `Button_{kind}_Pressed`)
		end
	end)
	local function release()
		if b.Active then
			Skin.setState(b, `Button_{kind}_Normal`)
		end
	end
	b.MouseButton1Up:Connect(release)
	b.MouseLeave:Connect(release)
end

-- Grey out a button and stop it taking input. Works skinned or flat.
function Skin.setEnabled(b: GuiButton, enabled: boolean)
	b.Active = enabled
	b.AutoButtonColor = enabled and not Skin.isSkinned(b)
	local kind = b:GetAttribute("SkinKind")
	if typeof(kind) == "string" then
		Skin.setState(b, if enabled then `Button_{kind}_Normal` else `Button_{kind}_Disabled`)
	end
end

-- A standalone image (icon, glyph, log...) inside `parent`, or nil until the
-- art is uploaded. `id` may be an art name or a raw image id.
function Skin.icon(parent: Instance, nameOrId: string, size: UDim2): ImageLabel?
	local id: string? = nil
	if string.sub(nameOrId, 1, 13) == "rbxassetid://" then
		id = nameOrId
	else
		local entry = UiArt.get(nameOrId)
		id = entry and entry.id
	end
	if not id then
		return nil
	end
	local image = Instance.new("ImageLabel")
	image.Name = "Icon"
	image.BackgroundTransparency = 1
	image.Size = size
	image.ScaleType = Enum.ScaleType.Fit
	image.Image = id
	image.Parent = parent
	return image
end

-- White art tinted by the frame's own colour, so code that recolours the
-- frame (bar fills, crush dots) keeps working. Default art: the progress fill.
function Skin.tintedFill(fill: Frame, name: string?)
	local found = Skin.backdrop(fill, name or "LA_Progress_Fill")
	if not found then
		return
	end
	local image: ImageLabel = found
	image.ImageColor3 = fill.BackgroundColor3
	fill:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		image.ImageColor3 = fill.BackgroundColor3
	end)
end

return Skin
