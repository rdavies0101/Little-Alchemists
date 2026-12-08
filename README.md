# Little Alchemists

A cosy, slightly fast-paced Roblox game: brew potions in your shop, then run
out into town to find customers and sell them. Built with [Rojo](https://rojo.space).

## Development

1. Install [Rokit](https://github.com/rojo-rbx/rokit), then install the pinned toolchain: `rokit install`
2. Install packages (once any are added to `wally.toml`): `wally install`
3. Start syncing: `rojo serve`
4. In Roblox Studio, connect with the Rojo plugin.

## Structure

- `src/shared` → ReplicatedStorage/Shared: types, config, pure utilities
- `src/server` → ServerScriptService/Server: authoritative game systems (`Systems/`)
- `src/client` → StarterPlayerScripts/Client: rendering, input, UI (`Controllers/`)

Each module in `Systems/` or `Controllers/` may export `init()` and `start()`.
The entry scripts call every `init()` first, then every `start()`.

All Luau files use `--!strict`.

## Brewing prototype (single camp)

Run `rojo serve`, connect from Studio and press Play. You claim a camp slot,
spawn inside it and the overhead brewing view starts.

1. Pick a recipe (1, 2 or 3 ingredients).
2. Light the fire: take a log from the woodpile (kindling, split or big log) to the
   cauldron. The first log lights it; logs burn gradually and the pot cools between.
3. Tap the cupboard prompt and pick the ingredient on the unlocked card.
4. Chop / grind it if the card says so (Chop button or Space; scrub side to side, or tap, to grind).
5. Bring it to the cauldron and stir (prompt on the cauldron) at the right speed: the
   brew only progresses while you stir, and the speed gauge tells you when you're too
   slow or too fast. Keep heat in range with more logs.
6. When the potion is done a bottle floats over the cauldron: collect it there, then
   choose the next brew. Wrong item in hand? Walk to the bin to drop it.

Stirring is swappable (top-right button): **Circle** (drag around the pot) or
**Tap** (tapping pace sets the speed). The Glowcap Elixir's last step asks for a
**figure of 8** (two loops, opposite ways); Tap works for it too. Grinding is a side-to-side
**scrub** (Config.Input.Scrub*). Chopping is a timing game: tap Chop while the marker is in the green zone (one count per sweep, a
mistimed tap locks chopping briefly; Config.Brewing Chop*). The station you need next glows
(Config.Brewing.StationGlow). You can't walk out of your camp except through the entrance, which
asks before abandoning a brew.
The **sand pile** (hold to scoop, carry it, hold at the cauldron to pour) cools the fire slowly;
the heat meter shows HEATING UP when a log will overshoot the band (Config.Brewing Sand*).
Par times are built from
`Config.Brewing` (BrewTimeScale, Par*). Methods live in `src/client/Brewing/StirMethods`.

Where things live:

- `src/shared/Config.luau` — day length, camp ring, brewing tuning, input, rate limits
- `src/shared/Brewing/` — ingredient, recipe and fuel (log) catalogs and the pure `BrewRules`
- `src/server/Systems/CampService.luau` — slot claim/release, camp spawning
- `src/server/Systems/BrewingService.luau` — server-owned brew state, validated remotes
- `src/server/Systems/InventoryService.luau` — session-only stock and potions
- `src/client/Controllers/BrewingController.luau` — HUD, camera, input
- `assets/` — camp arena + equipment and carry props (from the Pack01/02 builds)

## Checks

- Format: `stylua src`
- Lint: `selene src`

CI runs both, plus a `rojo build`, on every push to `main` and every pull request.

## Test place

Every merge to `main` is built and published to a private Roblox test place, so
it can be played from the Roblox app on a phone. Setup (API key and GitHub
secrets): [docs/test-place-publishing.md](docs/test-place-publishing.md).
