# Art pass: make Ebb Run look like a finished game

For the Claude on the computer with Roblox Studio (MCP connected). The owner rejected the block-out. Rebuild the look
completely; keep the working rules and scripts. This file is the shared design bible: every agent works from it.

## Target
Direction: **Saltmere Harbour**, chosen by the owner: `art/concepts/2_saltmere_harbour.jpg`.

**Already built in code (23 Dec 2026), start from it, do not restart:** `Kit.luau` (houses, windows, roofs, plants),
`Town.luau` (quay, bell tower, forge, dock, homes, hills), `World.luau` (sky, three seabeds, finds), `Beasts.luau`
(four creatures), `Sea.client.luau` (moving sea, bell, light), new `Hud.client.luau`. `tools/preview.py` renders it
without Studio; see `art/build/`. It has never been seen in Studio. Your job is steps 0 to 2 below as a **polish**:
fix what looks wrong in Studio, tune light, terrain and water, measure speed (about 3,700 parts, about 60 lights),
then replace the pieces that need real meshes first: creatures, boats, plants, egg.

Also: `creatures.jpg` (four species) and `screen_mockup.jpg` (interface and how far real-time meshes should go).
These are AI-generated concept pictures, not screenshots. Match mood, shapes, colour and materials, not every detail.
Two known errors in them: in picture 2 the companion is just an otter (use our four species), and in the mockup the sea is in, not out.

**Maritime fantasy, handcrafted stylized realism.** Recognizable from one screenshot. Not a simulator, not generic
medieval, not a pile of mismatched packs. Plain low-poly blocks are not an art style.

| Thing | Rule |
|---|---|
| Colours | deep sea 1F4E5F, shallows 5FB3B3, wet sand 8C7A62, dry sand D9C29A, plaster EFE6D2, terracotta B8583C, driftwood 6E5A4B, moss 6F8A4E, lantern F2B441 |
| Materials | weathered timber, glazed ceramic, brass, stone, salt |
| Signature | a dark high-water line at the same height on every wall, post and stair |
| Light | warm town, cool sea; lantern gold only marks useful things |
| Feeling | peaceful, mysterious, sometimes unsettling |
| Screen | brass tide dial, small item strip, nothing else; no gradients, shop buttons or pop-ups; touch corners free |

## Use the Studio tools for this
From https://create.roblox.com/docs/studio/mcp (18 Dec 2026):
- `search_asset` + `insert_asset`: free Creator Store models, textures, audio.
- `generate_mesh`: textured mesh from words. `store_image` + `generate_procedural_model`: build from a concept picture.
- `generate_material`: plaster, terracotta, ceramic, wet sand, timber, in our colours.
- `screen_capture` after every step, at player eye height. Video for the tide moving.
- `start_stop_play`, `character_navigation`, `get_console_output`: check the game still works.
- `skill`, `http_get`: Roblox's own guidance on lighting, performance and devices.

## Other resources: what each is for
Check licence, last update and usefulness before adopting anything. Use what helps; do not install overlapping tools.

| Job | Use | Skip for now |
|---|---|---|
| Original meshes, rigs, animation | Blender with Blender MCP or Python (`art/directions.py` is an example) | Sverchok, unless a kit needs it |
| Town, ruins, props, plants | Quaternius (pages below say CC0), Kenney, Creator Store | random packs that clash |
| Textures and light | Poly Haven, ambientCG, Material Maker | photo-real textures as they come |
| Small meshes | Blender decimate, then Meshoptimizer if needed | |
| Sound | Creator Store audio, Freesound, OpenGameArt (check each licence) | |
| Human animation | Mixamo (check terms), `generate_animation` | |
| Interface study | Game UI Database, DREDGE, Sea of Thieves | copying any of them |
| Code | Rojo (in use), StyLua, Selene, Luau LSP; Fusion for the new interface; ProfileStore before public release | Matter, Jecs, Nevermore, Zap, Charm, Vide, React Lua, roblox-ts |
| Layout | hand-made seabeds | WaveFunctionCollapse, noise terrain, Recast, LDtk |

Quaternius packs that fit, CC0 on their page 23 Dec 2026: `piratekit` (71), `ultimatemodularruins` (90),
`stylizednaturemegakit` (116), `medievalvillagemegakit` (304), `cutefish` (52, background life only),
all at `https://quaternius.com/packs/<name>.html`. Repaint them to our palette and add the high-water line so they match.

