# The Ebb pack: a tested inventory

Waiting for the owner's decision. Not merged.

Independent reviewer: **pass**

I would ship this. I read the module, spec and document against Main.server.luau, Run, Profile, Forge, Creatures, World and the client scripts. I ran nothing myself; the runner reports specs and types passed.

- Atomicity: add, remove, drop, deposit and spend validate everything before changing anything. Deposit and spend are all-or-nothing.
- Bad input: unknown ids, wrong types, zero, negative, fractional, NaN and huge amounts have defined answers and are tested.
- Saved data: today's bare bags and whole profiles load without loss. Records that lost their storage are refused, and repairs only ever lower a count.
- Conservation: the random test runs 200 rounds of 300 steps, checks in == out + held after every step, and checks that refused requests change nothing.
- Satchel: the decision (one extra slot, once) is made and explained.
- Document: it names the real functions to change, and its account of current behaviour matches the code. Only the three listed files are added.

The findings are small gaps in the adoption notes and spec. None is a defect in how the module behaves within the planned use.

- **minor**: ebb-run/docs/gameplay/ebb-architecture.md:55 and :58: the steps read and write `profile.inventoryVersion` in Main.server.luau, which is --!strict. Profile.load returns the inferred type of Profile.blank() (Profile.luau:9), which has only version, banked, items and creatures. Strict checking should reject the new field (I did not run this). The steps should say to add an optional `inventoryVersion: number?` to the profile type, left nil in blank(), or to cast.
- **minor**: ebb-run/docs/gameplay/ebb-architecture.md:66-67: the new Drop request misses a client effect. Sound.client.luau:87-89 plays "washed" whenever the carried count falls without banked or creatures rising. Every deliberate drop would therefore sound like losing the haul to the sea. Sound.client.luau should be listed in the adoption steps.
- **minor**: ebb-run/src/shared/Inventory.luau:75: no spec covers the `math.max(0, ...)` guard for a pack holding more than its slots. Every pack in inventory.spec.luau stays within its slots, so removing the guard would still pass. `room` would then go negative and `add` would return a negative count. Add a case that lowers `slots` below the slots used and expects room and add to answer 0. The table.freeze on STACK (line 20) is also untested.
- **minor**: ebb-run/src/shared/Inventory.luau:215 and :251-254: `save` does not record the slot count, and `load` defaults to 4 slots. Loading an undamaged full 5-slot pack without passing `slots` therefore cuts carried items. The cut is reported, but only as text without the number lost. The planned adoption never restores `carried`, so nobody is affected today. The comment above `load` should warn callers to pass the owner's capacity.
