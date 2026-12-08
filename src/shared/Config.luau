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
		InnerRadius = 24,
		-- Claim a camp automatically when a player joins (the only claim path for now).
		AutoClaimOnJoin = true,
		-- Camp wedge footprint in the template's local space (studs), used to tell
		-- when a player is inside their camp. Matches the Pack01 arena geometry.
		Footprint = table.freeze({
			Depth = 38,
			HalfWidthNear = 9,
			HalfWidthFar = 21,
			Margin = 1.5,
		}),
		-- Where an owner's character appears, in camp-local space.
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

	Input = table.freeze({
		-- Stir interaction. Players can switch in the HUD; this is the default.
		DefaultStirMethod = "Circle",
		StirMethods = { "Circle", "Rhythm" },
		-- Rhythm method: needle period, sweet-spot width and strokes per good tap.
		RhythmPeriodSeconds = 1.1,
		RhythmSweetSpot = 0.22,
		RhythmStrokesPerHit = 3,
		-- Circle method: radius band of the gesture as a fraction of screen short side.
		CircleMinRadius = 0.045,
		CircleMaxRadius = 0.42,
	}),

	Debug = table.freeze({
		-- Who sees the hidden debug toggle (top-left "dbg"): Studio, the place's
		-- owner, and these Roblox UserIds. Display-only; grants no powers.
		AllowedUserIds = {} :: { number },
		AllowPlaceOwner = true,
	}),

	Network = table.freeze({
		-- Max brewing state snapshots per second sent to a player.
		StateHz = 6,
		-- Server rate limits on stroke-style input.
		MaxStrokesPerSecond = 10,
		StrokeBurst = 8,
		MaxStrokesPerMessage = 3,
	}),
})
