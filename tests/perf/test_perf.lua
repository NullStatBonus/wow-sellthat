-- Performance gate (docs/guardrails.md G1; docs/prototype-contract.md, "Scorecard"): a full Auctionator scan of
-- 8,000 items, 2,000 of them not in the item cache. The sweep runs in chunks, item data is never asked for an item
-- that is only a flip candidate, item-info events for other items refresh nothing, two scan-done callbacks run
-- one more sweep (not parallel ones), and the scan ends in at most 2 full refreshes.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local fixture = assert(loadfile(here .. "/../fixtures/auctionator.lua"))()

-- Use synthetic IDs outside the client catalog. Real vendor prices change the eligible routes.
local FIRST, COUNT, UNCACHED, CHEAP = 9000001, 8000, 2000, 20
local uncached = {}
for i = 0, UNCACHED - 1 do uncached[#uncached + 1] = FIRST + COUNT - UNCACHED + i end

local function settle(ctx, ns)
    for _ = 1, 600 do
        ctx.advance(0.05)
        if not ns.Core.sweeping and not ns.Core.trimming then break end
    end
    ctx.advance(2) -- any delayed refresh
end

ct.test("a full scan of 8000 items sweeps in chunks and refreshes at most twice", { uncachedItems = uncached }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    ns.OutsideData.Speed = function() return 5000 end
    local prices, ages, universe = {}, {}, {}
    for id = FIRST, FIRST + COUNT - 1 do
        prices[id], ages[id] = (id < FIRST + CHEAP) and 5000 or 9000, 0
        ns.Core.books[id] = { price = prices[id], qty = 1, nextPrice = 10000, at = ns.Adapter.Clock() }
        universe[#universe + 1] = id
    end
    local au = fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
    ns.Integrations.Start()
    ns.db.settings.scanMin, ns.db.settings.flipQty = 1, 3
    local today = ns.Core.Today()
    for id = FIRST, FIRST + COUNT - 1 do -- 30 days of history for every item; a 1g trend for the cheap ones
        local flat, unit = {}, (id < FIRST + CHEAP) and 10000 or 9000
        for d = 30, 1, -1 do flat[#flat + 1] = today - d; flat[#flat + 1] = unit end
        ns.db.prices[id] = flat
    end

    local asked, refreshes, yields = {}, 0, 0
    local itemInfo, refresh, after = ns.Adapter.ItemInfo, ns.Core.Refresh, ns.Adapter.After
    ns.Adapter.ItemInfo = function(id) asked[#asked + 1] = id; return itemInfo(id) end
    ns.Adapter.After = function(s, fn) if s == 0 then yields = yields + 1 end; return after(s, fn) end
    ns.Core.Refresh = function() refreshes = refreshes + 1; return refresh() end

    ctx.ok(#au.dbUpdate > 0, "SellThat registered for Auctionator's scan-done callback")
    au.scanDone() -- Auctionator finished a scan ...
    ctx.eq(ns.Core.sweeping, true, "the sweep yields to the game between chunks")
    au.scanDone() -- ... and reports it twice more: coalesced into one more sweep
    au.scanDone()
    for _, id in ipairs(uncached) do ctx.fire("GET_ITEM_INFO_RECEIVED", id, true) end
    settle(ctx, ns)
    ctx.eq(ns.Core.sweeping, false, "the sweep finished")
    ctx.ok(au.reads.price >= COUNT, "the sweep read the whole universe from Auctionator.Database.db")
    ctx.ok(au.reads.age <= COUNT * 2 + CHEAP * 4, "at most one extra sweep, got " .. au.reads.age .. " full reads")
    ctx.ok(refreshes <= 4, "at most 2 full refreshes for each of the 2 sweeps, got " .. refreshes)
    ctx.ok(yields >= COUNT / 400 - 1, "the sweep ran in chunks of at most 400 items")
    local allowed = {}
    for _, p in ipairs(ns.plan.picks) do allowed[p.itemID] = true end
    for _, s in ipairs(ns.Adapter.BagStacks()) do allowed[s.itemID] = true end
    for _, id in ipairs(asked) do ctx.ok(allowed[id], "no item data asked for flip-only item " .. id) end
    ctx.eq(#ns.db.scanSet, CHEAP, "only the qualifying items are kept for the flips")
    -- Auctionator's vendor cache holds merchant buy prices: the sweep never reads it.
    ctx.eq(au.reads.vendor, 0, "vendor price never asked, got " .. au.reads.vendor)
    ctx.ok(#ns.plan.picks > 0, "the plan has picks")

    -- In the game item data trickles in over minutes: a late arrival for a flip-only item refreshes nothing.
    local before = refreshes
    ctx.fire("GET_ITEM_INFO_RECEIVED", uncached[1], true)
    ctx.advance(2)
    ctx.eq(refreshes, before, "late item data for a flip-only item refreshes nothing")

    -- A bag change recomputes the bag rows only: the flip rows are the sweep's.
    local flips = ns.Core.flips
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.advance(2)
    ctx.eq(ns.Core.flips, flips, "flip rows kept from the sweep")

    -- A budget change re-plans without a sweep; a flip setting re-sweeps once.
    local reads = au.reads.price
    ctx.slash("/st set budgetcopper 50g")
    ctx.eq(au.reads.price, reads, "a budget change does not re-sweep")
    ctx.slash("/st set minprofit 2s")
    settle(ctx, ns)
    ctx.ok(au.reads.price - reads <= COUNT + CHEAP * 2, "a flip setting re-sweeps once")
end)
