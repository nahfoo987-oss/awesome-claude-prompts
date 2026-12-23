local Creatures = require("../src/shared/Creatures")
assert(#Creatures.list == 4)
local owned, n = {}, 0
for _ = 1, 4 do
	local id = Creatures.hatch(owned, 0.999)
	assert(id and not owned[id])
	owned[id] = true
	n += 1
end
assert(n == 4 and Creatures.hatch(owned, 0) == nil)
assert(Creatures.nearest({ x = 0, z = 0 }, { { x = 9, z = 0 }, { x = 1, z = 1 } }) == 2)
assert(Creatures.nearest({ x = 0, z = 0 }, {}) == nil)
print("creatures ok")
