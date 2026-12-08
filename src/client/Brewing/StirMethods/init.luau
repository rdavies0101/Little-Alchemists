--!strict
-- Swappable stir/grind input. Every method turns player input into "strokes"
-- (one stroke ~ a quarter turn of the spoon) and hands them to onStrokes; the
-- server caps how many strokes it accepts per second, so no method can be
-- faster than another by cheating. Add a method: new module + one line below
-- + its name in Config.Input.StirMethods.

export type Context = {
	focus: BasePart, -- world point the gesture is centred on (potion / mortar)
	layer: Frame, -- full-screen GUI layer the method may draw into
	onStrokes: (count: number) -> (),
	onSpin: (delta: number) -> (), -- cosmetic only (spoon/pestle follow the hand)
}

export type Method = {
	id: string,
	label: string,
	start: (Context) -> () -> (), -- returns a cleanup function
}

local StirMethods = {}

local registry: { [string]: Method } = {
	Circle = require(script.Circle) :: Method,
	Rhythm = require(script.Rhythm) :: Method,
}

function StirMethods.get(id: string): Method?
	return registry[id]
end

return StirMethods
