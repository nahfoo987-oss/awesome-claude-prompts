local Layout = require("../src/shared/Layout")
local rocks = { { x = 0, z = 0, size = 10 } }
assert(not Layout.clear(0, 0, rocks))
assert(not Layout.clear(6, 0, rocks))
assert(Layout.clear(10, 0, rocks))
assert(Layout.clear(0, 0, {}))
print("layout ok")
