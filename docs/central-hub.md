# Central hub tower

The hub tower in the middle of the camp ring comes from the art pack in
`art/central-hub/` (58 studs across, sunken pit 30 across and 3 deep, six
stairs, master cauldron, tall crystal tower). `server/Lib/CentralHub.luau`
builds it when the server starts:

- **Collision** is always the same simple invisible blocks (a ring of 72
  boxes for the walkway, the pit floor, 30 stair blocks, dais, cauldron and
  six pillars). The mesh never collides.
- **The look** is the real mesh when the game can get it, otherwise greybox
  blocks of the same shape. The server log says which it used, and the model's
  `Look` attribute is `Mesh` or `Greybox`.
- The ground, plaza and walk discs have the pit cut out of them at start-up.
- `client/Controllers/HubAnimationController.luau` turns and bobs the crystal,
  rings and shards.

The six stairs and arches face the six camp entrances. Dispensers, the test
customer ring and the hub customer spots sit in the lanes at radius 38, between
the hub's edge (29) and the camp entrances (48).

## Getting the real mesh in (one time)

Roblox needs the mesh uploaded as an asset; Rojo can't carry a .glb. Either
route gives an asset id for `Config.Map.CentralHub.ModelAssetId`. The asset must
belong to whoever owns the experience, or the game is not allowed to load it.

### Route A: GitHub Actions (no Studio)

1. Creator Hub > Open Cloud > API Keys > edit the key used for publishing.
   Add the **Assets API** with **asset:read** and **asset:write**. Save.
2. GitHub > Actions > **Upload hub model** > Run workflow. Enter your Roblox
   user id (the number in your profile's URL).
3. The run's summary shows the asset id. Put it in `ModelAssetId` (or ask
   Claude to) and merge.

### Route B: Studio

1. In any place, Home > Import 3D, pick `art/central-hub/LA_CentralHub.glb`,
   keep the default settings, Insert.
2. Right-click the new model > Save to Roblox. Copy the asset id from the
   Creator Hub page it opens and put it in `ModelAssetId`.

Don't run the pack's `SetupHub_CommandBar.lua`; the server does the same setup
(it is kept in `art/central-hub/original-scripts/` for reference only).

The loader scales the model so the Foundation is 58 across, so it doesn't
matter whether the importer used metres or studs.

## The Studio town

The place now holds a hand-built town (Workspace `LA_Town_V14`, with its own
`LA_CentralHub`). When that folder exists the server skips the generated
greybox town and only adds camp-slot outlines and dispenser pads round
`Config.Camps.HubCenter` (0, 18.15, -20), the plaza centre. A Rojo-built place
has no such town, so **publishing a build to the test place would replace it**:
the Publish workflow now only publishes when the repository variable
`PUBLISH_TEST_PLACE` is `true` (Settings > Secrets and variables > Actions >
Variables). Until the town lives in a place file the build can use, sync code
into the open place with Rojo in Studio instead.
