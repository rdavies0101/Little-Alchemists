# Little Alchemists — Central Hub V2: Tall Crystal Tower & Sunken Arena

Revision of the actual V1 mesh source, preserving the 58-stud diameter, six arches, purple dome, palette, master cauldron and separate animated crystal parts. The two requested changes are implemented in geometry, not just the concept art.

## Dimensions (studs)
- Outer diameter: 58. Local ground datum Y=0; outer walkway surface Y=0.12.
- Crystal tip: Y=71.2 (previously 55.2); taller two-storey timber tower with a second row of windows. Crown raised 16 studs; rotation and floating unchanged.
- Pit floor: Y=-2.88, exactly 3 studs below the walkway, diameter 30. Six stairs aligned to the portals at 30+60n degrees; five 0.6-stud risers, 0.8-stud treads, 8-stud width. Dais and pot lowered together by 3 studs.
- Foundation bounds: X/Z ±29, Y=-4.4 to +0.12. Total mesh bounding height 75.6 studs including below-ground foundation. 31 named mesh groups, 22,048 triangles.

## Studio installation
1. Back up your place. Import LA_CentralHub.glb as a model via 3D Import. Retain named meshes and embedded palette. The two split GLBs are alternatives, not additional copies. Scale the full model uniformly so Foundation measures 58 studs across. Maintain upright Y axis and original rotation.
2. Position the outer walkway to meet the existing central town floor (nominal town datum Y=12). Keep all six camps and dispensers. **Clear the existing ground, baseplate, or terrain below the central 30-stud-diameter pit down to at least local Y=-4.4.** Do this manually, preferably using modular plaza geometry; the installer never deletes existing terrain. Otherwise an old ground surface will fill the pit even though this mesh has a real opening.
3. Select the new Model, paste SetupHub_CommandBar.lua into Studio's edit-mode Command Bar. It verifies dimensions and names, assigns simplified collision and six approach markers, and sets up lights and beacon. Use this V2 setup rather than the V1 solid floor collider. Do not keep the old model's colliders or duplicate the hub.
4. Use HubAnimation.client.lua as a LocalScript in StarterPlayerScripts. The model must be named LA_CentralHub. The crown, rings and shards animate separately; the script is unchanged and reads their initial positions. If you already installed it, replace or reuse it, not both. For StreamingEnabled, verify the hub remains loaded and consider a persistent model. Test visibility from all districts.
5. In Play, test all six stairs, walk around the pot, inspect entry clearances and verify no terrain fills the pit. The invisible ring collision uses 72 overlapping boxes and the stairs use 30 blocks; inspect on mobile and tune if needed. The dome is not a playable roof. This is an architectural asset only, not the Grand Brew gameplay implementation.

## Contents
Complete GLB, optional static and animated GLBs (common origin), original mesh-generation Python source, palette, setup and animation scripts, mesh statistics and four actual geometry previews. Source model is original; no third-party asset meshes included.

## Validation
All GLBs reloaded in trimesh; complete geometry has 31 groups and 22,048 triangles, finite vertices and expected bounding box; upper foundation triangles checked to remain outside the pit. Renders are software previews, not Studio screenshots; lighting, physics, stairs, streaming, and animations are not live-tested. Pit depth, new height and step dimensions are design choices for this pass. Existing camps and gameplay not modified.
