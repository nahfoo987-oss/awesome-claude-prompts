# Play-check in Studio

For a person, or a Claude running on the computer that has Roblox Studio open with its MCP server connected.

0. Look first: town facing the sea at spawn, sand and hills are terrain, no gaps at the edges, sea and foam move smoothly.
1. Open `EbbRun.rbxlx` (or `rojo build -o EbbRun.rbxlx`), press Play, watch Output for errors.
2. One round: bell rings, sea drains, walk down the ramp, take loot and the egg, reach the dock, craft at the forge.
3. Stay out once: the returning tide should send you to the spawn and take what you carried.
4. Two players (Test > Clients and Servers): loot taken by one disappears for both.
5. Try a phone size in the device emulator: buttons must not cover the movement controls.
6. After publishing with API access on: rejoin and check your items and helpers are still there.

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
