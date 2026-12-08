--!strict
-- Quality is a 0-100 number on the server; players only ever see stars.
-- Bands come from Config.Brewing.QualityBands (highest first).

local Config = require(script.Parent.Parent.Config)

local QualityStars = {}

local MAX_STARS = 3

-- Stars earned for a quality (1 to 3).
function QualityStars.count(quality: number): number
	for _, band in Config.Brewing.QualityBands do
		if quality >= band.min then
			return band.stars
		end
	end
	return 1
end

-- "★★☆" style text for a quality.
function QualityStars.text(quality: number): string
	local n = math.clamp(QualityStars.count(quality), 0, MAX_STARS)
	return string.rep("★", n) .. string.rep("☆", MAX_STARS - n)
end

-- What a customer asks for, as stars ("Any quality" when they don't mind).
function QualityStars.wish(minQuality: number): string
	if minQuality <= 0 then
		return "Any quality"
	end
	return `{QualityStars.text(minQuality)} or better`
end

return QualityStars
