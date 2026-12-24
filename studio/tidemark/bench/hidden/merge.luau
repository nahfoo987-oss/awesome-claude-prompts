local a, b = { brass = 2 }, { brass = 2, shell = 1 }
local out, left = M.merge(a, b, 3)
assert(out.brass == 3 and out.shell == 1, "merge caps at max"); assert(left.brass == 1 and left.shell == nil, "left over holds only what did not fit")
assert(a.brass == 2 and a.shell == nil and b.brass == 2 and b.shell == 1, "inputs must not change")
local o2, l2 = M.merge({ egg = 5 }, { egg = 1 }, 3); assert(o2.egg == 5 and l2.egg == 1, "an amount already above max is kept, nothing added")
local o3, l3 = M.merge({}, { x = 0, y = -2, z = 1.5, w = 0/0 }, 3); assert(next(o3) == nil and next(l3) == nil, "zero, negative, fractional and NaN counts are ignored")
