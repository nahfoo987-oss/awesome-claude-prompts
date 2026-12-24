# Interface contracts

Other departments may rely on these. Changing one needs both sides and the owner.

| Contract | Promise |
|---|---|
| `World.build()` | returns `water`, `bell`, `forge`, `dock` |
| `World.layout(n, materials)` | n is 1 to 3; returns a folder and a list of `{ item, part }` |
| `Tide.at(seconds)` | returns `phase` (`in`, `leaving`, `out`, `returning`) and `remaining` |
| `Run.new/pickup/bank/wash` | bags are `{ [itemId]: count }`; pickup only while the flat is open and within `Run.REACH` |
| `Forge.craft(banked, id, makerId, name, time)` | all or nothing; returns the item, or nil and `unknown` or `missing` |
| `Profile.load(store, userId, pause)` | returns the profile and `canSave`; `canSave` is false when loading failed |
| `Profile.save(store, userId, profile, canSave)` | true only when it was written; never overwrites a newer version |
| `Kit.*(parent, ..., CFrame, ...)` | builds from a CFrame so any piece can be turned and moved |
| `src/server/Buildings/<Name>.luau` | returns `{ build = function(parent: Instance, cf: CFrame) }`; origin is the middle of the ground floor, front faces +Z, stands on y = 0 |
| `art/creatures/<name>.py` | defines `NAME` and `make()`; creature faces +Z, stands on y = 0, units are studs |
| `assets/creatures/<name>.glb` | made only by `tools/turntable.py`; concepts stay out of `Sculpts/`, which ships |
