--!strict
-- Pure rules for the preparation activities (no Instances, no services), read
-- by the server to decide grades and by the client to draw the same thing:
--   chop   - rhythm lane: notes slide to a blade, tap as each one crosses it
--   grind  - crushing: hold and drag the pestle along a pattern in the mortar
--   infuse - set and collect: steep in the jar, pull it at the right moment
-- Every activity ends with a prep score 0-1 that the prepared ingredient
-- carries to the cauldron (see BrewRules.quality).

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

local PrepRules = {}

export type Grade = Types.PrepGrade

local TUNE = Config.Prep

-- Score of each grade (miss = 0).
PrepRules.GRADE_SCORE = table.freeze({
	perfect = 1,
	great = 0.8,
	good = 0.55,
	miss = 0,
	weak = 0.35,
	bitter = 0.3,
} :: { [string]: number })

PrepRules.GRADE_LABEL = table.freeze({
	perfect = "Perfect!",
	great = "Great",
	good = "Good",
	miss = "Miss",
	weak = "Weak",
	bitter = "Bitter",
} :: { [string]: string })

-- Chopping -------------------------------------------------------------------

-- Mortar rhythms use the original timing lane. Each tier has one duration and hit window.
type ChopPhrase = { beat: number, beats: { number }, travel: number, window: number }
local CHOP_PATTERNS: { [string]: ChopPhrase } = {
	steady = { beat = 0.32, beats = { 0, 1, 4, 5 }, travel = 1, window = 1 },
	swing = { beat = 0.255, beats = { 0, 1, 2, 3, 7, 8, 9, 10 }, travel = 0.8, window = 0.76 },
	gallop = {
		beat = 0.215,
		beats = { 0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14 },
		travel = 0.59,
		window = 0.5,
	},
	cascade = {
		beat = 0.215,
		beats = { 0, 1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 13, 15, 16, 17, 18 },
		travel = 0.59,
		window = 0.5,
	},
}
local INGREDIENT_RHYTHMS: { [string]: { [string]: { number } } } = {
	quartz = { steady = { 0, 1, 4, 5 } },
	puffball = { steady = { 0, 2, 3, 5 } },
	coppercarrot = { steady = { 0, 1, 3, 5 } },
	swiftreed = { steady = { 0, 1, 2, 5 } },
	sunbloom = { steady = { 0, 1.5, 3.5, 5 } },
	moonberry = { steady = { 0, 3, 4, 5 } },
	rainwillow_bark = { steady = { 0, 2, 4, 5 } },
	riverlily = { steady = { 0, 1.5, 3, 5 } },
	lantern_squash = { steady = { 0, 2, 3.5, 5 } },
	emberroot = { swing = { 0, 1, 2, 3, 7, 8, 9, 10 } },
	hearth_truffle = { swing = { 0, 1, 3, 4, 6, 7, 9, 10 } },
	stonecap = { swing = { 0, 2, 4, 6, 7, 8, 9, 10 } },
	honeysap = { swing = { 0, 1, 2, 4, 5, 7, 8, 10 } },
	mendleaf = { swing = { 0, 2, 3, 4, 6, 7, 8, 10 } },
	frostmint = { swing = { 0, 1, 2, 4, 6, 7, 8, 10 } },
	fourleaf_clover = { swing = { 0, 1, 3, 4, 5, 7, 8, 10 } },
	windseed = { swing = { 0, 2, 3, 5, 6, 7, 9, 10 } },
	amberstone = { swing = { 0, 2, 3, 4, 5, 7, 9, 10 } },
	dragon_pepper = { gallop = { 0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14 } },
	rime_crystal = { gallop = { 0, 1, 3, 4, 6, 7, 9, 10, 11, 12, 13, 14 } },
	moonstone = { gallop = { 0, 1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 14 } },
	honeybell = { gallop = { 0, 2, 3, 4, 5, 7, 8, 9, 10, 12, 13, 14 } },
	glowcap = { gallop = { 0, 1, 2, 4, 5, 6, 7, 9, 10, 11, 13, 14 } },
	dreaming_morel = { gallop = { 0, 1, 3, 4, 5, 6, 8, 9, 10, 11, 13, 14 } },
	hushpetal = { gallop = { 0, 2, 3, 4, 6, 7, 8, 10, 11, 12, 13, 14 } },
	starglass = { cascade = { 0, 1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 13, 15, 16, 17, 18 } },
	phoenix_ember = { cascade = { 0, 1, 2, 4, 5, 6, 8, 9, 10, 11, 13, 14, 15, 16, 17, 18 } },
	moonlotus = { cascade = { 0, 1, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 17, 18 } },
}

