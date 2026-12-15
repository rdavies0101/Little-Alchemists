-- Swap a kit house's roof for a colour variant from ServerStorage.RoofVariants.
-- ApplyRoof(houseModel, variantName) ; house name is "<Colour>_<Type>".
local ROOF = {
	["Red_CompactCottage"] = 3,
	["Red_CornerShop"] = 2,
	["Red_Cottage"] = 2,
	["Red_JettyHouse"] = 2,
	["Red_NarrowTownhouse"] = 2,
	["Red_StaggeredTerrace"] = 2,
	["Red_TerracePair"] = 2,
	["Red_WideHouse"] = 2,
	["Blue_CompactCottage"] = 3,
	["Blue_CornerShop"] = 2,
	["Blue_Cottage"] = 2,
	["Blue_JettyHouse"] = 2,
	["Blue_NarrowTownhouse"] = 2,
	["Blue_StaggeredTerrace"] = 2,
	["Blue_TerracePair"] = 2,
	["Blue_WideHouse"] = 2,
	["Green_CompactCottage"] = 3,
	["Green_CornerShop"] = 2,
	["Green_Cottage"] = 2,
	["Green_JettyHouse"] = 2,
	["Green_NarrowTownhouse"] = 2,
	["Green_StaggeredTerrace"] = 2,
	["Green_TerracePair"] = 2,
	["Green_WideHouse"] = 2,
	["Orange_CompactCottage"] = 3,
	["Orange_CornerShop"] = 2,
	["Orange_Cottage"] = 2,
	["Orange_JettyHouse"] = 2,
	["Orange_NarrowTownhouse"] = 2,
	["Orange_StaggeredTerrace"] = 2,
	["Orange_TerracePair"] = 2,
	["Orange_WideHouse"] = 2,
	["Purple_CompactCottage"] = 2,
	["Purple_CornerShop"] = 3,
	["Purple_Cottage"] = 3,
	["Purple_JettyHouse"] = 3,
	["Purple_NarrowTownhouse"] = 3,
	["Purple_StaggeredTerrace"] = 3,
	["Purple_TerracePair"] = 2,
	["Purple_WideHouse"] = 3,
	["Yellow_CompactCottage"] = 2,
	["Yellow_CornerShop"] = 3,
	["Yellow_Cottage"] = 3,
	["Yellow_JettyHouse"] = 3,
	["Yellow_NarrowTownhouse"] = 3,
	["Yellow_StaggeredTerrace"] = 3,
	["Yellow_TerracePair"] = 2,
	["Yellow_WideHouse"] = 3,
}
return function(house, variant)
	local key = house:GetAttribute("KitKey") or house.Name
	local j = ROOF[key]
	if not j then
		return false, "no roof index " .. key
	end
	local roof = house:FindFirstChild("LA_Kit_" .. key .. "__" .. j) or house:FindFirstChild("Roof")
	if not roof then
		return false, "no roof part"
	end
	local ty = key:match("_(.+)$")
	local v = game.ServerStorage.RoofVariants:FindFirstChild("Roof_" .. ty .. "_" .. variant)
	if not v then
		return false, "no variant"
	end
	local n = v:Clone()
	n.Name = "Roof"
	n.Size = roof.Size
	n.CFrame = roof.CFrame
	n.Anchored = true
	n.CanCollide = roof.CanCollide
	n.CastShadow = roof.CastShadow
	n.Parent = house
	if roof.Name ~= "Roof" then
		roof:Destroy()
	else
		roof:Destroy()
	end
	house:SetAttribute("KitKey", key)
	house:SetAttribute("RoofVariant", variant)
	return true
end
