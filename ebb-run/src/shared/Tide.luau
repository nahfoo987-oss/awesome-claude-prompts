--!strict
local Tide = {}

Tide.DURATIONS = { calm = 20, bell = 5, out = 45, returning = 15 }

Tide.HIGH = 8
Tide.LOW = -3
local DRAIN = 8 -- seconds for the sea to pull back once the run starts

-- Height of the water surface; the seabed is at 0.
function Tide.water(phase: string, remaining: number): number
	local high = 0
	if phase == "calm" or phase == "bell" then
		high = 1
	elseif phase == "out" then
		high = 1 - math.min(1, (Tide.DURATIONS.out - remaining) / DRAIN)
	else
		high = 1 - remaining / Tide.DURATIONS.returning
	end
	return Tide.LOW + (Tide.HIGH - Tide.LOW) * high
end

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
