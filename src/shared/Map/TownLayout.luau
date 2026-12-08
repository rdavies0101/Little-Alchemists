--!strict
-- Greybox town layout, read by server/Systems/MapService. Plain data in studs:
-- x/z are world coordinates with the hub tower at (0, 0), north is -Z.
-- Heights come from Config.Map.Levels, so moving a tier is one number.
--
-- Sizes follow the hub and town plans in the project files, stretched to fit
-- the 1.6x camp: the hub is 304 across instead of 176-240, so the districts sit
-- further out than on the town plan (middle tier to |x| 420, river at z 240-300,
-- upper cliff north of z -260, riverside south of z 300).

export type Level = "Upper" | "Middle" | "Riverside"

export type Slab = {
	name: string,
	level: Level,
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	color: Color3,
}

export type Road = { level: Level, width: number, points: { Vector2 } }

export type Stair = { x: number, width: number, edgeZ: number }

export type Bridge = { x: number, width: number, fromZ: number, toZ: number }

export type Landmark = {
	name: string,
	level: Level,
	x: number,
	z: number,
	sizeX: number,
	sizeZ: number,
	height: number,
	shape: "Block" | "Disc",
	color: Color3,
}

export type Spot = { id: string, district: string, level: Level, x: number, z: number }

export type Pocket = {
	id: string,
	kind: string,
	level: Level,
	x: number,
	z: number,
	radius: number,
}

export type House = { level: Level, x: number, z: number, sizeX: number, sizeZ: number }

local GRASS_MIDDLE = Color3.fromRGB(150, 178, 110)
local GRASS_UPPER = Color3.fromRGB(170, 190, 126)
local GRASS_LOW = Color3.fromRGB(128, 166, 100)

local function v(x: number, z: number): Vector2
	return Vector2.new(x, z)
end

local slabs: { Slab } = {
	{
		name = "MiddleTier",
		level = "Middle",
		minX = -420,
		maxX = 420,
		minZ = -260,
		maxZ = 240,
		color = GRASS_MIDDLE,
	},
	{
		name = "UpperCliff",
		level = "Upper",
		minX = -420,
		maxX = 420,
		minZ = -470,
		maxZ = -260,
		color = GRASS_UPPER,
	},
	{
		name = "Riverside",
		level = "Riverside",
		minX = -420,
		maxX = 420,
		minZ = 300,
		maxZ = 500,
		color = GRASS_LOW,
	},
}

-- The river runs east-west between the middle tier and riverside.
local river = { minX = -420, maxX = 420, minZ = 240, maxZ = 300 }

-- Stairs climb from the middle tier up the cliff face at edgeZ (12 broad steps).
local stairs: { Stair } = {
	{ x = -170, width = 12, edgeZ = -260 },
	{ x = 0, width = 14, edgeZ = -260 },
	{ x = 170, width = 12, edgeZ = -260 },
}

-- Gentle ramps (about 11 degrees) from the middle tier down across the river.
local bridges: { Bridge } = {
	{ x = -200, width = 12, fromZ = 240, toZ = 300 },
	{ x = 0, width = 16, fromZ = 240, toZ = 300 },
	{ x = 200, width = 12, fromZ = 240, toZ = 300 },
}

