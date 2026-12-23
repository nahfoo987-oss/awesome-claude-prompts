--!strict
local Tide = {}

Tide.DURATIONS = { calm = 20, bell = 5, out = 45, returning = 15 }

local ORDER = { "calm", "bell", "out", "returning" }
local CYCLE = 0
for _, phase in ORDER do
	CYCLE += (Tide.DURATIONS :: any)[phase]
end

-- Pure function of elapsed seconds, so late joiners agree with everyone else.
function Tide.at(t: number)
	local ebb = math.floor(t / CYCLE) + 1
	local left = t % CYCLE
	for _, phase in ORDER do
		local length = (Tide.DURATIONS :: any)[phase]
		if left < length then
			return { phase = phase, remaining = length - left, ebb = ebb, layout = (ebb - 1) % 3 + 1 }
		end
		left -= length
	end
	error("unreachable")
end

return Tide
