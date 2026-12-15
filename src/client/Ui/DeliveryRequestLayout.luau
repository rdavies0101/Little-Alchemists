--!strict
-- Layout of the delivery request card, in a 960x620 reference canvas
-- ({ x, y, width, height }). From the Delivery Request Kit.
return {
	panel = { 20, 48, 920, 552 },
	header = { 230, 0, 500, 161 },
	close = { 866, 49, 74, 74 },
	customer = { 40, 133, 298, 447 },
	location = { 378, 145, 520, 70 },
	locationIcon = { 391, 155, 47, 47 },
	locationText = { 447, 148, 432, 64 },
	potionSlot = { 365, 228, 180, 180 },
	potion = { 382, 239, 146, 148 },
	potionName = { 354, 408, 203, 38 },
	message = { 560, 232, 320, 150 },
	rarity = { 48, 548, 282, 30 },
	ingredient = { 560, 388, 320, 40 },
	rewards = { 374, 451, 524, 79 },
	rewardsLabel = { 554, 433, 214, 48 },
	goldChip = { 395, 479, 221, 43 },
	xpChip = { 643, 479, 221, 43 },
	goldIcon = { 406, 477, 46, 46 },
	xpIcon = { 654, 477, 46, 46 },
	goldText = { 453, 479, 145, 43 },
	xpText = { 702, 479, 145, 43 },
	primary = { 476, 535, 320, 54 },
	primaryText = { 508, 535, 256, 54 },
} :: { [string]: { number } }
