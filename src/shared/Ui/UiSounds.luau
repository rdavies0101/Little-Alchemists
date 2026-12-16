--!strict
-- Every UI/brewing sound cue, keyed like AudioIds in Rob's brewing sound pack
-- (Optional_Brewing_Sound_Pack.zip, inside the UI Polish pack). Each cue's WAV
-- is art/sound/LA_SFX_<Cue>.wav in this repo. Upload it in Studio and paste
-- the id ("rbxassetid://123...") into `id`; blank cues are silent, so the
-- hooks work before the sounds are uploaded. Volumes are the pack's.
--
-- loop: plays until stopped (volume/pitch follow the activity).
-- haptic: what phones feel when the cue plays ("tick", "strong", "buzz"),
-- even while the sound id is still blank.
-- Cues marked "not wired yet" have no hook in the code so far.

export type Haptic = "tick" | "strong" | "buzz"
export type Cue = { id: string, volume: number, loop: boolean?, haptic: Haptic? }

local cues: { [string]: Cue } = {
	-- UI
	UIButton = { id = "", volume = 0.25 },
	PanelOpen = { id = "", volume = 0.26 },
	PanelClose = { id = "", volume = 0.26 },
	UIError = { id = "", volume = 0.28, haptic = "buzz" }, -- not wired yet
	PageTurn = { id = "", volume = 0.26 }, -- not wired yet (codex)
	CodexOpen = { id = "", volume = 0.3 }, -- not wired yet (codex)
	CodexClose = { id = "", volume = 0.3 }, -- not wired yet (codex)

	-- Chopping: hits rotate 1-2-3, pitch rises with the combo
	ChopHit1 = { id = "", volume = 0.48, haptic = "tick" },
	ChopHit2 = { id = "", volume = 0.48, haptic = "tick" },
	ChopHit3 = { id = "", volume = 0.48, haptic = "tick" },
	ChopPerfect = { id = "", volume = 0.54, haptic = "strong" },
	ChopMiss = { id = "", volume = 0.35 },

	-- Crushing
	CrushLoop = { id = "", volume = 0.24, loop = true },
	CrushOffPath = { id = "", volume = 0.3, haptic = "buzz" },
	CrushFinish = { id = "", volume = 0.5, haptic = "strong" },

	-- Steeping
	SteepPour = { id = "", volume = 0.42 },
	SteepLoop = { id = "", volume = 0.173, loop = true }, -- not wired yet
	SteepReady = { id = "", volume = 0.47, haptic = "tick" },
	SteepCollect = { id = "", volume = 0.43, haptic = "tick" },

	-- Cauldron, fire, stirring
	IngredientPlop = { id = "", volume = 0.45, haptic = "tick" },
	StirLoop = { id = "", volume = 0.203, loop = true }, -- not wired yet
	CauldronLoop = { id = "", volume = 0.217, loop = true }, -- not wired yet
	FireLoop = { id = "", volume = 0.203, loop = true }, -- not wired yet
	FireLight = { id = "", volume = 0.5, haptic = "tick" }, -- not wired yet
	WoodAdd = { id = "", volume = 0.43 }, -- not wired yet
	SandHiss = { id = "", volume = 0.37 }, -- not wired yet

	-- Broom ride: the default walking/running footsteps are muted while riding
	-- (ActionButtonsController). Paste the broom whoosh id here later.
	BroomRide = { id = "", volume = 0.35, loop = true }, -- not wired yet

	-- Grades (crush / steep results) and combos
	GradePerfect = { id = "", volume = 0.394 }, -- not wired yet
	GradeGreat = { id = "", volume = 0.328 }, -- not wired yet
	GradeGood = { id = "", volume = 0.279 }, -- not wired yet
	GradeMiss = { id = "", volume = 0.238 }, -- not wired yet
	Combo = { id = "", volume = 0.32 }, -- not wired yet

	-- Potion done
	PotionReveal = { id = "", volume = 0.369, haptic = "strong" },
	CorkPop = { id = "", volume = 0.48 }, -- not wired yet
	StarChime = { id = "", volume = 0.312 }, -- not wired yet

	-- Selling
	SaleCoin = { id = "", volume = 0.45, haptic = "tick" }, -- not wired yet
	SaleCombo = { id = "", volume = 0.43 }, -- not wired yet
}

return table.freeze(cues)
