--!nonstrict
-- Presentation only. Pass existing server-authoritative tier and qualityStars (0..3).
local PotionArtwork = {}
local Recipes = require(script.Parent.Parent.Brewing.Recipes)
local QualityStars = require(script.Parent.Parent.Util.QualityStars)

function PotionArtwork.fromRecipe(recipeId: string, quality: number?)
	local recipe = Recipes.byId[recipeId]
	if not recipe then
		return nil
	end
	return {
		typeId = recipe.effect,
		tier = recipe.tier,
		qualityStars = if quality ~= nil then QualityStars.count(quality) else nil,
	}
end
local aliases = {
	stamina = "Stamina",
	cooling = "Cooling",
	healing = "Healing",
	warmth = "Warmth",
	calm = "Calm",
	nightsight = "NightSight",
	swiftness = "Swiftness",
	protection = "Protection",
	luck = "Luck",
}
local tiers = {
	[1] = "Minor",
	[2] = "Strong",
	[3] = "Grand",
	minor = "Minor",
	strong = "Strong",
	grand = "Grand",
	common = "Minor",
	uncommon = "Strong",
	rare = "Grand",
}
function PotionArtwork.typeKey(value)
	return aliases[string.lower(tostring(value or "")):gsub("[^%a]", "")]
end
function PotionArtwork.icon(assets, typeId)
	local key = PotionArtwork.typeKey(typeId)
	local value = key and assets["Potion" .. key]
	return type(value) == "string" and value ~= "" and value or nil
end
local function sprite(root, name, z, pos, size)
	local obj = Instance.new("ImageLabel")
	obj.Name = name
	obj.BackgroundTransparency = 1
	obj.BorderSizePixel = 0
	obj.Position = pos
	obj.Size = size
	obj.ScaleType = Enum.ScaleType.Fit
	obj.ZIndex = z
	obj.Parent = root
	return obj
end
-- Parent is the content enclosure. Size reserves an independent star row below the bottle.
function PotionArtwork.mount(parent, options)
	local o = options or {}
	local a = assert(o.assets, "Pass uploaded image IDs")
	local z = o.z or parent.ZIndex + 1
	local root = Instance.new("Frame")
	root.Name = o.name or "PotionArtwork"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.AnchorPoint = o.anchor or Vector2.new(0.5, 0.5)
	root.Position = o.position or UDim2.fromScale(0.5, 0.5)
	root.Size = o.size or UDim2.fromScale(1, 1)
	root.ZIndex = z
	root.ClipsDescendants = false
	root.Parent = parent
	local requestOnly = o.requestOnly == true
	local bottle = Instance.new("Frame")
	bottle.Name = "BottleBounds"
	bottle.BackgroundTransparency = 1
	bottle.BorderSizePixel = 0
	bottle.AnchorPoint = Vector2.new(0.5, 0)
	bottle.Position = UDim2.fromScale(0.5, 0)
	bottle.Size = UDim2.fromScale(1, requestOnly and 1 or 0.77)
	bottle.ZIndex = z
	bottle.Parent = root
	local art = sprite(bottle, "PotionType", z, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	local grade = sprite(bottle, "Tier", z + 1, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	local stars = {}
	for i = 1, 3 do
		stars[i] = sprite(
			root,
			"QualityStar" .. i,
			z + 2,
			UDim2.fromScale(0.14 + (i - 1) * 0.24, 0.78),
			UDim2.fromScale(0.24, 0.21)
		)
	end
	local h = { Root = root }
	function h:Set(data)
		data = data or {}
		local fallback = type(data.icon) == "string" and (a[data.icon] or data.icon) or ""
		art.Image = PotionArtwork.icon(a, data.typeId) or fallback
		local tier = tiers[data.tier]
			or tiers[tonumber(data.tier)]
			or tiers[string.lower(tostring(data.tier or ""))]
		grade.Image = (tier and a["PotionTier" .. tier]) or ""
		grade.Visible = not requestOnly and art.Image ~= "" and grade.Image ~= ""
		local n = tonumber(data.qualityStars)
		if not n and string.lower(tostring(data.quality or "")) == "masterwork" then
			n = 3
		end
		if n and n == n and math.abs(n) ~= math.huge then
			n = math.clamp(math.floor(n), 0, 3)
		else
			n = nil
		end
		bottle.Size = UDim2.fromScale(
			1,
			not requestOnly and n ~= nil and a.StarGold and a.StarEmpty and 0.77 or 1
		)
		for i, star in ipairs(stars) do
			star.Visible = not requestOnly and art.Image ~= "" and n ~= nil
			star.Image = (n and i <= n and a.StarGold or a.StarEmpty) or ""
		end
	end
	function h:Show(visible)
		root.Visible = visible ~= false
	end
	function h:Destroy()
		root:Destroy()
	end
	h:Set(o.data)
	return h
end
return PotionArtwork
