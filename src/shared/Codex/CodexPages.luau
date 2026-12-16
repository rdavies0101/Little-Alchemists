--!strict
-- Codex content: turns the shared catalogs (recipes, ingredients, fuel) and
-- the player's read-only snapshot into chapters of pages. Pure, no services,
-- so it can be unit tested and the client draws whatever it returns.
--
-- A page is laid out the same in the two-page spread (desktop/tablet) and the
-- single-page view (phones): the client just shows one or two at a time.

local Effects = require(script.Parent.Parent.Brewing.Effects)
local Ingredients = require(script.Parent.Parent.Brewing.Ingredients)
local Recipes = require(script.Parent.Parent.Brewing.Recipes)
local Types = require(script.Parent.Parent.Types)

-- What the server sends (CodexService). Stars, never raw quality numbers.
export type Snapshot = {
	learned: { [string]: boolean },
	receipt: string?,
	receiptId: string?,
	ready: boolean, -- saved data has loaded
	coins: number,
	brewed: number,
	stock: { [string]: number }, -- recipeId -> doses in this player's dispensers
	best: { [string]: number }, -- recipeId -> best stars brewed (1-3)
	satchel: number,
	capacity: number,
	requests: { Request }?, -- delivery requests (accepted first)
}

export type Request = {
	districtId: string,
	districtName: string,
	accepted: boolean,
	potionName: string,
	count: number,
	wish: string,
	message: string,
	customerRole: string?,
	customerHome: string?,
	rarityName: string,
	gold: number,
	xp: number,
	ingredientName: string?,
	ingredientCount: number,
	recipeName: string?,
}

export type Row = {
	label: string,
	value: string?,
	heading: boolean?, -- a small section heading instead of a label/value line
	color: Color3?, -- a colour dot before the label
}

export type Page = {
	skill: string?,
	districtId: string?, -- shows a "Show on map" button for this district
	title: string,
	recipeId: string?,
	subtitle: string?,
	color: Color3?, -- a colour swatch beside the title
	progress: { value: number, text: string }?, -- 0-1 bar under the subtitle
	rows: { Row },
	note: string?, -- small italic line at the bottom
}

export type Chapter = { id: string, title: string, pages: { Page } }

local CodexPages = {}

local MAX_STARS = 3
local PREP_WORDS: { [string]: string } =
	{ pluck = "plucked", infuse = "steeped", chop = "chopped", grind = "ground", crush = "crushed" }

function CodexPages.emptySnapshot(): Snapshot
	return {
		learned = {},
		ready = false,
		coins = 0,
		brewed = 0,
		stock = {},
		best = {},
		satchel = 0,
		capacity = 0,
	}
end

local function stars(n: number?): string
	if n == nil or n <= 0 then
		return "Not brewed yet"
	end
	local k = math.clamp(n, 1, MAX_STARS)
	return string.rep("★", k) .. string.rep("☆", MAX_STARS - k)
end

local function range(r: Types.Range, fmt: string): string
	return `{string.format(fmt, r[1])} to {string.format(fmt, r[2])}`
end

local function ingredientName(id: string): string
	local ing = Ingredients.byId[id]
	return if ing then ing.name else id
end

local function prepWord(prep: string?): string
	if prep == nil then
		return "whole"
	end
	return PREP_WORDS[prep] or prep
end

-- Newer recipe fields (effect/tier/colour) are read if a branch adds them.
local function recipeExtra(recipe: Types.Recipe): (string?, Color3?)
	local any = recipe :: any
	local effect = if typeof(any.effect) == "string" then any.effect else nil
	local color = if typeof(any.color) == "Color3" then any.color else nil
	return effect, color
end

local function alchemist(snap: Snapshot): Chapter
	local totalStock = 0
	for _, n in snap.stock do
		totalStock += n
	end
	local mastered = 0
	for _, recipe in Recipes.list do
		if (snap.best[recipe.id] or 0) >= MAX_STARS then
			mastered += 1
		end
	end
	local recipeCount = #Recipes.list
	local loading = if snap.ready then nil else "Fetching your notes…"

	local overview: Page = {
		title = "My Alchemist",
		subtitle = "Your notes so far",
		progress = {
			value = if recipeCount > 0 then mastered / recipeCount else 0,
			text = `{mastered} / {recipeCount} recipes mastered (★★★)`,
		},
		rows = {
			{ label = "Coins", value = tostring(snap.coins) },
			{ label = "Potions brewed", value = tostring(snap.brewed) },
			{ label = "Potions in your dispensers", value = tostring(totalStock) },
			{ label = "Satchel", value = `{snap.satchel} / {snap.capacity}` },
		},
		note = loading,
	}

	local potionRows: { Row } = {}
	for _, recipe in Recipes.list do
		local _, color = recipeExtra(recipe)
		table.insert(potionRows, {
			label = recipe.name,
			value = `{snap.stock[recipe.id] or 0} in stock`,
			color = color,
		})
		table.insert(potionRows, { label = "Best brew", value = stars(snap.best[recipe.id]) })
	end
	local potions: Page = {
		title = "Your potions",
		subtitle = "Only you can see your own stock.",
		rows = potionRows,
		note = loading,
	}
	return { id = "alchemist", title = "My Alchemist", pages = { overview, potions } }
end

