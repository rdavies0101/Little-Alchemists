--!strict
-- Types for selling potions to customers, shared by server and client.

local Types = require(script.Parent.Parent.Types)

-- One carried dose, as the satchel holds it (front = picked up first).
export type PotionItem = Types.PotionItem

-- A customer type from Config.Selling.Types.
export type CustomerType = {
	id: string,
	name: string,
	weight: number,
	patience: number,
	priceMultiplier: number,
	qualityWishes: { number },
	acceptsOtherPotions: boolean,
	otherPotionRate: number,
	ingredientChance: number,
	ingredientIds: { string },
	color: Color3,
	hat: Color3?,
}

-- What a customer asks for.
export type Request = { recipeId: string, minQuality: number }

-- Prices and limits from Config.Selling that the pure rules need.
export type PriceRules = {
	BasePrice: { [string]: number },
	QualityFloorFactor: number,
	BelowPreferenceRate: number,
	MaxGoldPerSale: number,
}

export type Match = "perfect" | "lowQuality" | "otherPotion"
export type Refusal = "wrongPotion" | "unknownPotion"

export type SaleOutcome = {
	accepted: boolean,
	refusal: Refusal?,
	match: Match?,
	gold: number,
	ingredientId: string?,
}

export type ToastTone = "good" | "bad" | "info"

-- Server -> client selling view (the satchel itself is drawn by the stock HUD).
export type SellView = {
	coins: number,
	front: PotionItem?, -- the potion the next sale would hand over
	ready: boolean, -- false until the player's saved data has loaded
}

return nil
