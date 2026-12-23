--!strict
local Items = {}

Items.materials = { "driftwood", "brass", "saltglass", "rope", "shell", "tidestone" }

export type Recipe = { name: string, cost: { [string]: number } }

Items.recipes = {
	lantern = { name = "Ebb Lantern", cost = { brass = 2, saltglass = 1 } },
	compass = { name = "Drowned Compass", cost = { brass = 1, tidestone = 1 } },
	satchel = { name = "Net Satchel", cost = { rope = 2, driftwood = 1 } },
	charm = { name = "Shell Charm", cost = { shell = 3 } },
} :: { [string]: Recipe }

return Items
