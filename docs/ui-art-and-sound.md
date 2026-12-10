# UI art and sound ids

The brewing screens draw their art from two tables. Until an id is filled in,
that piece keeps the plain flat look (or stays silent), so nothing breaks while
art is still being made.

## Images: `src/shared/Ui/UiArt.luau`

1. Upload the PNGs from `art/ui/` in Studio (Asset Manager, bulk import). Use
   the image id that works in `ImageLabel.Image`, not a decal id.
2. Paste each id into the entry with the same name as the file, for example
   `Panel_Leather = art("rbxassetid://1234567890", Rect.new(42, 42, 470, 342)),`.
   The keys match `Image_Upload_Index.csv` in the UI Polish pack.
3. Ingredient and log icons are looked up through the `ingredients` and
   `fuels` tables, so filling `LA_Ing_Sunbloom` is enough.

What uses what:

| Art | Used for |
| --- | --- |
| `Panel_Leather` | Cupboard and woodpile trays, meters, recipe picker, leave confirm, prep bar, steeping gauge |
| `Button_Secondary_*` | Every normal button (pressed and disabled states swap automatically) |
| `Button_Primary_*` | Chop and Stay |
| `Card_Default` / `Card_Selected` / `LA_Card_Done` | Recipe step cards (locked / active / done) |
| `LA_Progress_Track`, `LA_Progress_Fill` | Recipe progress and prep bar (fill is tinted in code) |
| `LA_Gauge_Track`, `LA_Gauge_Heat`, `LA_Gauge_Stir` | Heat and stir meters |
| `LA_Ing_*` | Recipe cards and cupboard tiles |
| `LA_Wood_Kindling` / `LA_Wood_SplitLog` / `LA_Wood_BigLog` | Woodpile tiles |
| `Glyph_Close` | Tray close buttons |
| `LA_Chop_Board`, `LA_Chop_Cleaver`, `LA_Chop_NoteRound`, `LA_Chop_HitGlow` | Chopping lane |
| `LA_Grade_Perfect` / `Great` / `Good` / `Miss` | Chop grade pop-ups (text until uploaded) |
| `LA_Crush_Mortar`, `LA_Crush_Pestle`, `LA_Crush_RibbonDot`, `LA_Crush_FinishMarker` | Crushing pad |
| `Steam_Wisp_1` | Cauldron steam particles |

Not used yet (ready for later steps): rarity frames, prep overlays, gilded
overlay, category icons, gauge needle/bracket/arrows, steep jar and bands,
toasts, tutorial hands, bottles, effect icons, quality meter, star burst,
combo backing, count badge, Pack 03 cauldron and potion layers.

## Sounds: `src/shared/Ui/UiSounds.luau`

Upload the WAVs from `art/sound/` and paste each id into the cue with the same
name (`LA_SFX_ChopHit1.wav` -> `ChopHit1`). Cues with a `haptic` also vibrate phones that support
it, even before the sound exists. Players can turn Sound and Buzz off with the
toggles at the top right of the brewing screen (for the session only, for now).
