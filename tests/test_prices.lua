-- Compact price storage (G1.7): round trip, merges, pruning, the legacy formats, and the size of a full universe.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Prices.lua", ns)
local P = ns.Prices

local v = P.Add(nil, 100, 9000, 15)
eq(v, "64:2328", "first day and copper in hex")
v = P.Add(v, 101, 9100, 15)
v = P.Add(v, 103, 9300, 15)
eq(v, "64:2328,238c,,2454", "a missing day is an empty cell")
local obs = P.Decode(v)
eq(#obs, 3, "three observations")
eq(obs[3].day, 103, "day kept")
eq(obs[3].copper, 9300, "copper kept")
eq(select(1, P.Last(v)), 103, "the newest day without decoding")
eq(select(2, P.Last(v)), 9300, "the newest copper")
eq(P.Last(P.Add(nil, 100, 3000000000, 15)), 100, "a copper over 31 bits")
eq(select(2, P.Last(P.Add(nil, 100, 3000000000, 15))), 3000000000, "is read back")
eq(P.Last({ 1, 2 }), nil, "an older table format has no fast read")
eq(P.Last(nil), nil, "no value")
v = P.Add(v, 103, 9400, 15)
eq(P.Decode(v)[3].copper, 9400, "a later price of the same day replaces it")
v = P.Add(v, 102, 9200, 15)
eq(#P.Decode(v), 4, "an older day is merged in order")
eq(P.Decode(v)[3].day, 102, "in order")
v = P.Add(v, 130, 1, 15)
obs = P.Decode(v)
eq(obs[1].day, 130, "days older than the window plus age are dropped")
eq(#obs, 1, "only the newest")
-- Big values do not overflow 31-bit hex.
local big = P.Add(nil, 5, 3000000000, 15)
eq(P.Decode(big)[1].copper, 3000000000, "copper above 2^31 written in decimal")
-- Legacy formats from earlier builds and fixtures.
eq(#P.Decode({ 1, 10, 2, 20 }), 2, "flat table")
eq(P.Decode({ { day = 2, copper = 20 }, { day = 1, copper = 10 } })[1].day, 1, "list of observations, sorted")
eq(#P.Decode("junk"), 0, "junk is empty, never an error")
eq(#P.Decode(nil), 0, "nothing")
-- Random round trips.
math.randomseed(7)
for _ = 1, 500 do
    local list, day = {}, 20000
    for _ = 1, math.random(1, 30) do
        day = day + math.random(1, 3)
        list[#list + 1] = { day = day, copper = math.random(1, 50000000) }
    end
    local back = P.Decode(P.Encode(list))
    eq(#back, #list, "round trip length")
    for i, o in ipairs(list) do
        eq(back[i].day, o.day, "round trip day")
        eq(back[i].copper, o.copper, "round trip copper")
    end
end
-- 8,000 items x 16 days at realistic prices (5 to 7 hex digits): well under 2 MB.
local bytes = 0
for id = 1, 8000 do
    local s
    for d = 1, 16 do s = P.Add(s, 20000 + d, 10000 * (id % 500 + 1) + d, 15) end
    bytes = bytes + #s + 2 + #tostring(20000 + id) + 4
end
H.n = H.n + 1
assert(bytes < 2 * 1024 * 1024, "8000 items at real prices: " .. bytes)
H.done(("8000 items at real prices: %d bytes"):format(bytes))

-- Trim to a byte budget (G1.7, 90-day history).
do
    eq(P.MAX_DAYS, 90, "history cap is 90 days")
    local function build(items, days, today)
        local t = {}
        for id = 1, items do
            local v
            for d = days - 1, 0, -1 do v = P.Add(v, today - d, 9000 + d, P.MAX_DAYS - 1) end
            t[id] = v
        end
        return t
    end
    local today = 30000
    local t = build(20, 120, today)
    eq(#P.Decode(t[1]), 90, "90 days kept, older dropped")
    local total = P.Bytes(t)
    eq(select(2, P.Trim(t, total, total, today - 15)), 0, "under budget: nothing cut")
    local budget = math.floor(total * 0.5)
    local protect = today - 15
    local after, cut = P.Trim(t, total, budget, protect)
    eq(after, P.Bytes(t), "returned total matches the strings")
    eq(after <= budget, true, "size cap reached")
    local o = P.Decode(t[3])
    eq(o[#o].day, today, "newest day kept")
    eq(o[#o].copper, 9000, "newest copper kept")
    local firstDay = o[1].day
    eq(firstDay <= protect, true, "protected window kept")
    for id = 1, 20 do eq(P.Decode(t[id])[1].day, firstDay, "same cutoff day for all items (oldest days first)") end
    eq(cut > 0, true, "days cut counted")
    -- protected days survive an impossible budget; newest price survives
    local t2 = build(5, 90, today)
    P.Trim(t2, P.Bytes(t2), 10, today - 15)
    o = P.Decode(t2[1])
    eq(o[1].day, today - 15, "protected window is never trimmed")
    eq(#o, 16, "protected days kept")
    -- items without a recent price go last, oldest newest-price first
    local t3 = build(3, 40, today)
    t3[100] = P.Add(nil, today - 60, 5, 89)
    t3[101] = P.Add(nil, today - 50, 5, 89)
    local tot3 = P.Bytes(t3)
    local keep = P.Bytes(build(3, 16, today)) + #t3[101] -- only the protected days plus the newer stale item
    local _, c3, d3 = P.Trim(t3, tot3, keep, today - 15)
    eq(d3, 1, "one stale item dropped")
    eq(t3[100], nil, "oldest stale item dropped first")
    eq(t3[101] ~= nil, true, "newer stale item kept")
    eq(#P.Decode(t3[1]) > 0, true, "recent items kept")
    eq(c3 > 0, true, "oldest days cut before any item is dropped")
    -- Gold-cap copper values (> 2^31 - 1) encode cleanly with %.0f and round-trip without 32-bit %d overflow.
    local bigEnc = P.Add(nil, 20797, 99999990498, 90)
    local bigDay, bigCop = P.Last(bigEnc)
    eq(bigDay, 20797, "gold-cap price day round-trips")
    eq(bigCop, 99999990498, "gold-cap price copper round-trips")
    -- Duplicate-day legacy tables deduplicate cleanly instead of shifting observations onto future days.
    local dupEnc = P.Add({ { day = 100, copper = 500 }, { day = 100, copper = 600 }, { day = 101, copper = 700 } }, 102, 800, 90)
    local dupDec = P.Decode(dupEnc)
    eq(#dupDec, 3, "duplicate day deduplicated to 3 distinct days")
    eq(dupDec[1].day, 100, "first day 100"); eq(dupDec[1].copper, 600, "later duplicate wins")
    eq(dupDec[2].day, 101, "second day stays 101 (not shifted to 102)")
    eq(dupDec[3].day, 102, "newest day stays 102")
    -- Sparse history trim accounts for empty-day commas without over-trimming valid history.
    local sparse = { [1] = P.Encode({ { day = 100, copper = 1000 }, { day = 130, copper = 1200 }, { day = 160, copper = 1400 } }) }
    local sBytes = P.Bytes(sparse)
    P.Trim(sparse, sBytes, sBytes - 10, 145)
    local sDec = P.Decode(sparse[1])
    eq(#sDec, 2, "dropping day 100 freed 30+ comma bytes so day 130 was preserved")
    eq(sDec[1].day, 130, "day 130 preserved")
end
