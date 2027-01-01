-- Scan-stutter gates (docs/review-codex.md section 2): saved-set rebuilds are chunked, the auto list retries when
-- names arrive, the AH opens with one refresh, a bag refresh merges instead of sorting, a sweep is pinned to its
-- day, universe discovery is inside the chunk budget, and no client item load happens through the vendor API.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local fixture = assert(loadfile(here .. "/../fixtures/auctionator.lua"))()

local FIRST = 30001
local SILK, LINEN = 4306, 2589

local function settle(ctx, ns)
    for _ = 1, 400 do
        ctx.advance(0.1)
        if not ns.Core.sweeping and not ns.Core.rebuilding then break end
    end
    ctx.ok(not ns.Core.sweeping and not ns.Core.rebuilding, "the background work finished within 40 seconds")
    ctx.advance(2)
end

-- count items with a trend of 1g and, for ids below cheap, a price of 50s today.
local function world(ctx, count, cheap)
    local ns = ctx.ns
    local prices, ages, universe = {}, {}, {}
    for id = FIRST, FIRST + count - 1 do
        prices[id], ages[id] = (id < FIRST + cheap) and 5000 or 9000, 0
        universe[#universe + 1] = id
    end
    return ns, prices, ages, universe
end

local function history(ns, count, cheap, withToday)
    local today = ns.Core.Today()
    for id = FIRST, FIRST + count - 1 do
        local flat, unit = {}, (id < FIRST + cheap) and 10000 or 9000
        for d = 30, 1, -1 do flat[#flat + 1] = today - d; flat[#flat + 1] = unit end
        if withToday and id < FIRST + cheap then flat[#flat + 1] = today; flat[#flat + 1] = 5000 end
        ns.db.prices[id] = flat
    end
end

ct.test("a saved flip set is rebuilt in chunks on login, a new day and a settings change", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    local N = 3000
    ns.db.settings.flipQty = 3
    history(ns, N, N, true)
    local set = {}
    for id = FIRST, FIRST + N - 1 do set[#set + 1] = id end
    local biggest, priced = 0, {}
    local flipRows = ns.Core.FlipRows
    ns.Core.FlipRows = function(ids, ...)
        biggest = math.max(biggest, #ids)
        for _, id in ipairs(ids) do priced[id] = (priced[id] or 0) + 1 end
        return flipRows(ids, ...)
    end
    -- One trigger: a first batch at once, the rest in the background, every item priced once, a new complete cache.
    local function rebuilds(name, trigger)
        biggest, priced = 0, {}
        local old = ns.Core.flips
        trigger()
        ctx.ok(biggest > 0 and biggest <= 400, name .. ": the first frame prices at most 400 saved items, got " .. biggest)
        ctx.ok(ns.Core.rebuilding ~= nil, name .. ": the rebuild goes on in the background")
        settle(ctx, ns)
        ctx.eq(ns.Core.rebuilding, nil, name .. ": the rebuild finished")
        ctx.ok(biggest <= 400, name .. ": no later frame prices more than 400 saved items, got " .. biggest)
        local once, kept, rows = 0, 0, {}
        for _, r in ipairs(ns.Core.flips) do rows[r.itemID] = true end
        for _, id in ipairs(set) do
            if priced[id] == 1 then once = once + 1 end
            if rows[id] then kept = kept + 1 end
        end
        ctx.eq(once, N, name .. ": every saved item is priced once")
        ctx.eq(#ns.Core.flips, N, name .. ": the cache has one row for each item")
        ctx.eq(kept, N, name .. ": every qualifying item has its row")
        ctx.ok(ns.Core.flips ~= old, name .. ": the cache is new")
    end

    rebuilds("login", function()
        ns.db.scanSet, ns.Core.flips = set, nil -- an older save: a set, no cache
        ns.Core.Refresh()
    end)
    rebuilds("new day", function()
        ns.Core.flipsDay = ns.Core.flipsDay - 1
        ns.Core.Refresh()
    end)
    ctx.eq(ns.Core.flipsDay, ns.Core.Today(), "the cache is for today again")
    ctx.ok(ns.db.settings.minProfit ~= 200, "the setting will change")
    rebuilds("setting", function()
        ctx.slash("/st set minprofit 2s") -- a flip setting, no Auctionator: the rebuild path
        ctx.eq(ns.db.settings.minProfit, 200, "the setting changed")
    end)
end)

ct.test("the automatic shopping list is retried when the pick names arrive", { uncachedItems = { SILK, LINEN } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    local au = fixture({ prices = { [SILK] = 5000, [LINEN] = 5000 }, ages = { [SILK] = 0, [LINEN] = 0 },
        universe = { SILK, LINEN }, dbUpdate = true })
    ns.Integrations.Start()
    -- Decode CheckThat’s item database before timing the retry. Both picks remain uncached.
    ns.Adapter.CachedItemName(2592)
    ns.OutsideData.Speed = function() return 5000 end
    ns.db.settings.scanMin, ns.db.settings.flipQty, ns.db.settings.autoList = 1, 3, true
    local today = ns.Core.Today()
    for _, id in ipairs({ SILK, LINEN }) do
        ns.Core.books[id] = { price = 5000, qty = 1, nextPrice = 10000, at = ns.Adapter.Clock() }
        local flat = {}
        for d = 30, 1, -1 do flat[#flat + 1] = today - d; flat[#flat + 1] = 10000 end
        ns.db.prices[id] = flat
    end
    ns.Core.Sweep()
    local first = au.lists["SellThat: Flips"]
    ctx.ok(first ~= nil and #first < 2, "the first list leaves out the cold names")
    settle(ctx, ns)
    ctx.eq(#au.lists["SellThat: Flips"], 2, "the list is complete once the names arrived")
    ctx.ok(ns.db.listedFor ~= nil, "the scan counts as listed")
end)

ct.test("opening the auction house refreshes once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns, prices, ages, universe = world(ctx, 200, 5)
    local au = fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
    ns.Integrations.Start()
    ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
    history(ns, 200, 5)
    local refreshes, refresh = 0, ns.Core.Refresh
    ns.Core.Refresh = function() refreshes = refreshes + 1; return refresh() end
    ctx.fire("AUCTION_HOUSE_SHOW") -- 200 items fit one chunk: the sweep ends in this frame
    ctx.ok(au.reads.price >= 200, "the sweep ran")
    ctx.eq(refreshes, 1, "one refresh for the sweep and the open together, before any item data arrives")

    Auctionator = nil -- no sweep can start: the open refreshes directly
    ns.Integrations.Start()
    refreshes = 0
    ctx.fire("AUCTION_HOUSE_SHOW")
    ctx.eq(refreshes, 1, "without a sweep the open refreshes once")
end)

ct.test("a bag refresh merges the sorted flips instead of sorting them", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns, prices, ages, universe = world(ctx, 600, 300)
    local au = fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
    ns.Integrations.Start()
    ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
    history(ns, 600, 300)
    ns.Core.Sweep()
    settle(ctx, ns)
    ctx.ok(#ns.Core.flips >= 300, "many flips are cached")
    local biggest, sort = 0, table.sort
    table.sort = function(t, ...) biggest = math.max(biggest, #t); return sort(t, ...) end
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.advance(2)
    table.sort = sort
    ctx.ok(biggest < #ns.Core.flips, "no sort over the flips on a bag refresh, sorted " .. biggest)
    for i = 2, #ns.rows do
        local a, b = ns.rows[i - 1], ns.rows[i]
        ctx.ok((a.profit or 0) >= (b.profit or 0), "rows stay best first")
    end
end)

ct.test("a sweep that crosses midnight is discarded and run again", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local N = 1000
    local ns, prices, ages, universe = world(ctx, N, 20)
    local au = fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
    ns.Integrations.Start()
    ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
    history(ns, N, 20)
    local offset, serverTime = 0, ns.Adapter.ServerTime
    ns.Adapter.ServerTime = function() local t = serverTime(); return t and t + offset end
    local day = ns.Core.Today()
    ns.Core.Sweep()
    while not ns.Core.dealsReady do ctx.advance(0.02) end
    ctx.advance(0.1) -- some items are read on the old day
    local before = au.reads.age
    offset = 86400
    settle(ctx, ns)
    ctx.eq(ns.Core.Today(), day + 1, "the day moved")
    ctx.eq(ns.Core.flipsDay, day + 1, "the published cache is for the new day")
    ctx.ok(before > 0 and au.reads.age >= N + before, "the sweep started again, got " .. au.reads.age .. " reads after " .. before)
end)

ct.test("universe discovery and merging are inside the chunk budget", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local function firstFrame(N)
        local ns, prices, ages, universe = world(ctx, N, 5)
        for id = FIRST + 5, FIRST + N - 1 do prices[id] = nil end -- unpriced: the sweep cost is discovery
        fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
        ns.Integrations.Start()
        ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
        ns.Core.sweeping = false
        local n = 0
        debug.sethook(function() n = n + 1 end, "", 100)
        ns.Core.Sweep()
        debug.sethook()
        settle(ctx, ns)
        return n
    end
    local small, large = firstFrame(1000), firstFrame(8000)
    ctx.ok(small > 0, "the hook counted")
    ctx.ok(large < small * 2, "the first frame does not grow with the universe: " .. small .. " vs " .. large .. " hook ticks")
end)

-- Item loads are counted at the client, not only in the adapter: the sweep must load no item data for scan items.
local function countLoads()
    local loads = { n = 0, ids = {} }
    local function wrap(t, name)
        local f = t and t[name]
        if type(f) ~= "function" then return end
        t[name] = function(id, ...) loads.n = loads.n + 1; loads.ids[#loads.ids + 1] = id; return f(id, ...) end
    end
    wrap(_G, "GetItemInfo"); wrap(_G.C_Item, "GetItemInfo"); wrap(_G.C_Item, "RequestLoadItemDataByID")
    return loads
end

ct.test("vendor learning with overlapping Companion histories fits one timer", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, count = ctx.ns, 5800
    local day, items = ns.Core.Today(), {}
    local history = ("%x:"):format(day - 39) .. ("64,"):rep(39) .. "64"
    local current = ("%x:c8"):format(day)
    for id = FIRST, FIRST + count - 1 do
        items[id] = {p=history}
        ns.db.prices[id] = current
    end
    ns.OutsideData.Attach({items=items})
    ns.Integrations.Start()
    -- A fresh outside quote fills a gap. A legacy record still overrides it.
    ns.db.prices[FIRST] = ("%x:1"):format(day - 1)
    ns.db.prices[FIRST + 1] = {day, 50}
    ns.db.prices[FIRST + count] = ("%x:1"):format(day - 1)
    local started, queued
    C_Timer.After(0, function() started, queued = ns.Core.LearnVendorPrices() end)
    ctx.advance(.1)
    ctx.ok(started)
    ctx.eq(queued, count, "exclude yesterday without a fresh outside price")
    local queue = ns.Core.vendorLearn.queue
    ctx.eq(queue[1].cur, 50)
    ctx.eq(queue[2].cur, 100)
    ctx.eq(queue[3].cur, 200)
end)

ct.test("a full scan loads no item data through the vendor API", { uncachedItems = { FIRST + 1, FIRST + 2 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns, prices, ages, universe = world(ctx, 2000, 20)
    local loads, seen = countLoads(), 0
    fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true, onVendor = function() seen = seen + 1 end })
    ns.Integrations.Start()
    ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
    history(ns, 2000, 20)
    ns.Core.Sweep()
    settle(ctx, ns)
    ctx.eq(seen, 0, "the sweep never reads Auctionator's vendor cache (merchant buy prices)")
    local allowed = {}
    for _, p in ipairs(ns.plan.picks) do allowed[p.itemID] = true end
    for _, s in ipairs(ns.Adapter.BagStacks()) do allowed[s.itemID] = true end
    for _, id in ipairs(loads.ids) do ctx.ok(allowed[id], "no client item load for flip-only item " .. tostring(id)) end
end)
