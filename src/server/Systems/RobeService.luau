-- Server-fitted Apprentice robe. The profile stores the dye, never a client asset id.
local Players = game:GetService("Players")
local Storage = game:GetService("ServerStorage")
local Data = require(script.Parent.DataService)
local Network = require(script.Parent.Network)
local Limit = require(script.Parent.Parent.Lib.RateLimiter)
local shades = {
	Ruby = "CF3451",
	Tangerine = "EF742B",
	Honey = "F4C733",
	Jade = "27A676",
	Azure = "3385D6",
	Violet = "8652CB",
}
-- Premium robe dyes (Config.PremiumShop) are worn like the free ones but only
-- when the player owns them (saved in profile.premiumOwned).
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local premiumRobes = {}
for _, item in Config.PremiumShop.Items do
	if item.kind == "robe" then
		shades[item.id] = item.hex
		premiumRobes[item.id] = true
	end
end
local function usable(player, name)
	if not shades[name] then
		return false
	end
	if premiumRobes[name] then
		local profile = Data.get(player)
		return profile ~= nil and profile.premiumOwned[name] == true
	end
	return true
end
local keys = { "Ruby", "Tangerine", "Honey", "Jade", "Azure", "Violet" }
local random = Random.new()
local choice = {}
-- Size and neck-relative offset of the imported cloth pair (used when the mesh
-- parts carry no NeckOffset / Yaw attributes).
-- Checked on R15 rigs in Studio from the front, back and side: the cloth sits behind
-- the neck with its drape down the back (Z +0.5, no turn), and the pins are the
-- clasp at the front of the collar (Z -0.04). The old wardrobe's -0.31 put the
-- collar out in front of the chest.
local fitting = {
	ApprenticeCloth = {
		size = Vector3.new(3.96, 3.28892, 2.34127),
		offset = Vector3.new(0, -1.35854, 0.5),
	},
	ApprenticePins = {
		size = Vector3.new(1.00714, 1.44105, 2.19606),
		offset = Vector3.new(0, -0.91041, -0.04084),
	},
}
local manual = {}
local function equip(player)
	local char = player.Character
	if not char or not choice[player] then
		return
	end
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
	if not torso then
		return
	end
	local color = Color3.fromHex(shades[choice[player]])
	local prev = char:FindFirstChild("LA_GuildCloak")
	local world = Instance.new("Model")
	world.Name = "LA_GuildCloak"
	world:SetAttribute("Colour", choice[player])
	local neck = torso:FindFirstChild("NeckRigAttachment")
	local origin = torso.CFrame
		* CFrame.new(neck and neck.Position or Vector3.yAxis * torso.Size.Y / 2)
	local scale = torso.Size
		/ (torso.Name == "Torso" and Vector3.new(2, 2, 1) or Vector3.new(1.9432, 1.698, 1.004))
	local function wear(part, size, center, rotation, tint)
		part.Size = size * scale
		part.CFrame = origin * CFrame.new(center * scale) * rotation
		local surface = part:FindFirstChildOfClass("SurfaceAppearance")
		if surface then
			surface.Color = tint
			part.Color = Color3.new(1, 1, 1)
		else
			part.Color = tint
		end
		part.Massless = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Anchored = false
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = torso
		weld.Part1 = part
		weld.Parent = part
		part.Parent = world
	end
	local folder = Storage:FindFirstChild("GuildCloaks")
	if
		folder
		and folder:FindFirstChild("ApprenticeCloth")
		and folder:FindFirstChild("ApprenticePins")
	then
		for _, src in { folder.ApprenticeCloth, folder.ApprenticePins } do
			local copy = src:Clone()
			local fit = fitting[src.Name]
			wear(
				copy,
				fit.size,
				src:GetAttribute("NeckOffset") or fit.offset,
				CFrame.Angles(0, src:GetAttribute("Yaw") or 0, 0),
				src.Name == "ApprenticeCloth" and color or Color3.new(1, 1, 1)
			)
		end
	else
		-- Lightweight tailoring for places missing the imported mesh pair.
		local gold = Color3.fromRGB(253, 191, 84)
		local function patch(name, size, at, angle, dye)
			local part = Instance.new("Part")
			part.Name = name
			part.Material = if dye == gold then Enum.Material.Metal else Enum.Material.Fabric
			wear(part, size, at, angle, dye)
		end
		for i = -3, 3 do
			local x = i * 0.385
			local z = 1.03 - 0.038 * i * i
			local rot = CFrame.Angles(0, i * 0.17, i * 0.059) * CFrame.Angles(-0.21, 0, 0)
			local at = Vector3.new(x, -1.54, z)
			local len = 3.04 - 0.05 * i * i
			patch(
				"Pleat",
				Vector3.new(0.54, len, 0.15),
				at,
				rot,
				color:Lerp(Color3.new(), 0.07 * (i % 2))
			)
			patch(
				"GoldHem",
				Vector3.new(0.55, 0.09, 0.16),
				at + rot.UpVector * (-len * 0.5),
				rot,
				gold
			)
		end
		for _, i in { -1, 1 } do
			patch(
				"Mantle",
				Vector3.new(1.65, 0.38, 1.42),
				Vector3.new(i * 0.82, -0.18, 0),
				CFrame.Angles(0, 0, -i * 0.18),
				color
			)
			patch(
				"Lapel",
				Vector3.new(0.22, 1.1, 0.16),
				Vector3.new(i * 0.39, -0.48, -0.58),
				CFrame.Angles(0, 0, -i * 0.75),
				gold
			)
		end
		patch(
			"Clasp",
			Vector3.new(0.35, 0.35, 0.15),
			Vector3.new(0, -0.83, -0.64),
			CFrame.Angles(0, 0, 0.785),
			gold
		)
		patch(
			"Star",
			Vector3.new(0.52, 0.52, 0.13),
			Vector3.new(0, -1.45, 1.13),
			CFrame.Angles(-0.21, 0, 0.785),
			gold
		)
	end
	if prev then
		prev:Destroy()
	end
	world.Parent = char
