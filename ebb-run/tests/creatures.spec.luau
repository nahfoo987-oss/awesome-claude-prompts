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
local banked, mine = { egg = 2, brass = 1 }, {}
local born = Creatures.hatchAll(banked, mine, function() return 0 end)
assert(#born == 2 and mine[born[1]] and mine[born[2]] and banked.egg == nil and banked.brass == 1)
assert(#Creatures.hatchAll({}, mine, function() return 0 end) == 0)
print("hatchAll ok")
