--!strict
-- Log types for the hearth. Tune the numbers here:
--   power    heat added per second at full strength
--   burnTime seconds it burns before it is gone
--   ramp     seconds to reach full power (big logs warm up slowly)
-- Heat rises towards ambient + power / HeatCoolPerSecond but logs burn out
-- first. Simulated alone (ambient 15): a split log peaks near 55 at ~30 s then
-- cools; a big log is slow (~40 at 20 s, ~60 at 60 s) and holds heat for over a
-- minute; kindling spikes to ~36 and fades. Later recipes have cooler, narrower
-- windows (Recipes.luau), so a big log sits too hot and you manage fuel instead.

local Types = require(script.Parent.Parent.Types)

local list: { Types.Fuel } = {
	{
		id = "kindling",
		name = "Kindling",
		blurb = "Quick spike",
		power = 5.0,
		burnTime = 6,
		ramp = 0,
		scale = 0.55,
		color = Color3.fromRGB(205, 170, 110),
	},
	{
		id = "split",
		name = "Split log",
		blurb = "Steady heat",
		power = 2.6,
		burnTime = 30,
		ramp = 3,
		scale = 1,
		color = Color3.fromRGB(150, 104, 62),
	},
	{
		id = "big",
		name = "Big log",
		blurb = "Slow, long burn",
		power = 2.4,
		burnTime = 70,
		ramp = 12,
		scale = 1.5,
		color = Color3.fromRGB(96, 64, 40),
	},
}

local byId: { [string]: Types.Fuel } = {}
for _, fuel in list do
	byId[fuel.id] = fuel
end

return table.freeze({
	list = table.freeze(list),
	byId = table.freeze(byId),
})