local function ingredientPatternId(patternId: string, ingredientId: string): string
	return patternId .. ":" .. ingredientId
end

for ingredientId, phrases in INGREDIENT_RHYTHMS do
	for patternId, beats in phrases do
		local variant = table.clone(CHOP_PATTERNS[patternId])
		variant.beats = beats
		CHOP_PATTERNS[ingredientPatternId(patternId, ingredientId)] = variant
	end
end

function PrepRules.timedScale(rarity: string?, assist: number?): number
	local base = if rarity == "rare" or rarity == "legendary"
		then 0.82
		elseif rarity == "uncommon" then 0.91
		else 1
	return base * (assist or 1)
end

function PrepRules.chopPattern(id: string?, ingredientId: string?): string
	local tier = if id and CHOP_PATTERNS[id] then id else "steady"
	if ingredientId then
		local variantId = ingredientPatternId(tier, ingredientId)
		if CHOP_PATTERNS[variantId] then
			return variantId
		end
	end
	return tier
end

local mortarTiers: { [string]: string } =
	{ common = "steady", uncommon = "swing", rare = "gallop", legendary = "cascade" }
function PrepRules.mortarPattern(rarity: string?, ingredientId: string): string
	return PrepRules.chopPattern(mortarTiers[rarity or "common"], ingredientId)
end

local function chopPhrase(id: string?): ChopPhrase
	return CHOP_PATTERNS[PrepRules.chopPattern(id)]
end

function PrepRules.chopTravelSeconds(id: string?, timeScale: number?): number
	return TUNE.ChopLaneSeconds * chopPhrase(id).travel * (timeScale or 1)
end

function PrepRules.chopMissSeconds(id: string?, timeScale: number?): number
	return TUNE.ChopWindows.miss * chopPhrase(id).window * (timeScale or 1)
end

function PrepRules.chopAccent(id: string?, index: number): boolean
	local beats = chopPhrase(id).beats
	return index == 1
		or (beats[index] ~= nil and beats[index - 1] ~= nil and beats[index] - beats[index - 1] > 1)
end

-- Seconds after the chop start at which each note reaches the blade.
function PrepRules.chopNoteTimes(patternId: string?, timeScale: number?): { number }
	local pattern = chopPhrase(patternId)
	local times = {}
	for i, beat in pattern.beats do
		times[i] = (TUNE.ChopLeadIn + beat * pattern.beat) * (timeScale or 1)
	end
	return times
end

-- Grade a tap that is `offset` seconds from a note (negative = early).
-- nil = too far from the note to count as aimed at it at all.
function PrepRules.gradeChop(offset: number, timeScale: number?, id: string?): Grade?
	local d = math.abs(offset) / ((timeScale or 1) * chopPhrase(id).window)
	local w = TUNE.ChopWindows
	if d <= w.perfect then
		return "perfect"
	elseif d <= w.great then
		return "great"
	elseif d <= w.good then
		return "good"
	elseif d <= w.miss then
		-- Close but off: the note is used up. This is what stops mashing.
		return "miss"
	end
	return nil
end

-- Which unresolved note a tap at `t` (seconds from chop start) is aimed at:
-- the nearest one within the miss window. nil = a stray tap, ignored.
-- A note the tap is already clearly late for (past the "good" window) has
-- been missed: it only takes the tap when no other note is in reach, so
-- missing one note never makes the next tap eat the note after it too.
function PrepRules.chopTarget(
	times: { number },
	results: { string },
	t: number,
	timeScale: number?,
	id: string?
): number?
	local missWindow = PrepRules.chopMissSeconds(id, timeScale)
	local lateAfter = TUNE.ChopWindows.good * chopPhrase(id).window * (timeScale or 1)
	local best, bestDistance = nil, math.huge
	local lateBest, lateDistance = nil, math.huge
	for i, noteTime in times do
		if results[i] == "" then
			local d = math.abs(t - noteTime)
			if d <= missWindow then
				if t - noteTime > lateAfter then
					if d < lateDistance then
						lateBest, lateDistance = i, d
					end
				elseif d < bestDistance then
					best, bestDistance = i, d
				end
			end
		end
	end
	return best or lateBest
