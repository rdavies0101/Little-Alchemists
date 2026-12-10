--!strict
-- Every UI image the game uses, by name. Paste each uploaded image's id
-- ("rbxassetid://123...") next to its name. A blank id means "not uploaded
-- yet": the UI then keeps its plain flat look, so nothing breaks while art is
-- still on its way. Names match the PNG file names (see the brewing UI asset
-- spec doc) so a bulk import can be copied straight in.
--
-- Slice centres are in source-image pixels, from each pack's manifest.

export type Entry = {
	id: string,
	slice: Rect?, -- 9-slice centre; nil = draw whole (icons, sockets)
}

local function art(id: string, slice: Rect?): Entry
	return { id = id, slice = slice }
end

local PANEL = Rect.new(42, 42, 470, 342)
local CARD = Rect.new(30, 30, 482, 82)
local BUTTON = Rect.new(64, 58, 448, 70)
local TAB = Rect.new(38, 38, 346, 90)
local BAR = Rect.new(24, 24, 488, 24) -- progress/gauge tracks (new art, 512x48)

local entries: { [string]: Entry } = {
	-- Pack01 foundations -----------------------------------------------------
	Panel_Parchment = art("", PANEL),
	Panel_Leather = art("", PANEL),
	Card_Default = art("", CARD),
	Card_Selected = art("", CARD),
	Card_Done = art("", CARD), -- new: green-edged card
	Button_Primary_Normal = art("", BUTTON),
	Button_Primary_Pressed = art("", BUTTON),
	Button_Primary_Disabled = art("", BUTTON),
	Button_Secondary_Normal = art("", BUTTON),
	Button_Secondary_Pressed = art("", BUTTON),
	Button_Secondary_Disabled = art("", BUTTON),
	Tab_Active = art("", TAB),
	Tab_Inactive = art("", TAB),
	Socket_Empty = art(""),
	Socket_Filled = art(""),
	Socket_Selected = art(""),
	Socket_Disabled = art(""),
	Round_Button = art(""),
	Glyph_Close = art(""),
	Glyph_Star = art(""),
	Glyph_Plus = art(""),

	-- Pack03 layers (brewing) -------------------------------------------------
	Steam_Wisp_1 = art(""),
	Brew_Bubbles = art(""),
	Brew_Sparkles = art(""),
	Brew_Glow = art(""),
	Alchemy_Circle = art(""),
	Socket_Halo = art(""),
	Potion_Glass = art(""),
	Potion_Liquid = art(""),
	Potion_Seal = art(""),
	Preset_Favourite = art(""), -- star, full
	Preset_Favourite_Empty = art(""), -- star, empty

	-- New art (spec): bars, gauges, prep stations, feedback ---------------------
	Bar_Track = art("", BAR),
	Bar_Fill = art("", BAR), -- white, tinted in code
	Gauge_Heat_Icon = art(""),
	Gauge_Stir_Icon = art(""),
	Chop_Board = art("", Rect.new(48, 48, 976, 80)), -- lane, 1024x128
	Chop_Note = art(""),
	Chop_Blade = art(""),
	Crush_Bowl = art(""),
	Crush_Pestle = art(""),
	Steep_Jar = art(""),
	Grade_Perfect = art(""),
	Grade_Great = art(""),
	Grade_Good = art(""),
	Grade_Miss = art(""),
	Log_Kindling = art(""),
	Log_Split = art(""),
	Log_Big = art(""),
}

-- Ingredient icons: LA_Ing_<Name> in the spec, keyed here by ingredient id.
local ingredients: { [string]: string } = {
	sunbloom = "",
	frostmint = "",
	mendleaf = "",
	windseed = "",
	hushpetal = "",
	emberroot = "",
	fourleaf_clover = "",
	glowcap = "",
	puffball = "",
	stonecap = "",
	hearth_truffle = "",
	dreaming_morel = "",
	moonberry = "",
	swiftreed = "",
	riverlily = "",
	moonlotus = "",
	quartz = "",
	amberstone = "",
	rime_crystal = "",
	moonstone = "",
	honeybell = "",
	dragon_pepper = "",
	starglass = "",
	phoenix_ember = "",
}

-- Log icons by fuel id.
local fuels: { [string]: string } = {
	kindling = "Log_Kindling",
	split = "Log_Split",
	big = "Log_Big",
}

local UiArt = {}

-- The entry for `name` if its image has been uploaded, else nil.
function UiArt.get(name: string): Entry?
	local e = entries[name]
	if e and e.id ~= "" then
		return e
	end
	return nil
end

function UiArt.has(name: string): boolean
	return UiArt.get(name) ~= nil
end

-- Image id for an ingredient's icon, or nil until it's uploaded.
function UiArt.ingredient(ingredientId: string): string?
	local id = ingredients[ingredientId]
	if id and id ~= "" then
		return id
	end
	return nil
end

-- Art name for a fuel's log icon (may itself be blank).
function UiArt.fuel(fuelId: string): string?
	return fuels[fuelId]
end

return table.freeze(UiArt)
