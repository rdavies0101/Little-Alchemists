--!strict
-- District delivery requests. Every player has one request per sub-district of
-- the town (a customer wanting a few doses of one potion effect). Requests are
-- saved with the profile, so they survive logging out. The notice board opens
-- the town map; the client shows the request when its district name is tapped.
-- Walking to a delivery spot in that district and using "Deliver" hands in the
-- potions: the server checks the potion, its quality, the player's distance and
-- pays the gold and XP. The next request appears after a short wait.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BrewRules = require(ReplicatedStorage.Shared.Brewing.BrewRules)
local Config = require(ReplicatedStorage.Shared.Config)
local Effects = require(ReplicatedStorage.Shared.Brewing.Effects)
local Ingredients = require(ReplicatedStorage.Shared.Brewing.Ingredients)
local QualityStars = require(ReplicatedStorage.Shared.Util.QualityStars)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)
local RequestRules = require(ReplicatedStorage.Shared.Delivery.RequestRules)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local UpgradeService = require(script.Parent.UpgradeService)
local CustomerLooks = require(script.Parent.Parent.Lib.CustomerLooks)
local RareLooks = require(script.Parent.Parent.Lib.RareLooks)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local CFG = Config.Requests
local SELL = Config.Selling

type District = {
	id: string,
	name: string,
	area: string,
	centre: Vector3,
	spots: { BasePart },
}

type RequestView = {
	effect: string,
	potionName: string,
	color: Color3,
	count: number,
	wish: string, -- "Any quality" / "★★☆ or better"
	message: string,
	seed: number,
	gold: number,
	xp: number,
	rarity: number,
	rarityName: string,
	customerRole: string?,
	customerHome: string?,
	ingredientName: string?,
	ingredientColor: Color3?,
	ingredientCount: number,
	recipeName: string?,
	rerollCost: number,
}

export type DistrictView = {
	id: string,
	name: string,
	x: number, -- world position of the district (to find the nearest on the map)
	z: number,
	request: RequestView?,
	tracked: boolean,
	nextIn: number, -- seconds until the next request (0 when there is one)
}

export type RequestsView = { districts: { DistrictView }, open: boolean }

local RequestService = {}

local districts: { District } = {}
local districtsById: { [string]: District } = {}
local recipeEffect: { [string]: string } = {}
local recipeTier: { [string]: number } = {}
local tracked: { [Player]: string? } = {}
local rng = Random.new()
local stateRemote: RemoteEvent
local trackedListeners: { (Player, string) -> () } = {}
local deliveredListeners: { (Player, string) -> () } = {}
local GRANNY = Config.FirstOrder

-- Look up ---------------------------------------------------------------------------

-- Bottle colour for a request: the owned recipe of the asked tier (else the
-- nearest owned tier of that effect).
local function effectColour(owned: { [string]: boolean }, effect: string, tier: number): Color3?
	local colour: Color3? = nil
	local bestGap = math.huge
	for _, recipe in Recipes.list do
		if recipe.effect == effect and owned[recipe.id] then
			local gap = math.abs(recipe.tier - tier)
			if gap < bestGap then
				bestGap = gap
				colour = BrewRules.finishedColor(recipe)
			end
		end
	end
	return colour
end

-- One option per owned potion: the effect, its tier and its base price.
local function ownedOptions(
	profile: Types.PlayerProfile
): { { effect: string, tier: number, basePrice: number } }
	local owned = Recipes.ownership(profile.learnedRecipes)
	local list = {}
	for _, recipe in Recipes.list do
		local price = SELL.BasePrice[recipe.id]
		if owned[recipe.id] and price then
			table.insert(list, { effect = recipe.effect, tier = recipe.tier, basePrice = price })
		end
	end
	table.sort(list, function(x, y)
		if x.effect ~= y.effect then
			return x.effect < y.effect
		end
		return x.tier < y.tier
	end)
	return list
end

-- State -------------------------------------------------------------------------------

local function savedOf(profile: Types.PlayerProfile, id: string): Types.SavedRequest
	local saved = profile.requests[id]
	if not saved then
		saved = { request = nil, readyAt = 0, rerolls = 0 }
		profile.requests[id] = saved
	end
	return saved
