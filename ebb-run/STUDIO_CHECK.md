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
- About 4,200 parts plus 195 sculpted pieces (roughly 380,000 triangles). Measure frame rate on a phone before adding more.

## Play-test log (Studio 0.751, one player, unpublished place)
This run was on the old block-out, before Saltmere Harbour and the new interface. The rules are the same, but
repeat steps 0 to 5 on the new build, above all the phone layout.

Checked and working: Play starts with no errors from Ebb Run (only "saving is off", expected unpublished);
one full round (bell, drain, ramp, loot by prompt, egg, dock banks the haul, egg hatches a helper that follows you);
crafting by clicking a forge button; staying out through the returning tide (teleported to spawn, carried items
lost, banked items and crafted items kept).
Fixed: on the smallest phone preset (iPhone 7, 667x375) the bag panel covered the movement thumbstick; the panel
is now shorter with smaller text on viewports under 500px high. The forge panel clears the jump button.
Not checked: step 4 (two players), step 6 (saving and rejoin; needs a published place), a real phone, frame rate,
sound. Pathing note for automated tests: walking in a straight line gets stuck on seabed rocks; use PathfindingService.

Known gap: a quick rejoin on a different server can lose that session's progress
(a session lock such as ProfileStore fixes it; do this before a public release).
