--!strict
-- Pure upgrade rules: no Instances, no services. Shared so the server (which
-- decides every purchase) and the client (which only displays) agree on
-- levels, costs and effects. Upgrades are data in Config.Upgrades:
--
--   upgrade  -> raises one EFFECT (a number gameplay reads) by level
--   effect   -> combines every upgrade that feeds it ("add" or "multiply"),
--               so later sources (skill-tree nodes, guild upgrades) can feed
--               the same effect without changing the code that reads it.
--   requires -> other upgrades' levels needed first (the hook for trees).
--
-- Gameplay code never asks "what level is X"; it asks for an effect value.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type UpgradeDef = Types.UpgradeDef
type Levels = { [string]: number }

local UpgradeRules = {}

local CFG = Config.Upgrades

local defs: { UpgradeDef } = CFG.List
local byId: { [string]: UpgradeDef } = {}
for _, def in defs do
	byId[def.id] = def
end
UpgradeRules.list = defs
UpgradeRules.byId = byId

local function isWhole(value: any): boolean
	return typeof(value) == "number" and value == value and value == math.floor(value)
end

function UpgradeRules.maxLevel(def: UpgradeDef): number
	return #def.costs
end

-- Saved level of an upgrade, clamped to what the catalog allows now.
function UpgradeRules.level(levels: Levels?, id: string): number
	local def = byId[id]
	local raw = levels and levels[id]
	if not def or not isWhole(raw) then
		return 0
	end
	return math.clamp(raw :: number, 0, #def.costs)
end

-- Gold to buy the level after `level`, or nil at max.
function UpgradeRules.costOfNext(def: UpgradeDef, level: number): number?
	return def.costs[level + 1]
end

-- Effect value this upgrade contributes at a level (values[1] = level 0).
function UpgradeRules.valueAt(def: UpgradeDef, level: number): number
	return def.values[math.clamp(level, 0, #def.costs) + 1]
end

-- Combined value of an effect across every upgrade that feeds it.
function UpgradeRules.effect(levels: Levels?, effectId: string): number
	local spec = CFG.Effects[effectId]
	if not spec then
		return 0
	end
	local value = spec.base
	for _, def in defs do
		if def.effect == effectId then
			local contribution = UpgradeRules.valueAt(def, UpgradeRules.level(levels, def.id))
			if spec.combine == "multiply" then
				value *= contribution
			else
				value += contribution
			end
		end
	end
	return value
end

-- Level 1 starts with zero points. Existing paid ranks are always retained.
function UpgradeRules.spent(levels: Levels?): number
	local count = 0
	for _, def in defs do
		count += UpgradeRules.level(levels, def.id)
	end
	return count
end

function UpgradeRules.threshold(level: number): number
	local n = level - 1
	return CFG.XP.First * n + CFG.XP.Step * n * (n - 1) / 2
end

function UpgradeRules.progress(xp: number, levels: Levels?)
	local ranks = 0
	for _, d in defs do
		ranks += #d.costs
	end
	local level = 1
	while level <= ranks and xp >= UpgradeRules.threshold(level + 1) do
		level += 1
	end
	local earned = level - 1
	local needed = if level > ranks
		then 0
		else UpgradeRules.threshold(level + 1) - UpgradeRules.threshold(level)
	return level,
		math.max(0, earned - UpgradeRules.spent(levels)),
		xp - UpgradeRules.threshold(level),
		needed
end

function UpgradeRules.extraDose(
	quality: number,
	chance: number,
	roll: number,
	room: number,
	batch: number
): number
	return if quality == 100 and roll < chance and room > batch then 1 else 0
end

-- Satchel slots for a profile's upgrade levels.
function UpgradeRules.satchelCapacity(levels: Levels?): number
	return Config.Satchel.Capacity + math.floor(UpgradeRules.effect(levels, "satchelBonus"))
end

-- First unmet requirement as text for the player, or nil when all are met.
function UpgradeRules.missingRequirement(levels: Levels?, def: UpgradeDef): string?
	local requires = def.requires
	if not requires then
		return nil
	end
	for _, need in requires do
		if UpgradeRules.level(levels, need.id) < need.level then
			local other = byId[need.id]
			return `Needs {if other then other.name else need.id} level {need.level}`
		end
	end
	return nil
end

export type BuyCheck = "ok" | "unknown" | "stale" | "maxed" | "locked" | "poor"

-- May a player with these levels and coins buy the next level of `id`?
-- expectedLevel is the level the client saw: a mismatch means a repeated or
-- out-of-date tap, which is refused so one tap can never buy two levels.
function UpgradeRules.canBuy(
	levels: Levels?,
	coins: number,
	id: string,
	expectedLevel: number
): (BuyCheck, number?)
	local def = byId[id]
	if not def then
		return "unknown", nil
	end
	local level = UpgradeRules.level(levels, id)
	if level ~= expectedLevel then
		return "stale", nil
	end
	local cost = UpgradeRules.costOfNext(def, level)
	if not cost then
		return "maxed", nil
	end
	if UpgradeRules.missingRequirement(levels, def) then
		return "locked", cost
	end
	if coins < cost then
		return "poor", cost
	end
	return "ok", cost
end

-- Short text for what an upgrade gives at a level ("+20% brew speed").
function UpgradeRules.describe(def: UpgradeDef, level: number): string
	local value = UpgradeRules.valueAt(def, level)
	if def.effect == "brewSpeed" then
		return `+{math.floor((value - 1) * 100 + 0.5)}% brew speed`
	elseif def.effect == "satchelBonus" then
		return `{Config.Satchel.Capacity + math.floor(value)} satchel slots`
	elseif def.effect == "stirLeeway" then
		return `+{math.floor(value * 100 + 0.5)}% wider stir zone`
	end
	if def.effect == "heatMargin" then
		return `+{value} heat each side`
	end
	local suffix = ({
		masterChance = "bonus chance",
		saveChance = "recovery",
		shuffleCut = "shorter pause",
		saleBoost = "sale gold",
		prepTempo = "prep leeway",
	})[def.effect]
	if suffix then
		local v = if def.effect == "prepTempo" then value - 1 else value
		return `{math.round(v * 100)}% {suffix}`
	end
	return tostring(value)
end

-- Checks the catalog is well formed. Returns a list of problems (empty = ok).
function UpgradeRules.validate(): { string }
	local problems: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, def in defs do
		if seen[def.id] then
			table.insert(problems, `duplicate upgrade id {def.id}`)
		end
		seen[def.id] = true
		local spec = CFG.Effects[def.effect]
		if not spec then
			table.insert(problems, `{def.id}: unknown effect {def.effect}`)
		elseif spec.combine ~= "add" and spec.combine ~= "multiply" then
			table.insert(problems, `effect {def.effect}: combine must be "add" or "multiply"`)
		end
		if #def.values ~= #def.costs + 1 then
			table.insert(problems, `{def.id}: needs one value per level plus level 0`)
		end
		local previous = 0
		for i, cost in def.costs do
			if not isWhole(cost) or cost <= previous then
				table.insert(problems, `{def.id}: cost {i} must be a whole number above the last`)
			end
			previous = cost
		end
		if def.category ~= "gameplay" then
			-- Only gold-bought gameplay upgrades exist. Cosmetics are planned as a
			-- separate catalog with no effects, so no paid item can change play.
			table.insert(problems, `{def.id}: category must be "gameplay"`)
		end
	end
	for _, def in defs do
		local requires = def.requires
		if requires then
			for _, need in requires do
				if not byId[need.id] then
					table.insert(problems, `{def.id}: requires unknown upgrade {need.id}`)
				end
			end
		end
	end
	return problems
end

return UpgradeRules