end
local function set(player, name)
	choice[player] = name
	player:SetAttribute("RobeColour", name)
	equip(player)
end
local function join(player)
	if choice[player] then
		return
	end
	local name = keys[random:NextInteger(1, #keys)]
	local function fit(char)
		task.delay(0.5, function()
			if player.Character == char then
				equip(player)
			end
		end)
	end
	player.CharacterAdded:Connect(fit)
	player.CharacterAppearanceLoaded:Connect(fit)
	choice[player] = name
	player:SetAttribute("RobeColour", name)
	if player.Character then
		fit(player.Character)
	end
end
local function choose(player, name)
	if not usable(player, name) then
		return false
	end
	manual[player] = name
	local profile = Data.get(player)
	if profile then
		profile.robeColour = name
	end
	set(player, name)
	return true
end
return {
	choose = choose,
	init = function()
		-- The older GuildCloakService (a Studio-side script) also dresses characters,
		-- with the old offsets, and can overwrite this robe. Switch it off.
		local old = game:GetService("ServerScriptService"):FindFirstChild("GuildCloakService")
		if old and old:IsA("Script") then
			old.Enabled = false
		end
		Players.PlayerAdded:Connect(join)
		for _, p in Players:GetPlayers() do
			join(p)
		end
		Players.PlayerRemoving:Connect(function(p)
			choice[p] = nil
			manual[p] = nil
		end)
		Data.onLoaded(function(p, profile)
			if p.Parent ~= Players then
				return
			end
			join(p)
			local selected = manual[p] or profile.robeColour or choice[p]
			if not usable(p, selected) then
				selected = choice[p]
			end
			profile.robeColour = selected
			set(p, selected)
		end)
		Network.get("MoveAction").OnServerEvent:Connect(function(p, verb, name)
			if
				verb ~= "robe"
				or typeof(name) ~= "string"
				or not usable(p, name)
				or not Limit.allow(p, "robe", 3, 5)
			then
				return
			end
			manual[p] = name
			local profile = Data.get(p)
			if profile then
				profile.robeColour = name
			end
			set(p, name)
		end)
	end,
}
