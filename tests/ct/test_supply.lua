-- "Require market supply count" applies only while SellThat Companion data is current, and the Settings item
-- summary names a missing price source.
-- ct.test
local ct = ...
local H = require("helpers")

local SILK, WOOL = 4306, 2592

-- Two cheap buys today. The Companion file has a listed count for silk only.
local function setup(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 1000000 })
    H.market(ctx, { [SILK] = 5000, [WOOL] = 5000 })
    local s = ns.db.settings
    s.scanMin, s.flipQty, s.minPoints, s.minProfit, s.minMarginBp, s.budgetBp = 1, 3, 3, 3000, 3000, 1000
    ns.OutsideData.Speed = function() return 6000 end
    H.tiers(ctx, { [SILK] = 5000, [WOOL] = 5000 }, 3, 10000)
    H.history(ctx, { SILK, WOOL }, 10000)
    return ns
end

-- ageDays: age of the export. itemAge: age of the newest price day of the counted item (default 0).
local function attach(ns, ageDays, itemAge)
    local p = ns.Prices.Encode({ { day = ns.Core.Today() - (itemAge or 0), copper = 5000 } })
    ns.OutsideData.Attach({ items = { [SILK] = { q = 3, p = p }, [WOOL] = {} }, generatedAt = ns.Core.Now() - (ageDays or 0) * 86400 })
    ns.Integrations.Start() -- as at login, where the data file is already loaded
end

local function sweep(ctx, ns)
    ns.Core.Sweep()
    H.settle(ctx, ns)
    local found = {}
    for _, r in ipairs(ns.Core.flips or {}) do found[r.itemID] = true end
    return found[SILK] or false, found[WOOL] or false
end

local function buyNotes(ctx, ns)
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("buy")
    local out = {}
    for _, e in ipairs((ns.Rows.Buy(v:OppContext()))) do
        if e.kind == "note" then out[#out + 1] = e.text end
    end
    return table.concat(out, "\n")
end

ct.test("supply count: with Companion data, Buy hides an item whose listed count is unknown", function(ctx)
    local ns = setup(ctx)
    attach(ns)
    local silk, wool = sweep(ctx, ns)
    ctx.eq(silk, true, "a counted item stays")
    ctx.eq(wool, false, "an uncounted item is hidden")
end)

ct.test("supply count: without Companion data nothing is hidden", function(ctx)
    local ns = setup(ctx)
    local silk, wool = sweep(ctx, ns)
    ctx.eq(silk, true)
    ctx.eq(wool, true)
end)

ct.test("supply count: the option turned off hides nothing", function(ctx)
    local ns = setup(ctx)
    attach(ns)
    ctx.slash("/st set requiresupply off")
    local silk, wool = sweep(ctx, ns)
    ctx.eq(silk, true)
    ctx.eq(wool, true)
    ctx.slash("/st set requiresupply on")
    H.settle(ctx, ns)
    ctx.eq(#ns.Core.flips, 1, "on again, the uncounted item is hidden")
end)

ct.test("supply count: the export limit is the price age limit", function(ctx)
    local ns = setup(ctx)
    local limit = ns.db.settings.maxAgeDays
    attach(ns, limit, limit)
    local silk, wool = sweep(ctx, ns)
    ctx.eq(silk, true, "maxAgeDays old data is current")
    ctx.eq(wool, false, "current data enforces the count")
    attach(ns, limit + 1, limit + 1)
    silk, wool = sweep(ctx, ns)
    ctx.eq(silk, true, "old data hides nothing")
    ctx.eq(wool, true, "old data hides nothing")
    ctx.eq(ns.Core.flipsNoSupply, 0)
    ctx.ok(not buyNotes(ctx, ns):find(ns.OutsideData.SupplyAdvice(), 1, true), "no supply note")
    ctx.eq(ns.db.settings.requireSupply, true, "the stored setting is untouched")
end)

ct.test("supply count: an old item day in a new export has no count", function(ctx)
    local ns = setup(ctx)
    local limit = ns.db.settings.maxAgeDays
    attach(ns, 0, limit)
    ctx.eq(ns.OutsideData.ListedQty(SILK, ns.Core.Today(), limit), 3)
    attach(ns, 0, limit + 1)
    ctx.eq(ns.OutsideData.ListedQty(SILK, ns.Core.Today(), limit), nil)
    local silk = sweep(ctx, ns)
    ctx.eq(silk, false, "current data hides an item with an old count")
    local advice = ns.OutsideData.SupplyAdvice()
    ctx.ok(buyNotes(ctx, ns):find(advice, 1, true), "the empty Buy page says: " .. advice)
    ctx.ok(advice:find("Browse the AH", 1, true) or advice:find("browse the AH", 1, true), "browse")
    ctx.eq(advice:find("Run SellThat Companion", 1, true) ~= nil, ctx.client ~= "era", "sync advice on Forever only")
end)

ct.test("Settings summary names a missing price source, not a missing scan", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    ctx.ok(S.Open("home"))
    local function summary() return S.controls.showReport:GetParent().t1:GetText() end
    ctx.eq(ns.Integrations.Active("auctionator"), false, "no price source")
    ctx.eq(summary(), "SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade.")
    H.market(ctx, { [SILK] = 5000 })
    ns.db.scan.day, ns.db.scan.time = nil, nil
    S.Redraw()
    ctx.eq(summary(), "Run a full scan in Auctionator.", "with Auctionator, the scan is what is missing")
end)
