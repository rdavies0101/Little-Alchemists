--!strict
-- Codex artwork from Rob's UI restoration packs (Pack 01 foundations, Pack 02
-- codex book). Source PNGs live in art/ui/ at the repo root; upload them as
-- Roblox images and paste each numeric image id into `id` below.
--
-- An empty id means "not uploaded yet": the codex then draws the same layout
-- with plain coloured frames, so it works before any upload.
--
-- Book layers share a 1600 x 960 design canvas (Pack 02 manifest).
-- Slices are 9-slice centres in source-image pixels (Pack 01 manifest).

export type Layer = { id: string, pos: Vector2, size: Vector2, z: number }
export type Skin = { id: string, slice: Rect? }

local CodexArt = {}

CodexArt.CANVAS = Vector2.new(1600, 960)
-- Where page content goes on each half of the open book (design pixels).
CodexArt.LEFT_CONTENT = Rect.new(218, 120, 685, 840)
CodexArt.RIGHT_CONTENT = Rect.new(915, 120, 1382, 840)
-- The page surfaces themselves, for the plain fallback.
CodexArt.LEFT_PAGE = Rect.new(50, 28, 800, 928)
CodexArt.RIGHT_PAGE = Rect.new(800, 28, 1550, 928)

local function layer(id: string, x: number, y: number, w: number, h: number, z: number): Layer
	return { id = id, pos = Vector2.new(x, y), size = Vector2.new(w, h), z = z }
end

-- Pack 02: the open book, back to front.
CodexArt.book = {
	Binding_Left = layer("", 0, 32, 800, 916, 10),
	Binding_Right = layer("", 800, 32, 800, 916, 10),
	PageStack_Left = layer("", 50, 28, 750, 900, 20),
	PageStack_Right = layer("", 800, 28, 750, 900, 20),
	Page_Left = layer("", 50, 28, 750, 900, 30),
	Page_Right = layer("", 800, 28, 750, 900, 30),
	Gutter_Left = layer("", 610, 28, 190, 900, 40),
	Gutter_Right = layer("", 800, 28, 190, 900, 40),
	Spine_Seam = layer("", 788, 91, 24, 830, 41),
	PageBorder_Left = layer("", 50, 28, 750, 900, 45),
	PageBorder_Right = layer("", 800, 28, 750, 900, 45),
	Botanical_Lower_Left = layer("", 77, 575, 142, 274, 50),
	Botanical_Lower_Right = layer("", 1381, 575, 142, 274, 50),
	Botanical_Upper_Left = layer("", 67, 68, 118, 156, 50),
	Botanical_Upper_Right = layer("", 1415, 68, 118, 156, 50),
	Ribbon_Bookmark = layer("", 770, 802, 74, 155, 55),
	BrassCorner_TL = layer("", 10, 35, 120, 120, 60),
	BrassCorner_TR = layer("", 1470, 35, 120, 120, 60),
	BrassCorner_BL = layer("", 10, 821, 120, 120, 60),
	BrassCorner_BR = layer("", 1470, 821, 120, 120, 60),
} :: { [string]: Layer }

-- Pack 01: controls and the single-page (phone) panel.
CodexArt.skin = {
	Panel_Parchment = { id = "", slice = Rect.new(42, 42, 470, 342) },
	Panel_Leather = { id = "", slice = Rect.new(42, 42, 470, 342) },
	Tab_Active = { id = "", slice = Rect.new(38, 38, 346, 90) },
	Tab_Inactive = { id = "", slice = Rect.new(38, 38, 346, 90) },
	Card_Default = { id = "", slice = Rect.new(30, 30, 482, 82) },
	Round_Button = { id = "", slice = nil },
	Glyph_Close = { id = "", slice = nil },
	Divider_Celestial = { id = "", slice = nil },
} :: { [string]: Skin }

local function valid(id: string): boolean
	local n = tonumber(id)
	return n ~= nil and n > 0
end

-- "rbxassetid://123" for an uploaded image, nil while it is still blank.
function CodexArt.image(id: string): string?
	return if valid(id) then `rbxassetid://{id}` else nil
end

-- True once every book layer has an id (a half-built book looks worse than
-- the plain fallback, so the layers are all-or-nothing).
function CodexArt.bookReady(): boolean
	for _, l in CodexArt.book do
		if not valid(l.id) then
			return false
		end
	end
	return true
end

return CodexArt
