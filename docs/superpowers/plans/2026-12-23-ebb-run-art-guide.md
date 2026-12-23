# Ebb Run art guide (research notes, 2026-12-23)

Roblox's export settings, general specifications and polished-assets pages were read on 2026-12-23. Asset pack contents are from search results. Kenney's site refused the download from here, so get that pack in a browser.

## Pro habits
1. Lock one style board first: chunky low-poly, one palette, one light setup.
2. Greybox the map at stud scale, play it, then make art.
3. Build a modular kit: pieces that snap together (dock planks, posts, walls, roofs).
4. Share one trim sheet or palette texture across the kit; keep one-off details off it. [Roblox polished assets guide](https://create.roblox.com/docs/tutorials/curriculums/environmental-art/develop-polished-assets)
5. Spend effort on what players stare at: forge, egg, creatures, the returning wave.
6. Check every asset in Studio, on a phone, early.

## Blender to Roblox
- Model in Blender, export FBX or glTF.
- FBX: Path Mode = Copy with Embed Textures; Apply Scalings = FBX Unit Scale; Add Leaf Bones off; Bake Animation off unless animating. [Export settings](https://create.roblox.com/docs/art/modeling/export-requirements)
- Import scale is easy to get wrong, so import one test crate and measure it before making the kit.
- Blender runs here without a screen (`pip install bpy`, 5.3.1 imported successfully): models can be scripted, rendered to preview images and exported.

- Meshes: at most 20,000 triangles, watertight, no zero thickness. One animation per export. [Specifications](https://create.roblox.com/docs/art/modeling/specifications)
- Modular pieces need consistent pivots and sizes that divide by the smallest piece (5 studs in Roblox's sample kit).
- Textures: 1024x1024 at most; smaller is cheaper.

## Style test
`ebb-run/art/style_test.py` renders `style_dusk.png` and `style_bright.png`. It is a throwaway mood check rendered in Blender, not how Roblox will look.

## Made in Blender vs elsewhere
- Blender: models, UVs, creature rigs and animation, preview and thumbnail renders.
- Roblox Studio: lighting, water, particles, placement.
- Figma: screens and icons. Sound: separate licensed files.

## Starting assets (CC0; check the licence file in each download)
- [Kenney Pirate Kit](https://kenney.nl/assets/pirate-kit): boats, islands, about 70 models.
- [Quaternius](https://quaternius.com/): nature and pirate packs.
- [Poly Haven](https://polyhaven.com/): textures and skies.
- Recolour everything to our palette. Creatures, forge and egg are our own.

## Palette
Deep sea #1F4E5F, shallows #5FB3B3, wet sand #8C7A62, dry sand #D9C29A, plaster #EFE6D2, terracotta #B8583C, driftwood #6E5A4B, moss #6F8A4E, lantern #F2B441 (things you can use).

## How AI-using developers handle art (search summaries, mostly tool vendors and tutorials; unverified)
- Fix the style first: concept images or a style guide before any model.
- AI generates rough forms; a person cleans, reduces triangles and recolours in Blender. [Roblox jam write-up using Meshy](https://hackernoon.com/what-i-learned-shipping-30-ai-generated-game-assets-to-roblox-in-a-48-hour-game-jam-using-meshy)
- Claude can drive Blender through scripts: render, look, adjust, repeat. [Guide](https://www.strayspark.studio/blog/blender-mcp-ai-assisted-3d-modeling-step-by-step-2026)
- Our split: scripted Blender for buildings, props and terrain; Meshy (optional, spends credits) for creatures if ours look too simple.
