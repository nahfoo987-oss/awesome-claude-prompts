# Ebb Run Demo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable Roblox demo: the tide goes out, you grab salvage and an egg, get back, and forge an item carrying your name.

**Architecture:** Game rules are plain Luau modules with no Roblox calls, tested from the command line. Thin server and client scripts connect them to Roblox. Rojo builds one place file to open in Studio. The first version uses plain blocks; art replaces them later.

**Tech Stack:** Luau, Rojo, the standalone `luau` command for tests, DataStoreService for saves.

**Spec:** "The demo: Ebb Run" in https://claude.ai/artifact/DiGJ9uRQD5Q5TBKzqy3F91

## Global Constraints

- Everything lives in `ebb-run/`. No other file in the repository changes.
- In: one dock, one forge, 3 seabed layouts, 4 creatures, about 10 items, parties of 4, phone-friendly, saving.
- Out: combat, story, trading, AI villagers, breeding, anything sold.
- No Toolbox free models. Each mesh is at most 20,000 triangles.
- The server decides loot, tide and forging. A client only asks.
- Tide lengths (a starting choice, kept in one table): calm 20 s, bell 5 s, out 45 s, returning 15 s.

## Review Focus

- A player leaves mid-run: nothing is saved as banked, and no error.
- Saved data fails to load: the player can play, and the old save is never overwritten.
- Forge asked twice at once: materials are spent once.
- A pickup asked from far away or during calm: refused.
- A player joins mid-ebb or respawns: the client shows the current phase.

---

### Task 1: Tide cycle

**Files:** Create `ebb-run/src/shared/Tide.luau`, `ebb-run/tests/tide.spec.luau`

**Interfaces:** Produces `Tide.DURATIONS`, `Tide.at(t: number) -> {phase: "calm"|"bell"|"out"|"returning", remaining: number, ebb: number, layout: 1|2|3}`

- [ ] **Step 1:** Test: `at(0).phase=="calm"`, `at(20).phase=="bell"`, `at(25).phase=="out"`, `at(70).phase=="returning"`, `at(85).ebb==2`, `at(85).layout==2`, `at(255).layout==1`.
- [ ] **Step 2:** Run `luau tests/tide.spec.luau` from `ebb-run/`. Expected: fails, module missing.
- [ ] **Step 3:** Implement `at` as a pure function of elapsed seconds, so late joiners agree.
- [ ] **Step 4:** Run the test. Expected: PASS. Commit.

### Task 2: Run inventory and banking

**Files:** Create `ebb-run/src/shared/Run.luau`, `ebb-run/tests/run.spec.luau`

**Interfaces:** Produces `Run.new() -> {carried: {[string]: number}, banked: {[string]: number}}`, `Run.pickup(run, itemId: string, phase: string, distance: number) -> boolean`, `Run.bank(run)`, `Run.wash(run)`

- [ ] **Step 1:** Test: pickup succeeds in "out" and "returning" at distance 10; fails in "calm" and at distance 11; `bank` moves carried to banked; `wash` empties carried and leaves banked.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it. Expected: PASS. Commit.

### Task 3: Forge and maker's marks

**Files:** Create `ebb-run/src/shared/Forge.luau`, `ebb-run/src/shared/Items.luau`, `ebb-run/tests/forge.spec.luau`

**Interfaces:** Consumes `run.banked`. Produces `Items.materials` (6 ids), `Items.recipes` (4 recipes), `Forge.craft(banked, recipeId: string, makerId: number, makerName: string, time: number) -> (item?: {recipe: string, makerId: number, maker: string, madeAt: number}, err?: "unknown"|"missing")`

- [ ] **Step 1:** Test: an exact amount crafts one item with the maker's name and leaves zero; a second call returns "missing" and changes nothing; an unknown recipe returns "unknown".
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement: check every cost before spending any.
- [ ] **Step 4:** Run it. Expected: PASS. Commit.

### Task 4: Eggs and creatures

**Files:** Create `ebb-run/src/shared/Creatures.luau`, `ebb-run/tests/creatures.spec.luau`

**Interfaces:** Produces `Creatures.list` (4 ids), `Creatures.hatch(owned: {[string]: boolean}, roll: number) -> string?` (roll in [0,1); only unowned; nil when all owned), `Creatures.nearest(from: {x: number, z: number}, loot: {{x: number, z: number}}) -> number?`

- [ ] **Step 1:** Test: four hatches give four different ids, the fifth gives nil; `nearest` returns the closest index and nil for no loot.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement. Eggs are found, never sold.
- [ ] **Step 4:** Run it. Expected: PASS. Commit.

### Task 5: Saving

**Files:** Create `ebb-run/src/shared/Profile.luau`, `ebb-run/tests/profile.spec.luau`

**Interfaces:** Produces `Profile.blank()`, `Profile.load(store, userId) -> (profile, canSave: boolean)`, `Profile.save(store, userId, profile, canSave) -> boolean`, where `store` has `GetAsync(key)` and `SetAsync(key, value)`

- [ ] **Step 1:** Test with a fake store: round trip keeps banked, items and creatures; a failing `GetAsync` gives `canSave == false` and `save` never calls `SetAsync`.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement with `pcall`.
- [ ] **Step 4:** Run it. Expected: PASS. Commit.

### Task 6: World and server

**Files:** Create `ebb-run/src/server/World.luau`, `ebb-run/src/server/Main.server.luau`, `ebb-run/default.project.json`, `ebb-run/README.md`

**Interfaces:** Consumes Tasks 1 to 5. Produces remotes `Craft(recipeId)` and `State` (server to client: tide, carried, banked, items, creatures).

- [ ] **Step 1:** `World` builds the dock, forge, 3 layouts and moving water from parts. `Main` runs the tide, uses proximity prompts for pickups, banks on the dock, washes anyone on the flat when the tide is back, and loads and saves profiles.
- [ ] **Step 2:** Run `rojo build -o EbbRun.rbxlx`. Expected: the file is written.
- [ ] **Step 3:** Commit. README says how to open and play it in Studio.

### Task 7: Screens

**Files:** Create `ebb-run/src/client/Hud.client.luau`

**Interfaces:** Consumes `State` and `Craft`.

- [ ] **Step 1:** Show tide phase and countdown, carried and banked counts, forge recipes, and each item's maker. Buttons at least 44 px; scale layout.
- [ ] **Step 2:** Rebuild. Expected: success.
- [ ] **Step 3:** Commit.

### Task 8: Play check in Studio (needs a person)

- [ ] **Step 1:** Open `EbbRun.rbxlx`, press Play: finish one ebb, forge one item, rejoin in a published test place and confirm it is still there.
- [ ] **Step 2:** Report anything wrong. Scripts cannot be play-tested without Studio.

Art, sound, party bonus and the creature journal follow in a second plan once the loop is fun in blocks.