local function requests(snap: Snapshot): Chapter
	local list = snap.requests or {}
	local pages: { Page } = {}
	local waiting: { Row } = {}
	local acceptedCount = 0
	for _, r in list do
		if r.accepted then
			acceptedCount += 1
			local who = r.customerRole or "Customer"
			local rows: { Row } = {
				{ label = "Customer", value = `{who} ({r.rarityName})` },
				{ label = "District", value = r.districtName },
				{ label = "Potion", value = `{r.count} x {r.potionName}` },
				{ label = "Quality", value = r.wish },
				{ label = "Reward", value = `{r.gold} gold, {r.xp} XP` },
			}
			if r.ingredientName and r.ingredientCount > 0 then
				table.insert(
					rows,
					{ label = "Bonus", value = `{r.ingredientCount} x {r.ingredientName}` }
				)
			end
			if r.recipeName then
				table.insert(rows, { label = "Teaches", value = r.recipeName })
			end
			if r.customerHome and r.customerHome ~= "" then
				table.insert(rows, { label = "Lives at", value = r.customerHome })
			end
			table.insert(pages, {
				title = r.districtName,
				subtitle = `To deliver: {r.count} x {r.potionName}`,
				districtId = r.districtId,
				rows = rows,
				note = `"{r.message}"`,
			})
		else
			table.insert(waiting, {
				label = r.districtName,
				value = `{r.count} x {r.potionName}`,
			})
		end
	end
	if #waiting > 0 then
		table.insert(waiting, 1, { heading = true, label = "Waiting on the notice board" })
	end
	local overview: Page = {
		title = "Delivery requests",
		subtitle = if acceptedCount > 0
			then "Accepted orders are on the next pages."
			else "No accepted orders yet.",
		rows = waiting,
		note = if snap.ready
			then "Use a notice board to accept an order, then deliver it to its district."
			else "Fetching your notes…",
	}
	table.insert(pages, 1, overview)
	return { id = "requests", title = "Requests", pages = pages }
end

local function recipes(snap: Snapshot): Chapter
	local pages: { Page } = {}
	for _, recipe in Recipes.list do
		local effect, color = recipeExtra(recipe)
		local rows: { Row } = {
			{ label = "Your best", value = stars(snap.best[recipe.id]) },
			{ label = "Rarity", value = Effects.rarityName(recipe.tier) },
			{ label = "Makes", value = `{recipe.batch} doses` },
			{ label = "Par time", value = `{recipe.parSeconds} s` },
		}
		if effect then
			table.insert(rows, 1, { label = "Effect", value = effect })
		end
		for i, s in recipe.steps do
			local ing = Ingredients.byId[s.ingredientId]
			table.insert(rows, {
				heading = true,
				label = `Step {i}: {ingredientName(s.ingredientId)}, {prepWord(s.prep)}`,
				color = if ing then ing.color else nil,
			})
			table.insert(rows, { label = "Heat", value = range(s.heat, "%d") })
			local pattern = if s.stirPattern == "figure8"
				then " (figure of eight)"
				elseif s.stirPattern == "oval" then " (oval)"
				elseif s.stirPattern == "reverse" then " (reverse each turn)"
				elseif s.stirPattern == "stir_zigzag" then " (zigzag sweep)"
				elseif s.stirPattern == "stir_spiral" then " (spiral in and out)"
				elseif s.stirPattern == "stir_half" then " (half-circle sweep)"
				elseif s.stirPattern == "stir_across" then " (half-circle and cross)"
				else ""
			table.insert(
				rows,
				{ label = `Stir{pattern}`, value = `{range(s.stir, "%.1f")} turns/s` }
			)
			table.insert(
				rows,
				{ label = "Hold it there", value = `{math.floor(s.duration + 0.5)} s` }
			)
		end
		local count = #recipe.steps
		table.insert(pages, {
			title = recipe.name,
			recipeId = recipe.id,
			subtitle = `{count} ingredient{if count == 1 then "" else "s"}`,
			color = color,
			rows = rows,
			note = "Brew at your camp's cauldron. Finish near par time for more stars.",
		})
	end
	return { id = "recipes", title = "Recipes", pages = pages }
end

local function ingredients(): Chapter
	local pages: { Page } = {}
	for _, ing in Ingredients.list do
		local rows: { Row } =
			{ { label = "Kind", value = ing.category }, { heading = true, label = "Used in" } }
		for _, recipe in Recipes.list do
			for i, s in recipe.steps do
				if s.ingredientId == ing.id then
					table.insert(
						rows,
						{ label = recipe.name, value = `step {i}, {prepWord(s.prep)}` }
					)
				end
			end
		end
		if #rows == 2 then
			table.insert(rows, { label = "No recipe yet" })
		end
		table.insert(pages, { title = ing.name, color = ing.color, rows = rows })
	end
	return { id = "ingredients", title = "Ingredients", pages = pages }
end

-- All chapters, in tab order.
function CodexPages.build(snap: Snapshot): { Chapter }
	local skills: Chapter = {
		id = "skills",
		title = "Skills",
		pages = {
			{ title = "Skill tree", skill = "Overview", rows = {} },
			{ title = "Alchemy", skill = "Alchemy", rows = {} },
			{ title = "Efficiency", skill = "Efficiency", rows = {} },
			{ title = "Merchant", skill = "Merchant", rows = {} },
		},
	}
	return { alchemist(snap), skills, requests(snap), recipes(snap), ingredients() }
end

return CodexPages
