local Forge = require("../src/shared/Forge")
local Items = require("../src/shared/Items")
assert(#Items.materials == 6)
local count = 0
for _ in Items.recipes do count += 1 end
assert(count == 4)
for _, recipe in Items.recipes do
	for id in recipe.cost do assert(table.find(Items.materials, id), id) end
end
local id, recipe = next(Items.recipes)
local banked = table.clone(recipe.cost)
local item, err = Forge.craft(banked, id, 7, "Mara", 100)
assert(item and not err)
assert(item.recipe == id and item.makerId == 7 and item.maker == "Mara" and item.madeAt == 100)
assert(next(banked) == nil)
local again, why = Forge.craft(banked, id, 7, "Mara", 101)
assert(again == nil and why == "missing" and next(banked) == nil)
-- short on one material: nothing is spent
local short = table.clone(recipe.cost)
local first = next(short)
short[first] -= 1
if short[first] == 0 then short[first] = nil end
local before = table.clone(short)
assert(select(2, Forge.craft(short, id, 7, "Mara", 1)) == "missing")
for k, v in before do assert(short[k] == v) end
assert(select(2, Forge.craft({}, "nope", 7, "Mara", 1)) == "unknown")
print("forge ok")
