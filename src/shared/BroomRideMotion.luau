-- Little Alchemists | BroomRideMotion V2
-- Presentation only: the caller owns movement, collision, mount and replication.
-- Neutral frame: forward -Z, up +Y. Positive steer means RIGHT.
local Motion = {}
local defaults = {
	ReferenceSpeed = 32, -- studs/s, visual normalisation only
	CruisePitch = 4,
	AccelPitch = 3,
	BrakePitch = 5,
	MaxBank = 14,
	AccelReference = 25,
	TurnReference = 90,
	Response = 9,
	AccelResponse = 5,
}
function Motion.new(options)
	local config = table.clone(defaults)
	for k, v in pairs(options or {}) do
		assert(
			defaults[k] ~= nil
				and type(v) == "number"
				and v == v
				and math.abs(v) < math.huge
				and v >= 0,
			"Invalid motion option " .. tostring(k)
		)
		config[k] = v
	end
	assert(
		config.ReferenceSpeed > 0
			and config.AccelReference > 0
			and config.TurnReference > 0
			and config.Response > 0
			and config.AccelResponse > 0,
		"Motion references and response must be positive"
	)
	return {
		Config = config,
		Pitch = 0,
		Bank = 0,
		Acceleration = 0,
		LastSpeed = nil,
		LastHeading = nil,
	}
end
local function heading(cf)
	local v = cf.LookVector
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 0.001 then
		return nil
	end
	return flat.Unit
end
function Motion.reset(state)
	state.Pitch = 0
	state.Bank = 0
	state.Acceleration = 0
	state.LastSpeed = nil
	state.LastHeading = nil
end
-- steer: optional -1 (left) to +1 (right); nil derives steering from neutral yaw change.
-- signed forward speed: pass measured forward velocity, not commanded throttle.
-- dt in seconds. Returns ONLY visual local offset, plus pitch/bank in degrees.
function Motion.step(state, dt, neutral, speed, steer)
	if dt <= 0 then
		return CFrame.Angles(math.rad(state.Pitch), 0, math.rad(state.Bank)),
			state.Pitch,
			state.Bank
	end
	local c = state.Config
	speed = math.max(0, speed)
	local h = heading(neutral)
	local fresh = dt > 0.25 or state.LastSpeed == nil
	local a = 0
	if not fresh then
		a = math.clamp((speed - state.LastSpeed) / dt, -c.AccelReference, c.AccelReference)
	end
	if steer == nil then
		steer = 0
		if not fresh and h and state.LastHeading then
			local old = state.LastHeading
			local yaw = math.atan2(old:Cross(h).Y, math.clamp(old:Dot(h), -1, 1))
			steer = -math.deg(yaw) / dt / c.TurnReference
		end
	end
	state.LastSpeed = speed
	state.LastHeading = h
	if fresh then
		state.Acceleration = 0
	end
	local t = math.min(dt, 0.1)
	state.Acceleration += (a - state.Acceleration) * (1 - math.exp(-c.AccelResponse * t))
	local s = math.clamp(speed / c.ReferenceSpeed, 0, 1)
	local accel = state.Acceleration / c.AccelReference
	local targetPitch = -c.CruisePitch * s
		- c.AccelPitch * math.max(0, accel) * math.min(1, s * 3)
		+ c.BrakePitch * math.max(0, -accel)
	if speed < 0.1 then
		targetPitch = 0
	end
	local targetBank = -c.MaxBank * math.clamp(steer, -1, 1) * s
	local alpha = 1 - math.exp(-c.Response * t)
	state.Pitch += (targetPitch - state.Pitch) * alpha
	state.Bank += (targetBank - state.Bank) * alpha
	return CFrame.Angles(math.rad(state.Pitch), 0, math.rad(state.Bank)), state.Pitch, state.Bank
end
-- Anchored dummy ONLY. Call after BroomMount.MountPreview, with the original root
-- and mesh. Drives them and the rider together so grip targets stay registered.
-- stop this preview BEFORE calling BroomMount cleanup.

return Motion
