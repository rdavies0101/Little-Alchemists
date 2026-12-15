--!strict
-- Saved player data. One DataStore key per player, claimed with a session lock
-- so only one server owns a profile at a time (no dupes on fast rejoin).
-- Gameplay never touches DataStores: it changes the in-memory profile through
-- the owning service (PotionService, coins here) and this module saves it on
-- an autosave timer, when the player leaves, and on server shutdown.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local ProfileSchema = require(script.Parent.Parent.Lib.ProfileSchema)

type Profile = Types.PlayerProfile
type Lock = { jobId: string, time: number }
type Stored = { data: any, lock: Lock? }

type Entry = {
	profile: Profile,
	saving: boolean, -- a save is in flight
	released: boolean, -- final save done (or never allowed to save)
	persistent: boolean, -- false = Studio without API access, never saved
}

local DataService = {}

local CFG = Config.Data
local IS_STUDIO = RunService:IsStudio()
-- Studio playtests all share JobId ""; give each run its own lock id.
local JOB_ID = if game.JobId ~= "" then game.JobId else `studio-{HttpService:GenerateGUID(false)}`

local store: DataStore? = nil
local entries: { [Player]: Entry } = {}
local loadedListeners: { (Player, Profile) -> () } = {}
local coinsListeners: { (Player, number) -> () } = {}
local shuttingDown = false
-- UserIds whose final save is still in flight on this server (fast rejoin).
local releasing: { [number]: boolean } = {}

local function keyFor(userId: number): string
	return `player_{userId}`
end

local function isApiAccessError(message: string): boolean
	return string.find(message, "StudioAccessToApisNotAllowed", 1, true) ~= nil
		or string.find(message, "API Services", 1, true) ~= nil
		or string.find(message, "Publish", 1, true) ~= nil
end

-- pcall with exponential backoff. Returns ok plus the call's first result.
local function withRetry(label: string, fn: () -> any): (boolean, any)
	local delaySeconds = 1
	for attempt = 1, CFG.CallAttempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(`[DataService] {label} attempt {attempt}/{CFG.CallAttempts} failed: {result}`)
		if IS_STUDIO and isApiAccessError(tostring(result)) then
			-- Studio without API access: retrying cannot help.
			return false, nil
		end
		if attempt < CFG.CallAttempts and not shuttingDown then
			task.wait(delaySeconds)
			delaySeconds = math.min(delaySeconds * 2, 16)
		elseif attempt < CFG.CallAttempts then
			task.wait(0.5)
		end
	end
	return false, nil
end

local function lockIsFresh(lock: Lock?, now: number): boolean
	return lock ~= nil
		and lock.jobId ~= JOB_ID
		and typeof(lock.time) == "number"
		and now - lock.time < CFG.LockStaleSeconds
end

-- Claim the profile: one UpdateAsync that checks the lock, migrates, and
-- writes our lock. Returns "ok" + profile, "locked", or "failed".
local function claim(userId: number): (string, Profile?)
	local activeStore = store
	if not activeStore then
		return "failed", nil
	end
	for attempt = 1, CFG.LockClaimAttempts do
		local lockedByOther = false
		local claimed: Profile? = nil
		local ok = withRetry(`load {userId}`, function()
			lockedByOther = false
			claimed = nil
			activeStore:UpdateAsync(keyFor(userId), function(old: any): any
				local now = os.time()
				local stored: Stored = if typeof(old) == "table" then old else { data = nil }
				if lockIsFresh(stored.lock, now) then
					lockedByOther = true
					return nil -- abort: another server still owns it
				end
				local profile = ProfileSchema.load(stored.data)
				claimed = profile
				return { data = profile, lock = { jobId = JOB_ID, time = now } }
			end)
			return true
		end)
		if not ok then
			return "failed", nil
		end
		if claimed then
			return "ok", claimed
		end
		if lockedByOther and attempt < CFG.LockClaimAttempts then
			task.wait(CFG.LockRetrySeconds)
		end
	end
	return "locked", nil
end

-- Write the profile. release = clear our lock (player left / shutdown).
-- Refuses to overwrite a profile another server has since claimed.
local function save(player: Player, entry: Entry, release: boolean): boolean
	local activeStore = store
	if not entry.persistent or entry.released or not activeStore then
		if release then
			entry.released = true
		end
		return true
	end
	while entry.saving do
		task.wait(0.1)
	end
	if entry.released then
		return true
	end
	entry.saving = true
	local data = ProfileSchema.serialize(entry.profile)
	local stolen = false
	local ok = withRetry(`save {player.UserId}`, function()
		stolen = false
		activeStore:UpdateAsync(keyFor(player.UserId), function(old: any): any
			local stored: Stored = if typeof(old) == "table" then old else { data = nil }
			local lock = stored.lock
			if lock and lock.jobId ~= JOB_ID then
				stolen = true
				return nil
			end
			return {
				data = data,
				lock = if release then nil else { jobId = JOB_ID, time = os.time() },
			}
		end)
		return true
	end)
	entry.saving = false
	if stolen then
		warn(`[DataService] profile {player.UserId} is owned by another server; not saving here`)
		entry.released = true
		return false
	end
	if release then
		entry.released = true
	end
	return ok
end

