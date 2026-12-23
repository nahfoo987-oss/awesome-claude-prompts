--!strict
-- Eggs are found on the seabed, never sold.
local Creatures = {}

Creatures.list = { "skimmer", "bellcrab", "lampfin", "mudpup" }

function Creatures.hatch(owned: { [string]: boolean }, roll: number): string?
	local left: { string } = {}
	for _, id in Creatures.list do
		if not owned[id] then
			table.insert(left, id)
		end
	end
	return left[math.floor(roll * #left) + 1]
end

-- Turns every egg brought home into a creature not yet owned.
function Creatures.hatchAll(banked: { [string]: number }, owned: { [string]: boolean }, random: () -> number): { string }
	local born: { string } = {}
	for _ = 1, banked.egg or 0 do
		local id = Creatures.hatch(owned, random())
		if id then
			owned[id] = true
			table.insert(born, id)
		end
	end
	banked.egg = nil
	return born
end

function Creatures.nearest(from: { x: number, z: number }, loot: { { x: number, z: number } }): number?
	local best, bestDistance = nil, math.huge
	for i, spot in loot do
		local d = (spot.x - from.x) ^ 2 + (spot.z - from.z) ^ 2
		if d < bestDistance then
			best, bestDistance = i, d
		end
	end
	return best
end

return Creatures
