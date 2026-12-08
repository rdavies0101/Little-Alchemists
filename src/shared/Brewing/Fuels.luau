--!strict
-- Log types for the hearth. Tune the numbers here:
--   power    heat added per second at full strength
--   burnTime seconds it burns before it is gone
--   ramp     seconds to reach full power (big logs warm up slowly)
-- With Config.Brewing.HeatCoolPerSecond = 0.05 a lone split log settles near
-- 55 heat, a big log near 60 (after a slow start), and kindling is a quick spike.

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
