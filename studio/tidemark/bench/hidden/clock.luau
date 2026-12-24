for s, want in { ["90s"] = 90, ["1m30s"] = 90, ["2m"] = 120, ["1h"] = 3600, ["1h2m3s"] = 3723, ["0s"] = 0, ["1h5s"] = 3605 } do assert(M.parse(s) == want, "parse " .. s .. " gave " .. tostring(M.parse(s))) end
for _, s in { "", "m", "10", "1s2m", "1m1m", "-5s", "1.5m", " 5s", "5s ", "5x", "1h60m", "1m75s" } do assert(M.parse(s) == nil, "must refuse '" .. s .. "'") end
assert(M.parse(nil) == nil and M.parse(5) == nil, "must refuse things that are not text")