end

-- Crushing -------------------------------------------------------------------

-- Patterns are polylines in a unit square (-1..1, y down) drawn over the
-- mortar. Speed doesn't matter; staying on the line does.
local function spiral(turns: number, points: number): { Vector2 }
	local out = {}
	for i = 0, points do
		local f = i / points
		local angle = -math.pi / 2 + f * turns * 2 * math.pi
		local radius = 0.95 * (1 - f) + 0.08 * f
		table.insert(out, Vector2.new(math.cos(angle) * radius, math.sin(angle) * radius))
	end
	return out
end

local CRUSH_PATTERNS: { [string]: { Vector2 } } = {
	-- Circles that wind in to the centre of the bowl.
	spiral = spiral(1.45, 54),
	faceted = spiral(2.35, 78),
	-- Back and forth down the bowl.
	zigzag = {
		Vector2.new(-0.85, -0.85),
		Vector2.new(0.85, -0.5),
		Vector2.new(-0.85, -0.15),
		Vector2.new(0.85, 0.2),
		Vector2.new(-0.85, 0.55),
		Vector2.new(0.85, 0.9),
	},
}

local CRUSH_INGREDIENTS: { [string]: { Vector2 } } = {
	puffball = spiral(1.05, 44),
	quartz = {
		Vector2.new(-0.75, 0.6),
		Vector2.new(-0.56, -0.35),
		Vector2.new(0, -0.69),
		Vector2.new(0.59, -0.35),
		Vector2.new(0.67, 0.28),
	},
	emberroot = {
		Vector2.new(-0.78, -0.61),
		Vector2.new(-0.36, 0.25),
		Vector2.new(0.06, -0.47),
		Vector2.new(0.44, 0.38),
		Vector2.new(0.77, -0.13),
	},
	rime_crystal = {
		Vector2.new(-0.66, 0.72),
		Vector2.new(-0.76, -0.32),
		Vector2.new(-0.18, -0.76),
		Vector2.new(0.68, -0.66),
		Vector2.new(0.78, -0.04),
		Vector2.new(0.39, 0.42),
		Vector2.new(0.12, -0.15),
	},
	hearth_truffle = {
		Vector2.new(-0.7, 0.41),
		Vector2.new(-0.56, -0.41),
		Vector2.new(-0.21, -0.76),
		Vector2.new(0.54, -0.63),
		Vector2.new(0.74, -0.09),
		Vector2.new(0.46, 0.49),
		Vector2.new(-0.02, 0.32),
	},
	honeysap = {
		Vector2.new(-0.73, -0.54),
		Vector2.new(-0.48, 0.36),
		Vector2.new(-0.1, 0.62),
		Vector2.new(0.35, 0.45),
		Vector2.new(0.66, -0.04),
		Vector2.new(0.48, -0.55),
		Vector2.new(0.12, -0.28),
	},
	stonecap = {
		Vector2.new(-0.71, 0.6),
		Vector2.new(-0.77, -0.19),
		Vector2.new(-0.38, -0.65),
		Vector2.new(0, -0.38),
		Vector2.new(0.43, -0.7),
		Vector2.new(0.75, -0.25),
		Vector2.new(0.56, 0.41),
	},
	dragon_pepper = {
		Vector2.new(-0.76, 0.67),
		Vector2.new(-0.64, -0.35),
		Vector2.new(-0.17, -0.66),
		Vector2.new(0.51, -0.57),
		Vector2.new(0.76, -0.08),
		Vector2.new(0.39, 0.43),
		Vector2.new(-0.18, 0.46),
		Vector2.new(-0.12, -0.06),
	},
	moonstone = {
		Vector2.new(-0.69, 0.56),
		Vector2.new(-0.8, -0.2),
		Vector2.new(-0.37, -0.71),
		Vector2.new(0.37, -0.78),
		Vector2.new(0.74, -0.31),
		Vector2.new(0.55, 0.28),
		Vector2.new(0.02, 0.66),
		Vector2.new(-0.24, 0.13),
		Vector2.new(0.22, -0.27),
	},
}

