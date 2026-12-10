--!strict
-- One shared rule for sizing the HUD: everything is drawn for a phone held
-- sideways (400 px tall) and scaled from the screen's short side, so touch
-- targets stay big on phones without becoming huge on desktop.

local Workspace = game:GetService("Workspace")

local DESIGN_SHORT_SIDE = 400
local MIN_SCALE, MAX_SCALE = 0.85, 1.6

local ScreenScale = {}

function ScreenScale.value(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	local size = camera.ViewportSize
	return math.clamp(math.min(size.X, size.Y) / DESIGN_SHORT_SIDE, MIN_SCALE, MAX_SCALE)
end

-- Keep every UIScale in `scales` at the current value, now and whenever the
-- screen changes. The list may grow later (new scales pick up the next
-- change; call the returned refresh to apply at once). Returns a disconnect.
function ScreenScale.bind(scales: { UIScale }): (() -> (), () -> ())
	local connections: { RBXScriptConnection } = {}
	local cameraConnection: RBXScriptConnection? = nil
	local function apply()
		local s = ScreenScale.value()
		for _, scale in scales do
			scale.Scale = s
		end
	end
	local function bindCamera()
		if cameraConnection then
			cameraConnection:Disconnect()
			cameraConnection = nil
		end
		local camera = Workspace.CurrentCamera
		if camera then
			cameraConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
		end
		apply()
	end
	table.insert(
		connections,
		Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
	)
	bindCamera()
	return function()
		for _, c in connections do
			c:Disconnect()
		end
		if cameraConnection then
			cameraConnection:Disconnect()
		end
	end,
		apply
end

return ScreenScale
