-- Visual-only adapter. The existing minigame owns input, time, scoring and quality.
-- Call only after the controller confirms a valid selection/detachment.
local TweenService = game:GetService("TweenService")
local M = {}
local function tweenPivot(obj, goal, duration, onDone)
	local value = Instance.new("CFrameValue")
	value.Value = obj:GetPivot()
	local connection = value:GetPropertyChangedSignal("Value"):Connect(function()
		if obj.Parent then
			obj:PivotTo(value.Value)
		end
	end)
	local tween = TweenService:Create(
		value,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = goal }
	)
	tween.Completed:Once(function(state)
		connection:Disconnect()
		value:Destroy()
		if state == Enum.PlaybackState.Completed and onDone then
			onDone()
		end
	end)
	tween:Play()
	return tween
end
function M.slotCFrame(sprigOrigin, slot)
	local p = slot.position
	return sprigOrigin
		* CFrame.new(p[1], p[2], p[3])
		* CFrame.Angles(0, math.rad(slot.yawDegrees), 0)
end
function M.bend(piece, rest, worldPull, amount)
	local localPull = rest:VectorToObjectSpace(worldPull)
	local a = math.clamp(amount, 0, 1)
	piece:PivotTo(
		rest
			* CFrame.new(0, 0.035 * a, 0)
			* CFrame.Angles(
				math.clamp(localPull.Z, -1, 1) * 0.22 * a,
				0,
				-math.clamp(localPull.X, -1, 1) * 0.3 * a
			)
	)
end
function M.release(piece, rest)
	return tweenPivot(piece, rest, 0.15)
end
function M.detach(piece, collectionCFrame, onDone)
	return tweenPivot(
		piece,
		collectionCFrame * CFrame.Angles(0, math.rad(35), math.rad(18)),
		0.25,
		onDone
	)
end
function M.recoil(stem, rest)
	stem:PivotTo(rest * CFrame.Angles(0, 0, math.rad(2)))
	return tweenPivot(stem, rest, 0.18)
end
return M
