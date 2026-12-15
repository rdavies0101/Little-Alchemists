--!strict
-- The intro tour: a short list of cards, one idea each. Plain data so the
-- wording can be tuned (or a step added, e.g. the broom) without touching UI
-- code. Keep each body to two short lines: players read these on a phone.

export type Step = {
	id: string,
	title: string,
	body: string,
	icon: string, -- emoji shown big on the card (no art needed)
}

local IntroSteps: { Step } = {
	{
		id = "welcome",
		title = "Welcome, alchemist!",
		body = "You run a potion camp. Brew potions, then carry them out and sell them. First, a customer is waiting: follow the arrow and I will explain each step before it happens.",
		icon = "🧪",
	},
	{
		id = "brew",
		title = "1. Brew",
		body = "Pick ingredients from your cupboard, prepare them (chop, crush or steep), and add them to the cauldron. Switch the fire on first with the lever at the foot of the cauldron.",
		icon = "🔥",
	},
	{
		id = "stir",
		title = "2. Stir and watch the heat",
		body = "Stir at the right speed to make progress. Turn the heat dial on the cauldron screen to keep the heat in the gold; the target drifts as you brew. A faster, steadier brew earns more stars.",
		icon = "🥄",
	},
	{
		id = "collect",
		title = "3. Collect and load up",
		body = "Collect finished potions from the cauldron. At a dispenser, tap Load out to fill your satchel before you head out.",
		icon = "🎒",
	},
	{
		id = "sell",
		title = "4. Sell",
		body = "Customers ask for a potion effect. Walk up and tap Sell. Quick, high-star sales pay best. The delivery board has bigger orders around town.",
		icon = "💰",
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
