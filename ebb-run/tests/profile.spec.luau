local Profile = require("../src/shared/Profile")
local data, sets = {}, 0
local store = {
	GetAsync = function(_, key) return data[key] end,
	SetAsync = function(_, key, value) sets += 1; data[key] = value end,
}
local p, canSave = Profile.load(store, 1)
assert(canSave and next(p.banked) == nil and #p.items == 0 and next(p.creatures) == nil)
p.banked.wood = 3
table.insert(p.items, { recipe = "lantern", makerId = 1, maker = "Mara", madeAt = 5 })
p.creatures.skimmer = true
assert(Profile.save(store, 1, p, canSave))
local q = Profile.load(store, 1)
assert(q.banked.wood == 3 and q.items[1].maker == "Mara" and q.creatures.skimmer)
local broken = {
	GetAsync = function() error("down") end,
	SetAsync = function() sets += 1 end,
}
sets = 0
local r, ok = Profile.load(broken, 1)
assert(ok == false and r.banked)
assert(Profile.save(broken, 1, r, ok) == false and sets == 0)
local failing = { SetAsync = function() error("down") end }
assert(Profile.save(failing, 1, r, true) == false)
print("profile ok")
