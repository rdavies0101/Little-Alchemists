--!strict
-- The apprentice robe: a small cloak fitted to every character on the server.
-- The profile stores only the dye name; the client can ask to change it (verb
-- "robe" on MoveAction) but never supplies colours or assets. Built from plain
-- parts so it works in any place; if a ServerStorage.GuildCloaks mesh pair
-- (ApprenticeCloth + ApprenticePins) is present it is used instead.

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local DataService = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local RobeService = {}

local MODEL_NAME = "LA_GuildCloak"
local GOLD = Color3.fromRGB(253, 191, 84)
local R15_TORSO = Vector3.new(1.9432, 1.698, 1.004)
local R6_TORSO = Vector3.new(2, 2, 1)

local COLOURS: { [string]: Color3 } = Config.Robe.Colours
local random = Random.new()
local choice: { [Player]: string } = {}

local function tint(part: BasePart, colour: Color3)
	local surface = part:FindFirstChildOfClass("SurfaceAppearance")
	if surface then
		surface.Color = colour
		part.Color = Color3.new(1, 1, 1)
	else
		part.Color = colour
	end
end

-- Fit `part` to the torso and weld it on. `center` is relative to the neck, in
-- unscaled studs; `scale` adapts to the avatar's body size.
local function wear(
	torso: BasePart,
	model: Model,
	part: BasePart,
	origin: CFrame,
	scale: Vector3,
	size: Vector3,
	center: Vector3,
	rotation: CFrame,
	colour: Color3
)
	part.Size = size * scale
	part.CFrame = origin * CFrame.new(center * scale) * rotation
	tint(part, colour)
	part.Massless = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Anchored = false
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = part
	weld.Parent = part
	part.Parent = model
end

local function buildProcedural(
	torso: BasePart,
	model: Model,
	origin: CFrame,
	scale: Vector3,
	colour: Color3
)
	local function patch(name: string, size: Vector3, at: Vector3, rotation: CFrame, dye: Color3)
		local part = Instance.new("Part")
		part.Name = name
		part.Material = if dye == GOLD then Enum.Material.Metal else Enum.Material.Fabric
		wear(torso, model, part, origin, scale, size, at, rotation, dye)
	end
	for i = -3, 3 do
		local z = 1.03 - 0.038 * i * i
		local rotation = CFrame.Angles(0, i * 0.17, i * 0.059) * CFrame.Angles(-0.21, 0, 0)
		local at = Vector3.new(i * 0.385, -1.54, z)
		local length = 3.04 - 0.05 * i * i
		patch(
			"Pleat",
			Vector3.new(0.54, length, 0.15),
			at,
			rotation,
			colour:Lerp(Color3.new(), 0.07 * (i % 2))
		)
		patch(
			"GoldHem",
			Vector3.new(0.55, 0.09, 0.16),
			at + rotation.UpVector * (-length * 0.5),
			rotation,
			GOLD
		)
	end
	for _, side in { -1, 1 } do
		patch(
			"Mantle",
			Vector3.new(1.65, 0.38, 1.42),
			Vector3.new(side * 0.82, -0.18, 0),
			CFrame.Angles(0, 0, -side * 0.18),
			colour
		)
		patch(
			"Lapel",
			Vector3.new(0.22, 1.1, 0.16),
			Vector3.new(side * 0.39, -0.48, -0.58),
			CFrame.Angles(0, 0, -side * 0.75),
			GOLD
		)
	end
	patch(
		"Clasp",
		Vector3.new(0.35, 0.35, 0.15),
		Vector3.new(0, -0.83, -0.64),
		CFrame.Angles(0, 0, 0.785),
		GOLD
	)
	patch(
		"Star",
		Vector3.new(0.52, 0.52, 0.13),
		Vector3.new(0, -1.45, 1.13),
		CFrame.Angles(-0.21, 0, 0.785),
		GOLD
	)
end

local function buildFromMeshes(
	torso: BasePart,
	model: Model,
	origin: CFrame,
	scale: Vector3,
	colour: Color3,
	folder: Instance
): boolean
	for _, name in { "ApprenticeCloth", "ApprenticePins" } do
		local source = folder:FindFirstChild(name)
		if not (source and source:IsA("MeshPart")) then
			return false
		end
		local neck = source:GetAttribute("NeckOffset")
		local yaw = source:GetAttribute("Yaw")
		if typeof(neck) ~= "Vector3" or typeof(yaw) ~= "number" then
			return false
		end
		wear(
			torso,
			model,
			source:Clone(),
			origin,
			scale,
			source.Size,
			neck,
			CFrame.Angles(0, yaw, 0),
			if name == "ApprenticeCloth" then colour else Color3.new(1, 1, 1)
		)
	end
	return true
end

local function equip(player: Player)
	local character = player.Character
	local name = choice[player]
	local colour = if name then COLOURS[name] else nil
	if not character or not colour then
		return
	end
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if not torso or not torso:IsA("BasePart") then
		return
	end
	local neck = torso:FindFirstChild("NeckRigAttachment")
	local neckPos = if neck and neck:IsA("Attachment")
		then neck.Position
		else Vector3.yAxis * torso.Size.Y / 2
	local origin = torso.CFrame * CFrame.new(neckPos)
	local scale = torso.Size / (if torso.Name == "Torso" then R6_TORSO else R15_TORSO)

	local model = Instance.new("Model")
	model.Name = MODEL_NAME
	model:SetAttribute("Colour", name)
	local folder = ServerStorage:FindFirstChild("GuildCloaks")
	if not (folder and buildFromMeshes(torso, model, origin, scale, colour, folder)) then
		for _, child in model:GetChildren() do
			child:Destroy()
		end
		buildProcedural(torso, model, origin, scale, colour)
	end
	-- Swap in one step so there is never a doubled or missing cloak.
	local previous = character:FindFirstChild(MODEL_NAME)
	if previous then
		previous:Destroy()
	end
	model.Parent = character
end

local function setColour(player: Player, name: string)
	choice[player] = name
	player:SetAttribute("RobeColour", name)
	equip(player)
end

local function fitLater(player: Player, character: Model)
	-- Wait for the avatar to finish loading so the torso is final.
	task.delay(0.5, function()
		if player.Character == character then
			equip(player)
		end
	end)
end

local function join(player: Player)
	if choice[player] then
		return
	end
	local order = Config.Robe.Order
	choice[player] = order[random:NextInteger(1, #order)]
	player:SetAttribute("RobeColour", choice[player])
	player.CharacterAdded:Connect(function(character)
		fitLater(player, character)
	end)
	player.CharacterAppearanceLoaded:Connect(function(character)
		fitLater(player, character)
	end)
	if player.Character then
		fitLater(player, player.Character)
	end
end

function RobeService.init()
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		choice[player] = nil
	end)

	DataService.onLoaded(function(player, profile)
		if player.Parent ~= Players then
			return
		end
		join(player)
		local saved = profile.robeColour
		if saved == nil or not COLOURS[saved] then
			-- First visit: keep the random pick and save it.
			profile.robeColour = choice[player]
		elseif saved ~= choice[player] then
			setColour(player, saved)
		end
	end)

	Network.get("MoveAction").OnServerEvent
		:Connect(function(player: Player, verb: unknown, name: unknown)
			if verb ~= "robe" or typeof(name) ~= "string" or not COLOURS[name] then
				return
			end
			if not RateLimiter.allow(player, "robe", 3, 5) then
				return
			end
			local profile = DataService.get(player)
			if profile then
				profile.robeColour = name
			end
			setColour(player, name)
		end)
end

return RobeService