local roads: { Road } = {
	-- Middle tier: four main approaches from the hub's outer ring.
	{ level = "Middle", width = 16, points = { v(0, 150), v(0, 240) } },
	{ level = "Middle", width = 16, points = { v(0, -150), v(0, -230) } },
	{ level = "Middle", width = 16, points = { v(150, 0), v(268, 0) } },
	{ level = "Middle", width = 16, points = { v(-150, 0), v(-262, 0) } },
	-- Along the foot of the cliff, joining the three stairs.
	{ level = "Middle", width = 12, points = { v(-170, -224), v(170, -224) } },
	{ level = "Middle", width = 12, points = { v(-170, -230), v(-170, -224) } },
	{ level = "Middle", width = 12, points = { v(170, -230), v(170, -224) } },
	-- Along the river bank, joining the three bridges.
	{ level = "Middle", width = 12, points = { v(-200, 232), v(200, 232) } },
	{ level = "Middle", width = 12, points = { v(-200, 232), v(-200, 240) } },
	{ level = "Middle", width = 12, points = { v(200, 232), v(200, 240) } },
	-- Winding diagonals so routes are not all straight lines.
	{ level = "Middle", width = 10, points = { v(-108, -108), v(-150, -160), v(-170, -224) } },
	{ level = "Middle", width = 10, points = { v(108, -108), v(150, -160), v(170, -224) } },
	{ level = "Middle", width = 10, points = { v(-108, 108), v(-170, 170), v(-200, 232) } },
	{ level = "Middle", width = 10, points = { v(108, 108), v(170, 170), v(200, 232) } },
	{ level = "Middle", width = 8, points = { v(-200, 232), v(-340, 214), v(-380, 216) } },
	-- Upper cliff: a lane along the top joining the stairs, with spurs.
	{ level = "Upper", width = 12, points = { v(-330, -300), v(330, -300) } },
	{ level = "Upper", width = 12, points = { v(-170, -260), v(-170, -300) } },
	{ level = "Upper", width = 14, points = { v(0, -260), v(0, -300) } },
	{ level = "Upper", width = 12, points = { v(170, -260), v(170, -300) } },
	{ level = "Upper", width = 10, points = { v(-230, -300), v(-230, -330) } },
	{ level = "Upper", width = 10, points = { v(0, -300), v(0, -330) } },
	{ level = "Upper", width = 10, points = { v(230, -300), v(230, -330) } },
	{ level = "Upper", width = 8, points = { v(60, -300), v(60, -425), v(14, -425) } },
	-- Riverside: a lane joining the bridges, with spurs to the landmarks.
	{ level = "Riverside", width = 12, points = { v(-340, 330), v(340, 330) } },
	{ level = "Riverside", width = 12, points = { v(-200, 300), v(-200, 330) } },
	{ level = "Riverside", width = 16, points = { v(0, 300), v(0, 330) } },
	{ level = "Riverside", width = 12, points = { v(200, 300), v(200, 330) } },
	{ level = "Riverside", width = 10, points = { v(-230, 330), v(-230, 372) } },
	{ level = "Riverside", width = 10, points = { v(0, 330), v(0, 382) } },
	{ level = "Riverside", width = 10, points = { v(230, 330), v(230, 368) } },
	{ level = "Riverside", width = 8, points = { v(340, 330), v(340, 437) } },
}

local landmarks: { Landmark } = {
	-- Upper cliff (+12): magic shops, tavern, codex hall, observatory.
	{
		name = "Magic shops",
		level = "Upper",
		x = -230,
		z = -350,
		sizeX = 60,
		sizeZ = 40,
		height = 18,
		shape = "Block",
		color = Color3.fromRGB(140, 118, 170),
	},
	{
		name = "Tavern",
		level = "Upper",
		x = 0,
		z = -350,
		sizeX = 50,
		sizeZ = 40,
		height = 16,
		shape = "Block",
		color = Color3.fromRGB(168, 118, 82),
	},
	{
		name = "Codex hall",
		level = "Upper",
		x = 230,
		z = -350,
		sizeX = 60,
		sizeZ = 40,
		height = 20,
		shape = "Block",
		color = Color3.fromRGB(140, 118, 170),
	},
	{
		name = "Observatory",
		level = "Upper",
		x = 0,
		z = -425,
		sizeX = 28,
		sizeZ = 28,
		height = 40,
		shape = "Block",
		color = Color3.fromRGB(120, 102, 156),
	},
	-- Middle tier (0): festival green, grand market, watermill.
	{
		name = "Festival green",
		level = "Middle",
		x = -300,
		z = 0,
		sizeX = 76,
		sizeZ = 76,
		height = 0.3,
		shape = "Disc",
		color = Color3.fromRGB(116, 156, 92),
	},
	{
		name = "Grand market",
		level = "Middle",
		x = 305,
		z = 0,
		sizeX = 76,
		sizeZ = 64,
		height = 0.3,
		shape = "Block",
		color = Color3.fromRGB(226, 196, 150),
	},
	{
		name = "Watermill",
		level = "Middle",
		x = -385,
		z = 190,
		sizeX = 30,
		sizeZ = 24,
		height = 14,
		shape = "Block",
		color = Color3.fromRGB(168, 118, 82),
	},
	-- Riverside (-12): greenhouse, study gardens, blacksmith, crystal works.
	{
		name = "Greenhouse",
		level = "Riverside",
		x = -230,
		z = 392,
		sizeX = 56,
		sizeZ = 36,
		height = 14,
		shape = "Block",
		color = Color3.fromRGB(122, 160, 112),
	},
	{
		name = "Study gardens",
		level = "Riverside",
		x = 0,
		z = 412,
		sizeX = 56,
		sizeZ = 56,
		height = 0.3,
		shape = "Disc",
		color = Color3.fromRGB(116, 156, 92),
	},
	{
		name = "Blacksmith",
		level = "Riverside",
		x = 230,
		z = 386,
		sizeX = 44,
		sizeZ = 34,
		height = 14,
		shape = "Block",
		color = Color3.fromRGB(150, 104, 72),
	},
	{
		name = "Crystal works",
		level = "Riverside",
		x = 340,
		z = 456,
		sizeX = 36,
		sizeZ = 36,
		height = 22,
		shape = "Block",
		color = Color3.fromRGB(140, 118, 170),
	},
}

