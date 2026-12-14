--!strict
-- Per-player token buckets. Lives outside Systems so it is not bootstrapped.

local Players = game:GetService("Players")

type Bucket = { tokens: number, last: number }

local buckets: { [Player]: { [string]: Bucket } } = {}

local RateLimiter = {}

-- Spend `cost` tokens from player's `key` bucket. Returns false (and spends
-- nothing) when the bucket does not hold enough.
function RateLimiter.allow(
	player: Player,
	key: string,
	ratePerSecond: number,
	burst: number,
	cost: number?
): boolean
	local spend = cost or 1
	local now = os.clock()
	local playerBuckets = buckets[player]
	if not playerBuckets then
		playerBuckets = {}
		buckets[player] = playerBuckets
	end
	local bucket = playerBuckets[key]
	if not bucket then
		bucket = { tokens = burst, last = now }
		playerBuckets[key] = bucket
	end
	bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.last) * ratePerSecond)
	bucket.last = now
	if bucket.tokens < spend then
		return false
	end
	bucket.tokens -= spend
	return true
end

Players.PlayerRemoving:Connect(function(player: Player)
	buckets[player] = nil
end)

return RateLimiter
