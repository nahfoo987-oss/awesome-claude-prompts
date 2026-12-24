local Sculpt = require("../src/shared/Sculpt")
assert(buffer.tostring(Sculpt.bytes("RWJiIFJ1bi4h")) == "Ebb Run.!")
for _, id in { "skimmer", "bellcrab", "lampfin", "mudpup", "egg" } do
	local pieces = require("../src/shared/Sculpts/" .. id)
	local lowest = math.huge
	for _, piece in pieces do
		local mesh = Sculpt.unpack(piece)
		assert(#mesh.positions == piece.verts and #mesh.faces == piece.faces, id)
		-- Roblox refuses more than this in one mesh
		assert(piece.verts <= 60000 and piece.faces <= 20000, id)
		local outward = 0
		for _, f in mesh.faces do
			local a, b, c = mesh.positions[f[1]], mesh.positions[f[2]], mesh.positions[f[3]]
			assert(a and b and c, id)
			local u, v = { b[1] - a[1], b[2] - a[2], b[3] - a[3] }, { c[1] - a[1], c[2] - a[2], c[3] - a[3] }
			local n = mesh.normals[f[1]]
			local dot = (u[2] * v[3] - u[3] * v[2]) * n[1] + (u[3] * v[1] - u[1] * v[3]) * n[2] + (u[1] * v[2] - u[2] * v[1]) * n[3]
			outward += if dot >= 0 then 1 else 0
		end
		-- faces must run counterclockwise seen from outside, or Roblox draws them inside out
		assert(outward > piece.faces * 0.95, id .. " " .. piece.name .. " is inside out")
		lowest = math.min(lowest, piece.low[2])
	end
	assert(math.abs(lowest) < 0.15, id .. " does not stand on the ground")
end

-- boats and plants: leaves are drawn on both sides, so only size and sound data are checked
for _, id in { "boat", "boatred", "boatsail", "cypress", "cypressfar", "bush", "bloom", "posy", "trail", "trailbloom", "kelp", "weed", "coral", "fan", "driftwood", "brass", "saltglass", "rope", "shell", "tidestone", "rocka", "rockb", "rockc", "craga", "cragb", "seaarch", "anvil", "smithy", "shellsign", "hearth", "hand", "wreck", "temple", "guardian" } do
	local total = 0
	for _, piece in require("../src/shared/Sculpts/" .. id) do
		local mesh = Sculpt.unpack(piece)
		assert(#mesh.positions == piece.verts and #mesh.faces == piece.faces, id)
		assert(piece.verts <= 60000 and piece.faces <= 20000, id) -- the most Roblox takes in one mesh
		for _, f in mesh.faces do
			assert(mesh.positions[f[1]] and mesh.positions[f[2]] and mesh.positions[f[3]], id)
		end
		total += piece.faces
	end
	-- there is only one forge, and one landmark at a time; there are dozens of rocks
	local limit = if string.find(id, "^rock") or string.find(id, "^crag") then 2500 elseif id == "hearth" or id == "wreck" or id == "temple" or id == "guardian" then 24000 else 9000
	assert(total <= limit, id .. " is too heavy to repeat around the town")
end
print("sculpt ok")
