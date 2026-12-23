--!strict
local Layout = {}

local MARGIN = 2 -- studs between a rock's edge and loot

export type Rock = { x: number, z: number, size: number }

-- True when a loot spot is not buried in any rock.
function Layout.clear(x: number, z: number, rocks: { Rock }): boolean
	for _, rock in rocks do
		-- half the diagonal of a square rock, whichever way it is turned
		local reach = rock.size * 0.71 + MARGIN
		if (x - rock.x) ^ 2 + (z - rock.z) ^ 2 < reach * reach then
			return false
		end
	end
	return true
end

return Layout