end

local RARITY_RANK = { common = 1, uncommon = 2, rare = 3, legendary = 3 }

-- An ingredient to give for finishing a request. Weighted towards what the
-- player has unlocked: mostly ingredients their own recipes use (a restock),
-- sometimes one for a potion they cannot brew yet. Rarer customers (higher
-- tier) give rarer ingredients.
local function rewardIngredient(profile: Types.PlayerProfile, tier: number): (string?, number)
	local owned = Recipes.ownership(profile.learnedRecipes)
	local used: { [string]: boolean } = {}
	local needed: { [string]: boolean } = {}
	for _, recipe in Recipes.list do
		if owned[recipe.id] then
			for _, step in recipe.steps do
				used[step.ingredientId] = true
			end
		end
	end
	for _, recipe in Recipes.list do
		if not owned[recipe.id] then
			for _, step in recipe.steps do
				if not used[step.ingredientId] then
					needed[step.ingredientId] = true
				end
			end
		end
	end
	local function listOf(set: { [string]: boolean }): { string }
		local out = {}
		for id in set do
			if Ingredients.byId[id] then
				table.insert(out, id)
			end
		end
		table.sort(out)
		return out
	end
	local newOnes = listOf(needed)
	local known = listOf(used)
	local pool = if #newOnes > 0
			and (#known == 0 or rng:NextNumber() < CFG.NewIngredientChance)
		then newOnes
		else known
	if #pool == 0 then
		return nil, 0
	end
	-- Weight by how close the ingredient's rarity is to the customer's tier.
	local weights: { number } = {}
	local total = 0
	for index, id in pool do
		local rank = RARITY_RANK[Ingredients.rarityById[id] or "common"] or 1
		local weight = if rank == tier then 6 elseif math.abs(rank - tier) == 1 then 2 else 1
		weights[index] = weight
		total += weight
	end
	local target = rng:NextNumber() * total
	local picked = pool[#pool]
	for index, id in pool do
		target -= weights[index]
		if target < 0 then
			picked = id
			break
		end
	end
	local counts = CFG.IngredientCount
	return picked, rng:NextInteger(counts[1], counts[2])
end

local customersByColour: { [string]: { { key: string, role: string, home: string, seed: number, pos: Vector3 } } } =
	{}

-- Town residents (Workspace.LA_TownResidents, mounted with a fixed look seed by
-- TownResidentLooks) that can be customers, grouped by their colour district.
local function collectResidents()
	local root = Workspace:FindFirstChild("LA_TownResidents")
	if not root or next(customersByColour) ~= nil then
		return
	end
	local prefix = root:GetFullName() .. "."
	for _, model in root:GetDescendants() do
		local role = model:GetAttribute("ResidentRole")
		local seed = model:GetAttribute("LookSeed")
		local colour = model:GetAttribute("HomeDistrict")
		local pos = model:GetAttribute("HomePosition")
		if
			model:IsA("Model")
			and typeof(role) == "string"
			and typeof(seed) == "number"
			and typeof(colour) == "string"
			and typeof(pos) == "Vector3"
			and CFG.RoleTier[role]
			and not model:GetAttribute("WalkStart")
		then
			local home = model:GetAttribute("HomeLocation")
			local list = customersByColour[colour] or {}
			customersByColour[colour] = list
			table.insert(list, {
				key = string.sub(model:GetFullName(), #prefix + 1),
				role = role,
				home = if typeof(home) == "string" then home else "",
				seed = math.floor(seed),
				pos = pos,
			})
		end
	end
end

-- Residents nearest to a district, as customers.
local function customersFor(district: District): { RequestRules.Customer }
	collectResidents()
	local pool = customersByColour[district.area] or {}
	local sorted = table.clone(pool)
	local flat = Vector3.new(district.centre.X, 0, district.centre.Z)
	table.sort(sorted, function(a, b)
		return (Vector3.new(a.pos.X, 0, a.pos.Z) - flat).Magnitude
			< (Vector3.new(b.pos.X, 0, b.pos.Z) - flat).Magnitude
	end)
	local out: { RequestRules.Customer } = {}
	for index = 1, math.min(#sorted, CFG.CustomersPerDistrict) do
		local c = sorted[index]
		table.insert(out, {
			key = c.key,
			role = c.role,
			home = c.home,
			seed = c.seed,
			tier = CFG.RoleTier[c.role] or 1,
		})
	end
	return out
end

-- A recipe the player could buy next (tier I of any effect, or the tier after
-- one they own), no higher than the customer's tier. Nil if none.
local function giftRecipe(profile: Types.PlayerProfile, tier: number): string?
	local chance = CFG.RecipeChance[tier] or 0
	if chance <= 0 or rng:NextNumber() >= chance then
		return nil
	end
	local owned = Recipes.ownership(profile.learnedRecipes)
	local options: { string } = {}
	for _, recipe in Recipes.list do
		if not owned[recipe.id] and recipe.tier <= tier then
			local need = Recipes.previous[recipe.id]
			if not need or owned[need] then
				table.insert(options, recipe.id)
			end
		end
	end
	if #options == 0 then
		return nil
	end
	return options[rng:NextInteger(1, #options)]
end

local function makeRequest(profile: Types.PlayerProfile, district: District): RequestRules.Request?
	local made = RequestRules.make(
		ownedOptions(profile),
		CFG.Portraits,
		customersFor(district),
		#CFG.Messages,
		CFG.Doses,
		CFG.QualityOptions,
		CFG.GoldMultiplier,
		CFG.XpPerDose,
		CFG.TierXp,
		{
			rng:NextNumber(),
			rng:NextNumber(),
			rng:NextNumber(),
			rng:NextNumber(),
			rng:NextNumber(),
			rng:NextNumber(),
		},
		function(tier: number)
			local ingredient, count = rewardIngredient(profile, tier)
			return ingredient, count + (CFG.TierIngredientBonus[tier] or 0)
		end,
		CFG.TierWeights,
		CFG.TierGold,
		CFG.PortraitSplit
	)
	if made then
		made.recipe = giftRecipe(profile, made.tier)
	end
	return made
end

-- Make a request for every district that has none and whose wait is over.
-- Returns true when anything changed.
local function fill(profile: Types.PlayerProfile): boolean
	local changed = false
	local now = os.time()
	for _, district in districts do
		local saved = savedOf(profile, district.id)
		if not saved.request and now >= saved.readyAt then
			local made = makeRequest(profile, district)
			if made then
				saved.request = made
				changed = true
			end
		end
	end
	return changed
end

-- The customer's face for the request card, built only when the player opens the
-- card. Each player gets their own folder in PlayerGui (so nobody else downloads
-- it) holding at most CFG.PortraitCacheMax models, oldest dropped first. Residents
-- show the same look they are mounted with in town; made-up customers use the
-- old pool seed rule. Rare customers use a rare look when this server has the
-- rare pack, otherwise the ordinary look for the same seed (see RareLooks).
local portraitOrder: { [Player]: { string } } = {}

local function portraitFolder(player: Player): Folder?
	local gui = player:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return nil
	end
	local folder = gui:FindFirstChild("RequestPortraits")
	if folder and folder:IsA("Folder") then
		return folder
	end
	local made = Instance.new("Folder")
	made.Name = "RequestPortraits"
	made.Parent = gui
	return made
end

local function dropPortrait(player: Player, seed: number)
	local name = tostring(seed)
	local order = portraitOrder[player]
	if order then
		local at = table.find(order, name)
		if at then
			table.remove(order, at)
		end
	end
	local gui = player:FindFirstChildOfClass("PlayerGui")
	local folder = gui and gui:FindFirstChild("RequestPortraits")
	local old = folder and folder:FindFirstChild(name)
	if old then
		old:Destroy()
	end
end

local function ensurePortrait(player: Player, request: RequestRules.Request)
	if not request.customer then
		return
	end
	local folder = portraitFolder(player)
	local name = tostring(request.seed)
	if not folder or folder:FindFirstChild(name) then
		return
	end
	local holder = Instance.new("Model")
	holder.Name = name
	local height: number, seed: number
	if request.seed <= CFG.Portraits then
		seed, height = request.seed * 7919 + 13, 5
	else
		-- Same height rule as TownResidentLooks.
		seed, height = request.seed, 4.8 + (request.seed % 51) / 100
	end
	local mounted: number?
	if request.seed == GRANNY.GrannySeed then
		mounted = CustomerLooks.mountGranny(holder, CFrame.new(), 5)
	elseif request.tier >= CFG.RareTier then
		mounted = RareLooks.mount(holder, CFrame.new(), seed, height)
	end
	if not mounted then
		mounted = CustomerLooks.mount(holder, CFrame.new(), seed, height)
	end
	if not mounted then
		holder:Destroy()
		return
	end
	holder.Parent = folder
	if request.seed == GRANNY.GrannySeed then
		-- Granny is never evicted by the cache: the guide stands her in the town
		-- from this copy, and opening other districts' cards must not remove it.
		return
	end
	local order = portraitOrder[player] or {}
	portraitOrder[player] = order
	table.insert(order, name)
	while #order > CFG.PortraitCacheMax do
		local oldest = table.remove(order, 1)
		local gone = oldest and folder:FindFirstChild(oldest)
		if gone then
			gone:Destroy()
		end
	end
end

local function rerollCost(request: RequestRules.Request, rerolls: number): number
	local base = CFG.Reroll.Cost[request.tier] or CFG.Reroll.Cost[1]
	return math.floor(base * (1 + CFG.Reroll.Escalation * rerolls) + 0.5)
end

local function viewOf(
	profile: Types.PlayerProfile,
	request: RequestRules.Request?,
	rerolls: number,
	player: Player
): RequestView?
	if not request then
		return nil
	end
	local owned = Recipes.ownership(profile.learnedRecipes)
	local colour = effectColour(owned, request.effect, request.tier)
	local ingredient = if request.ingredient then Ingredients.byId[request.ingredient] else nil
	return {
		effect = request.effect,
		potionName = `{Effects.name(request.effect)} {Effects.tierName(request.tier)}`,
		color = colour or Color3.fromRGB(190, 120, 220),
		count = request.count,
		wish = QualityStars.wish(request.minQuality),
		message = if request.seed == GRANNY.GrannySeed
			then `Hi {player.DisplayName}, it's Granny. I am so pleased you opened your shop! I could really do with a healing potion, can you bring me one?`
			else CFG.Messages[request.message] or CFG.Messages[1],
		seed = request.seed,
		gold = request.gold,
		xp = request.xp,
		rarity = request.tier,
		rarityName = Effects.rarityName(request.tier),
		customerRole = request.role,
		customerHome = request.home,
		ingredientName = if ingredient then ingredient.name else nil,
		ingredientColor = if ingredient then ingredient.color else nil,
		ingredientCount = if ingredient then request.ingredientCount else 0,
		recipeName = if request.recipe and Recipes.byId[request.recipe]
			then Recipes.byId[request.recipe].name
			else nil,
		rerollCost = rerollCost(request, rerolls),
	}
end

local function send(player: Player, open: boolean?)
	if player.Parent ~= Players then
		return
	end
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local now = os.time()
	local views: { DistrictView } = {}
	for _, district in districts do
		local saved = profile.requests[district.id]
		table.insert(views, {
			id = district.id,
			name = district.name,
			x = district.centre.X,
			z = district.centre.Z,
			request = if saved
				then viewOf(profile, saved.request, saved.rerolls or 0, player)
				else nil,
			tracked = tracked[player] == district.id,
			nextIn = if saved and not saved.request then math.max(0, saved.readyAt - now) else 0,
		})
	end
	local view: RequestsView = {
		districts = views,
		open = open == true,
	}
	stateRemote:FireClient(player, "state", view)
end

local function toast(player: Player, text: string)
	stateRemote:FireClient(player, "toast", text)
end

-- Hand-in ---------------------------------------------------------------------------

local function nearDistrict(player: Player, district: District): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	for _, spot in district.spots do
		if spot.Parent and (spot.Position - root.Position).Magnitude <= CFG.DeliverRange then
			return true
		end
	end
	return false
end

local function deliver(player: Player, district: District)
	if not RateLimiter.allow(player, "requestDeliver", 2, 3) then
		return
	end
	local profile = DataService.get(player)
	if not profile or not nearDistrict(player, district) then
		return
	end
	local saved = profile.requests[district.id]
	local request = if saved then saved.request else nil
	if not saved or not request then
		toast(player, `Nobody in {district.name} is waiting for a potion right now`)
		return
	end
	-- The weakest doses that qualify go first, so the best ones stay in the satchel.
	local matches: { { index: number, quality: number } } = {}
	for index, item in PotionService.satchel(player) do
		if
			recipeEffect[item.recipeId] == request.effect
			and (recipeTier[item.recipeId] or 1) >= request.tier
			and item.quality >= request.minQuality
		then
			table.insert(matches, { index = index, quality = item.quality })
		end
	end
	if #matches < request.count then
		toast(
			player,
			`{district.name} wants {request.count} {Effects.name(request.effect)} ({QualityStars.wish(
				request.minQuality
			)}): you carry {#matches}`
		)
		return
	end
	table.sort(matches, function(a, b)
		return a.quality < b.quality
	end)
	local chosen: { number } = {}
	for i = 1, request.count do
		table.insert(chosen, matches[i].index)
	end
	table.sort(chosen, function(a, b)
		return a > b -- take from the back so earlier indexes stay valid
	end)
	for _, index in chosen do
		PotionService.takeSatchelAt(player, index)
	end
	DataService.addCoins(player, request.gold)
	UpgradeService.award(player, request.xp)
	local extra = ""
	if request.ingredient and request.ingredientCount > 0 then
		local added = InventoryService.add(player, request.ingredient, request.ingredientCount)
		local ingredient = Ingredients.byId[request.ingredient]
		if added > 0 and ingredient then
			extra = `, +{added} {ingredient.name}`
		elseif ingredient then
			extra = `, cupboard full ({ingredient.name} lost)`
		end
	end
	if request.recipe and Recipes.byId[request.recipe] then
		local recipe = Recipes.byId[request.recipe]
		if
			profile.learnedRecipes[recipe.id]
			or Recipes.ownership(profile.learnedRecipes)[recipe.id]
		then
			local refund =
				math.floor((Recipes.prices[recipe.id] or 0) * CFG.RecipeRefundShare + 0.5)
			if refund > 0 and DataService.addCoins(player, refund) then
				extra ..= `, +{refund} coins (you already knew {recipe.name})`
			end
		else
			profile.learnedRecipes[recipe.id] = true
			extra ..= `, learned {recipe.name}!`
		end
	end
	dropPortrait(player, request.seed)
	saved.request = nil
	saved.rerolls = 0
	saved.readyAt = os.time() + CFG.RefillSeconds
	if tracked[player] == district.id then
		tracked[player] = nil
	end
	toast(player, `{district.name}: +{request.gold} coins, +{request.xp} XP{extra}`)
	send(player)
	for _, listener in deliveredListeners do
		listener(player, district.id)
	end
end

-- Actions ---------------------------------------------------------------------------

local function onAction(player: Player, verb: unknown, arg: unknown)
	if typeof(verb) ~= "string" or not RateLimiter.allow(player, "requestAction", 4, 8) then
		return
	end
	if verb == "hello" then
		send(player)
	elseif verb == "track" then
		local profile = DataService.get(player)
		if typeof(arg) ~= "string" or not profile then
			return
		end
		local saved = profile.requests[arg]
		if districtsById[arg] and saved and saved.request then
			tracked[player] = arg
			send(player)
			for _, listener in trackedListeners do
				listener(player, arg)
			end
		end
	elseif verb == "reroll" then
		local profile = DataService.get(player)
		if typeof(arg) ~= "string" or not profile or not districtsById[arg] then
			return
		end
		local saved = profile.requests[arg]
		local request = if saved then saved.request else nil
		if not saved or not request then
			return
		end
		if request.seed == GRANNY.GrannySeed then
			toast(player, "Granny is not going anywhere. Bring her that potion!")
			return
		end
		local cost = rerollCost(request, saved.rerolls or 0)
		if not DataService.addCoins(player, -cost) then
			toast(player, `A reroll costs {cost} coins`)
			return
		end
		dropPortrait(player, request.seed)
		saved.request = makeRequest(profile, districtsById[arg])
		saved.rerolls = (saved.rerolls or 0) + 1
		if tracked[player] == arg then
			tracked[player] = nil
		end
		toast(player, `New customer in {districtsById[arg].name} (-{cost} coins)`)
		send(player)
	elseif verb == "portrait" then
		local profile = DataService.get(player)
		if typeof(arg) ~= "string" or not profile or not districtsById[arg] then
			return
		end
		local saved = profile.requests[arg]
		if saved and saved.request then
			ensurePortrait(player, saved.request)
		end
	elseif verb == "untrack" then
		tracked[player] = nil
		send(player)
	elseif verb == "map" then
		-- The Codex "Show on map" button: open the town map with the pin on.
		send(player, true)
	end
end

-- Granny's delivery (the guided first order) -------------------------------------------

export type GrannyOrder = { districtId: string, districtName: string, spot: Vector3 }

-- Listeners for the guided first order: a request was accepted (tracked) /
-- handed in. Both get the player and the sub-district id.
function RequestService.onTracked(listener: (Player, string) -> ())
	table.insert(trackedListeners, listener)
end

function RequestService.onDelivered(listener: (Player, string) -> ())
	table.insert(deliveredListeners, listener)
end

-- Put Granny's request (one Healing I, any quality) on the board in the district
-- whose delivery spot is nearest `from`. Returns where she waits, or nil when the
-- town has no delivery spots yet. Replaces whatever request that district held.
function RequestService.giveGranny(player: Player, from: Vector3): GrannyOrder?
	local profile = DataService.get(player)
	if not profile or #districts == 0 then
		return nil
	end
	local bestDistrict: District? = nil
	local bestSpot: BasePart? = nil
	local bestGap = math.huge
	for _, district in districts do
		for _, spot in district.spots do
			if spot.Parent then
				local gap = (spot.Position - from).Magnitude
				if gap < bestGap then
					bestGap, bestDistrict, bestSpot = gap, district, spot
				end
			end
		end
	end
	if not bestDistrict or not bestSpot then
		return nil
	end
	local saved = savedOf(profile, bestDistrict.id)
	if saved.request then
		dropPortrait(player, saved.request.seed)
	end
	saved.request = {
		effect = "healing",
		tier = 1,
		count = 1,
		minQuality = 0,
		seed = GRANNY.GrannySeed,
		customer = "granny",
		role = GRANNY.GrannyName,
		home = bestDistrict.name,
		message = 1,
		gold = GRANNY.Gold,
		xp = Config.Upgrades.XP.First,
		ingredient = GRANNY.Ingredient,
		ingredientCount = GRANNY.IngredientCount,
		recipe = nil,
	}
	saved.readyAt = 0
	saved.rerolls = 0
	send(player)
	return {
		districtId = bestDistrict.id,
		districtName = bestDistrict.name,
		spot = (bestSpot :: BasePart).Position,
	}
end

-- Build Granny's face model in this player's portrait folder (the same place
-- request cards read from), so the intro and the tour can show her.
function RequestService.ensureGrannyPortrait(player: Player)
	ensurePortrait(player, {
		effect = "healing",
		tier = 1,
		count = 1,
		minQuality = 0,
		seed = GRANNY.GrannySeed,
		customer = "granny",
		message = 1,
		gold = 0,
		xp = 0,
		ingredientCount = 0,
	})
end

-- Called by the notice board: show this player the map.
function RequestService.open(player: Player)
	local profile = DataService.get(player)
	if profile then
		fill(profile)
	end
	send(player, true)
end

-- For the Codex: the player's accepted (tracked) request and the other open
-- ones waiting on the board, as plain data.
export type CodexRequest = {
	districtId: string,
	districtName: string,
	accepted: boolean,
	potionName: string,
	count: number,
	wish: string,
	message: string,
	customerRole: string?,
	customerHome: string?,
	rarityName: string,
	gold: number,
	xp: number,
	ingredientName: string?,
	ingredientCount: number,
	recipeName: string?,
}

function RequestService.listFor(player: Player): { CodexRequest }
	local profile = DataService.get(player)
	local out: { CodexRequest } = {}
	if not profile or not CFG.Enabled then
		return out
	end
	for _, district in districts do
		local saved = profile.requests[district.id]
		local view = if saved then viewOf(profile, saved.request, 0, player) else nil
		if view then
			table.insert(out, {
				districtId = district.id,
				districtName = district.name,
				accepted = tracked[player] == district.id,
				potionName = view.potionName,
				count = view.count,
				wish = view.wish,
				message = view.message,
				customerRole = view.customerRole,
				customerHome = view.customerHome,
				rarityName = view.rarityName,
				gold = view.gold,
				xp = view.xp,
				ingredientName = view.ingredientName,
				ingredientCount = view.ingredientCount,
				recipeName = view.recipeName,
			})
		end
	end
	table.sort(out, function(a, b)
		if a.accepted ~= b.accepted then
			return a.accepted
		end
		return a.districtName < b.districtName
	end)
	return out
end

function RequestService.enabled(): boolean
	return CFG.Enabled
end

-- Lifecycle -------------------------------------------------------------------------

local function slugOf(name: string): string
	return RequestRules.slug(name)
end

local function collectDistricts()
	local groups: { [string]: { BasePart } } = {}
	local names: { [string]: string } = {}
	local areas: { [string]: string } = {}
	for _, instance in CollectionService:GetTagged(SELL.SpotTag) do
		if instance:IsA("BasePart") then
			local name = instance:GetAttribute("SubDistrict")
			if typeof(name) == "string" and name ~= "" then
				local id = slugOf(name)
				groups[id] = groups[id] or {}
				table.insert(groups[id], instance)
				names[id] = name
				local area = instance:GetAttribute("District")
				areas[id] = if typeof(area) == "string" then area else ""
			end
		end
	end
	for id, spots in groups do
		local sum = Vector3.zero
		for _, spot in spots do
			sum += spot.Position
		end
		local centre = sum / #spots
		local district: District = {
			id = id,
			name = names[id],
			area = areas[id],
			centre = centre,
			spots = spots,
		}
		table.insert(districts, district)
		districtsById[id] = district
	end
	table.sort(districts, function(a, b)
		return a.id < b.id
	end)
end

function RequestService.init()
	stateRemote = Network.get("RequestState")
	Network.get("RequestAction").OnServerEvent:Connect(onAction)
	for _, recipe in Recipes.list do
		recipeEffect[recipe.id] = recipe.effect
		recipeTier[recipe.id] = recipe.tier
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		tracked[player] = nil
		portraitOrder[player] = nil
	end)
end

function RequestService.start()
	if not CFG.Enabled then
		return
	end
	-- Wait for the map to tag its spots (as the other delivery systems do).
	local waited = 0
	while #districts == 0 and waited < 30 do
		task.wait(2.5)
		waited += 2.5
		collectDistricts()
	end
	if #districts == 0 then
		warn("[Requests] no sub-district delivery spots found (CustomerSpot with SubDistrict)")
		return
	end
	CustomerLooks.refresh()
	RareLooks.refresh()
	for _, district in districts do
		for _, spot in district.spots do
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "DeliverRequest"
			prompt.ObjectText = district.name
			prompt.ActionText = "Deliver request"
			prompt.MaxActivationDistance = 12
			prompt.RequiresLineOfSight = false
			prompt.Parent = spot
			prompt.Triggered:Connect(function(who: Player)
				deliver(who, district)
			end)
		end
	end
	DataService.onLoaded(function(player: Player, profile: Types.PlayerProfile)
		fill(profile)
		send(player)
	end)
	-- New requests when a wait ends.
	while true do
		task.wait(5)
		for _, player in Players:GetPlayers() do
			local profile = DataService.get(player)
			if profile and fill(profile) then
				send(player)
			end
		end
	end
end

return RequestService
