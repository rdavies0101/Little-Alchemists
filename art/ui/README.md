# Codex art

Source PNGs for the Codex, from Rob's UI restoration packs (December 2026):

- `codex/`: Pack 02, the open book. 20 layers on a shared 1600 x 960 canvas.
- `foundations/`: the Pack 01 pieces the Codex uses (parchment panel for the
  phone page, tabs, round button, close glyph, divider).

The full packs (Pack 01-03, 08, 09 with previews, sources and the old Studio
modules) are kept in the project files under `ui-restoration/`, not here.

## Getting them into the game

Rojo cannot ship images, so each PNG has to be uploaded to Roblox once as an
image (under the account or group that owns the experience). Then paste each
numeric image id into `src/shared/Codex/CodexArt.luau`, in the entry with the
same name as the file.

- Use the image id that works in `ImageLabel.Image`, not a decal id.
- The book layers are all-or-nothing: the book art only switches on when every
  layer in `CodexArt.book` has an id. Until then the Codex draws the same layout
  with plain coloured frames.
- Each Pack 01 skin switches on by itself as soon as its id is filled.
- Do not upload the preview images as backgrounds.
