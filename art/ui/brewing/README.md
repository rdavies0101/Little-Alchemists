# Brewing UI art and sound

From Rob's UI Polish pack (`LittleAlchemists_UI_Polish_Pilot_v1.zip`, December
2026; a copy is in the project files under `ui-polish/`).

- `art/ui/brewing/`: 98 new sprites (ingredients, rarity, prep overlays, chop,
  crush, steep, gauges, bars, wood, toasts, tutorial hands, bottles, effects,
  grade words, quality meter, star burst). File name = key in `UiArt`.
- `art/ui/brewing-layers/`: Pack 03 brewing layers (steam, bubbles, potion glass...).
- `art/ui/foundations/`: Pack 01 foundations (panels, 3-state buttons, cards, sockets).
- `art/sound/`: the brewing sound pack, one WAV per cue (`LA_SFX_<Cue>.wav`).

Upload each file once in Studio (Asset Manager, bulk import) under the account
or group that owns the experience, then paste the id next to the matching key
in `src/shared/Ui/UiArt.luau` (images) or `src/shared/Ui/UiSounds.luau`
(sounds). Blank ids keep the flat look / silence, so ids can arrive a few at a
time. See `docs/ui-art-and-sound.md` for what each image is used on.
