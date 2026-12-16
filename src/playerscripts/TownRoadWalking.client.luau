local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local walkers = {}
local function track(model)
	local start = model:GetAttribute("WalkStart")
	local finish = model:GetAttribute("WalkEnd")
	local speed = model:GetAttribute("WalkSpeed")
	local duration = (finish - start).Magnitude / speed
	local pause = model:GetAttribute("WalkPause")
	local phase = model:GetAttribute("WalkPhase")
	walkers[model] = {
		origin = CFrame.lookAt(start, finish),
		length = (finish - start).Magnitude,
		duration = duration,
		pause = pause,
		phase = phase * 2 * (duration + pause),
		nextUpdate = 0,
	}
end

CollectionService:GetInstanceAddedSignal("TownRoadWalker"):Connect(track)
CollectionService:GetInstanceRemovedSignal("TownRoadWalker"):Connect(function(model)
	walkers[model] = nil
end)
for _, model in CollectionService:GetTagged("TownRoadWalker") do
	track(model)
end

RunService.Heartbeat:Connect(function()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local now = workspace:GetServerTimeNow()
	for model, route in walkers do
		if now < route.nextUpdate then
			continue
		end
		local distance = (camera.CFrame.Position - route.origin.Position).Magnitude
		route.nextUpdate = now + (if distance > 210 then 0.2 elseif distance > 100 then 0.05 else 0)

		local leg = route.duration + route.pause
		local cycle = (now + route.phase) % (2 * leg)
		local returning = cycle >= leg
		local elapsed = cycle % leg
		local progress = math.min(elapsed / route.duration, 1)
		local along = (if returning then 1 - progress else progress) * route.length
		-- Turn round only while standing at the end of the route. (It used to start
		-- 1.4s before the end of each leg, so with a short pause residents turned
		-- away while still walking and finished the leg backwards.)
		local turn = math.clamp((elapsed - route.duration) / math.max(route.pause, 0.05), 0, 1)
		local yaw = (if returning then math.pi else 0) + math.pi * turn * turn * (3 - 2 * turn)
		local stride = progress * route.length * 4.5
		local weight = math.clamp(math.min(elapsed, route.duration - elapsed) * 3, 0, 1)
		local bob = math.sin(stride) ^ 2 * 0.045 * weight
		local lean = math.sin(stride) * 0.035 * weight
		model:PivotTo(route.origin * CFrame.new(0, bob, -along) * CFrame.Angles(0, yaw, lean))
	end
end)
