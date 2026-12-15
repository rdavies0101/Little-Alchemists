local W = (function()
	-- Guild cloak wardrobe. All dimensions in studs relative to the neck.
	local Wardrobe = {}
	Wardrobe.order = { "Ruby", "Tangerine", "Honey", "Jade", "Azure", "Violet" }
	Wardrobe.colours = {
		Ruby = Color3.fromHex("CF3451"),
		Tangerine = Color3.fromHex("EF742B"),
		Honey = Color3.fromHex("F4C733"),
		Jade = Color3.fromHex("27A676"),
		Azure = Color3.fromHex("3385D6"),
		Violet = Color3.fromHex("8652CB"),
	}
	local pieces = {
		ApprenticeCloth = {
			Vector3.new(3.96, 3.28892, 2.34127),
			Vector3.new(0, -1.35854, -0.31212),
		},
		ApprenticePins = {
			Vector3.new(1.00714, 1.44105, 2.19606),
			Vector3.new(0, -0.91041, -0.04084),
		},
		GuildCloak = { Vector3.new(3.96, 4.06061, 2.83284), Vector3.new(0, -1.68269, -0.20142) },
	}
	local function tint(part, colour)
		local surface = part:FindFirstChildOfClass("SurfaceAppearance")
		if surface then
			surface.Color = colour
			part.Color = Color3.new(1, 1, 1)
		else
			part.Color = colour
		end
	end
	function Wardrobe.equip(character, folder, colour, master)
		local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
		if not torso or not Wardrobe.colours[colour] then
			return false
		end
		local old = character:FindFirstChild("LA_GuildCloak")
		if
			old
			and old:GetAttribute("Master") == master
			and old:FindFirstChild("ApprenticeCloth")
		then
			tint(old.ApprenticeCloth, Wardrobe.colours[colour])
			return true
		end
		local neck = torso:FindFirstChild("NeckRigAttachment")
		local pos = if neck then neck.Position else Vector3.yAxis * torso.Size.Y / 2
		local frame = CFrame.new(pos) * CFrame.Angles(0, if master then math.pi else 0, 0)
		local scale = torso.Size
			/ (
				if torso.Name == "Torso"
					then Vector3.new(2, 2, 1)
					else Vector3.new(1.9432, 1.698, 1.004)
			)
		local outfit = Instance.new("Model")
		outfit.Name = "LA_GuildCloak"
		outfit:SetAttribute("Master", master)
		local names = if master then { "GuildCloak" } else { "ApprenticeCloth", "ApprenticePins" }
		for _, name in names do
			local source = folder:FindFirstChild(name)
			local template = source
				and (
					source:IsA("MeshPart") and source
					or source:FindFirstChildWhichIsA("MeshPart", true)
				)
			if not template then
				outfit:Destroy()
				return false
			end
			local part = template:Clone()
			for _, child in part:GetChildren() do
				if not child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			part.Name = name
			part.Size = pieces[name][1] * scale
			local offset = pieces[name][2] * scale
			part.PivotOffset = CFrame.new(-offset)
			part.CFrame = torso.CFrame * frame * CFrame.new(offset)
			part.Massless = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Anchored = false
			tint(
				part,
				if name == "ApprenticeCloth" then Wardrobe.colours[colour] else Color3.new(1, 1, 1)
			)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = torso
			weld.Part1 = part
			weld.Parent = part
			part.Parent = outfit
		end
		if old then
			old:Destroy()
		end
		outfit.Parent = character
		return true
	end
	return Wardrobe
end)()
local players = game:GetService("Players")
local folder = game.ServerStorage:WaitForChild("GuildCloaks")
local remote = Instance.new("RemoteEvent")
remote.Name = "CloakChoice"
local state = {}
local function apply(p)
	local s = state[p]
	if not s then
		return
	end
	local master = s.choice == "Starstill" and p:GetAttribute("StarstillUnlocked") == true
	local dye = W.colours[s.choice] and s.choice or s.base
	local value = master and "Starstill" or dye
	p:SetAttribute("CloakChoice", value)
	if p.Character then
		W.equip(p.Character, folder, dye, master)
	end
end
local rng = Random.new()
local function join(p)
	if state[p] then
		return
	end
	local base = W.order[rng:NextInteger(1, #W.order)]
	state[p] = { base = base, last = -1 }
	p.CharacterAdded:Connect(function(c)
		task.delay(1, function()
			if p.Character == c then
				apply(p)
			end
		end)
	end)
	p.CharacterAppearanceLoaded:Connect(function(c)
		if c == p.Character then
			local old = c:FindFirstChild("LA_GuildCloak")
			if old then
				old:Destroy()
			end
			apply(p)
		end
	end)
	p:GetAttributeChangedSignal("StarstillUnlocked"):Connect(function()
		local s = state[p]
		if s and s.choice == "Starstill" and p:GetAttribute("StarstillUnlocked") ~= true then
			s.choice = nil
		end
		apply(p)
	end)
	apply(p)
end
players.PlayerRemoving:Connect(function(p)
	state[p] = nil
end)
players.PlayerAdded:Connect(join)
for _, p in players:GetPlayers() do
	join(p)
end
remote.OnServerEvent:Connect(function(p, key)
	local s = state[p]
	if not s or type(key) ~= "string" or os.clock() - s.last < 0.15 then
		return
	end
	if
		not W.colours[key]
		and not (key == "Starstill" and p:GetAttribute("StarstillUnlocked") == true)
	then
		return
	end
	s.last = os.clock()
	s.choice = key
	apply(p)
end)
remote.Parent = game.ReplicatedStorage
