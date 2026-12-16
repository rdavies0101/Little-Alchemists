--!nonstrict
-- Granny's face for the intro box and her thank-you: a ViewportFrame showing the
-- model the server builds into this player's PlayerGui (RequestPortraits, keyed by
-- her seed; see RequestService.ensureGrannyPortrait). Shows head and shoulders.
-- If the model never arrives the frame stays empty and `onMissing` runs, so the
-- caller can fall back to an emoji.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer

local GrannyPortrait = {}

local function frameModel(vp: ViewportFrame, portrait: Model)
	local clone = portrait:Clone()
	for _, v in clone:GetDescendants() do
		if v:IsA("BasePart") then
			v.Anchored = true
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
		end
	end
	local world = Instance.new("WorldModel")
	world.Parent = vp
	clone.Parent = world
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ clone })
		end)
	end)
	clone:PivotTo(CFrame.new())
	local cf, size = clone:GetBoundingBox()
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.Parent = vp
	vp.CurrentCamera = cam
	-- Head, shoulders and body down to the waist: the top 85% of her, camera on the
	-- -Z side (portraits face -Z).
	local shown = size.Y * 0.85
	local tan = math.tan(math.rad(cam.FieldOfView / 2))
	local distance = shown / (2 * tan) + size.Z / 2
	local focus = cf.Position + Vector3.new(0, size.Y * 0.075, 0)
	cam.CFrame = CFrame.lookAt(focus + Vector3.new(0, 0, -distance), focus)
end

-- Fill `parent` with Granny. Returns the ViewportFrame (empty until her model arrives).
function GrannyPortrait.attach(parent: GuiObject, onMissing: (() -> ())?): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.Name = "Granny"
	vp.BackgroundTransparency = 1
	vp.Size = UDim2.fromScale(1, 1)
	vp.Ambient = Color3.fromRGB(185, 177, 168)
	vp.LightColor = Color3.fromRGB(255, 233, 207)
	vp.LightDirection = Vector3.new(-1, -1, -1)
	vp.Parent = parent
	task.spawn(function()
		local gui = player:WaitForChild("PlayerGui")
		local folder = gui:WaitForChild("RequestPortraits", 10)
		local model = folder and folder:WaitForChild(tostring(Config.FirstOrder.GrannySeed), 10)
		if model and model:IsA("Model") and vp.Parent then
			frameModel(vp, model)
		elseif onMissing then
			onMissing()
		end
	end)
	return vp
end

return GrannyPortrait
