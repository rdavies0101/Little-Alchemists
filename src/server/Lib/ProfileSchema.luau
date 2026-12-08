--!strict
-- Player profile schema: defaults, migrations and sanitising of saved data.
-- Pure (no services), so it can be unit tested. Lives in Lib so it is not
-- bootstrapped as a system.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

type Profile = Types.PlayerProfile

local ProfileSchema = {}

ProfileSchema.VERSION = 1

-- Migrations from version N to N+1. Version 0 = nothing saved yet / unknown.
local MIGRATIONS: { [number]: (any) -> any } = {
	[0] = function(_old: any): any
		return nil -- no earlier format exists: start from defaults
	end,
}

function ProfileSchema.default(): Profile
	return {
		version = ProfileSchema.VERSION,
		coins = 0,
		potions = { stock = {}, satchel = {} },
		stats = { brewed = 0, bestQuality = {} },
	}
end

local function isWholeNumber(value: any): boolean
	return typeof(value) == "number" and value == value and value == math.floor(value)
end

local function cleanQuality(value: any): number?
	if typeof(value) ~= "number" or value ~= value then
		return nil
	end
	return math.clamp(math.floor(value + 0.5), 0, 100)
end

-- Rebuild a profile from whatever was stored, keeping only valid fields.
-- Unknown recipe ids are kept (a recipe may come back), bad values dropped.
local function sanitize(raw: any): Profile
	local profile = ProfileSchema.default()
	if typeof(raw) ~= "table" then
		return profile
	end
	if isWholeNumber(raw.coins) and raw.coins >= 0 then
		profile.coins = raw.coins
	end
	local potions = raw.potions
	if typeof(potions) == "table" then
		if typeof(potions.stock) == "table" then
			for recipeId, qualities in potions.stock do
				if typeof(recipeId) == "string" and typeof(qualities) == "table" then
					local list: { number } = {}
					for _, q in ipairs(qualities) do
						local clean = cleanQuality(q)
						if clean and #list < Config.Potions.MaxStockPerRecipe then
							table.insert(list, clean)
						end
					end
					if #list > 0 then
						profile.potions.stock[recipeId] = list
					end
				end
			end
		end
		if typeof(potions.satchel) == "table" then
			for _, item in ipairs(potions.satchel) do
				local clean: number? = if typeof(item) == "table"
					then cleanQuality(item.quality)
					else nil
				if clean and typeof(item.recipeId) == "string" then
					if #profile.potions.satchel < Config.Satchel.Capacity then
						table.insert(
							profile.potions.satchel,
							{ recipeId = item.recipeId, quality = clean }
						)
					else
						-- Capacity shrank since the save: overflow goes back to stock.
						local list = profile.potions.stock[item.recipeId] or {}
						table.insert(list, 1, clean)
						profile.potions.stock[item.recipeId] = list
					end
				end
			end
		end
	end
	local stats = raw.stats
	if typeof(stats) == "table" then
		if isWholeNumber(stats.brewed) and stats.brewed >= 0 then
			profile.stats.brewed = stats.brewed
		end
		if typeof(stats.bestQuality) == "table" then
			for recipeId, q in stats.bestQuality do
				local clean = cleanQuality(q)
				if typeof(recipeId) == "string" and clean then
					profile.stats.bestQuality[recipeId] = clean
				end
			end
		end
	end
	return profile
end

-- Stored value -> current profile. Runs inside the claiming UpdateAsync, so it
-- must not yield. Errors (missing migration) abort the load rather than wipe.
function ProfileSchema.load(stored: any): Profile
	if typeof(stored) ~= "table" then
		return ProfileSchema.default()
	end
	local data: any = stored
	local version = if isWholeNumber(data.version) then data.version else 0
	if version > ProfileSchema.VERSION then
		error(`profile version {version} is newer than this server ({ProfileSchema.VERSION})`)
	end
	while version < ProfileSchema.VERSION do
		local migrate = MIGRATIONS[version]
		if not migrate then
			error(`missing profile migration from v{version}`)
		end
		data = migrate(data)
		if data == nil then
			return ProfileSchema.default()
		end
		version += 1
		data.version = version
	end
	return sanitize(data)
end

-- Deep, JSON-safe copy for saving (so later edits do not race the write).
function ProfileSchema.serialize(profile: Profile): any
	local stock: { [string]: { number } } = {}
	for recipeId, qualities in profile.potions.stock do
		if #qualities > 0 then
			stock[recipeId] = table.clone(qualities)
		end
	end
	local satchel = {}
	for _, item in profile.potions.satchel do
		table.insert(satchel, { recipeId = item.recipeId, quality = item.quality })
	end
	return {
		version = ProfileSchema.VERSION,
		coins = profile.coins,
		potions = { stock = stock, satchel = satchel },
		stats = {
			brewed = profile.stats.brewed,
			bestQuality = table.clone(profile.stats.bestQuality),
		},
	}
end

return ProfileSchema
