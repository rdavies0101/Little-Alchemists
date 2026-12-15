--!strict
-- Drives the in-game clock from Config.Day. Lighting replicates to clients, and
-- the day number is exposed as a ReplicatedStorage attribute for later systems.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local DayCycleService = {}

local startClock = 0

-- Fraction of the current day elapsed (0-1) and the 1-based day number.
function DayCycleService.now(): (number, number)
	local length = math.max(Config.Day.LengthSeconds, 1)
	local seconds = os.clock() - startClock + (Config.Day.StartHour / 24) * length
	return (seconds % length) / length, math.floor(seconds / length) + 1
end

function DayCycleService.start()
	startClock = os.clock()
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < 1 then
			return
		end
		accumulator = 0
		local fraction, day = DayCycleService.now()
		Lighting.ClockTime = fraction * 24
		ReplicatedStorage:SetAttribute("DayNumber", day)
		ReplicatedStorage:SetAttribute("MarketHour", fraction * 24)
	end)
end

return DayCycleService
