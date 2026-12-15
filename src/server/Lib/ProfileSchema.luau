--!strict
-- Player profile schema: defaults, migrations and sanitising of saved data.
-- Pure (no services), so it can be unit tested. Lives in Lib so it is not
-- bootstrapped as a system.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local RequestRules = require(ReplicatedStorage.Shared.Delivery.RequestRules)
local UpgradeRules = require(ReplicatedStorage.Shared.Upgrades.UpgradeRules)

type Profile = Types.PlayerProfile

local ProfileSchema = {}

ProfileSchema.VERSION = 1

-- Migrations from version N to N+1. Version 0 = nothing saved yet / unknown.
local MIGRATIONS: { [number]: (any) -> any } = {
	[0] = function(_old: any): any
		return nil -- no earlier format exists: start from defaults
	end,
}

local function starterIngredients(): { [string]: number }
	local stock: { [string]: number } = {}
	for id, n in Config.Inventory.StarterStock do
		stock[id] = math.clamp(math.floor(n), 0, Config.Inventory.CupboardCapacity)
	end
	return stock
end

function ProfileSchema.default(): Profile
	return {
		version = ProfileSchema.VERSION,
		coins = 0,
		firstOrder = 0,
		potions = { stock = {}, satchel = {} },
		stats = { xp = 0, skillGold = 0, brewed = 0, bestQuality = {} },
		-- New players (and profiles saved before ingredients were saved) start
		-- with the starter cupboard.
		ingredients = starterIngredients(),
		economy = { day = 0, gathered = 0, rewards = 0, rescues = 0, bought = {} },
		upgrades = {},
		learnedRecipes = {},
		premiumOwned = {},
		introDone = false,
		requests = {},
	}
end

