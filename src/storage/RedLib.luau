local M = {}
function M.yv(px)
	return 426 + 7 * math.sin(px / 90) + 4 * math.sin(px / 37)
end
function M.gh(x, z)
	local px, py = x, -20 - z
	if py < 150 then
		return 16
	end
	local t = py - M.yv(px)
	local gap = false
	if
		(math.abs(px + 470) < 14 or math.abs(px) < 14 or math.abs(px - 470) < 14)
		and math.abs(t) < 22
	then
		gap = true
	end
	local lat = px * 0.866 + py * 0.5
	if math.abs(lat) < 14 and math.abs(t) < 22 then
		gap = true
	end
	local lat30 = px * 0.866 - py * 0.5
	if math.abs(lat30) < 14 and math.abs(t) < 22 then
		gap = true
	end
	if gap then
		return 16 + 24 * math.clamp((t + 22) / 44, 0, 1)
	end
	return 16 + 24 * math.clamp((t + 3) / 6, 0, 1)
end
return M
