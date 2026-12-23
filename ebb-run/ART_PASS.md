# Art pass: make Ebb Run stop looking like blocks

For the Claude on the computer with Roblox Studio (MCP connected). The owner says the block-out looks bad. Fix that.

## Target
Art direction B, "Bell of the Drowned": `art/dir_drowned.png` (renderer `art/directions.py`), with brighter daylight
while the tide is in. Maritime fantasy, handcrafted stylized realism, readable from one screenshot.
Weathered stone, timber, brass, verdigris roofs, teal glow, warm windows, a visible high-water line on structures.

## Before building
1. Check which tools and skills you have. Use every one that helps (Blender, Roblox Studio, art direction,
   frontend design, game UI, research). Search for missing ones; read any third-party skill or repo before installing.
2. Look up current Roblox guidance on lighting, terrain water, SurfaceAppearance and mesh import.
3. Gather references (DREDGE, Sea of Thieves, A Short Hike, Arcane Odyssey, Deepwoken). Study, never copy.

## Order of work. Screenshot in Studio after each step and compare with the target
1. Atmosphere (biggest change, cheapest): Future lighting, Atmosphere, Bloom, ColorCorrection, SunRays, sky,
   terrain sand and rock, terrain water or a proper water surface with foam that still drains and returns.
2. One finished corner seen from the dock: bell ring, one house, forge, dock, a patch of seabed.
   STOP and show the owner. Continue only when they like it.
3. The rest of Saltmere, the three seabed layouts, loot, the egg, four creatures with distinct silhouettes.
4. Interface: small, nautical, readable on a phone. Sound: bell, ambience, returning water, with licences.

## Assets
- Sources: Roblox Creator Store free assets, Kenney, Quaternius, Poly Haven, ambientCG.
- Creator Store models can carry harmful scripts. Delete every Script, LocalScript and ModuleScript inside an
  inserted model, avoid anything with `require(<number>)`, and check before saving.
- Recolour to one palette. The bell, forge, egg and creatures are our own, made in Blender (install it if missing).
- Keep a list in `assets/SOURCES.md`: name, link, author, licence.
- Meshes: at most 20,000 triangles. If you cannot import a mesh yourself, export the FBX and give the owner exact clicks.

## Do not break
- `World.build()` still returns `water`, `bell`, `forge`, `dock`, and gameplay keeps working.
- The place is built from this folder by Rojo, so save art as `.rbxm` under `assets/`, map it in
  `default.project.json`, and have `World.luau` clone it. Work done only in the open place gets lost.
- Run the tests in `tests/`, play-test per `STUDIO_CHECK.md`, check frame rate with a phone preset.
- Commit and push on this branch after each step. Say what you could not do or test; never claim a check you did not run.