-- Saved upgrade ids kept per profile, known or not (a removed upgrade may come back).
local MAX_UPGRADE_ENTRIES = 64
local MAX_REQUEST_ENTRIES = 64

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
	-- Upgrades first: the satchel's capacity below depends on them.
	if typeof(raw.upgrades) == "table" then
		local kept = 0
		for id, level in raw.upgrades do
			if
				typeof(id) == "string"
				and isWholeNumber(level)
				and level > 0
				and kept < MAX_UPGRADE_ENTRIES
			then
				local def = UpgradeRules.byId[id]
				-- Known upgrades are clamped to today's max level; unknown are kept.
				profile.upgrades[id] = if def
					then math.min(level, UpgradeRules.maxLevel(def))
					else math.min(level, 1000)
				kept += 1
			end
		end
	end
	profile.introDone = raw.introDone == true
	if typeof(raw.requests) == "table" then
		local kept = 0
		for slug, saved in raw.requests do
			if typeof(slug) == "string" and #slug <= 48 and kept < MAX_REQUEST_ENTRIES then
				local clean = RequestRules.cleanSaved(
					saved,
					Config.Requests.Portraits,
					#Config.Requests.Messages
				)
				if clean then
					profile.requests[slug] = clean
					kept += 1
				end
			end
		end
	end
	local satchelCapacity = UpgradeRules.satchelCapacity(profile.upgrades)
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
					if #profile.potions.satchel < satchelCapacity then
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
	-- Keep purchases. For old records only, honour actual brewing history,
	-- never free test stock. Restore prerequisite tiers along with each recipe.
	local saved = if typeof(raw.learnedRecipes) == "table" then raw.learnedRecipes else nil
	local history = if typeof(raw.stats) == "table"
			and typeof(raw.stats.bestQuality) == "table"
		then raw.stats.bestQuality
		else {}
	for _, r in Recipes.list do
		if (saved and saved[r.id] == true) or (not saved and typeof(history[r.id]) == "number") then
			local id: string? = r.id
			while id do
				if Recipes.prices[id] > 0 then
					profile.learnedRecipes[id] = true
				end
				id = Recipes.previous[id]
			end
		end
	end
	local stats = raw.stats
	if typeof(stats) == "table" then
		if isWholeNumber(stats.skillGold) then
			profile.stats.skillGold = math.clamp(stats.skillGold, 0, 1000000)
		end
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
	-- Ingredients: a saved table replaces the starter stock entirely (an empty
	-- cupboard stays empty). Unknown ids are kept, like potions.
	if typeof(raw.ingredients) == "table" then
		local stock: { [string]: number } = {}
		for id, n in raw.ingredients do
			if typeof(id) == "string" and isWholeNumber(n) and n > 0 then
				stock[id] = math.min(n, Config.Inventory.CupboardCapacity)
			end
		end
		profile.ingredients = stock
	end
	local economy = raw.economy
	if typeof(economy) == "table" and isWholeNumber(economy.day) then
		local function counter(value: any): number
			return if isWholeNumber(value) and value >= 0 then value else 0
		end
		local bought: { [string]: number } = {}
		if typeof(economy.bought) == "table" then
			for id, n in economy.bought do
				if typeof(id) == "string" and isWholeNumber(n) and n > 0 then
					bought[id] = n
				end
			end
		end
		profile.economy = {
			day = economy.day,
			gathered = counter(economy.gathered),
			rewards = counter(economy.rewards),
			rescues = counter(economy.rescues),
			bought = bought,
		}
	end
	if typeof(stats) == "table" and isWholeNumber(stats.xp) then
		profile.stats.xp = math.clamp(stats.xp, 0, 1000000000)
	else
		profile.stats.xp = math.max(
			UpgradeRules.threshold(1 + UpgradeRules.spent(profile.upgrades)),
			math.floor(profile.stats.brewed / 3) * Config.Upgrades.XP.Batch
		)
	end
	-- Older saves have already joined. Positive values reserve a dose by quality.
	-- Premium cosmetics: only known item ids are kept.
	local premiumKinds: { [string]: string } = {}
	for _, item in Config.PremiumShop.Items do
		premiumKinds[item.id] = item.kind
	end
	if typeof(raw.premiumOwned) == "table" then
		for id, owned in raw.premiumOwned do
			if typeof(id) == "string" and owned == true and premiumKinds[id] then
				profile.premiumOwned[id] = true
			end
		end
	end
	if
		typeof(raw.robeColour) == "string"
		and table.find({ "Ruby", "Tangerine", "Honey", "Jade", "Azure", "Violet" }, raw.robeColour)
	then
		profile.robeColour = raw.robeColour
	elseif
		typeof(raw.robeColour) == "string"
		and premiumKinds[raw.robeColour] == "robe"
		and profile.premiumOwned[raw.robeColour]
	then
		profile.robeColour = raw.robeColour
	end
	profile.firstOrder = -1
	if isWholeNumber(raw.firstOrder) and raw.firstOrder >= 0 and raw.firstOrder <= 100 then
		profile.firstOrder = raw.firstOrder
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
	local requests: { [string]: Types.SavedRequest } = {}
	for slug, saved in profile.requests do
		requests[slug] = {
			request = if saved.request then table.clone(saved.request) else nil,
			readyAt = saved.readyAt,
			rerolls = saved.rerolls,
		}
	end
	return {
		version = ProfileSchema.VERSION,
		coins = profile.coins,
		firstOrder = profile.firstOrder,
		robeColour = profile.robeColour,
		potions = { stock = stock, satchel = satchel },
		stats = {
			xp = profile.stats.xp,
			skillGold = profile.stats.skillGold,
			brewed = profile.stats.brewed,
			bestQuality = table.clone(profile.stats.bestQuality),
		},
		ingredients = table.clone(profile.ingredients),
		economy = {
			day = profile.economy.day,
			gathered = profile.economy.gathered,
			rewards = profile.economy.rewards,
			rescues = profile.economy.rescues,
			bought = table.clone(profile.economy.bought),
		},
		upgrades = table.clone(profile.upgrades),
		learnedRecipes = table.clone(profile.learnedRecipes),
		premiumOwned = table.clone(profile.premiumOwned),
		introDone = profile.introDone,
		requests = requests,
	}
end

return ProfileSchema
