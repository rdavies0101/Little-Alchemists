-- Coordinates in board studs. Each path follows the seam as it sits after the previous cut.
local function piece(name, x, y, z, w, h, d)
	return { name = name, position = { x, y, z }, size = { w, h, d } }
end
local function cut(action, points, offsets)
	return {
		action = action,
		points = points,
		offsets = offsets,
		phase = "main",
		extract = {},
		cutSeam = false,
	}
end
local function set(rarity, yaw, pieces, steps)
	return {
		rarity = rarity,
		initialPose = "main",
		poses = { main = { offset = { 0, 0, 0 }, yaw = yaw, pitch = 0 } },
		pieces = pieces,
		steps = steps,
	}
end
return {
	Emberroot = set("Uncommon", -21, {
		piece("Crown", -1.13, 0.47, 0, 0.62, 0.68, 1.12),
		piece("Shoulder", -0.49, 0.46, 0, 0.66, 0.92, 0.92),
		piece("Heart", 0.19, 0.46, 0, 0.7, 0.8, 0.8),
		piece("Tip", 0.97, 0.46, 0, 0.86, 0.6, 0.6),
		piece("Shoot", 0.16, 0.45, 0.79, 0.43, 0.43, 0.78),
	}, {
		cut(
			"Trim the crown",
			{ { -0.82, 0.48, -0.45 }, { -0.82, 0.9, 0 }, { -0.82, 0.48, 0.45 } },
			{ Crown = { -0.18, 0, -0.13 } }
		),
		cut(
			"Snip the shoot",
			{ { -0.09, 0.49, 0.39 }, { 0.14, 0.64, 0.39 }, { 0.39, 0.49, 0.39 } },
			{ Shoot = { 0.15, 0, 0.29 } }
		),
		cut(
			"Slice the shoulder",
			{ { -0.16, 0.48, -0.46 }, { -0.16, 0.92, 0 }, { -0.16, 0.48, 0.46 } },
			{ Shoulder = { -0.13, 0, 0 }, Crown = { -0.08, 0, 0 } }
		),
		cut(
			"Cut off the tip",
			{ { 0.54, 0.46, 0.4 }, { 0.54, 0.86, 0 }, { 0.54, 0.46, -0.4 } },
			{ Tip = { 0.18, 0, 0.04 } }
		),
	}),
	RainwillowBark = set("Common", 13, {
		piece("UpperLeft", -0.91, 0.19, -0.34, 0.98, 0.32, 0.68),
		piece("UpperRight", 0.49, 0.19, -0.34, 1.82, 0.32, 0.68),
		piece("LowerLeft", -0.49, 0.19, 0.34, 1.82, 0.32, 0.68),
		piece("LowerRight", 0.91, 0.19, 0.34, 0.98, 0.32, 0.68),
	}, {
		cut("Split along the grain", { { -1.4, 0.35, 0 }, { 0, 0.35, 0 }, { 1.4, 0.35, 0 } }, {
			UpperLeft = { 0, 0, -0.14 },
			UpperRight = { 0, 0, -0.14 },
			LowerLeft = { 0, 0, 0.14 },
			LowerRight = {
				0,
				0,
				0.14,
			},
		}),
		cut(
			"Trim the upper strip",
			{ { -0.42, 0.28, -0.82 }, { -0.42, 0.36, -0.48 }, { -0.42, 0.36, -0.14 } },
			{ UpperLeft = { -0.18, 0, 0 } }
		),
		cut(
			"Trim the lower strip",
			{ { 0.42, 0.36, 0.14 }, { 0.42, 0.36, 0.48 }, { 0.42, 0.28, 0.82 } },
			{ LowerRight = { 0.18, 0, 0 } }
		),
	}),
}
