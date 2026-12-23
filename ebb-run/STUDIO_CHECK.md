# Play-check in Studio

For a person, or a Claude running on the computer that has Roblox Studio open with its MCP server connected.

0. Look first: town facing the sea at spawn, sand and hills are terrain, no gaps at the edges, sea and foam move smoothly.
1. Open `EbbRun.rbxlx` (or `rojo build -o EbbRun.rbxlx`), press Play, watch Output for errors.
2. One round: bell rings, sea drains, walk down the ramp, take loot and the egg, reach the dock, craft at the forge.
3. Stay out once: the returning tide should send you to the spawn and take what you carried.
4. Two players (Test > Clients and Servers): loot taken by one disappears for both.
5. Try a phone size in the device emulator: buttons must not cover the movement controls.
6. After publishing with API access on: rejoin and check your items and helpers are still there.

Never run in Studio yet. Known gap: a quick rejoin on a different server can lose that session's progress
(a session lock such as ProfileStore fixes it; do this before a public release).
