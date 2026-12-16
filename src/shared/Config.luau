--!strict
-- Tunable gameplay values. NOTE: replicated to clients, so nothing secret here,
-- and the server never trusts a client-reported value from this file.
-- All brewing numbers are playtest starting points, not final balance.

local Types = require(script.Parent.Types)

-- One kind of town gathering pocket (see Gathering.Kinds).
export type GatherKind = {
	label: string,
	color: Color3,
	respawnSeconds: number,
	amount: { number },
	yields: { { id: string, weight: number } },
}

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
		-- Hub centre and the distance from it to each camp's narrow (hub) end.
		-- The central hub is 58 across (radius 29), so 48 leaves a ~19 stud walk
		-- between its outer edge and the camp entrances.
		-- Centre of the town plaza in the Studio town (plaza top is y 18.12; the
		-- camps stand a hair above it so their floors don't flicker against it).
		HubCenter = Vector3.new(0, 18.15, -20),
		InnerRadius = 64,
		-- Camp models are raised this much above the ring height so their floors never
		-- share a plane with the plaza meshes (that shows as flicker / z-fighting).
		GroundLift = 0.33,
		-- Claim a camp automatically when a player joins (the only claim path for now).
		AutoClaimOnJoin = true,
		-- Uniform scale applied to the arena shell (floor, walls, deck, stairs).
		-- Stations keep their size and move out to the scaled mount points.
		-- 1.6 gives roughly the hub plan's ~60 wide x ~65 deep camp.
		ArenaScale = 2.1333,
		-- Camp stations (cauldron, racks, tables, bin) were authored for the old
		-- 0.75 player; they grow with the 1.0 player by this factor.
		StationScale = 1.3333,
		-- Camp wedge footprint in the UNSCALED template's local space (studs),
		-- used to tell when a player is inside their camp. Multiplied by ArenaScale
		-- (Margin is not), so it matches the scaled floor.
		Footprint = table.freeze({
			Depth = 38,
			HalfWidthNear = 9,
			HalfWidthFar = 21,
			Margin = 1.5,
		}),
		-- The cauldron stands in the middle of the camp with the other stations
		-- around it. Positions are unscaled camp-local (x across, z from the hub
		-- end to the back); YawDegrees turns a station about its mount (0 faces
		-- the hub end). Keep everything inside the camp dressing's rails.
		-- Stations not listed keep the template's mount point.
		StationMounts = table.freeze({
			Cauldron = table.freeze({ Mount = Vector3.new(0, 0, 15), YawDegrees = 0 }),
			-- Tables keep the authored facing (towards the hub end) so the prep
			-- cameras and chopping/crushing views line up as designed.
			ChoppingStation = table.freeze({ Mount = Vector3.new(8, 0, 21), YawDegrees = 0 }),
			GrindingStation = table.freeze({ Mount = Vector3.new(-8, 0, 21), YawDegrees = 0 }),
		}),
		-- The herb cupboard stands at the back of the camp between the two stairs,
		-- facing the cauldron. Mount is in unscaled template space (x, z);
		-- Scale is relative to the template's cupboard.
		Cupboard = table.freeze({
			Mount = Vector3.new(0, 0, 26),
			Scale = 2,
			-- Template cupboard faces -x; this turns it to face the cauldron (-z).
			RotationDegrees = -90,
		}),
		-- Leaving the camp: the exit marker sits at the entrance (template space z).
		-- After confirming, the player may walk out for this many seconds.
		ExitZ = 0.6,
		LeaveGraceSeconds = 20,
		-- The camp's bin (drop a wrongly held item), unscaled camp-local studs.
		-- Walking to it is the cost of a mistake.
		BinOffset = Vector3.new(8, 0, 9),
		-- The steeping jar for infusing, to the right of the cauldron (the camp dressing nudges it 3 studs left).
		InfuserOffset = Vector3.new(13, 0, 15),
		-- Where an owner's character appears, in unscaled camp-local space.
		SpawnOffset = Vector3.new(0, 3, 6),
		-- Which way the owner faces on spawn: true = into the camp (away from the
		-- hub, toward the back/cupboard), false = toward the hub and cauldron.
		SpawnFacesOutward = true,
	}),

	-- Greybox town and hub, built by server/Systems/MapService from these numbers
	-- and the layout in shared/Map/TownLayout.luau. Studs; in the greybox town the hub centre is (0, 0, 0),
	-- north is -Z, slot 1 sits at +Z (south) and slots go round clockwise.
	Map = table.freeze({
		-- Rob's hand-built Studio town: a Workspace folder with one of these names. When it
		-- exists MapService builds only the camp-slot outlines and dispenser pads
		-- round Camps.HubCenter and leaves the ground, roads, houses and the central
		-- hub to the place. Without it (a bare Rojo place) the old greybox town is
		-- built instead, for quick tests.
		StudioTown = table.freeze({
			-- Checked in order: LA_Town is the rebuilt town in the new place,
			-- LA_Town_V14 the first hand-built test town.
			FolderNames = { "LA_Town", "LA_Town_V14" },
		}),
		-- Floor heights of the three town tiers (tops of the walkable slabs).
		-- The hub is on the middle tier, so camp code keeps working at y = 0.
		Levels = table.freeze({
			Upper = 12,
			Middle = 0,
			Riverside = -12,
		}),
		-- Hub sizes. Camps run from Camps.InnerRadius (48) out to about 142 at
		-- their back corners (the 1.6x camp is ~61 deep to the back of its floor
		-- and ~91 to the back of its raised rear platform), so the plaza is 320
		-- across: the central hub, a ~19 stud walk, the camps, a 16 stud outer ring.
		Hub = table.freeze({
			PlazaRadius = 213.33,
			OuterWalkInnerRadius = 192,
			-- Where the first-order guide points: the market ring between the camp
			-- backs and the town wall.
			MarketRadius = 238, -- between the two MarketRings (228 and 248)
			LaneWidth = 18.67, -- radial walks between neighbouring camps
			MainRoadWidth = 21.33,
		}),
		-- The central hub tower (art/central-hub): 58 studs across with a sunken
		-- pit 30 across and 3 deep, six stairs down into the pit facing the camp
		-- entrances, and the master cauldron in the middle. Built by
		-- server/Lib/CentralHub.luau. Collision is always simple invisible blocks;
		-- the look comes from the imported mesh model when it can be loaded, or
		-- from greybox blocks of the same shape when it cannot.
		CentralHub = table.freeze({
			-- Roblox asset id of the uploaded LA_CentralHub.glb model (0 = not
			-- uploaded yet, use the greybox). Loaded with InsertService, so the
			-- asset must belong to the experience's owner. A model named
			-- LA_CentralHub in ServerStorage.Assets wins over the asset id.
			ModelAssetId = 0,
			Radius = 38.67, -- outer edge of the foundation
			-- Ground under the pit is cut away inside this radius (pit wall is 15.45).
			PitCutRadius = 20.8,
			-- Turn the whole hub about its centre (degrees). At 0 the six stairs and
			-- arches face the six camp entrances and the pillars face the lanes.
			YawDegrees = 0,
		}),
		-- Flat pads that reserve the three communal dispenser spots on the walk
		-- round the hub (radius 38, in the lanes between camp entrances, at 30,
		-- 150 and 270 degrees). Dispensers themselves are placed by Config.Dispensers.
		DispenserPads = {
			Vector3.new(25.333, 0, 43.879),
			Vector3.new(25.333, 0, -43.879),
			Vector3.new(-50.667, 0, 0),
		},
		-- Show a faint outline and number for every camp slot, claimed or not.
		ShowSlotOutlines = true,
		-- Scattered greybox trees (2 parts each) on open ground.
		TreeCount = 40,
		TreeSeed = 7,
		-- Distance (studs) at which floating landmark / marker names show.
		LabelDistance = 220,
		-- Invisible walls round the edge of the map so nobody walks off.
		EdgeWallHeight = 40,
	}),

	-- Automated alchemists for load testing: each claims a free camp, walks
	-- between the real stations and brews with the same BrewRules as players.
	-- They hand their camp over when a real player needs one.
	Bots = table.freeze({
		Enabled = false,
		Count = 0,
		-- Wait this long after the server starts so a player joining in Studio
		-- claims slot 1 first.
		StartDelaySeconds = 4,
		WalkSpeed = 14,
		ArriveDistance = 6, -- studs from a station that counts as there
		MoveTimeoutSeconds = 6, -- per leg; longer counts as a stall (bot is nudged)
		PauseSeconds = { 0.5, 1.2 }, -- think time at each station (random)
		ChopSeconds = 7, -- time spent at the board (≈ 6 good chops)
		GrindSeconds = 5,
		-- Where in the stir band the bot aims (0 = slow edge, 1 = fast edge).
		StirBandPosition = 0.5,
		RestSeconds = 3, -- between batches
		-- A batch taking longer than par x this is logged as a stall.
		StallParFactor = 4,
		ReportIntervalSeconds = 60, -- server log summary of bot batches
	}),

	Brewing = table.freeze({
		-- How close (studs, horizontal) a character must be to a station marker.
		InteractRange = 9.33,
		-- Seconds between server simulation steps, and the largest step allowed.
		TickInterval = 0.15,
		MaxTickDelta = 0.35,
		-- Fire and heat. The pot starts cold with the heat dial at 0. Turning the
		-- dial up on the cauldron screen lights the fire and sets where the pot
		-- warms to. The pot follows the dial (and cools towards AmbientHeat when
		-- the dial is at 0) with a time constant of about
		-- 1 / HeatFollowPerSecond seconds.
		AmbientHeat = 15,
		HeatFollowPerSecond = 0.4,
		-- Where the dial rests when a brew starts.
		DialStart = 0,
		-- The heat band a step asks for slides by up to this much (heat points)
		-- over the step as the brew progresses. Which way it slides is fixed per
		-- recipe step, so an experienced player knows where to turn the dial.
		HeatDriftSpan = 14,
		-- After the last stir the potion brews by itself for this long (seconds)
		-- before it can be collected.
		BrewStageSeconds = 8,
		-- Stirring is about keeping the right SPEED. The brew only progresses while
		-- you stir; each recipe step sets its target band in turns per second
		-- (Recipes.luau). Speed is measured from strokes over a short window.
		StrokesPerTurn = 8, -- one stroke = 1/8 of a turn
		StirSpeedWindow = 1.0, -- seconds of strokes averaged into the speed
		StirIdleSpeed = 0.2, -- below this (turns/s) you are not stirring: brew pauses
		StirGaugeMax = 3, -- top of the speed gauge (turns/s)
		-- Progress while stirring at the right speed but with heat out of range,
		-- as a fraction of full speed. Keeps heat mistakes recoverable.
		PartialProgressRate = 0.35,
		-- Quality comes from how fast you finish: seconds from choosing the recipe
		-- to the potion being done, against the recipe's parSeconds (Recipes.luau).
		-- At par = 100; twice par = 50. Slow brews never drop below MinQuality.
		MinQuality = 25,
		-- Pacing. BrewTimeScale multiplies every recipe step's brewing seconds
		-- (Recipes.luau; 1 = as written). The par time is built from the same numbers:
		--   par = ParOverheadSeconds + brewSeconds * ParSlack + ParPerPrepSeconds * prepSteps
		-- Tightened after a first try of Glowcap Elixir took 75 s (par is now ~63 s).
		BrewTimeScale = 0.72,
		ParOverheadSeconds = 20, -- fire, fetching and adding the first ingredient
		ParSlack = 1.3, -- allowance for speed/heat mistakes on top of brew time
		ParPerPrepSeconds = 8, -- per chop/grind/infuse step
		-- Dropping an ingredient in the bin returns it to stock (practice stock is
		-- unlimited anyway). Set false once ingredients become a real cost.
		BinRefundsIngredient = true,
		-- How much prep grades (chopping, crushing, infusing; see Config.Prep)
		-- count towards quality: quality = time quality x (1 - w + w x prep score),
		-- where prep score is the average of the brew's prep steps, 0-1. 0 turns
		-- it off; a brew with no prep steps is unaffected.
		PrepQualityWeight = 0.25,
		-- Highlight the station a new player needs next.
		StationGlow = true,
		-- Quality bands for the result message (stars out of 3).
		QualityBands = {
			{ min = 90, label = "Excellent", stars = 3 },
			{ min = 60, label = "Good", stars = 2 },
			{ min = 35, label = "Fair", stars = 1 },
			{ min = 0, label = "Rough", stars = 1 },
		},
	}),

	-- Preparation activities (shared/Brewing/PrepRules.luau). Each one ends in a
	-- grade; the prepared ingredient carries its score (0-1) to the cauldron.
	Prep = table.freeze({
		-- Chopping: a rhythm lane. Notes slide along a straight lane to the blade
		-- and you tap as each crosses it. Patterns are in PrepRules (per recipe
		-- step: chopPattern). ChopLeadIn = seconds before the first note arrives;
		-- ChopLaneSeconds = how long a note is visible on the lane.
		ChopLeadIn = 1.05,
		ChopLaneSeconds = 1.05,
		-- Timing windows, seconds either side of the note. A tap within `miss`
		-- but outside `good` uses the note up as a miss (stops button mashing);
		-- further out, a tap is ignored.
		ChopWindows = table.freeze({ perfect = 0.06, great = 0.11, good = 0.17, miss = 0.3 }),
		-- Taps are timed by the tapping device's clock (synced server time), so
		-- lag doesn't cost a perfect. The server accepts a tap up to this many
		-- seconds old (larger = a laggy tap counts as made now).
		ChopMaxTapLag = 0.35,
		-- Crushing: hold and drag the pestle along a pattern (PrepRules; per
		-- step: crushPattern). Speed doesn't matter, staying on the line does.
		-- Sizes are in HUD design pixels (scaled with the HUD).
		CrushPadSize = 250,
		CrushOnLine = 14, -- within this of the line = full accuracy
		CrushTolerance = 34, -- further than this = off the line (no progress)
		CrushLookAhead = 46, -- how far along the line one drag can jump
		-- Fastest the server accepts a whole pattern, seconds (caps progress).
		CrushMinSeconds = 1.8,
		-- Infusing: set and collect at the steeping jar. Drop the ingredient in,
		-- go and do something else, come back and pull it. Grade by how far the
		-- steep got (fraction of InfuseSeconds), first band whose upTo is above.
		InfuseSeconds = 8,
		InfuseGoldWidths = table.freeze({ 0.27, 0.18, 0.115 }),
		InfuseGreatScale = 1.7,
		InfuseGoodScale = 2.65,
		-- Prep score bots use (they don't play the minigames).
		BotScore = 0.8,
	}),

	-- Finished potions. Each dose is one item carrying its own quality (25-100).
	-- Collecting at the cauldron puts the batch into the player's own stock;
	-- stock is collected from the communal dispensers into the satchel.
	Potions = table.freeze({
		-- Most doses of one potion a player can keep in stock. Collecting a batch
		-- that would go over this is refused until some are taken out.
		MaxStockPerRecipe = 15,
	}),

	-- TEST SETTINGS for playtesting the selling loop. Turn both off before any
	-- real economy balancing: they hand out free potions and fill the hub.
	-- The guided first order (Granny's delivery): brew one Healing I at your own
	-- camp, collect it, take Granny's request at the notice board and carry it
	-- to her. Gold and the ingredient come from her request at hand-in.
	FirstOrder = table.freeze({
		Recipe = "coppercarrot_tonic",
		Gold = 30,
		Ingredient = "coppercarrot", -- gift on hand-in, so the next brew is possible
		IngredientCount = 4,
		GrannySeed = 1999, -- portrait key for Granny (above Requests.Portraits)
		GrannyName = "Granny",
		TrailRange = 9, -- studs from Granny at which the light trail stops (walls can hide her from further out)
	}),
	RecipeShop = table.freeze({
		Prices = table.freeze({ 60, 180, 450 }),
		Starters = table.freeze(
			{ coppercarrot_tonic = true, puffball_tonic = true, sunleaf_tonic = true } :: { [string]: boolean }
		),
	}),

	-- Premium (Robux) cosmetics shop. COSMETICS ONLY: no gameplay advantage, no
	-- random items, every item shows its price. While TestMode is true nothing
	-- is charged: Rob / Studio / Config.Debug.AllowedUserIds get a test "buy"
	-- that grants and saves ownership. To go live set TestMode = false and give
	-- each item a real developer ProductId (items with ProductId 0 then cannot
	-- be bought). Ownership is saved in the profile (premiumOwned).
	PremiumShop = table.freeze({
		TestMode = true,
		-- Buy/equip taps per player (per second, burst).
		Rate = 2,
		Burst = 4,
		InteractRange = 13.33,
		-- kind "robe": a robe colour (hex) worn like the free dyes.
		-- kind "campTrim": PLACEHOLDER, ownership only for now (no visual yet).
		Items = table.freeze({
			table.freeze({
				id = "robe_gilded",
				kind = "robe",
				name = "Gilded Robe",
				hex = "E8B923",
				robux = 99,
				productId = 0,
			}),
			table.freeze({
				id = "robe_midnight",
				kind = "robe",
				name = "Midnight Robe",
				hex = "262B6B",
				robux = 99,
				productId = 0,
			}),
			table.freeze({
				id = "robe_rosequartz",
				kind = "robe",
				name = "Rose Quartz Robe",
				hex = "E88FB4",
				robux = 99,
				productId = 0,
			}),
			table.freeze({
				id = "robe_frostglass",
				kind = "robe",
				name = "Frostglass Robe",
				hex = "9ADCF2",
				robux = 149,
				productId = 0,
			}),
			table.freeze({
				id = "camp_ivy_trim",
				kind = "campTrim",
				name = "Ivy Camp Trim (placeholder)",
				hex = "4F8F4A",
				robux = 199,
				productId = 0,
			}),
			table.freeze({
				id = "camp_ember_trim",
				kind = "campTrim",
				name = "Ember Camp Trim (placeholder)",
				hex = "D2562B",
				robux = 199,
				productId = 0,
			}),
		} :: { Types.PremiumItem }),
	}),

	Testing = table.freeze({
		-- Reset button for retesting: wipes the player's saved profile (potions,
		-- ingredients, upgrades, XP, tour progress) and sends them back to the
		-- menu to rejoin with a fresh start. TURN OFF before any real release.
		ResetButton = table.freeze({
			Enabled = true,
		}),
		-- Master unlock button for testing every recipe: learns all recipes
		-- (every tier) and adds Gold. Shown and honoured only in Studio, for the
		-- place owner, or for Config.Debug.AllowedUserIds; the server re-checks.
		-- The unlock is saved with the profile (use Reset to undo it).
		-- TURN OFF before any real release.
		MasterUnlock = table.freeze({
			Enabled = true,
			Gold = 5000,
		}),
		-- Minigame test menu: launches one minigame (chop, crush, pluck, steep, stir)
		-- straight away with a throwaway one-step brew; nothing is taken from stock
		-- or paid out. Shown and honoured only in Studio, for the place owner, or
		-- for Config.Debug.AllowedUserIds; the server re-checks. TURN OFF before
		-- any real release.
		MinigameTest = table.freeze({
			Enabled = true,
		}),
		-- TEST LAYOUT: stand the shops (skill tree, wholesaler, Grand Brew
		-- stand-in shop, premium shop) in a row just outside camp Slot's entrance
		-- so they are a few steps from that camp. Set Enabled = false and the
		-- shops go back to their real places (Wholesaler / Upgrades.Station /
		-- Wholesaler.GrandBrewShop). The recipe shop is a codex page, so it needs
		-- no spot. Offsets are tangent studs from the camp's centre line.
		ShopsAtCampOne = table.freeze({
			Enabled = true,
			Slot = 1,
			-- Distance from the hub centre; the camp entrance is at Camps.InnerRadius.
			Radius = 54,
			Offsets = table.freeze({
				PremiumShop = -48,
				UpgradeStation = -32,
				Wholesaler = 32,
				GrandBrewShop = 48,
			} :: { [string]: number }),
		}),
		-- Free dispenser stock: when a player's data loads, each potion's stock
		-- (what they see in its dispenser) is topped up to one dose per entry in
		-- Qualities, at those qualities. Only tops up, never removes. NOTE: the
		-- free doses are part of the saved profile like any other stock.
		FreeDispenserStock = table.freeze({
			Enabled = false,
			Qualities = { 45, 70, 95 }, -- 3 doses: low, middle and high quality
		}),
		-- Free ingredients: tops every ingredient up to TopUpTo when data loads.
		-- OFF by default so the real ingredient economy gets tested; turn on to
		-- practise brewing without gathering.
		FreeIngredients = table.freeze({
			Enabled = false,
			TopUpTo = 10,
		}),
		-- A crowd of customers around the hub: up to MaxCustomers at once, only
		-- at spots within HubRadius of the hub centre, with extra spots added on
		-- the hub's outer walk (OuterRingCount evenly spaced at OuterRingRadius)
		-- and on the walk round the tower (InnerRingAngles, degrees, at
		-- InnerRingRadius, kept clear of the dispensers at 30/150/270).
		CustomerCrowd = table.freeze({
			Enabled = true,
			MaxCustomers = 30,
			SpawnEverySeconds = { 1, 2 },
			HubRadius = 262, -- customers only use spots within this of the hub (covers the market rings)
			OuterRingRadius = 202.67,
			OuterRingCount = 12,
			InnerRingRadius = 50.67,
			-- The market: the empty ring between the camps (their backs end near
			-- radius 195) and the maze wall (radius ~267). Each ring gets Count
			-- spots, skipping GateClearDegrees either side of the six gate lanes
			-- (bearings 30 + 60n) so the gates stay clear. Spots are ground-snapped and
			-- dropped where something solid stands or there is no ground.
			MarketRings = {
				{ radius = 228, count = 36 },
				{ radius = 248, count = 42 },
			},
			GateClearDegrees = 7,
			-- 90 is the upgrade station, 210 the wholesaler, 330 the delivery board.
			InnerRingAngles = {},
		}),
	}),

	Satchel = table.freeze({
		-- Potions a player can carry at once (the pickup limit at dispensers).
		-- Starts small; the Bigger Satchel upgrade (Config.Upgrades) takes it up to 6.
		Capacity = 3,
	}),

	-- Upgrades bought with gold at the hub's upgrade station: the first gold
	-- sinks. Each upgrade raises one EFFECT per level; gameplay reads effects,
	-- not levels, so later sources (skill trees, guild upgrades) can feed the
	-- same effects. Every number here is a playtest starting point. A brew of
	-- 3 doses sells for roughly 30-180 gold, so level 1 of each is a few brews.
	-- Upgrades are gold-only and never sold for Robux (fair play).
	Upgrades = table.freeze({
		-- XP per collected batch, perfect bonus and successful shared sale.
		XP = table.freeze({ Batch = 30, Perfect = 10, Sale = 10, First = 30, Step = 30 }),
		-- The station on the walk round the hub tower, between the camp entrances
		-- at 60 and 120 degrees (radius 38, angle 90; dispensers are at radius 38 too).
		Station = table.freeze({
			Offset = Vector3.new(50.667, 0, 0),
			InteractRange = 12, -- studs, horizontal; prompt and purchases
		}),
		-- Purchase attempts per player (per second, burst).
		BuyRate = 2,
		BuyBurst = 3,
		-- Effects and how upgrades feeding the same one combine.
		Effects = table.freeze({
			-- Multiplies brewing progress while stirring and every chop/grind.
			brewSpeed = table.freeze({ base = 1, combine = "multiply" }),
			-- Extra satchel slots on top of Config.Satchel.Capacity.
			satchelBonus = table.freeze({ base = 0, combine = "add" }),
			-- Widens each step's stir speed band by this fraction at both edges.
			stirLeeway = table.freeze({ base = 0, combine = "add" }),
			masterChance = table.freeze({ base = 0, combine = "add" }),
			heatMargin = table.freeze({ base = 0, combine = "add" }),
			saveChance = table.freeze({ base = 0, combine = "add" }),
			shuffleCut = table.freeze({ base = 0, combine = "add" }),
			saleBoost = table.freeze({ base = 0, combine = "add" }),
			prepTempo = table.freeze({ base = 1, combine = "multiply" }),
		} :: { [string]: Types.EffectSpec }),
		-- The catalog. values[1] is level 0; costs[n] buys level n. Add an entry
		-- (or a level) here and the menu, saving and checks pick it up.
		-- requires = { { id = "...", level = n } } gates an upgrade behind another.
		List = table.freeze({
			table.freeze({
				branch = "Alchemy",
				id = "steady_hand",
				name = "Steady Hand",
				category = "gameplay",
				blurb = "Widen the stirring speed zone on both sides.",
				effect = "stirLeeway",
				values = { 0, 0.1, 0.2, 0.3 },
				costs = { 20, 120, 320 },
			}),
			table.freeze({
				branch = "Alchemy",
				id = "patient_prep",
				name = "Patient Prep",
				category = "gameplay",
				blurb = "Slow the chopping rhythm and widen the gold steeping window.",
				effect = "prepTempo",
				values = { 1, 1.15, 1.3, 1.45 },
				costs = { 45, 165, 410 },
				requires = { { id = "steady_hand", level = 1 } },
			}),
			table.freeze({
				branch = "Alchemy",
				id = "masters_touch",
				name = "Master’s Touch",
				category = "gameplay",
				blurb = "A 100-quality brew has a chance to make one extra dose if stock has room.",
				effect = "masterChance",
				values = { 0, 0.1, 0.2, 0.3 },
				costs = { 135, 350, 690 },
				requires = { { id = "patient_prep", level = 1 } },
			}),
			table.freeze({
				branch = "Efficiency",
				id = "swift_spoon",
				name = "Swift Spoon",
				category = "gameplay",
				blurb = "Build progress faster while stirring.",
				effect = "brewSpeed",
				values = { 1, 1.05, 1.1, 1.15, 1.2, 1.25 },
				costs = { 20, 80, 180, 350, 620 },
			}),
			table.freeze({
				branch = "Efficiency",
				id = "heat_control",
				name = "Heat Control",
				category = "gameplay",
				blurb = "Expand both ends of the ideal heat range.",
				effect = "heatMargin",
				values = { 0, 2, 4, 6 },
				costs = { 55, 180, 420 },
				requires = { { id = "swift_spoon", level = 1 } },
			}),
			table.freeze({
				branch = "Efficiency",
				id = "careful_measures",
				name = "Careful Measures",
				category = "gameplay",
				blurb = "Chance to recover one ingredient when collecting a batch, if space allows.",
				effect = "saveChance",
				values = { 0, 0.05, 0.1, 0.15 },
				costs = { 125, 320, 630 },
				requires = { { id = "heat_control", level = 1 } },
			}),
			table.freeze({
				branch = "Merchant",
				id = "big_satchel",
				name = "Bigger Satchel",
				category = "gameplay",
				blurb = "Carry extra doses on each market run.",
				effect = "satchelBonus",
				values = { 0, 1, 2, 3 },
				costs = { 20, 150, 350 },
			}),
			table.freeze({
				branch = "Merchant",
				id = "quick_draw",
				name = "Quick Draw",
				category = "gameplay",
				blurb = "Shorten the pause after shuffling your satchel.",
				effect = "shuffleCut",
				values = { 0, 0.15, 0.3, 0.45 },
				costs = { 50, 150, 360 },
				requires = { { id = "big_satchel", level = 1 } },
			}),
			table.freeze({
				branch = "Merchant",
				id = "sales_pitch",
				name = "Sales Pitch",
				category = "gameplay",
				blurb = "Earn extra gold from shared customers, up to the sale cap.",
				effect = "saleBoost",
				values = { 0, 0.05, 0.1, 0.15 },
				costs = { 125, 330, 675 },
				requires = { { id = "quick_draw", level = 1 } },
			}),
		} :: { Types.UpgradeDef }),
	}),

	-- Editable potion inventory posts live in Workspace.Dispensers.
	Dispensers = table.freeze({
		-- How close (studs, horizontal) a character must be to use one.
		InteractRange = 10.67,
		-- Taps per second allowed per player (take / put back).
		ActionsPerSecond = 6,
		ActionBurst = 6,
	}),

	Data = table.freeze({
		-- DataStore holding player profiles. Changing the name starts everyone fresh.
		StoreName = "PlayerProfiles_v1",
		-- A saved session lock older than this is treated as abandoned (crashed
		-- server). Keep well above AUTOSAVE_INTERVAL, which refreshes it.
		LockStaleSeconds = 150,
		-- Attempts to claim a locked profile before asking the player to rejoin.
		LockClaimAttempts = 5,
		LockRetrySeconds = 4,
		-- Attempts for any single DataStore call (exponential backoff between).
		CallAttempts = 5,
		-- Seconds the server waits on shutdown for final saves.
		ShutdownWaitSeconds = 25,
		-- In Studio without "Enable Studio Access to API Services", play on with
		-- unsaved data instead of kicking.
		StudioPlayWithoutSaving = true,
	}),

	Inventory = table.freeze({
		-- Ingredients are real, saved stock in the player's cupboard. A brand-new
		-- profile (and any profile saved before ingredients were saved) starts with
		-- StarterStock: enough for a few first brews.
		StarterStock = table.freeze({
			sunbloom = 6,
			moonberry = 3,
			glowcap = 1,
			frostmint = 1,
			coppercarrot = 1,
			puffball = 1,
		} :: { [string]: number }),
		-- Most of one ingredient the cupboard holds. Gathering, buying and order
		-- rewards stop at this (a reward over the cap is lost and the player told).
		CupboardCapacity = 20,
		-- Safety net so nobody is ever stuck: when a player cannot brew any recipe
		-- AND cannot afford the cheapest wholesaler ingredient, choosing a brew
		-- gives them Grant for free, at most MaxPerDay times per economy day.
		-- Gathering in town is always free as well.
		Rescue = table.freeze({
			Enabled = true,
			Grant = table.freeze({ sunbloom = 1 } :: { [string]: number }),
			MaxPerDay = 3,
		}),
	}),

	-- Town gathering. Each GatheringPocket marker on the map gets NodesPerPocket
	-- gather points (hold the interact button). Each point is on its own timer
	-- PER PLAYER (nobody can empty a pocket for everyone else). Daily caps are
	-- per "economy day" (Config.Day.LengthSeconds of real time, shared by all
	-- servers) and saved, so rejoining does not reset them.
	Gathering = table.freeze({
		PocketTag = "GatheringPocket",
		NodesPerPocket = 4,
		-- Points sit on a ring this fraction of the pocket's radius from its centre.
		RingFraction = 0.55,
		-- Studs (horizontal) a player may be from a point to gather it.
		InteractRange = 10.67,
		HoldSeconds = 0.8,
		-- Most ingredients one player can gather per economy day.
		MaxPerDay = 40,
		-- Gather attempts allowed per player (per second, burst).
		Rate = 2,
		Burst = 3,
		-- What each pocket Kind (map attribute) gives. yields are weighted picks;
		-- amount is { min, max } per gather; respawnSeconds is the per-player timer.
		-- Reeds and Crystals give existing ingredients until their own exist.
		Kinds = table.freeze({
			Herbs = table.freeze({
				label = "Herb patch",
				color = Color3.fromRGB(110, 170, 80),
				respawnSeconds = 45,
				amount = { 1, 2 },
				yields = {
					{ id = "sunbloom", weight = 3 },
					{ id = "coppercarrot", weight = 3 },
					{ id = "lantern_squash", weight = 2 },
					{ id = "mendleaf", weight = 2 },
					{ id = "fourleaf_clover", weight = 1 },
					{ id = "honeybell", weight = 1 },
					{ id = "hushpetal", weight = 1 },
					{ id = "dragon_pepper", weight = 1 },
					{ id = "moonberry", weight = 1 },
				},
			}),
			Mushrooms = table.freeze({
				label = "Mushroom ring",
				color = Color3.fromRGB(103, 176, 219),
				respawnSeconds = 120,
				amount = { 1, 1 },
				yields = {
					{ id = "glowcap", weight = 1 },
					{ id = "puffball", weight = 6 },
					{ id = "stonecap", weight = 3 },
					{ id = "hearth_truffle", weight = 2 },
					{ id = "dreaming_morel", weight = 1 },
				},
			}),
			Reeds = table.freeze({
				label = "Berry reeds",
				color = Color3.fromRGB(132, 81, 179),
				respawnSeconds = 60,
				amount = { 1, 2 },
				yields = {
					{ id = "moonberry", weight = 1 },
					{ id = "swiftreed", weight = 4 },
					{ id = "riverlily", weight = 4 },
					{ id = "rainwillow_bark", weight = 3 },
					{ id = "frostmint", weight = 3 },
					{ id = "windseed", weight = 2 },
					{ id = "honeysap", weight = 2 },
				},
			}),
			Crystals = table.freeze({
				label = "Glow crystals",
				color = Color3.fromRGB(170, 220, 240),
				respawnSeconds = 150,
				amount = { 1, 1 },
				yields = {
					{ id = "glowcap", weight = 1 },
					{ id = "quartz", weight = 5 },
					{ id = "amberstone", weight = 3 },
					{ id = "emberroot", weight = 3 },
					{ id = "rime_crystal", weight = 1 },
					{ id = "moonstone", weight = 1 },
					{ id = "moonberry", weight = 1 },
				},
			}),
		} :: { [string]: GatherKind }),
	}),

	-- The wholesaler: reliable common stock for gold at fixed prices. A stall on
	-- the walk round the tower (degrees and radius from Config.Camps.HubCenter,
	-- same angle convention as the customer crowd ring). No selling back, so gold
	-- and ingredients never cycle. dailyLimit = most one player can buy per
	-- economy day (saved), so the rarer stock stays rare.
	Wholesaler = table.freeze({
		AngleDegrees = 210,
		Radius = 50.67,
		InteractRange = 13.33,
		-- Buy taps allowed per player (per second, burst).
		Rate = 4,
		Burst = 6,
		Items = table.freeze({
			table.freeze({ id = "sunbloom", price = 4, dailyLimit = 30 }),
			table.freeze({ id = "moonberry", price = 8, dailyLimit = 20 }),
			table.freeze({ id = "glowcap", price = 20, dailyLimit = 3 }),
			table.freeze({ id = "swiftreed", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "riverlily", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "puffball", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "quartz", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "mendleaf", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "fourleaf_clover", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "windseed", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "stonecap", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "hearth_truffle", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "amberstone", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "dreaming_morel", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "hushpetal", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "honeybell", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "dragon_pepper", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "rime_crystal", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "moonstone", price = 24, dailyLimit = 3 }),
			table.freeze({ id = "coppercarrot", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "lantern_squash", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "rainwillow_bark", price = 5, dailyLimit = 16 }),
			table.freeze({ id = "honeysap", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "emberroot", price = 10, dailyLimit = 9 }),
			table.freeze({ id = "frostmint", price = 10, dailyLimit = 9 }),
		}),
		-- Stand-in shop at the Grand Brew cauldron: same stock, prices and
		-- (shared) daily limits as the wholesaler, so it only saves a walk.
		-- Position is local to Config.Camps.HubCenter on the pit floor (3 below the
		-- walkway), between a stair and a Grand Brew approach marker. Scaled x4/3
		-- with the world.
		GrandBrewShop = table.freeze({
			Offset = Vector3.new(16.8, -3.8, 0),
			InteractRange = 10.67,
		}),
	}),

	Selling = table.freeze({
		-- Customer rushes (waves of market customers on the plaza routes). Off
		-- while deliveries are the focus of the early game.
		RushesEnabled = false,
		-- Grey-box customers who buy potions from any player's satchel. All numbers
		-- are playtest starting points. Customers stand at map markers tagged
		-- "CustomerSpot" (CollectionService). If the map has none, these fallback
		-- spots in the hub are created instead (world positions, studs; move freely).
		SpotTag = "CustomerSpot",
		FallbackSpots = {
			Vector3.new(50.667, 0, 0),
			Vector3.new(-25.333, 0, -43.879),
			Vector3.new(-25.333, 0, 43.879),
			Vector3.new(0, 0, 202.67),
			Vector3.new(0, 0, -202.67),
		},
		-- Spawning. One new customer every SpawnEverySeconds (random in range)
		-- while fewer than MaxCustomers wait. A spot rests SpotCooldownSeconds after
		-- its customer leaves. InitialCustomers appear as soon as the server starts.
		MaxCustomers = 4,
		InitialCustomers = 2,
		SpawnEverySeconds = { 6, 12 },
		SpotCooldownSeconds = 8,
		-- Seconds a served or annoyed customer lingers (speech bubble) before leaving.
		LeaveDelaySeconds = 2.5,
		-- How close (studs, horizontal) a player must stand to sell.
		InteractRange = 10.67,
		-- Rate limit on sale attempts per player (per second, burst).
		SellRate = 2,
		SellBurst = 3,
		-- Base gold for one dose of each potion, before customer and quality factors.
		BasePrice = table.freeze({
			sunbloom_tonic = 10,
			moonberry_brew = 18,
			glowcap_elixir = 30,
			frostmint_cordial = 10,
			frostmint_draught = 18,
			rimecrystal_elixir = 30,
			coppercarrot_tonic = 10,
			mendleaf_draught = 18,
			honeybell_elixir = 30,
			emberroot_tonic = 10,
			lantern_squash_draught = 18,
			dragon_pepper_elixir = 30,
			rainwillow_tea = 10,
			honeysap_draught = 18,
			hushpetal_elixir = 30,
			puffball_tonic = 10,
			stonecap_draught = 18,
			dreaming_morel_elixir = 30,
			swiftreed_tonic = 10,
			windseed_draught = 18,
			gale_elixir = 30,
			quartz_tonic = 10,
			amberstone_draught = 18,
			moonstone_elixir = 30,
			sunleaf_tonic = 10,
			fourleaf_draught = 18,
			honeyclover_elixir = 30,
		} :: { [string]: number }),
		-- Quality only ever adds to the price. A potion at QualityBase (the lowest
		-- quality brewing gives, Config.Brewing.MinQuality) sells at base price; a
		-- quality-100 potion sells for base * (1 + QualityBonusAtMax), in a straight
		-- line between. Below a customer's quality wish still sells at that price,
		-- it just never earns an ingredient reward.
		QualityBase = 25,
		QualityBonusAtMax = 1,
		-- Shuffle: one tap moves the satchel's front potion to the back. It is a
		-- short fumble: no selling or shuffling again for this many seconds, and
		-- it resets the combo. Planning the satchel order saves the time.
		ShuffleSeconds = 1.5,
		-- Combo for clean selling: each sale within WindowSeconds of the last,
		-- with no shuffle between, adds a point (NewEffectPoints when its effect
		-- differs from the last sale's). Gold bonus = (points - 1) x StepBonus,
		-- up to MaxBonus. The bonus still respects MaxGoldPerSale.
		Combo = table.freeze({
			WindowSeconds = 20,
			StepBonus = 0.05,
			MaxBonus = 0.25,
			NewEffectPoints = 2,
		}),
		-- Hard ceiling on gold from one sale, whatever the factors say.
		MaxGoldPerSale = 150,
		-- Ingredient rewards: at most this many per player per economy day (saved,
		-- see Config.Gathering), and never past the cupboard cap, so
		-- selling can never mint ingredients faster than brewing uses them. Each
		-- type's ingredientChance must stay below 1 / (doses per brew) or the server
		-- warns on start (SaleRules.ingredientLoopRatio).
		MaxIngredientRewardsPerDay = 6,
		-- Customer types. weight = how often they appear. qualityWishes = minimum
		-- qualities they may ask for (0 = any). Every customer only buys exactly the
		-- potion they asked for. leavesWhenImpatient: if true the customer gives up
		-- after `patience` seconds; off for everyone for now (Rob: customers don't
		-- drop requests). Intended later for VIPs as a rush mechanic.
		Types = table.freeze({
			{
				id = "commoner",
				name = "Villager",
				weight = 6,
				patience = 50,
				leavesWhenImpatient = false,
				priceMultiplier = 1,
				qualityWishes = { 0, 35 },
				ingredientChance = 0,
				ingredientIds = {},
				color = Color3.fromRGB(150, 150, 150),
			},
			{
				id = "guild",
				name = "Guild member",
				weight = 3,
				patience = 45,
				leavesWhenImpatient = false,
				priceMultiplier = 1.4,
				qualityWishes = { 35, 60 },
				ingredientChance = 0.15,
				ingredientIds = { "moonberry", "emberroot" },
				color = Color3.fromRGB(120, 140, 125),
				hat = Color3.fromRGB(86, 150, 92),
			},
			{
				id = "vip",
				name = "VIP",
				weight = 1,
				patience = 35,
				leavesWhenImpatient = false,
				priceMultiplier = 2.2,
				qualityWishes = { 60, 90 },
				ingredientChance = 0.25,
				ingredientIds = { "emberroot" },
				color = Color3.fromRGB(140, 128, 150),
				hat = Color3.fromRGB(230, 190, 80),
			},
		}),
	}),

	-- Town deliveries: the slow pace. Landmarks post bulk orders on a board in
	-- the hub; take up to MaxActive, load the satchel, walk them out. Hand-in
	-- takes every matching potion at once, in any order; partial deliveries pay.
	-- Landmarks are the map's CustomerSpot markers grouped by their "Landmark"
	-- attribute (Studio town) or SpotId (greybox), outside HubRadius.
	Deliveries = table.freeze({
		-- The board, offset from Camps.HubCenter (330 degrees, between camp
		-- entrances, like the dispensers at 30/150/270).
		BoardOffset = Vector3.new(-18, 0, 31.2),
		BoardRange = 13.33, -- studs to use the board
		HubRadius = 226.67, -- landmarks closer than this to the hub are not used
		DeliverRange = 34.67, -- studs from a landmark's centre to hand in
		OffersShown = 3, -- orders on the board per player
		-- Who places orders (each order names a person and where they are).
		People = {
			"Mabel",
			"Old Tom",
			"Wren",
			"Hattie",
			"Bram",
			"Pip",
			"Odessa",
			"Fenwick",
			"Juniper",
			"Captain Rook",
			"Marigold",
			"Tobias",
		},
		MaxActive = 3,
		Doses = { 3, 6 }, -- doses per order (min, max), split across effects
		-- Pay per dose: the potion's base price x quality, like a sale at the hub
		-- but with no combo. On top:
		ExtraStopBonus = 0.15, -- each further landmark in one trip: +15% at that stop
		DistanceGoldPerStud = 0.0225, -- straight line from the last stop (hub first)
		CompletionBonus = 0.25, -- of the order's paid gold, when it is finished
		MixedEffectBonus = 0.15, -- extra completion bonus per extra effect in it
		IngredientChance = 0.5, -- on completing an order
		IngredientIds = { "moonberry", "emberroot" },
		MaxIngredientRewardsPerDay = 3,
	}),

	-- District delivery requests: every player has one request per sub-district,
	-- saved with the profile. The notice board opens the town map; tapping a
	-- district name opens its request.
	Requests = table.freeze({
		Enabled = true,
		Portraits = 24, -- made-up customer looks (seeds 1..24), built only when a card is opened
		PortraitCacheMax = 3, -- portrait models kept per player (matches MaxActive; budget doc)
		RareTier = 3, -- requests of this tier or above try a rare look first
		Doses = { 1, 3 },
		-- Minimum quality asked, picked at random, per tier: rarer customers are fussier.
		QualityOptions = { { 0, 0, 40, 60 }, { 40, 60, 80 }, { 60, 80, 80 } },
		GoldMultiplier = 1.6, -- on the potion's base price per dose
		XpPerDose = 12,
		IngredientCount = { 1, 2 }, -- ingredient reward per request (min, max)
		-- Chance the reward is an ingredient for a potion they cannot brew yet
		-- (otherwise a restock for ones they can). Rarer customers give rarer ones.
		NewIngredientChance = 0.25,
		-- Customer rarity = the potion tier they ask for. Only tiers the player can
		-- brew are offered, so rarer customers need investment. Weights and gold
		-- multipliers are per tier (I, II, III).
		-- Higher tiers are a big investment and a big payoff: they come up rarely
		-- (about 1 in 5 for tier II, 1 in 20 for tier III once unlocked) and pay much more.
		TierWeights = { 78, 18, 4 },
		TierGold = { 1, 2.5, 6 },
		TierXp = { 1, 2, 4 },
		TierIngredientBonus = { 0, 1, 2 }, -- extra ingredients on top of IngredientCount
		-- Portraits 1..16 common, 17..21 uncommon, 22..24 rare.
		PortraitSplit = { 16, 21 }, -- only for requests with no real resident to use
		-- Which town residents can be customers, by their role, and how rare they are.
		-- Walking residents are left out so a customer can be found at home.
		RoleTier = {
			Townsperson = 1,
			Villager = 1,
			Farmer = 1,
			Miner = 1,
			Rabbit = 1,
			Otter = 1,
			Merchant = 2,
			Hunter = 2,
			Fox = 2,
			Owl = 2,
			Adventurer = 3,
			Noble = 3,
			Mage = 3,
		},
		CustomersPerDistrict = 18, -- nearest residents of the district's colour
		-- Reroll: pay gold to swap a request for a new customer (a gold sink). The
		-- cost is by the current request's tier and rises with each reroll in that
		-- district until a request is handed in.
		Reroll = table.freeze({ Cost = { 20, 60, 160 }, Escalation = 0.5 }),
		-- Chance, by customer tier, that a request also teaches a recipe the player
		-- could buy next (never above the customer's own tier).
		RecipeChance = { 0, 0.15, 0.3 },
		RecipeRefundShare = 0.5, -- if already learned at hand-in: this share of its price in gold
		RefillSeconds = 90, -- after a request is done, until the next one
		DeliverRange = 34.67, -- studs from a delivery spot in that district
		Messages = {
			"Could you brew this for me? I would be so grateful!",
			"I have been waiting all week for one of these.",
			"The whole street has been asking for this potion.",
			"Please, only the best will do for my little shop.",
			"A friend told me you were the alchemist to ask.",
			"Can you spare a few doses? I will pay well.",
		},
	}),

	-- VIPs: appear at a landmark in the outer town for a few minutes, wanting
	-- one high-quality potion. Everyone hears about it; the first to serve them
	-- wins the big reward, anyone else who makes it in time gets a thank-you.
	Vip = table.freeze({
		-- Off for now (the VIP stood sunk in the ground). Turn on once the model is fixed.
		Enabled = false,
		SpawnEverySeconds = { 150, 300 }, -- wait between VIPs (random)
		FirstSpawnSeconds = 60,
		LifetimeSeconds = 180,
		MinQuality = 90, -- 3 stars
		PriceMultiplier = 3,
		MaxGold = 300,
		RareIngredientChance = 0.6,
		IngredientIds = { "emberroot", "frostmint" },
		ThankYouGold = 5, -- for each other player who arrives in time
		LingerSeconds = 10, -- after being served, still there for thank-yous
		-- Landmark choice is weighted towards players out on deliveries: each
		-- such player within NearRadius adds NearWeight to that landmark.
		NearRadius = 426.67,
		NearWeight = 4,
		ServeRange = 13.33,
	}),

	-- Movement buttons (bottom right, next to the interact button).
	Movement = table.freeze({
		-- Walking and sprinting speed (studs per second). Sprint is a toggle on
		-- touch screens and held Shift on a keyboard.
		WalkSpeed = 16,
		SprintSpeed = 26,
		BroomSpeed = 38,
		-- Blink spell: a short teleport forward, checked on the server. It stops
		-- WallMargin short of any wall, needs ground no more than MaxDrop below
		-- the landing point (trying shorter hops down to MinDistance), and never
		-- leaves your camp while the camp holds you in. Q on a keyboard.
		Blink = table.freeze({
			Distance = 18,
			MinDistance = 4,
			Cooldown = 5, -- seconds, enforced by the server
			WallMargin = 2.5,
			MaxDrop = 16,
		}),
	}),

	Camera = table.freeze({
		-- Camera while walking around your camp. The HUD button cycles these so
		-- they can be compared: "Follow" (angled third person, fixed direction),
		-- "Overhead" (whole camp from above) and "Free" (normal Roblox camera).
		DefaultView = "Free", -- Rob preferred the normal camera after playtesting
		Views = { "Free", "Follow", "Overhead" },
		Follow = table.freeze({
			Distance = 30, -- studs from the character
			PitchDegrees = 48, -- 90 = straight down
			FieldOfView = 50,
			Smoothing = 10, -- higher = snappier
		}),
		Overhead = table.freeze({
			FieldOfView = 44,
		}),
		-- Camera out in the town (walking or on the broom): high and steep, looking
		-- down from behind the player (Rob's preferred view, 2026-12-16). Players can
		-- still turn it by dragging; pitch and distance are fixed. The camp keeps
		-- its own camera.
		Town = table.freeze({
			Enabled = true,
			PitchDegrees = 62, -- 90 = straight down
			Distance = 44, -- studs from the player
			FocusHeight = 2, -- studs above the player's root
			FieldOfView = 70,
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
		StirMethods = { "Circle", "Tap" },
		-- Tap method: each tap counts as this fraction of a turn, so tapping pace
		-- sets stirring speed (4 taps/s at 0.25 = 1 turn/s).
		TapTurnsPerTap = 0.25,
		-- Circle method, measured in studs on the potion's surface (camera-angle
		-- independent). Inside Min the gesture is ignored; beyond Max it resets.
		CircleMinRadiusStuds = 0.25,
		CircleMaxRadiusStuds = 8,
		-- Radius of the on-screen guide ring, in studs around the potion.
		CircleGuideRadiusStuds = 2.2,
		-- Largest angle change (radians) accepted between two samples.
		CircleMaxStep = 1.2,
		-- Figure-of-8 (third recipe): two touching loops, each Radius studs wide,
		-- either side of the potion along the player's screen-left/right. Loops
		-- must go opposite ways and you must cross to the other loop within
		-- SwitchWindow seconds, so circling one side alone stops counting.
		Figure8LobeRadiusStuds = 2.0,
		Figure8Hysteresis = 0.3, -- studs either side of the middle before the lobe changes
		Figure8SwitchWindow = 3,
		-- Scrub (grinding): drag side to side. A sweep needs this much travel
		-- (fraction of the screen's short side) and must be mostly horizontal
		-- (vertical travel at most MaxSlope times horizontal), so circling does not count.
		ScrubMinSwipeFraction = 0.1,
		ScrubMaxSlope = 0.6,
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
		-- 28 strokes/s = 3.5 turns/s, above the gauge so "too fast" is reachable.
		MaxStrokesPerSecond = 28,
		StrokeBurst = 14,
		MaxStrokesPerMessage = 6,
		-- Clients batch strokes and send at most this often (seconds).
		StrokeFlushInterval = 0.1,
	}),
})
