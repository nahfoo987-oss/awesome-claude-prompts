--!strict
-- What a player is carrying on the flat, and what they have brought home.
local Run = {}

Run.REACH = 10

export type Bag = { [string]: number }
export type State = { carried: Bag, banked: Bag }

function Run.new(): State
	return { carried = {}, banked = {} }
end

function Run.pickup(run: State, itemId: string, phase: string, distance: number): boolean
	if (phase ~= "out" and phase ~= "returning") or distance > Run.REACH then
		return false
	end
	run.carried[itemId] = (run.carried[itemId] or 0) + 1
	return true
end

function Run.bank(run: State)
	for id, n in run.carried do
		run.banked[id] = (run.banked[id] or 0) + n
	end
	table.clear(run.carried)
end

function Run.wash(run: State)
	table.clear(run.carried)
end

return Run
