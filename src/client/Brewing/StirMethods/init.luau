--!strict
-- Swappable stir/grind input. Every method turns player input into "strokes"
-- (1 / Config.Brewing.StrokesPerTurn of a turn). The server measures stirring
-- SPEED from those strokes and caps how many it accepts, so no method can beat
-- another by cheating.
--
-- Stir patterns: each recipe step names a pattern ("circle" today). A method
-- lists the patterns it can recognise; `patterns = nil` means it ignores the
-- pattern (an accessibility fallback such as Tap). Figure8 emits strokes only
-- while the finger follows two opposite loops. Grinding is separate: Scrub
-- (drag side to side) unless the player chose Tap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type Context = {
	focus: BasePart, -- world point the gesture is centred on (potion / mortar)
	layer: Frame, -- full-screen GUI layer the method may draw into
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (), -- cosmetic only (spoon follows the hand)
}

export type Method = {
	id: string,
	label: string,
	patterns: { Types.StirPattern }?,
	start: (Context) -> () -> (), -- returns a cleanup function
}

local StirMethods = {}

local registry: { [string]: Method } = {
	Circle = require(script.Circle) :: Method,
	Figure8 = require(script.Figure8) :: Method,
	Tap = require(script.Tap) :: Method,
}
-- Order searched when the player's own choice can't do a pattern. Tap last:
-- it can do anything but is the least skilful.
local order = { "Circle", "Figure8", "Tap" }
local Scrub = require(script.Scrub) :: Method

function StirMethods.get(id: string): Method?
	return registry[id]
end

local function supports(method: Method, pattern: Types.StirPattern): boolean
	return method.patterns == nil or table.find(method.patterns, pattern) ~= nil
end

-- The player's chosen method if it can do this pattern, otherwise the first
-- registered method that can.
function StirMethods.forPattern(preferredId: string, pattern: Types.StirPattern): Method?
	local preferred = registry[preferredId]
	if preferred and supports(preferred, pattern) then
		return preferred
	end
	for _, id in order do
		local method = registry[id]
		if supports(method, pattern) then
			return method
		end
	end
	return nil
end

-- Method for grinding at the mortar: Scrub, or Tap if that is the player's pick.
function StirMethods.forGrind(preferredId: string): Method
	if preferredId == "Tap" then
		return registry.Tap
	end
	return Scrub
end

return StirMethods
