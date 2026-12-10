# UI art and sound ids

The brewing screens draw their art from two tables. Until an id is filled in,
that piece keeps the plain flat look (or stays silent), so nothing breaks while
art is still being made.

## Images: `src/shared/Ui/UiArt.luau`

1. Upload the PNGs in Studio (Asset Manager, bulk import). Use the image id that
   works in `ImageLabel.Image`, not a decal id.
2. Paste each id next to the name that matches its file name, for example
   `Panel_Leather = art("rbxassetid://1234567890", PANEL),`.
3. Ingredient icons go in the `ingredients` table by ingredient id
   (`sunbloom = "rbxassetid://..."`).

What uses what:

| Art | Used for |
| --- | --- |
| `Panel_Leather` | Cupboard and woodpile trays, meters, recipe picker, leave confirm, prep bar, steeping gauge |
| `Button_Secondary_*` | Every normal button (pressed and disabled states swap automatically) |
| `Button_Primary_*` | Chop and Stay |
| `Card_Default` / `Card_Selected` / `Card_Done` | Recipe step cards (locked / active / done) |
| `Bar_Track`, `Bar_Fill` | Recipe progress, heat and stir meters, prep bar (fill is tinted in code) |
| `Glyph_Close` | Tray close buttons |
| `Chop_Board`, `Chop_Blade`, `Chop_Note` | Chopping lane |
| `Grade_Perfect` / `Great` / `Good` / `Miss` | Chop grade pop-ups (text until uploaded) |
| `Crush_Bowl`, `Crush_Pestle` | Crushing pad |
| `Log_Kindling` / `Log_Split` / `Log_Big` | Woodpile tiles |
| `Steam_Wisp_1` | Cauldron steam particles |

## Sounds: `src/shared/Ui/UiSounds.luau`

Paste a sound id into a cue's `id` to switch it on. Free Creator Store sounds
are fine as stand-ins. Cues with a `haptic` also vibrate phones that support
it, even before the sound exists. Players can turn Sound and Buzz off with the
toggles at the top right of the brewing screen (for the session only, for now).
