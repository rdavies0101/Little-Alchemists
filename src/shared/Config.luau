--!strict
-- Tunable gameplay values. NOTE: replicated to clients, so nothing secret here,
-- and the server never trusts a client-reported value from this file.
-- All brewing numbers are playtest starting points, not final balance.

return table.freeze({
	AUTOSAVE_INTERVAL = 60,

	Day = table.freeze({
		-- Real seconds in one in-game day (charter: ~15 minutes, configurable).
		LengthSeconds = 15 * 60,
		-- Clock hour when the server starts.
		StartHour = 8,
	}),

	Camps = table.freeze({
		-- Number of camp slots around the hub. The layout is generated from this,
		-- so moving to 12 is a config change plus geometry that fits a 30° wedge.
		SlotCount = 6,
		-- Order in which free slots are handed out. With 12 slots, claiming
		-- 1,3,5,7,9,11 first fills alternate positions before the in-between ones.
		ClaimOrder = { 1, 2, 3, 4, 5, 6 },
		-- Hub centre and the distance from it to each camp's narrow (tower) end.
		HubCenter = Vector3.new(0, 0, 0),
		InnerRadius = 40,
		-- Claim a camp automatically when a player joins (the only claim path for now).
		AutoClaimOnJoin = true,
		-- Uniform scale applied to the arena shell (floor, walls, deck, stairs).
		-- Stations keep their size and move out to the scaled mount points.
		-- 1.6 gives roughly the hub plan's ~60 wide x ~65 deep camp.
		ArenaScale = 1.6,
		-- Camp wedge footprint in the UNSCALED template's local space (studs),
		-- used to tell when a player is inside their camp. Multiplied by ArenaScale.
		Footprint = table.freeze({
			Depth = 38,
			HalfWidthNear = 9,
			HalfWidthFar = 21,
			Margin = 1.5,
		}),
		-- Where an owner's character appears, in unscaled camp-local space.
		SpawnOffset = Vector3.new(0, 3, 12),
	}),

	Brewing = table.freeze({
		-- How close (studs, horizontal) a character must be to a station marker.
		InteractRange = 7,
		-- Seconds between server simulation steps, and the largest step allowed.
		TickInterval = 0.15,
		MaxTickDelta = 0.35,
		-- Heat: firewood adds a big chunk, then heat decays slowly.
		StartHeat = 35,
		HeatPerLog = 30,
		HeatDecayPerSecond = 1,
		-- Stirring: each stroke (a quarter turn) adds a little, decays faster.
		StirPerStroke = 2,
		StirDecayPerSecond = 3,
		-- Progress while only one of heat/stir is in range, as a fraction of full
		-- speed. Keeps mistakes recoverable instead of freezing the brew.
		PartialProgressRate = 0.35,
		-- Seconds after adding an ingredient before off-target time starts to
		-- lower quality, so bringing the meters up isn't punished.
		QualityGraceSeconds = 3,
		-- Preparation: chop taps / grind strokes needed.
		ChopActions = 8,
		GrindStrokes = 12,
		-- Quality bands for the result message (percent of time fully in range).
		QualityBands = {
			{ min = 90, label = "Excellent" },
			{ min = 70, label = "Good" },
			{ min = 40, label = "Fair" },
			{ min = 0, label = "Rough" },
		},
	}),

	Inventory = table.freeze({
		-- Session-only practice stock per ingredient (no persistence yet).
		StarterStock = 10,
		-- Top stock back up to StarterStock whenever a recipe is chosen.
		PracticeRestock = true,
	}),

	Camera = table.freeze({
		-- Camera while walking around your camp. The HUD button cycles these so
		-- they can be compared: "Follow" (angled third person, fixed direction),
		-- "Overhead" (whole camp from above) and "Free" (normal Roblox camera).
		DefaultView = "Follow",
		Views = { "Follow", "Overhead", "Free" },
		Follow = table.freeze({
			Distance = 30, -- studs from the character
			PitchDegrees = 48, -- 90 = straight down
			FieldOfView = 50,
			Smoothing = 10, -- higher = snappier
		}),
		Overhead = table.freeze({
			FieldOfView = 44,
		}),
		-- Close view while stirring / preparing. Overhead view looks straight down;
		-- the other views use this angled position (from the player's side).
		Station = table.freeze({
			Height = 8,
			Back = 5.5,
			FieldOfView = 50,
		}),
	}),

	Input = table.freeze({
		-- Stir interaction. Players can switch in the HUD; this is the default.
		DefaultStirMethod = "Circle",
		StirMethods = { "Circle", "Rhythm" },
		-- Rhythm method. The needle moves at constant speed (it used to follow a
		-- sine, which made it fastest exactly inside the sweet spot).
		RhythmPeriodSeconds = 1.6, -- one full left-right-left sweep
		RhythmSweetSpot = 0.34, -- width of the green zone (fraction of the bar)
		RhythmNearSpot = 0.6, -- width of the "close enough" zone around it
		RhythmStrokesPerHit = 3, -- strokes for a green hit
		RhythmStrokesPerNear = 1, -- strokes for a near hit
		RhythmMissLockSeconds = 0.25,
		-- Circle method, measured in studs on the potion's surface (camera-angle
		-- independent). Inside Min the gesture is ignored; beyond Max it resets.
		CircleMinRadiusStuds = 0.25,
		CircleMaxRadiusStuds = 8,
		-- Radius of the on-screen guide ring, in studs around the potion.
		CircleGuideRadiusStuds = 2.2,
		-- Largest angle change (radians) accepted between two samples.
		CircleMaxStep = 1.2,
	}),

	Debug = table.freeze({
		-- Who sees the hidden debug toggle (top-left "dbg"): Studio, the place's
		-- owner, and these Roblox UserIds. Display-only; grants no powers.
		AllowedUserIds = {} :: { number },
		AllowPlaceOwner = true,
	}),

	Network = table.freeze({
		-- Max brewing state snapshots per second sent to a player.
		StateHz = 10,
		-- Server rate limits on stroke-style input.
		MaxStrokesPerSecond = 10,
		StrokeBurst = 8,
		MaxStrokesPerMessage = 3,
	}),
})
