local function p(h, c, b) return { height = h, carried = c, banked = b } end
local ps = { p(1, { a = 2, b = 1 }, { z = 9 }), p(1, { a = 4 }, {}), p(5, { a = 1 }, {}), p(8, { a = 7 }, { z = 1 }) }
assert(M.apply(ps, 5) == 8, "lost counts items, including everyone at the line"); assert(#ps == 4, "players stay in the list")
assert(next(ps[1].carried) == nil and next(ps[2].carried) == nil and next(ps[3].carried) == nil, "carried is emptied")
assert(ps[1].banked.z == 9 and ps[4].carried.a == 7 and ps[4].banked.z == 1, "banked is safe and dry players keep everything")
ps[1].carried.q = 1; assert(ps[1].banked.q == nil, "carried and banked must not be the same table"); assert(M.apply({}, 5) == 0, "nobody")
