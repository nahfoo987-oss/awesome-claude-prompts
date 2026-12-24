# Play-check in Studio

For a person, or a Claude running on the computer that has Roblox Studio open with its MCP server connected.

0. Look first: town facing the sea at spawn, sand and hills are terrain, no gaps at the edges, sea and foam move smoothly.
1. Open `EbbRun.rbxlx` (or `rojo build -o EbbRun.rbxlx`), press Play, watch Output for errors.
2. One round: bell rings, sea drains, walk down the ramp, take loot and the egg, reach the dock, craft at the forge.
3. Stay out once: the returning tide should send you to the spawn and take what you carried.
4. Two players (Test > Clients and Servers): loot taken by one disappears for both.
5. Try a phone size in the device emulator: buttons must not cover the movement controls.
6. After publishing with API access on: rejoin and check your items and helpers are still there.

## New and not yet seen in Studio
- Creatures and the egg are sculpted meshes, built on each player's screen from `src/shared/Sculpts`. Output must not
  say "sculpted creatures are off". **Before publishing, turn on Experience Settings > Security > Allow Mesh / Image
  APIs**, or players get the old simple bodies. The longer-term fix is to import `assets/*.glb` and use those.
- Look at each creature up close: right way out, painted, feet on the ground, legs and tails moving. Four live in town
  (mudpup in the square, bellcrab by the forge, skimmer by the tower, lampfin on the west quay); more appear on the sand.
- Seven houses open: the four on the quay and three on the terrace. Try each door, sit on a stool, climb the ladder,
  step onto a balcony. Check the camera is comfortable indoors.
- Sounds: sea, gulls, wind, guitar, forge fire, bell, water leaving and returning, pickup, banking, anvil, hatching,
  door, creature calls. Nobody has listened to them in the game yet; set levels in `src/shared/Sounds.luau`.
- Boats: four along the quay. They should rest tilted on the sand, lift and level when the sea arrives, then rock. No water
  should show inside the hull. You should be able to stand in one.
- Plants: trees, bushes, hanging flowers, window boxes, wall weed, kelp and coral. Nearby ones sway. Coral should be pink,
  orange or gold; if it is all white, the tint is not reaching the mesh.
- Finds: driftwood bundle, brass gears, glass crystals, rope coil with a red float, sea snail, tidestone with violet
  runes that glow. They should sit on the sand and vanish when taken.
- The wreck (first tide of every three): walk in through the torn side, up the fallen boards and onto the stern deck, where
  a tidestone waits. Check nothing invisible blocks the breach, the hull stops you elsewhere, and the lantern glows.
- The temple (second tide): run up the fallen column, turn along the beam, take the tidestone at the far end.
- The guardian (third tide): walk up his arm into the palm for the tidestone. His eyes glow sea-green.
- All sculpted shapes load when a player joins. Watch how long that takes and how much memory it uses on a phone.
- The forge: copper scallop hood, fire that moves, sparks, anvil, bellows, tub, bench and tools. The crafting panel should
  still open near it, and the fire sound should come from it. You should bump into the hearth, anvil and bench, not walk through.
- Rocks on the sand, crags down both sides, a sea arch far out. You should bump into them about where they look solid.
- About 4,200 parts plus 278 sculpted pieces (roughly 480,000 to 500,000 triangles, a quarter more than before the rocks). If a phone
  struggles, remove crags first (`for i = 0, 11` in `World.luau`). Measure frame rate on a phone before adding more.

## Play-test log (Studio 0.751, one player, unpublished place)

### Saltmere Harbour build, commit 5f4fac4 (creatures, houses, sound, new interface)
Checked and working: Play starts with no errors from Ebb Run (only "saving is off", expected unpublished); one full
round (ebb, ramp, loot by prompt, egg, dock banks the haul, egg hatches a helper that follows you); crafting by
clicking a forge button (the panel scrolls: on a 428px-high viewport the fourth recipe is below the fold until you
scroll); staying out through the returning tide (teleported to spawn, carried items lost, banked and crafted items
kept); phone layout on the iPhone 7 preset (667x375): nothing overlaps the thumbstick or jump button, forge panel
clears jump by 7px; Heartbeat held 60 fps in Studio on desktop with about 7,000 instances.
Not checked on this build: step 4 (two players), step 6 (saving and rejoin; needs a published place), doors and
house interiors, hearing any of the sound, a real phone or phone frame rate (Studio's 60 fps says nothing about a
phone), anything added after 5f4fac4 (boats, plants, the wreck and finds).
Testing note: walking in a straight line gets stuck on seabed rocks; use PathfindingService in automated runs.

### Old block-out (commit 6099e9c)
Same loop passed. Found and fixed one bug, since removed with the old interface: the bag panel covered the
movement thumbstick on the smallest phone preset.

Known gap: a quick rejoin on a different server can lose that session's progress
(a session lock such as ProfileStore fixes it; do this before a public release).
