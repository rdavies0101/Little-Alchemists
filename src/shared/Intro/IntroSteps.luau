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
		body = "You are an alchemist, brewing potions to serve the people of this town.",
		icon = "🧪",
	},
	{
		id = "brew",
		title = "1. Brew",
		body = "Pick ingredients from your cupboard, prepare them (chop, crush or steep), and add them to the cauldron. No fire needed to start: add your ingredient, then stir.",
		icon = "🔥",
	},
	{
		id = "stir",
		title = "2. Stir and watch the heat",
		body = "Stir at the right speed to make progress. When stirring starts, set the temperature with the heat dial on the cauldron screen and keep the heat in the gold; the target drifts as you brew. A faster, steadier brew earns more stars.",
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
