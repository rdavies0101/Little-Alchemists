-- Pure deterministic visual recipe. No player data, market behaviour or gameplay RNG.
local A = {}
A.Species = {
	"Fox",
	"Rabbit",
	"Owl",
	"Badger",
	"Cat",
	"Frog",
	"Mouse",
	"Deer",
	"Raccoon",
	"Hedgehog",
	"Otter",
	"Monkey",
}
A.Roles = {
	"Villager",
	"Adventurer",
	"Farmer",
	"Miner",
	"Mage",
	"Hunter",
	"Noble",
	"Traveller",
	"Merchant",
	"Assistant",
	"Herbalist",
	"Courier",
}
local valid = {}
for _, r in ipairs(A.Roles) do
	valid[r] = true
end
A.Robes = { "328573", "3E6FB1", "BC4D39", "7744A9", "D98A32", "247892", "AF3A68", "65517B" }
A.Hair = { "302A2C", "52392D", "82513C", "AF6842", "D4B278", "A5A3A6", "E2D8C2" }
A.Skin = { "F2D1B6", "E1B58F", "C99566", "A97450", "815239", "593B30" }
A.Fur = {
	Fox = { "E76829", "8394B8" },
	Rabbit = { "D58C55", "FFF0E7" },
	Owl = { "A05836", "61799C" },
	Badger = { "9090A2", "7E594A" },
	Cat = { "F3A43C", "716184" },
	Frog = { "78C34C", "2DA58B" },
	Mouse = { "9A8B9A", "E7A375" },
	Deer = { "BA6031", "988393" },
	Raccoon = { "7D7B91", "AA7964" },
	Hedgehog = { "B76B3B", "886E7E" },
	Otter = { "95512C", "BC7B48" },
	Monkey = { "974C28", "7C6162" },
}
local noTail = { Frog = true, Hedgehog = true }
local M = 2147483647
function A.hash(seed)
	local str = tostring(seed)
	local h = 9187
	for i = 1, #str do
		h = (h * 131 + string.byte(str, i)) % M
	end
	return math.max(1, h)
end
local function chooser(seed)
	local x = A.hash(seed)
	return function(n)
		x = x * 48271 % M
		return 1 + x % n
	end
end
function A.visualRole(role)
	if role == "Trader" then
		return "Merchant"
	end
	return valid[role] and role or "Villager"
end
function A.choose(role, seed, animalPercent)
	local r = chooser(seed)
	local percent = tonumber(animalPercent) or 30
	percent = math.max(0, math.min(100, percent))
	local s = "Human"
	if r(100) <= percent then
		s = A.Species[r(#A.Species)]
	end
	local out = {
		species = s,
		role = A.visualRole(role),
		seed = A.hash(seed),
		variant = r(s == "Human" and 6 or 2),
		palette = r(8),
		kit = r(2),
	}
	if s == "Human" then
		out.face = r(3)
		out.hair = r(10)
		out.hairColor = r(7)
		out.beard = 0
		if out.face ~= 1 and (out.hair == 1 or out.hair == 3 or out.hair == 5 or out.hair >= 9) then
			local beard = r(5)
			if beard <= 2 then
				out.beard = beard
			end
		end
	end
	return out
end
local hats = {
	Mage = "Wizard",
	Farmer = "Straw",
	Miner = "Helmet",
	Merchant = "Cap",
	Traveller = "Cap",
	Courier = "Cap",
	Herbalist = "Cap",
	Noble = "Crown",
}
local fit = { Owl = true, Badger = true, Otter = true, Monkey = true, Raccoon = true, Human = true }
function A.hat(a)
	if not fit[a.species] or not hats[a.role] then
		return nil
	end
	if a.species == "Human" and a.hair ~= 9 and a.hair ~= 10 then
		return nil
	end
	return "Hat_" .. hats[a.role]
end
function A.parts(a, detail)
	if detail == "far" then
		return { { name = "Far_" .. a.species .. "_" .. a.variant, group = "body" } }
	end
	local human = a.species == "Human"
	local color = human and A.Skin[a.variant] or A.Fur[a.species][a.variant]
	local head = human and ("Head_Human_" .. a.face .. "_" .. a.variant)
		or ("Head_" .. a.species .. "_" .. a.variant)
	local out = {
		{ name = head, group = "head" },
		{ name = "Robe_" .. a.role, group = "body", color = A.Robes[a.palette] },
		{ name = "Kit_" .. a.role .. "_" .. a.kit, group = "body" },
		{ name = "Hand_L", group = "left", color = color },
		{ name = "Hand_R", group = "right", color = color },
	}
	if human and a.hair < 10 then
		out[#out + 1] = {
			name = "Hair_" .. a.face .. "_" .. a.hair,
			group = "head",
			color = A.Hair[a.hairColor],
		}
	elseif not human and not noTail[a.species] then
		out[#out + 1] = { name = "Tail_" .. a.species .. "_" .. a.variant, group = "tail" }
	end
	if human and (a.hair == 2 or a.hair == 4 or a.hair == 6 or a.hair == 7) then
		out[#out + 1] = { name = "Ribbon_" .. a.hair, group = "head" }
	end
	if human and (a.beard or 0) > 0 and detail == "near" then
		out[#out + 1] = { name = "Beard_" .. a.beard, group = "head", color = A.Hair[a.hairColor] }
	end
	local hat = A.hat(a)
	if hat and detail == "near" then
		out[#out + 1] = { name = hat, group = "head" }
	end
	return out
end
function A.key(a)
	return table.concat({
		a.species,
		a.role,
		a.variant,
		a.palette,
		a.kit,
		a.face or 0,
		a.hair or 0,
		a.hairColor or 0,
		a.beard or 0,
	}, ":")
end
-- Caller sorts distance ascending, ties resolved by stable identity. No engine types.
function A.tiers(sorted, low)
	local nearN = low and 6 or 12
	local midN = low and 8 or 16
	local nearD = low and 22 or 32
	local midD = low and 55 or 75
	local result = {}
	local near, mid = 0, 0
	for _, row in ipairs(sorted) do
		local d = row.distance
		local tier
		if d <= nearD and near < nearN then
			near = near + 1
			tier = "near"
		elseif d <= midD and mid < midN then
			mid = mid + 1
			tier = "mid"
		else
			tier = "far"
		end
		result[row.id] = tier
	end
	return result
end
return A
