local Profile = require("../src/shared/Profile")
local data, sets = {}, 0
local store = {
	GetAsync = function(_, key) return data[key] end,
	UpdateAsync = function(_, key, transform)
		local value = transform(data[key])
		if value ~= nil then
			sets += 1
			data[key] = value
		end
		return value
	end,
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
	UpdateAsync = function() sets += 1 end,
}
sets = 0
local r, ok = Profile.load(broken, 1)
assert(ok == false and r.banked)
assert(Profile.save(broken, 1, r, ok) == false and sets == 0)
local failing = { UpdateAsync = function() error("down") end }
assert(Profile.save(failing, 1, r, true) == false)
-- a session that loaded older data never overwrites a newer save
local first = Profile.load(store, 2)
local stale = Profile.load(store, 2)
first.banked.brass = 5
assert(Profile.save(store, 2, first, true))
stale.banked.brass = 1
assert(Profile.save(store, 2, stale, true) == false)
assert(Profile.load(store, 2).banked.brass == 5)
first.banked.brass = 6
assert(Profile.save(store, 2, first, true) and Profile.load(store, 2).banked.brass == 6)
-- a load that fails briefly is retried
local calls, pauses = 0, 0
local flaky = { GetAsync = function()
	calls += 1
	if calls < 3 then error("busy") end
	return nil
end }
local _, loaded = Profile.load(flaky, 3, function() pauses += 1 end)
assert(loaded and calls == 3 and pauses == 2)
print("profile ok")
