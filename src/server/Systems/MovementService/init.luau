-- Server-owned travel and temporary test fittings.
local Players = game:GetService("Players")
local Run = game:GetService("RunService")
local Storage = game:GetService("ServerStorage")
local Config = require(game.ReplicatedStorage.Shared.Config)
local Brewing = require(script.Parent.BrewingService)
local Camps = require(script.Parent.CampService)
local Network = require(script.Parent.Network)
local Limit = require(script.Parent.Parent.Lib.RateLimiter)
local Mount = require(script.BroomMount)
local Premium = require(script.PremiumBroomFit)
local riding = {}
local colors = {
	Classic = Color3.fromRGB(250, 192, 90),
	Celestial = Color3.fromRGB(157, 143, 255),
	Herbalist = Color3.fromRGB(126, 235, 161),
	Ember = Color3.fromRGB(255, 95, 42),
}
local function stop(p)
	local state = riding[p]
	if not state then
		return
	end
	riding[p] = nil
	state.cleanup()
	if state.h.Parent then
		state.h.HipHeight = state.hip
	end
	state.model:Destroy()
	if state.h.Parent and state.h.WalkSpeed == Config.Movement.BroomSpeed then
		state.h.WalkSpeed = Config.Movement.WalkSpeed
	end
	p:SetAttribute("RidingBroom", false)
end
local function mount(p)
	local c = p.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	if not h or not hrp or h.Health <= 0 or h.Sit or not Brewing.canRide(p) then
		return
	end
	local name = p:GetAttribute("BroomStyle") or "Classic"
	local model = Instance.new("Model")
	model.Name = "TravelBroom"
	local mesh = Storage[name .. "Broom"]:FindFirstChildWhichIsA("MeshPart", true):Clone()
	mesh.Parent = model
	mesh.CFrame = CFrame.identity
	local root
	if name == "Classic" then
		root = Mount.CreatePreviewRoot(mesh)
	else
		root = Premium.CreatePreviewRoot(mesh, name)
	end
	local offset = root.CFrame:ToObjectSpace(mesh.CFrame)
	local seat = CFrame.new(0, -0.93, 0)
	root.CFrame = hrp.CFrame * seat
	mesh.CFrame = root.CFrame * offset * CFrame.Angles(0, math.pi, 0)
	for _, part in { mesh, root } do
		part.Anchored = false
		part.Massless = true
		part.CanQuery = false
		part.CastShadow = false
	end
	local join = Instance.new("WeldConstraint")
	join.Part0 = root
	join.Part1 = mesh
	join.Parent = root
	local saddle = Instance.new("Weld")
	saddle.Name = "Saddle"
	saddle.Part0 = hrp
	saddle.Part1 = root
	saddle.C0 = seat
	saddle.Parent = root
	Mount.CreateTrail(
		root,
		{ Color = ColorSequence.new(colors[name], Color3.fromRGB(255, 236, 173)) }
	)
	model.PrimaryPart = root
	model.Parent = c
	local cleanup = function() end
	if h.RigType == Enum.HumanoidRigType.R15 then
		local ok, fn = pcall(Mount.ApplyPose, c, root)
		if ok then
			cleanup = fn
		else
			warn(fn)
		end
	end
	local hip = h.HipHeight
	riding[p] = { model = model, h = h, cleanup = cleanup, hip = hip }
	h.HipHeight = hip + 1.35
	h.WalkSpeed = Config.Movement.BroomSpeed
	p:SetAttribute("RidingBroom", true)
end
local function action(p, verb, value)
	if type(verb) ~= "string" or not Limit.allow(p, "move", 5, 6) then
		return
	end
	if verb == "broom" then
		if riding[p] then
			stop(p)
		else
			mount(p)
		end
		return
	end
	if
		not (
			Run:IsStudio()
			or (game.CreatorType == Enum.CreatorType.User and p.UserId == game.CreatorId)
		)
	then
		return
	end
	if type(value) ~= "string" or not Brewing.canRide(p) then
		return
	end
	if verb == "fitBroom" and colors[value] then
		stop(p)
		p:SetAttribute("BroomStyle", value)
		mount(p)
	elseif
		verb == "fitCamp"
		and table.find(
			{ "Starter", "Established", "Master", "Auto", "Celestial", "Ember", "Herbalist" },
			value
		)
	then
		local camp = Camps.get(p)
		if not camp then
			return
		end
		p:SetAttribute("PreviewCamp", if value == "Auto" then nil else value)
		Camps.refreshLayout(p)
		p:SetAttribute("FittedCamp", camp.model:GetAttribute("CampLayoutTier"))
	end
end
return {
	init = function()
		Network.get("MoveAction").OnServerEvent:Connect(action)
		Players.PlayerRemoving:Connect(stop)
		local elapsed = 0
		Run.Heartbeat:Connect(function(dt)
			elapsed += dt
			if elapsed < 0.1 then
				return
			end
			elapsed = 0
			for p, state in riding do
				if
					not state.h.Parent
					or state.h.Health <= 0
					or state.h.Sit
					or state.model.Parent ~= p.Character
					or not Brewing.canRide(p)
				then
					stop(p)
				end
			end
		end)
	end,
}
