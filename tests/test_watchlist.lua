-- Unit tests for pinned niche watchlist (Model/Watchlist.lua).
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Watchlist.lua", ns)

local WL = ns.Watchlist
local list = {}

eq(WL.Count(list), 0, "empty watchlist count is 0")
eq(WL.Has(list, 100), false, "unpinned item is not watched")

local ok, why = WL.Add(list, 300)
eq(ok, true, "added item 300")
eq(why, nil, "no error on add")
eq(WL.Has(list, 300), true, "item 300 is watched")

local okDup, whyDup = WL.Add(list, 300)
eq(okDup, false, "duplicate add fails")
eq(whyDup, "already pinned", "duplicate reason")

WL.Add(list, 100)
WL.Add(list, 200)
local ids = WL.List(list)
eq(#ids, 3, "three pinned items")
eq(ids[1], 100, "sorted ascending #1")
eq(ids[2], 200, "sorted ascending #2")
eq(ids[3], 300, "sorted ascending #3")

local pOff = WL.Toggle(list, 200)
eq(pOff, false, "toggle unpins existing item")
eq(WL.Has(list, 200), false, "200 removed")
local pOn = WL.Toggle(list, 200)
eq(pOn, true, "toggle re-pins item")

eq(WL.Remove(list, 200), true, "remove returns true")
eq(WL.Remove(list, 200), false, "second remove returns false")

-- Max cap enforcement (WL.MAX = 20)
local capped = {}
for i = 1, WL.MAX do
    eq(WL.Add(capped, i), true, "add up to max #" .. i)
end
local over, overWhy = WL.Add(capped, 999)
eq(over, false, "cannot exceed max watchlist size")
eq(overWhy, "watchlist full", "full reason")
local tOver, tWhy = WL.Toggle(capped, 999)
eq(tOver, false, "toggle fails when full")
eq(tWhy, "watchlist full", "toggle full reason")

-- Regression: Slash /st watch and /st unwatch convert item links and numeric IDs (never pass raw strings).
do
    local sNs = {
        L = setmetatable({}, { __index = function(_, k) return k end }),
        Adapter = {
            Slash = function() end,
            ItemIDFromLink = function(s)
                local id = type(s) == "string" and s:match("Hitem:(%d+):")
                return id and tonumber(id) or nil
            end,
        },
        Defaults = { Set = function() return true end, Format = function(_, v) return tostring(v) end },
        Flips = { ParseMoney = function() return nil end },
        Watchlist = WL,
        db = { watchlist = {}, settings = {} },
    }
    sNs.Core = {
        AuctionsOn = function() return true end,
        ItemName = function(id) return id == 2589 and "Linen Cloth" or nil end,
        Watchlist = function() return WL.List(sNs.db.watchlist) end,
        ToggleWatch = function(id) return WL.Toggle(sNs.db.watchlist, id) end,
        Unwatch = function(id) return WL.Remove(sNs.db.watchlist, id) end,
    }
    H.load("Core/Slash.lua", sNs)
    local out1 = sNs.Slash.Run("watch 2589")
    eq(out1[1], "Pinned Linen Cloth to your watchlist.", "/st watch <id> pins numeric itemID")
    eq(WL.Has(sNs.db.watchlist, 2589), true, "item 2589 stored as numeric key")
    local out2 = sNs.Slash.Run("watch |cffffffff|Hitem:2589::::::::1:::::|h[Linen Cloth]|h|r")
    eq(out2[1], "Removed Linen Cloth from your watchlist.", "/st watch <itemLink> toggles off by numeric itemID")
    eq(WL.Has(sNs.db.watchlist, 2589), false, "item 2589 unpinned via link")
    sNs.Slash.Run("watch 2589")
    local out3 = sNs.Slash.Run("unwatch 2589")
    eq(out3[1], "Removed Linen Cloth from your watchlist.", "/st unwatch <id> removes numeric itemID")
    -- Fill to max and verify full message
    for i = 1, WL.MAX do WL.Add(sNs.db.watchlist, 1000 + i) end
    local outFull = sNs.Slash.Run("watch 2589")
    eq(outFull[1], "Watchlist is full (max 20 items).", "full watchlist reports max cap message")
end

-- Dynamic Top-30 Hot Watchlist (ST-009): pinned -> owned -> flips by RoC/day desc, deduped, capped at 30
do
    local ids, sources = WL.HotList({
        pinned = { [500] = true, [100] = true },
        owned = { [200] = true, [100] = true, [900] = true }, -- 100 overlaps pinned; 900 will be ignored
        ignored = { [900] = true, [404] = true, [500] = true }, -- pinned 500 stays; owned 900 and flip 404 skipped
        flips = {
            { itemID = 301, rocPerDayBp = 1500, profit = 1000, qualifies = true, shown = true },
            { itemID = 302, rocPerDayBp = 4000, profit = 500, qualifies = true, shown = true },
            { itemID = 303, rocPerDayBp = 4000, profit = 2000, qualifies = true, shown = true },
            { itemID = 404, rocPerDayBp = 9000, profit = 9999, qualifies = true, shown = true }, -- ignored
            { itemID = 405, rocPerDayBp = 8000, profit = 9999, qualifies = false, shown = true }, -- does not qualify
            { itemID = 406, rocPerDayBp = 7000, profit = 9999, qualifies = true, shown = false }, -- hidden
            { itemID = 200, rocPerDayBp = 6000, profit = 9999, qualifies = true, shown = true }, -- already owned
            { itemID = 304, profit = 3000, qualifies = true, shown = true }, -- nil RoC falls back after positive RoC
        },
    })
    eq(#ids, 7, "hot list has 7 unique qualifying items")
    eq(ids[1], 100, "pinned sorted #1")
    eq(ids[2], 500, "pinned sorted #2 (stays even if ignored)")
    eq(ids[3], 200, "owned #1 (deduped from pinned and flips)")
    eq(ids[4], 303, "highest RoC/day + higher profit tie-break first")
    eq(ids[5], 302, "same RoC/day, lower profit second")
    eq(ids[6], 301, "lower RoC/day third")
    eq(ids[7], 304, "nil RoC/day fallback last")
    eq(sources[100], "pinned", "source pinned")
    eq(sources[200], "owned", "source owned")
    eq(sources[303], "hot", "source hot")
    eq(sources[900], nil, "ignored owned item excluded")
    eq(sources[404], nil, "ignored flip excluded")
    eq(sources[405], nil, "non-qualifying flip excluded")
    eq(sources[406], nil, "hidden flip excluded")

    -- Cap at WL.HOT_MAX (30) by default
    local manyFlips = {}
    for i = 1, 50 do
        manyFlips[i] = { itemID = 1000 + i, rocPerDayBp = i * 10, profit = i, qualifies = true, shown = true }
    end
    local capped30 = WL.HotList({ flips = manyFlips })
    eq(#capped30, WL.HOT_MAX, "hot list capped at WL.HOT_MAX (30)")
    eq(capped30[1], 1050, "highest RoC/day item is first")
    eq(capped30[30], 1021, "30th highest RoC/day item is last")

    -- Custom limit
    local top5 = WL.HotList({ flips = manyFlips, limit = 5 })
    eq(#top5, 5, "custom limit respected")
end

-- Slash /st quickscan and /st qs
do
    local stopped = false
    local sNs = {
        L = setmetatable({}, { __index = function(_, k) return k end }),
        Adapter = { Slash = function() end, Print = function() end },
        Defaults = { Set = function() return true end, Format = function(_, v) return tostring(v) end },
        Flips = { ParseMoney = function() return nil end },
        Watchlist = WL,
        db = { watchlist = {}, settings = {} },
    }
    sNs.Core = {
        AuctionsOn = function() return true end,
        QuickScan = function(onDone)
            onDone({ scanned = 12, total = 12, updated = 10, gone = 2, deals = 3 })
            return true, 12
        end,
        StopQuickScan = function() stopped = true; return true end,
    }
    H.load("Core/Slash.lua", sNs)
    local out = sNs.Slash.Run("quickscan")
    eq(out[1], "Quick scan done: 12/12 checked, 10 updated, 3 deals.", "/st quickscan reports completion summary")
    local outStop = sNs.Slash.Run("qs stop")
    eq(stopped, true, "/st qs stop stops quick scan")
    eq(outStop[1], "Quick scan stopped.", "/st qs stop message")

    sNs.Core.QuickScan = function() return false, "not at ah" end
    eq(sNs.Slash.Run("qs")[1], "Open the auction house to run a quick scan.", "/st qs outside AH reports error")
end

local cursor = {}
local pool = { 11, 12, 13, 14, 15 }
eq(table.concat(WL.Rotate(pool, {11, 20, 21}, cursor, 4), ","), "11,12,20,21", "alternate pools and skip duplicates")
eq(table.concat(WL.Rotate(pool, {11, 20, 21}, cursor, 4), ","), "13,14,11,20", "advance past first vendor batch")
eq(#WL.Rotate({1}, {1}, {}, 12), 1, "small pool does not repeat")
eq(#WL.Rotate({}, {}, {}, 12), 0, "empty radar")

H.done()
