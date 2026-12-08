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

## Checks

- Format: `stylua src`
- Lint: `selene src`

CI runs both, plus a `rojo build`, on every push to `main` and every pull request.

## Test place

Every merge to `main` is built and published to a private Roblox test place, so
it can be played from the Roblox app on a phone. Setup (API key and GitHub
secrets): [docs/test-place-publishing.md](docs/test-place-publishing.md).