local function finishLoad(player: Player, profile: Profile, persistent: boolean)
	if player.Parent ~= Players then
		-- Left while loading: give the lock straight back.
		if persistent then
			save(
				player,
				{ profile = profile, saving = false, released = false, persistent = true },
				true
			)
		end
		return
	end
	local entry: Entry =
		{ profile = profile, saving = false, released = false, persistent = persistent }
	entries[player] = entry
	for _, listener in loadedListeners do
		task.spawn(listener, player, profile)
	end
	for _, listener in coinsListeners do
		task.spawn(listener, player, profile.coins)
	end
end

local function onPlayerAdded(player: Player)
	-- Rejoined this same server before the last session's final save landed.
	local waitUntil = os.clock() + CFG.ShutdownWaitSeconds
	while releasing[player.UserId] and os.clock() < waitUntil do
		task.wait(0.2)
	end
	if not store then
		if IS_STUDIO and CFG.StudioPlayWithoutSaving then
			finishLoad(player, ProfileSchema.default(), false)
		else
			player:Kick("Saving is unavailable right now. Please rejoin in a moment.")
		end
		return
	end
	local status, profile = claim(player.UserId)
	if status == "ok" and profile then
		finishLoad(player, profile, true)
	elseif status == "locked" then
		player:Kick(
			"Your potions are still being saved from your last visit. Please rejoin in a moment."
		)
	elseif IS_STUDIO and CFG.StudioPlayWithoutSaving then
		warn("[DataService] could not load data in Studio; playing without saving")
		finishLoad(player, ProfileSchema.default(), false)
	else
		-- Never play on a blank profile: its first save would wipe real data.
		player:Kick("Your saved data could not be loaded. Please rejoin in a moment.")
	end
end

local function onPlayerRemoving(player: Player)
	local entry = entries[player]
	if not entry then
		return
	end
	releasing[player.UserId] = true
	save(player, entry, true)
	releasing[player.UserId] = nil
	if entries[player] == entry then
		entries[player] = nil
	end
end

-- Public API ------------------------------------------------------------------

-- The live profile, or nil until it has loaded. Callers mutate it in place;
-- it is saved on the next autosave / leave / shutdown.
function DataService.get(player: Player): Profile?
	local entry = entries[player]
	return if entry and not entry.released then entry.profile else nil
end

function DataService.isLoaded(player: Player): boolean
	return DataService.get(player) ~= nil
end

-- False when this session's data will not be saved (Studio without API access).
function DataService.isPersistent(player: Player): boolean
	local entry = entries[player]
	return entry ~= nil and entry.persistent
end

-- Replaces the player's profile with a brand new one and saves it at once.
-- For the testing reset button: the caller should send the player back to the
-- menu afterwards so every system reloads from the fresh profile.
function DataService.reset(player: Player): boolean
	local entry = entries[player]
	if not entry or entry.released then
		return false
	end
	entry.profile = ProfileSchema.default()
	save(player, entry, false)
	return true
end

-- Runs for every player whose profile loads (and for ones already loaded).
function DataService.onLoaded(listener: (Player, Profile) -> ())
	table.insert(loadedListeners, listener)
	for player, entry in entries do
		if not entry.released then
			task.spawn(listener, player, entry.profile)
		end
	end
end

function DataService.getCoins(player: Player): number
	local profile = DataService.get(player)
	return if profile then profile.coins else 0
end

-- Add (or, with a negative amount, spend) whole coins. Returns false if the
-- profile is not loaded, the amount is not a whole number, or the balance
-- would go below zero.
function DataService.addCoins(player: Player, amount: number): boolean
	local profile = DataService.get(player)
	if
		not profile
		or typeof(amount) ~= "number"
		or amount ~= amount
		or amount ~= math.floor(amount)
		or math.abs(amount) > 1e9
	then
		return false
	end
	local balance = profile.coins + amount
	if balance < 0 then
		return false
	end
	profile.coins = balance
	for _, listener in coinsListeners do
		task.spawn(listener, player, balance)
	end
	return true
end

function DataService.onCoinsChanged(listener: (Player, number) -> ())
	table.insert(coinsListeners, listener)
end

-- Lifecycle -------------------------------------------------------------------

function DataService.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(CFG.StoreName)
	end)
	if ok then
		store = result
	else
		local message = tostring(result)
		if IS_STUDIO and isApiAccessError(message) then
			warn(
				"[DataService] Studio has no DataStore access (Game Settings > Security > "
					.. "Enable Studio Access to API Services). Playing without saving."
			)
		else
			warn(`[DataService] DataStore unavailable: {message}`)
		end
	end
end

function DataService.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Autosave, staggered: each player saves on their own second of the interval.
	task.spawn(function()
		local interval = math.max(10, Config.AUTOSAVE_INTERVAL)
		local seconds = 0
		while not shuttingDown do
			task.wait(1)
			seconds += 1
			for player, entry in entries do
				if not entry.released and (player.UserId + seconds) % interval == 0 then
					task.spawn(save, player, entry, false)
				end
			end
		end
	end)

	game:BindToClose(function()
		shuttingDown = true
		local pending = 0
		for player, entry in entries do
			pending += 1
			task.spawn(function()
				save(player, entry, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + CFG.ShutdownWaitSeconds
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return DataService
