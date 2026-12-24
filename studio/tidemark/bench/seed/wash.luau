--!strict
-- What the tide takes. Everyone standing at or below the water line loses what they carry; what is banked is safe.
local Wash = {}

export type Player = { height: number, carried: { [string]: number }, banked: { [string]: number } }

function Wash.apply(players: { Player }, water: number): number
	local lost = 0
	for i, p in players do
		if p.height < water then
			for item, count in p.carried do
				lost += 1
			end
			p.carried = p.banked
			table.remove(players, i)
		end
	end
	return lost
end

return Wash