function PrepRules.crushControlScale(tier: number, rarity: string?): number
	return ({ 1, 0.84, 0.68, 0.58 })[math.min(4, PrepRules.prepTier(tier, rarity))]
end

function PrepRules.crushPattern(id: string?, ingredientId: string?): string
	if ingredientId and CRUSH_INGREDIENTS[ingredientId] then
		return ingredientId
	end
	return if id and (CRUSH_PATTERNS[id] or CRUSH_INGREDIENTS[id]) then id else "spiral"
end

function PrepRules.crushPath(id: string?): { Vector2 }
	local pattern = PrepRules.crushPattern(id)
	return CRUSH_INGREDIENTS[pattern] or CRUSH_PATTERNS[pattern]
end

-- Infusing -------------------------------------------------------------------

-- Ingredient character comes from where its best moment lands on the gauge.
local INFUSE_CENTRE: { [string]: number } = {
	glowcap = 0.88,
	frostmint = 0.80,
	riverlily = 0.86,
	honeybell = 0.94,
	dragon_pepper = 0.74,
	rainwillow_bark = 0.98,
	honeysap = 0.91,
	puffball = 0.76,
	dreaming_morel = 0.96,
	windseed = 0.82,
	amberstone = 1.04,
	sunbloom = 0.77,
}

function PrepRules.prepTier(tier: number, rarity: string?): number
	local ingredientTier = if rarity == "legendary"
		then 4
		elseif rarity == "rare" then 3
		elseif rarity == "uncommon" then 2
		else 1
	return math.max(tier, ingredientTier)
end

function PrepRules.infuseWindow(
	ingredientId: string,
	rarity: string?,
	tier: number,
	assist: number?
): (number, number, number)
	local assistance = assist or 1
	local difficulty = math.min(3, PrepRules.prepTier(tier, rarity))
	local centre = INFUSE_CENTRE[ingredientId] or 0.88
	local width = TUNE.InfuseGoldWidths[difficulty] * assistance
	local seconds = TUNE.InfuseSeconds * PrepRules.timedScale(rarity, assistance)
	return seconds, centre - width * 0.5, centre + width * 0.5
end

function PrepRules.infuseBands(
	goldStart: number,
	goldEnd: number
): { lo: number, hi: number, grade: Grade }
	local width = (goldEnd - goldStart) * 0.5
	local centre = (goldStart + goldEnd) * 0.5
	local great = width * TUNE.InfuseGreatScale
	local good = width * TUNE.InfuseGoodScale
	return {
		{ lo = centre - good, hi = centre + good, grade = "good" },
		{ lo = centre - great, hi = centre + great, grade = "great" },
		{ lo = goldStart, hi = goldEnd, grade = "perfect" },
	}
end

function PrepRules.gradeInfuse(fraction: number, goldStart: number, goldEnd: number): Grade
	local half = (goldEnd - goldStart) * 0.5
	local offset = fraction - (goldStart + goldEnd) * 0.5
	local distance = math.abs(offset)
	if fraction >= goldStart and fraction <= goldEnd then
		return "perfect"
	end
	if distance <= half * TUNE.InfuseGreatScale then
		return "great"
	end
	if distance <= half * TUNE.InfuseGoodScale then
		return "good"
	end
	return if offset < 0 then "weak" else "bitter"
end

-- Shared ---------------------------------------------------------------------

-- Overall grade for a 0-1 prep score (the line shown when prep finishes).
function PrepRules.scoreGrade(score: number): Grade
	if score >= 0.9 then
		return "perfect"
	elseif score >= 0.7 then
		return "great"
	elseif score >= 0.45 then
		return "good"
	end
	return "weak"
end

function PrepRules.average(scores: { number }): number
	if #scores == 0 then
		return 1
	end
	local total = 0
	for _, s in scores do
		total += s
	end
	return total / #scores
end

return PrepRules
