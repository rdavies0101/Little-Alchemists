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

-- Chop patterns, in beats from the first note. Each ingredient step can name
-- one (RecipeStep.chopPattern); the phrase is fixed so it can be learnt.
-- Beat length is per pattern so slow and quick phrases can sit side by side.
local CHOP_PATTERNS: { [string]: { beat: number, beats: { number } } } = {
	-- Eight even chops.
	steady = { beat = 0.5, beats = { 0, 1, 2, 3, 4, 5, 6, 7 } },
	-- Long-short pairs: chop, chop-chop.
	swing = { beat = 0.5, beats = { 0, 1, 1.5, 2.5, 3, 4, 5, 5.5, 6.5, 7 } },
	-- A quick run at the end.
	gallop = { beat = 0.5, beats = { 0, 1, 2, 3, 3.5, 4, 5, 5.5, 6, 6.5 } },
}

function PrepRules.chopPattern(id: string?): string
	return if id and CHOP_PATTERNS[id] then id else "steady"
end

-- Seconds after the chop start at which each note reaches the blade.
function PrepRules.chopNoteTimes(patternId: string?): { number }
	local pattern = CHOP_PATTERNS[PrepRules.chopPattern(patternId)]
	local times = {}
	for i, beat in pattern.beats do
		times[i] = TUNE.ChopLeadIn + beat * pattern.beat
	end
	return times
end

-- Grade a tap that is `offset` seconds from a note (negative = early).
-- nil = too far from the note to count as aimed at it at all.
function PrepRules.gradeChop(offset: number): Grade?
	local d = math.abs(offset)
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
function PrepRules.chopTarget(times: { number }, results: { string }, t: number): number?
	local best, bestDistance = nil, math.huge
	for i, noteTime in times do
		if results[i] == "" then
			local d = math.abs(t - noteTime)
			if d <= TUNE.ChopWindows.miss and d < bestDistance then
				best, bestDistance = i, d
			end
		end
	end
	return best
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
	spiral = spiral(2.25, 72),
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

function PrepRules.crushPattern(id: string?): string
	return if id and CRUSH_PATTERNS[id] then id else "spiral"
end

function PrepRules.crushPath(id: string?): { Vector2 }
	return CRUSH_PATTERNS[PrepRules.crushPattern(id)]
end

-- Infusing -------------------------------------------------------------------

-- Grade for pulling at `fraction` of the steep time (1 = InfuseSeconds).
function PrepRules.gradeInfuse(fraction: number): Grade
	for _, band in TUNE.InfuseBands do
		if fraction < band.upTo then
			return band.grade :: Grade
		end
	end
	return "bitter"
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
