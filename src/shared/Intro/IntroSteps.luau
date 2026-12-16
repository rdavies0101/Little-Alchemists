--!strict
-- The intro tour: a short list of cards, one idea each. Plain data so the
-- wording can be tuned (or a step added, e.g. the broom) without touching UI
-- code. Keep each body to two short lines: players read these on a phone.

export type Step = {
	id: string,
	title: string,
	body: string, -- "{name}" is replaced by the player's display name
	icon: string, -- emoji shown big on the card (no art needed)
	granny: boolean?, -- show Granny's face beside the box (the opening message)
}

local IntroSteps: { Step } = {
	{
		id = "granny",
		title = "Granny",
		body = "Hi {name}, it's Granny. I am so pleased you opened your shop! I could really do with a healing potion, can you bring me one?",
		icon = "👵",
		granny = true,
	},
	{
		id = "brew",
		title = "1. Brew",
		body = "Tap your cauldron and pick a potion. Fetch ingredients from the cupboard, prepare them (chop, crush or steep), then drop them in the cauldron.",
		icon = "🧪",
	},
	{
		id = "stir",
		title = "2. Stir and watch the heat",
		body = "Stirring sets the heat. Stir at a steady pace and keep the heat dial in the gold zone. The target drifts as you brew, and steady brewing earns more stars.",
		icon = "🥄",
	},
	{
		id = "collect",
		title = "3. Collect and load up",
		body = "Tap the cauldron to bottle the finished potion. At a hub dispenser, tap Load out to fill your satchel before you head out.",
		icon = "🎒",
	},
	{
		id = "deliver",
		title = "4. Deliver",
		body = "Notice boards list who needs what. Tap Accept Order, head to that district and use Deliver request. Higher stars pay more.",
		icon = "📜",
	},
	{
		id = "grow",
		title = "5. Restock and grow",
		body = "Gather wild ingredients, or buy more at the wholesaler. Spend gold at the upgrade station for a bigger satchel and more.",
		icon = "🌿",
	},
	{
		id = "codex",
		title = "Need a reminder?",
		body = "Open your Codex (the book button, or press B) for recipes and ingredients. Tap the ? button any time to see this tour again.",
		icon = "📖",
	},
}

return table.freeze(IntroSteps)
