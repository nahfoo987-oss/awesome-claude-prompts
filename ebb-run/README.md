# Ebb Run

The first playable version of Tidemark's demo, set in Saltmere Harbour. The town is built by code from Roblox parts and terrain.
Preview pictures are in `art/build/`; they are Blender renders of the same code, not Studio screenshots.

Design documents for the wider world are in [docs/tidemark](../docs/tidemark/README.md).

## Play it
1. Install Roblox Studio.
2. Get `EbbRun.rbxlx` (or build it: `rojo build -o EbbRun.rbxlx` in this folder).
3. Open it in Studio and press **Play**.

## The loop
The bell rings, the sea drains, take what glows on the seabed, then run up the ramp to the dock before the tide returns.
Eggs brought home hatch helpers that point to loot. Craft at the forge (open shed with the fire, right of the square) to make items carrying your name.

## Saving and parties
Saving needs a published place with *Game Settings > Security > Enable Studio Access to API Services* on.
Set the maximum players to 4 in the experience settings.

## Tests
`luau tests/<name>.spec.luau` for each file in `tests/`.

## Preview without Studio
`python tools/preview.py <luau> out.png 1 flat` (needs the `bpy` package). Views: flat, square, forge, dock, sea, high, landmark, beasts.
