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
	Parchment_Texture = art("rbxassetid://98373391965978"),
	Purple_Leather_Texture = art("rbxassetid://107674289541009"),
	Panel_Parchment = art("rbxassetid://88250284739634", Rect.new(42, 42, 470, 342)),
	Panel_Leather = art("rbxassetid://80740850517773", Rect.new(42, 42, 470, 342)),
	Card_Default = art("rbxassetid://116958470668219", Rect.new(30, 30, 482, 82)),
	Card_Selected = art("rbxassetid://99447278884327", Rect.new(30, 30, 482, 82)),
	Button_Primary_Normal = art("rbxassetid://73039754074683", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Normal = art("rbxassetid://75390969256667", Rect.new(64, 58, 448, 70)),
	Button_Primary_Pressed = art("rbxassetid://116030744822091", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Pressed = art("rbxassetid://110726075231604", Rect.new(64, 58, 448, 70)),
	Button_Primary_Disabled = art("rbxassetid://105629073315896", Rect.new(64, 58, 448, 70)),
	Button_Secondary_Disabled = art("rbxassetid://122219606166051", Rect.new(64, 58, 448, 70)),
	Tab_Active = art("rbxassetid://118912933214148", Rect.new(38, 38, 346, 90)),
	Tab_Inactive = art("rbxassetid://85287715253381", Rect.new(38, 38, 346, 90)),
	Socket_Empty = art("rbxassetid://96597755279351"),
	Socket_Filled = art("rbxassetid://136507805636160"),
	Socket_Selected = art("rbxassetid://96476886764594"),
	Socket_Disabled = art("rbxassetid://104692804290580"),
	Round_Button = art("rbxassetid://128075293482997"),
	Divider_Celestial = art("rbxassetid://107835629755192"),
	Corner_Brass_TL = art("rbxassetid://92452671208093"),
	Corner_Page_TL = art("rbxassetid://86902110118053"),
	Flourish_Laurel = art("rbxassetid://136706809380472"),
	Flourish_Lavender_BL = art("rbxassetid://76627128343227"),
	Glyph_Plus = art("rbxassetid://76467383228705"),
	Glyph_Close = art("rbxassetid://123377468659418"),
	Glyph_Star = art("rbxassetid://114043821925057"),
	-- Pack03 brewing layers -------------------------------------------------
	Cauldron_Body = art("rbxassetid://139715686817263"),
	Cauldron_Liquid = art("rbxassetid://105069981544396"),
	Cauldron_Rim = art("rbxassetid://104381939222785"),
	Brew_Glow = art("rbxassetid://132386078511704"),
	Steam_Wisp_1 = art("rbxassetid://90126867223686"),
	Steam_Wisp_2 = art("rbxassetid://133876262786811"),
	Steam_Wisp_3 = art("rbxassetid://113862833277620"),
	Brew_Bubbles = art("rbxassetid://133606787920283"),
	Brew_Sparkles = art("rbxassetid://102810751937156"),
	Alchemy_Circle = art("rbxassetid://135581807914377"),
	Socket_Halo = art("rbxassetid://104918719257669"),
	Potion_Liquid = art("rbxassetid://108359041378040"),
	Potion_Glass = art("rbxassetid://75610589089316"),
	Potion_Seal = art("rbxassetid://121977906375406"),
	Preset_Favourite = art("rbxassetid://77009395222558"),
	Preset_Favourite_Empty = art("rbxassetid://82931403962951"),
	-- Pack02 codex (page turns) ---------------------------------------------
	Turn_Page_Front = art(""),
	Turn_Page_Back = art(""),
	-- Polish Batch1: ingredients, prep overlays, rarity, categories ---------
	LA_Category_Garden = art("rbxassetid://135774192265620"),
	LA_Category_Reed = art("rbxassetid://105215881778589"),
	LA_Ing_Coppercarrot = art(""),
	LA_Ing_LanternSquash = art(""),
	LA_Ing_RainwillowBark = art(""),
	LA_Ing_Honeysap = art(""),
	LA_Ing_Amberstone = art("rbxassetid://116540327357818"),
	LA_Ing_DragonPepper = art("rbxassetid://127231115126592"),
	LA_Ing_DreamingMorel = art("rbxassetid://73873481943977"),
	LA_Ing_Emberroot = art("rbxassetid://125930681723901"),
	LA_Ing_FourleafClover = art("rbxassetid://108870569362979"),
	LA_Ing_Frostmint = art("rbxassetid://104605853144935"),
	LA_Ing_GildedOverlay = art("rbxassetid://80791615557379"),
	LA_Ing_Glowcap = art("rbxassetid://89698740863150"),
	LA_Ing_HearthTruffle = art("rbxassetid://98389876891827"),
	LA_Ing_Honeybell = art("rbxassetid://94969384966705"),
	LA_Ing_Hushpetal = art("rbxassetid://72487719562023"),
	LA_Ing_Mendleaf = art("rbxassetid://97219262370232"),
	LA_Ing_Moonberry = art("rbxassetid://125653393910697"),
	LA_Ing_Moonlotus = art("rbxassetid://92442535685585"),
	LA_Ing_Moonstone = art("rbxassetid://70406394823697"),
	LA_Ing_PhoenixEmber = art("rbxassetid://118296200662339"),
	LA_Ing_Puffball = art("rbxassetid://73460379471386"),
	LA_Ing_Quartz = art("rbxassetid://98023529568673"),
	LA_Ing_RimeCrystal = art("rbxassetid://91889929732995"),
	LA_Ing_Riverlily = art("rbxassetid://114336172098067"),
	LA_Ing_Starglass = art("rbxassetid://115393201041297"),
	LA_Ing_Stonecap = art("rbxassetid://135409928925647"),
	LA_Ing_Sunbloom = art("rbxassetid://132519820348505"),
	LA_Ing_Swiftreed = art("rbxassetid://93207073907288"),
	LA_Ing_Windseed = art("rbxassetid://83222380374095"),
	LA_Prep_Chopped = art("rbxassetid://75609895752863"),
	LA_Prep_Crushed = art("rbxassetid://139345971295214"),
	LA_Prep_Steeped = art("rbxassetid://105463987225129"),
	LA_Rarity_Common = art("rbxassetid://115411031383975"),
	LA_Rarity_Mythic = art("rbxassetid://110644033252878"),
	LA_Rarity_Rare = art("rbxassetid://92280284962467"),
	LA_Rarity_Uncommon = art("rbxassetid://72588733048879"),
	-- Polish Batch2: stations, gauges, bars, wood, toasts, tutorial ---------
	LA_Action_Chop = art("rbxassetid://82067132046018"),
	LA_Action_Crush = art("rbxassetid://97253375787922"),
	LA_Badge_Count = art("rbxassetid://75879482821314", Rect.new(24, 24, 72, 40)),
	LA_Card_Done = art("rbxassetid://88372737325342", Rect.new(30, 30, 482, 82)),
	LA_Chop_Board = art("rbxassetid://138189240696705", Rect.new(56, 32, 968, 96)),
	LA_Chop_Cleaver = art("rbxassetid://108175668301078"),
	LA_Chop_HitGlow = art("rbxassetid://83874197602740"),
	LA_Chop_NoteRound = art("rbxassetid://128077543023572"),
	LA_Chop_NoteSlice = art("rbxassetid://120888162763310"),
	LA_Chop_NoteStalk = art("rbxassetid://86185221228286"),
	LA_Crush_FinishMarker = art("rbxassetid://74631609672916"),
	LA_Crush_Mortar = art("rbxassetid://116512662172137"),
	LA_Crush_Pestle = art("rbxassetid://75948719858736"),
	LA_Crush_RibbonCap = art("rbxassetid://137379379883858"),
	LA_Crush_RibbonDot = art("rbxassetid://82992635201872"),
	LA_Gauge_Down = art("rbxassetid://107501909243452"),
	LA_Gauge_Heat = art("rbxassetid://93872101469414"),
	LA_Gauge_Needle = art("rbxassetid://119088341651492"),
	LA_Gauge_Stir = art("rbxassetid://92911960913642"),
	LA_Gauge_TargetBracket = art("rbxassetid://93528097742642"),
	LA_Gauge_Track = art("rbxassetid://79406714639696", Rect.new(32, 24, 480, 40)),
	LA_Gauge_Up = art("rbxassetid://139236049364566"),
	LA_Progress_Fill = art("rbxassetid://120954250133997", Rect.new(24, 17, 488, 31)),
	LA_Progress_Track = art("rbxassetid://135820064200778", Rect.new(24, 17, 488, 31)),
	LA_Steep_CollectPulse = art("rbxassetid://108352610664068"),
	LA_Steep_GaugeTrack = art("rbxassetid://80871087325198"),
	LA_Steep_Jar = art("rbxassetid://109252035686667"),
	LA_Steep_PerfectBand = art("rbxassetid://71818193169986", Rect.new(24, 20, 488, 44)),
	LA_Toast_Bubble = art("rbxassetid://134002390474735", Rect.new(40, 40, 472, 120)),
	LA_Toast_Tail = art("rbxassetid://120311756263346"),
	LA_Tutorial_HandHold = art("rbxassetid://89181807205652"),
	LA_Tutorial_HandTap = art("rbxassetid://96462392924222"),
	LA_Wood_BigLog = art("rbxassetid://131671510271544"),
	LA_Wood_Kindling = art("rbxassetid://117413059566670"),
	LA_Wood_SandScoop = art("rbxassetid://76032460163063"),
	LA_Wood_SplitLog = art("rbxassetid://131487049139445"),
	-- Polish Batch3: bottles, effects, grades, quality, feedback ------------
	LA_Bottle_Glow = art("rbxassetid://92188872198373"),
	LA_Bottle_Grand_Cork = art("rbxassetid://129481917750417"),
	LA_Bottle_Grand_Glass = art("rbxassetid://82451774306927"),
	LA_Bottle_Grand_Liquid = art("rbxassetid://106427650714706"),
	LA_Bottle_Minor_Cork = art("rbxassetid://136128711873361"),
	LA_Bottle_Minor_Glass = art("rbxassetid://106525404227852"),
	LA_Bottle_Minor_Liquid = art("rbxassetid://126110495847155"),
	LA_Bottle_Strong_Cork = art("rbxassetid://76605821775643"),
	LA_Bottle_Strong_Glass = art("rbxassetid://127592116968917"),
	LA_Bottle_Strong_Liquid = art("rbxassetid://107096312435711"),
	LA_Combo_Backing = art("rbxassetid://87598978483496"),
	LA_Effect_Calm = art("rbxassetid://127435257344899"),
	LA_Effect_Cooling = art("rbxassetid://107829577211397"),
	LA_Effect_Healing = art("rbxassetid://113471493900615"),
	LA_Effect_Luck = art("rbxassetid://117417773405708"),
	LA_Effect_NightSight = art("rbxassetid://125155529227713"),
	LA_Effect_Protection = art("rbxassetid://93247910314820"),
	LA_Effect_Stamina = art("rbxassetid://130459168959376"),
	LA_Effect_Swiftness = art("rbxassetid://113236652449263"),
	LA_Effect_Warmth = art("rbxassetid://98329343017206"),
	LA_Feedback_StarBurst = art("rbxassetid://129255098808295"),
	LA_Grade_Good = art("rbxassetid://119312338750009"),
	LA_Grade_Great = art("rbxassetid://72274516155854"),
	LA_Grade_Miss = art("rbxassetid://125296644464497"),
	LA_Grade_Perfect = art("rbxassetid://134479766114874"),
	LA_Quality_Fill = art("rbxassetid://108094076500832", Rect.new(32, 24, 480, 40)),
	LA_Quality_StarTick = art("rbxassetid://71353229111893"),
	LA_Quality_Track = art("rbxassetid://128565524155245", Rect.new(32, 24, 480, 40)),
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
