# Architecture

Rojo builds `ebb-run/` into the place. Nothing lives only in Studio.

| Folder | Runs on | Holds |
|---|---|---|
| `src/shared` | both | Rules and data. Pure Luau where possible, so `luau` can test it without Roblox |
| `src/shared/Sculpts` | client | Generated mesh data. Never edited by hand |
| `src/server` | server | `Main` (sessions, saving, remotes), `World` (sky, seabed), `Town`, `Doors`, `Buildings/` (one module each) |
| `src/client` | client | Screen, sea, sound, creature and scenery drawing |
| `art`, `tools` | your computer | Sculpting, previews, tests |

**Why rules are separate from Roblox services:** the tide, runs, crafting, hatching and saving decisions are plain functions that take
their inputs (store, time, random) as arguments. That is what makes them testable. Keep new rules the same way: a rule module never calls `game`.

**Trust:** clients send a request name and an id, nothing else. The server checks the type, the reach and the tide using its own positions.

**Saving:** `Profile` keeps a version number and refuses to write over a newer save. Known gap: two servers can hold the same player briefly after a quick
rejoin; the loser's progress is refused. See `DECISIONS.md` D-006.