-- Market stalls inside the grand market square (plain blocks).
local stalls: { Vector2 } = { v(282, -18), v(328, -18), v(282, 18), v(328, 18) }

-- Small background houses (one block each). Any that would overlap a road or
-- landmark are skipped at build time.
local houses: { House } = {
	{ level = "Upper", x = -365, z = -345, sizeX = 18, sizeZ = 16 },
	{ level = "Upper", x = -140, z = -425, sizeX = 18, sizeZ = 16 },
	{ level = "Upper", x = 150, z = -425, sizeX = 18, sizeZ = 16 },
	{ level = "Upper", x = 365, z = -380, sizeX = 18, sizeZ = 16 },
	{ level = "Middle", x = -370, z = -110, sizeX = 18, sizeZ = 16 },
	{ level = "Middle", x = -370, z = 95, sizeX = 18, sizeZ = 16 },
	{ level = "Middle", x = 370, z = -150, sizeX = 18, sizeZ = 16 },
	{ level = "Middle", x = 380, z = 140, sizeX = 18, sizeZ = 16 },
	{ level = "Middle", x = -250, z = 120, sizeX = 16, sizeZ = 14 },
	{ level = "Riverside", x = -370, z = 455, sizeX = 18, sizeZ = 16 },
	{ level = "Riverside", x = -110, z = 462, sizeX = 18, sizeZ = 16 },
	{ level = "Riverside", x = 120, z = 470, sizeX = 18, sizeZ = 16 },
}

-- Where customers can be met (the selling system finds these by the
-- "CustomerSpot" tag). District is free text for now.
local customerSpots: { Spot } = {
	{ id = "hub_east", district = "Hub", level = "Middle", x = 144, z = 12 },
	{ id = "hub_west", district = "Hub", level = "Middle", x = -144, z = -12 },
	{ id = "market", district = "Market", level = "Middle", x = 255, z = 18 },
	{ id = "festival", district = "Festival", level = "Middle", x = -250, z = 18 },
	{ id = "tavern", district = "Upper", level = "Upper", x = 16, z = -318 },
	{ id = "magic_shops", district = "Upper", level = "Upper", x = -214, z = -318 },
	{ id = "greenhouse", district = "Riverside", level = "Riverside", x = -212, z = 352 },
	{ id = "blacksmith", district = "Riverside", level = "Riverside", x = 212, z = 352 },
	{ id = "gardens", district = "Riverside", level = "Riverside", x = 18, z = 372 },
}

-- Gathering pockets: reserved areas for ingredient gathering (no gameplay yet).
local gatheringPockets: { Pocket } = {
	{ id = "upper_meadow", kind = "Herbs", level = "Upper", x = -350, z = -430, radius = 16 },
	{ id = "west_grove", kind = "Herbs", level = "Middle", x = -215, z = -115, radius = 14 },
	{ id = "east_grove", kind = "Mushrooms", level = "Middle", x = 225, z = -115, radius = 14 },
	{ id = "reed_bank", kind = "Reeds", level = "Riverside", x = -350, z = 395, radius = 16 },
	{
		id = "crystal_hollow",
		kind = "Crystals",
		level = "Riverside",
		x = 385,
		z = 372,
		radius = 14,
	},
}

return {
	slabs = slabs,
	river = river,
	stairs = stairs,
	bridges = bridges,
	roads = roads,
	landmarks = landmarks,
	stalls = stalls,
	houses = houses,
	customerSpots = customerSpots,
	gatheringPockets = gatheringPockets,
	-- Outer bounds of the playable map (edge walls go here).
	bounds = { minX = -420, maxX = 420, minZ = -470, maxZ = 500 },
}
