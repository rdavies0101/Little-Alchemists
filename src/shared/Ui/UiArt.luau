--!strict
-- Every UI image the game uses, keyed exactly like Image_Upload_Index.csv in
-- Rob's UI Polish pack (LittleAlchemists_UI_Polish_Pilot_v1.zip), so ids can be
-- pasted straight across. Paste each uploaded image's id ("rbxassetid://123...")
-- as the first argument. A blank id means "not uploaded yet": the UI keeps its
-- plain flat look, so nothing breaks while ids are missing.
--
-- Slice centres (9-slice, source-image pixels) are from the pack's
-- UiArtSlices. The PNGs themselves are in art/ui/ in this repo.

export type Entry = {
	id: string,
	slice: Rect?, -- 9-slice centre; nil = draw whole (icons, sockets)
}

local function art(id: string, slice: Rect?): Entry
	return { id = id, slice = slice }
end

local entries: { [string]: Entry } = {
	EnchantedPanelPurple = art("rbxassetid://91319781618614", Rect.new(36, 36, 252, 252)),
	EnchantedPanelCream = art("rbxassetid://93179209153303", Rect.new(36, 36, 252, 252)),
	EnchantedButtonPrimary = art("rbxassetid://131866845801929", Rect.new(30, 30, 258, 84)),
	EnchantedButtonSecondary = art("rbxassetid://114347038063793", Rect.new(30, 30, 258, 84)),
	EnchantedToast = art("rbxassetid://83181441264308", Rect.new(36, 36, 504, 108)),
	EnchantedCoin = art("rbxassetid://80812227529288"),
	-- Pack01 foundations ----------------------------------------------------
	Parchment_Texture = art(""),
	Purple_Leather_Texture = art(""),
	Panel_Parchment = art("", Rect.new(42, 42, 470, 342)),
	Panel_Leather = art("", Rect.new(42, 42, 470, 342)),
	Card_Default = art("", Rect.new(30, 30, 482, 82)),
	Card_Selected = art("", Rect.new(30, 30, 482, 82)),
	Button_Primary_Normal = art("", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Normal = art("", Rect.new(64, 58, 448, 70)),
	Button_Primary_Pressed = art("", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Pressed = art("", Rect.new(64, 58, 448, 70)),
	Button_Primary_Disabled = art("", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Disabled = art("", Rect.new(64, 58, 448, 70)),
	Tab_Active = art("", Rect.new(38, 38, 346, 90)),
	Tab_Inactive = art("", Rect.new(38, 38, 346, 90)),
	Socket_Empty = art(""),
	Socket_Filled = art(""),
	Socket_Selected = art(""),
	Socket_Disabled = art(""),
	Round_Button = art(""),
	Divider_Celestial = art(""),
	Corner_Brass_TL = art(""),
	Corner_Page_TL = art(""),
	Flourish_Laurel = art(""),
	Flourish_Lavender_BL = art(""),
	Glyph_Plus = art(""),
	Glyph_Close = art(""),
	Glyph_Star = art(""),
	-- Pack03 brewing layers -------------------------------------------------
	Cauldron_Body = art(""),
	Cauldron_Liquid = art(""),
	Cauldron_Rim = art(""),
	Brew_Glow = art(""),
	Steam_Wisp_1 = art(""),
	Steam_Wisp_2 = art(""),
	Steam_Wisp_3 = art(""),
	Brew_Bubbles = art(""),
	Brew_Sparkles = art(""),
	Alchemy_Circle = art(""),
	Socket_Halo = art(""),
	Potion_Liquid = art(""),
	Potion_Glass = art(""),
	Potion_Seal = art(""),
	Preset_Favourite = art(""),
	Preset_Favourite_Empty = art(""),
	-- Pack02 codex (page turns) ---------------------------------------------
	Turn_Page_Front = art(""),
	Turn_Page_Back = art(""),
	-- Polish Batch1: ingredients, prep overlays, rarity, categories ---------
	LA_Category_Garden = art(""),
	LA_Category_Reed = art(""),
	LA_Ing_Coppercarrot = art(""),
	LA_Ing_LanternSquash = art(""),
	LA_Ing_RainwillowBark = art(""),
	LA_Ing_Honeysap = art(""),
	LA_Ing_Amberstone = art(""),
	LA_Ing_DragonPepper = art(""),
	LA_Ing_DreamingMorel = art(""),
	LA_Ing_Emberroot = art(""),
	LA_Ing_FourleafClover = art(""),
	LA_Ing_Frostmint = art(""),
	LA_Ing_GildedOverlay = art(""),
	LA_Ing_Glowcap = art(""),
	LA_Ing_HearthTruffle = art(""),
	LA_Ing_Honeybell = art(""),
	LA_Ing_Hushpetal = art(""),
	LA_Ing_Mendleaf = art(""),
	LA_Ing_Moonberry = art(""),
	LA_Ing_Moonlotus = art(""),
	LA_Ing_Moonstone = art(""),
	LA_Ing_PhoenixEmber = art(""),
	LA_Ing_Puffball = art(""),
	LA_Ing_Quartz = art(""),
	LA_Ing_RimeCrystal = art(""),
	LA_Ing_Riverlily = art(""),
	LA_Ing_Starglass = art(""),
	LA_Ing_Stonecap = art(""),
	LA_Ing_Sunbloom = art(""),
	LA_Ing_Swiftreed = art(""),
	LA_Ing_Windseed = art(""),
	LA_Prep_Chopped = art(""),
	LA_Prep_Crushed = art(""),
	LA_Prep_Steeped = art(""),
	LA_Rarity_Common = art(""),
	LA_Rarity_Mythic = art(""),
	LA_Rarity_Rare = art(""),
	LA_Rarity_Uncommon = art(""),
	-- Polish Batch2: stations, gauges, bars, wood, toasts, tutorial ---------
	LA_Action_Chop = art(""),
	LA_Action_Crush = art(""),
	LA_Badge_Count = art("", Rect.new(24, 24, 72, 40)),
	LA_Card_Done = art("", Rect.new(30, 30, 482, 82)),
	LA_Chop_Board = art("", Rect.new(56, 32, 968, 96)),
	LA_Chop_Cleaver = art(""),
	LA_Chop_HitGlow = art(""),
	LA_Chop_NoteRound = art(""),
	LA_Chop_NoteSlice = art(""),
	LA_Chop_NoteStalk = art(""),
	LA_Crush_FinishMarker = art(""),
	LA_Crush_Mortar = art(""),
	LA_Crush_Pestle = art(""),
	LA_Crush_RibbonCap = art(""),
	LA_Crush_RibbonDot = art(""),
	LA_Gauge_Down = art(""),
	LA_Gauge_Heat = art("rbxassetid://93872101469414"),
	LA_Gauge_Needle = art(""),
	LA_Gauge_Stir = art("rbxassetid://92911960913642"),
	LA_Gauge_TargetBracket = art(""),
	LA_Gauge_Track = art("", Rect.new(32, 24, 480, 40)),
	LA_Gauge_Up = art(""),
	LA_Progress_Fill = art("", Rect.new(24, 17, 488, 31)),
	LA_Progress_Track = art("", Rect.new(24, 17, 488, 31)),
	LA_Steep_CollectPulse = art(""),
	LA_Steep_GaugeTrack = art(""),
	LA_Steep_Jar = art(""),
	LA_Steep_PerfectBand = art("", Rect.new(24, 20, 488, 44)),
	LA_Toast_Bubble = art("", Rect.new(40, 40, 472, 120)),
	LA_Toast_Tail = art(""),
	LA_Tutorial_HandHold = art(""),
	LA_Tutorial_HandTap = art(""),
	LA_Wood_BigLog = art(""),
	LA_Wood_Kindling = art(""),
	LA_Wood_SandScoop = art(""),
	LA_Wood_SplitLog = art(""),
	-- Polish Batch3: bottles, effects, grades, quality, feedback ------------
	LA_Bottle_Glow = art(""),
	LA_Bottle_Grand_Cork = art(""),
	LA_Bottle_Grand_Glass = art(""),
	LA_Bottle_Grand_Liquid = art(""),
	LA_Bottle_Minor_Cork = art(""),
	LA_Bottle_Minor_Glass = art(""),
	LA_Bottle_Minor_Liquid = art(""),
	LA_Bottle_Strong_Cork = art(""),
	LA_Bottle_Strong_Glass = art(""),
	LA_Bottle_Strong_Liquid = art(""),
	LA_Combo_Backing = art(""),
	LA_Effect_Calm = art(""),
	LA_Effect_Cooling = art(""),
	LA_Effect_Healing = art(""),
	LA_Effect_Luck = art(""),
	LA_Effect_NightSight = art(""),
	LA_Effect_Protection = art(""),
	LA_Effect_Stamina = art(""),
	LA_Effect_Swiftness = art(""),
	LA_Effect_Warmth = art(""),
	LA_Feedback_StarBurst = art(""),
	LA_Grade_Good = art(""),
	LA_Grade_Great = art(""),
	LA_Grade_Miss = art(""),
	LA_Grade_Perfect = art(""),
	LA_Quality_Fill = art("", Rect.new(32, 24, 480, 40)),
	LA_Quality_StarTick = art(""),
	LA_Quality_Track = art("", Rect.new(32, 24, 480, 40)),
}

-- Ingredient id -> its icon's key.
local ingredients: { [string]: string } = {
	coppercarrot = "LA_Ing_Coppercarrot",
	lantern_squash = "LA_Ing_LanternSquash",
	rainwillow_bark = "LA_Ing_RainwillowBark",
	honeysap = "LA_Ing_Honeysap",
	sunbloom = "LA_Ing_Sunbloom",
	frostmint = "LA_Ing_Frostmint",
	mendleaf = "LA_Ing_Mendleaf",
	windseed = "LA_Ing_Windseed",
	hushpetal = "LA_Ing_Hushpetal",
	emberroot = "LA_Ing_Emberroot",
	fourleaf_clover = "LA_Ing_FourleafClover",
	glowcap = "LA_Ing_Glowcap",
	puffball = "LA_Ing_Puffball",
	stonecap = "LA_Ing_Stonecap",
	hearth_truffle = "LA_Ing_HearthTruffle",
	dreaming_morel = "LA_Ing_DreamingMorel",
	moonberry = "LA_Ing_Moonberry",
	swiftreed = "LA_Ing_Swiftreed",
	riverlily = "LA_Ing_Riverlily",
	moonlotus = "LA_Ing_Moonlotus",
	quartz = "LA_Ing_Quartz",
	amberstone = "LA_Ing_Amberstone",
	rime_crystal = "LA_Ing_RimeCrystal",
	moonstone = "LA_Ing_Moonstone",
	honeybell = "LA_Ing_Honeybell",
	dragon_pepper = "LA_Ing_DragonPepper",
	starglass = "LA_Ing_Starglass",
	phoenix_ember = "LA_Ing_PhoenixEmber",
}

-- Fuel id -> its log icon's key.
local fuels: { [string]: string } = {
	kindling = "LA_Wood_Kindling",
	split = "LA_Wood_SplitLog",
	big = "LA_Wood_BigLog",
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

-- Every uploaded image id (for preloading).
function UiArt.allIds(): { string }
	local seen: { [string]: boolean } = {}
	local list: { string } = {}
	for _, e in entries do
		if e.id ~= "" and not seen[e.id] then
			seen[e.id] = true
			table.insert(list, e.id)
		end
	end
	return list
end

-- Image id for an ingredient's icon, or nil until it's uploaded.
function UiArt.ingredient(ingredientId: string): string?
	local key = ingredients[ingredientId]
	local e = key and UiArt.get(key)
	return e and e.id
end

-- Art key for a fuel's log icon (its id may still be blank).
function UiArt.fuel(fuelId: string): string?
	return fuels[fuelId]
end

return table.freeze(UiArt)
