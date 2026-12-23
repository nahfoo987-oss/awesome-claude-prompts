--!strict
local Items = require("./Items")

local Forge = {}

export type Item = { recipe: string, makerId: number, maker: string, madeAt: number }

-- Every cost is checked before any is spent. No yields, so two requests cannot both pay.
function Forge.craft(banked: { [string]: number }, recipeId: string, makerId: number, makerName: string, time: number): (Item?, string?)
	local recipe = (Items.recipes :: any)[recipeId]
	if not recipe then
		return nil, "unknown"
	end
	for id, need in recipe.cost do
		if (banked[id] or 0) < need then
			return nil, "missing"
		end
	end
	for id, need in recipe.cost do
		local left = banked[id] - need
		banked[id] = if left > 0 then left else nil
	end
	return { recipe = recipeId, makerId = makerId, maker = makerName, madeAt = time }, nil
end

return Forge
