local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MarketRush = {}

-- These are floor routes on the plaza, between the six occupied camp wedges.
-- Start and end at different offsets so nearby customers have their own lanes.
function MarketRush.routes(center)
	local routes = {}
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	local function floor(angle, radius)
		local offset = Vector3.new(math.sin(angle) * radius, 0, math.cos(angle) * radius)
		local sample = center + offset
		local hit = Workspace:Raycast(sample + Vector3.yAxis * 8, -Vector3.yAxis * 11, params)
		if hit and math.abs(hit.Position.Y - center.Y) < 1 then
			return hit.Position
		end
		return nil
	end
	for lane = 0, 5 do
		for index, offset in { -12, -5, 5, 12 } do
			local angle = math.rad(30 + 60 * lane + offset)
			local startRadius = 91 + (index % 2) * 5
			local endRadius = if index == 1 or index == 4 then 33 else 39
			local start = floor(angle, startRadius)
			local finish = floor(angle, endRadius)
			if not start or not finish then
				continue
			end
			local clear = true
			for sample = 1, 12 do
				if not floor(angle, startRadius + (endRadius - startRadius) * sample / 13) then
					clear = false
					break
				end
			end
			if clear then
				table.insert(routes, { from = start, to = finish, lane = lane + 1 })
			end
		end
	end
	return routes
end

local STUDIO_RUSH_DELAY = 12
local DAY_HOURS = { 10.5, 15.5 }

function MarketRush.secondsUntilNext(dayLength, startHour)
	if RunService:IsStudio() then
		return STUDIO_RUSH_DELAY
	end
	return (DAY_HOURS[1] - startHour) % 24 / 24 * dayLength
end

function MarketRush.interval(dayLength, wave)
	if RunService:IsStudio() then
		return 100
	end
	local gap = if wave % 2 == 1
		then DAY_HOURS[2] - DAY_HOURS[1]
		else 24 + DAY_HOURS[1] - DAY_HOURS[2]
	return gap / 24 * dayLength
end

return MarketRush