Skills: look through what is installed and use those for art direction, Blender, colour, lighting, materials,
character design, interface, Roblox and sound. Do not install dozens blindly. If you use several agents, split by
place, creatures, interface and sound, plus one critic who compares each screenshot with the target. Only one edits
the open Studio place at a time.

## Must be our own work
Bell tower, forge, egg, four creatures, crafted items. Packs are for background pieces.
- **skimmer**: flat glider on stilt legs with terracotta sail fins; skims shallow water; spots far loot.
- **bellcrab**: crab wearing a verdigris bell; rocks and wrecks; rings when the tide turns.
- **lampfin**: tall upright fish with a lantern fin; dark places; lights hidden things.
- **mudpup**: chubby mud salamander with coral gills and moss; soft sand; digs.
The special helper abilities above are ideas for later. In this pass give looks, idle and movement only.

## Order. Stop where it says stop
0. Save a "before" screenshot. Finish or stop any running play-test first and commit its fixes.
1. Light, sky, air haze, terrain sand and rock, water with foam that still drains and returns.
2. **One finished corner**: bell tower, forge, one house, dock with high-water line, a patch of seabed with
   tide pools. Take three eye-level screenshots beside the concept picture. Have a critic list what still looks
   cheap, fix it, repeat until the list is short. **STOP. Show the owner.**
3. After a yes: gathering square, three recognizable buildings, clear views to the sea, three designed seabeds.
4. The Ebb as an event: bell, birds scatter, water pulls back, wet sand shines, new sounds; return is seen and heard early.
5. Creatures, egg and hatching; forge with sparks, hammer and maker's mark; the new interface; sound.

## Do not break
- Creator Store models can hide harmful scripts. Delete every Script, LocalScript and ModuleScript inside anything
  inserted, and check before saving.
- Record every outside asset in `assets/SOURCES.md`: name, link, author, licence.
- Meshes at most 20,000 triangles; reuse meshes; check speed with a phone preset.
- `World.build()` still returns `water`, `bell`, `forge`, `dock`. Do not change `Tide`, `Run`, `Forge` or `Profile` rules.
- The place is built by Rojo: save art as `.rbxm` under `assets/`, map it in `default.project.json`, clone it from
  `World.luau`. Work left only in the open place gets lost.
- Run `tests/`, commit and push after each step. Say plainly what you did not do or test.
- Not now: shops, combat, trading, breeding, AI villagers, bigger maps.

## Update: creatures, houses and sound (second pass)
- `art/sculpt.py` sculpts and paints the creatures and egg. Change a shape there and run it; do not edit `Sculpts` by hand.
- `src/client/Beasts.client.luau` draws and animates them. `src/shared/Beasts.luau` is only the fallback.
- `src/shared/Kit.luau` builds the houses. `open = true` gives a house a door, rooms and furniture.
- `src/shared/Sounds.luau` lists every sound: free Creator Store audio by Pro Sound Effects and APM Music.
- Boats and plants are sculpted too. `Kit.place` leaves a marker, `src/client/Scenery.client.luau` draws, sways and floats
  them, and `Kit.simple` holds the plain versions used when meshes are not allowed. `src/shared/Meshes.luau` builds all meshes.
- The six finds and the wreck are sculpted (`driftwood` ... `wreck` in `art/sculpt.py`). A piece's name picks its material:
  `metal`, `gem` (glass), `glow` and `runes` (neon), anything else is painted. The wreck's hidden walls are in
  `World.luau` (`wreck`) and follow the same curves: change both together.
- The temple, the guardian and his hand are sculpted too. Their hidden walls are `temple` and `guardian` in `World.luau`.
  To check hidden walls against the art: `HIDDEN=1 python tools/preview.py <luau> out.png 2 beam`.
- The forge (`hearth`, `anvil`, `smithy`, `shellsign`) and the rocks (`rocka` to `rockc`, `craga`, `cragb`, `seaarch`) are
  sculpted. Rocks are drawn one stud in radius and scaled where they stand; a hidden ball does the bumping. More pieces with
  one job: `ember` and `flame` (neon); `Scenery.client.luau` makes the flame leap.
- Not redone yet: the big headlands and hills are still smooth terrain.
