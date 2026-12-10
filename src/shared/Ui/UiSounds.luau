--!strict
-- Every UI/brewing sound cue, by name. Paste a sound id ("rbxassetid://123...")
-- next to a cue to switch it on; blank cues are silent, so the hooks can ship
-- before the sounds do. Free Creator Store sounds work as stand-ins.
--
-- volume: 0-1. loop: plays until stopped (pitch/volume follow the activity).
-- haptic: what phones feel when the cue plays ("tick", "strong", "buzz"), even
-- while the sound id is still blank.

export type Haptic = "tick" | "strong" | "buzz"
export type Cue = { id: string, volume: number, loop: boolean?, haptic: Haptic? }

local cues: { [string]: Cue } = {
	-- UI
	button = { id = "", volume = 0.4 },
	panelOpen = { id = "", volume = 0.4 },
	panelClose = { id = "", volume = 0.35 },
	error = { id = "", volume = 0.5, haptic = "buzz" },

	-- Chopping (pitch rises with the combo)
	chopHit = { id = "", volume = 0.6, haptic = "tick" },
	chopPerfect = { id = "", volume = 0.5, haptic = "strong" },
	chopMiss = { id = "", volume = 0.5 },

	-- Crushing
	crushLoop = { id = "", volume = 0.5, loop = true },
	crushOff = { id = "", volume = 0.5, haptic = "buzz" },
	crushDone = { id = "", volume = 0.6, haptic = "strong" },

	-- Steeping
	steepPour = { id = "", volume = 0.5 },
	steepReady = { id = "", volume = 0.6, haptic = "tick" },
	steepCollect = { id = "", volume = 0.5, haptic = "tick" },

	-- Cauldron and fire
	ingredientPlop = { id = "", volume = 0.6, haptic = "tick" },
	stepDone = { id = "", volume = 0.5 },

	-- Potion done
	potionDone = { id = "", volume = 0.7, haptic = "strong" },
	star = { id = "", volume = 0.5 },
}

return table.freeze(cues)
