--!strict
-- Eggs are found on the seabed, never sold.
local Creatures = {}

Creatures.list = { "skimmer", "bellcrab", "lampfin", "mudpup" }

function Creatures.hatch(owned: { [string]: boolean }, roll: number): string?
	local left = {}
	for _, id in Creatures.list do
		if not owned[id] then
			table.insert(left, id)
		end
	end
	return left[math.floor(roll * #left) + 1]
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
