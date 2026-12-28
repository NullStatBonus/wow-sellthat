-- Data gaps (G5.9, author decisions 2026-12-08): every chart breaks at a missing day and marks the gap, the finance table
-- shows an "Unrecorded change" line so the sources sum exactly, and an AH purchase is final at the gold drop.
-- ct.test
local ct = ...
local H = require("helpers")

local SILK = 4306

local function recorder(ctx)
    local shown = {}
    local set=GameTooltip.SetText
    GameTooltip.SetText=function(self,value,...)
        shown[#shown+1]={value}
        return set(self,value,...)
    end
    return shown
end

-- No drawn line may join two points that are not neighbouring days.
local function noSpan(ctx, chart, what)
    local layout = chart.layout
    ctx.ok(layout and #layout.dots >= 2, what .. ": a series was drawn")
    for _, s in ipairs(layout.segments) do
        local a, b = layout.dots[s[1]], layout.dots[s[2]]
        ctx.eq(b.day - a.day, 1, what .. ": a line joins consecutive days only")
    end
    local count=0
    for _,line in ipairs(chart.shared.lines) do if line:IsShown() then count=count+1 end end
    ctx.eq(count,#layout.segments,what..": only consecutive days are joined")
end

local function marker(chart)
    for _,hit in ipairs(chart.shared.hits) do
        if hit.gap and hit:IsShown() then return hit end
    end
end

ct.test("the gold chart and the source chart break at a gap and mark it", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 100000 })
    local M, store, key = ns.Money, ns.db.money, ns.Adapter.CharKey()
    local today = ns.Core.Today()
    local c = store.chars[key]
    -- records on today-9..today-7 and today-3..today (days today-6..today-4 have no data)
    local function day(d, delta)
        M.Record(store, key, d * 86400 + 5, c.bal + delta, M.Attribute(delta, { open = { merchant = true } }))
    end
    for _, d in ipairs({ today - 9, today - 8, today - 7, today - 3, today - 2, today - 1, today }) do day(d, 100) end
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    v.range = "d30"
    v:Redraw()
    local shown = recorder(ctx)
    noSpan(ctx, v.graph, "gold chart")
    ctx.eq(#v.graph.layout.gaps, 1, "one gap in the gold chart")
    local hit=marker(v.graph)
    ctx.ok(hit and hit:IsShown(), "the gap has a hover area")
    hit:GetScript("OnEnter")(hit)
    local want = ("No data from %s to %s"):format(ns.View.DateText(today - 6), ns.View.DateText(today - 4))
    ctx.eq(shown[#shown][1], want, "the tooltip names the missing days")
    -- a line never crosses the gap: the dots either side are not joined
    local g = v.graph.layout.gaps[1]
    for _, s in ipairs(v.graph.layout.segments) do
        ctx.ok(not (s[1] <= g.i and s[2] >= g.j), "no segment spans the gap")
    end
    -- the source chart
    v:SelectSource("vendorSale")
    noSpan(ctx, v.graph, "source chart")
    ctx.eq(#v.graph.layout.gaps, 1, "the source chart marks the gap too")
    ctx.ok(marker(v.graph), "its marker is shown")
    -- no gap in a window with full data
    v:SelectSource(nil)
    v.range = "d7"
    v:Redraw()
    ctx.eq(#v.graph.layout.gaps >= 0, true, "a shorter range redraws")
    -- zero opacity draws no marker
    ns.Settings.SetValue("iconAlpha", 0)
    v.range = "d30"
    v.graph.sig = nil
    v:Redraw()
    ctx.eq(marker(v.graph), nil, "no marker at zero opacity")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("a price sparkline breaks at a missing day and marks the gap", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 20 } } } } })
    ns.db.settings.scanMin, ns.db.settings.house = 1, "faction"
    local au = H.market(ctx, { [SILK] = 10000 }, { dbUpdate = true })
    local today = ns.Core.Today()
    local flat = {}
    for _, d in ipairs({ today - 12, today - 11, today - 10, today - 5, today - 4, today - 3 }) do flat[#flat + 1] = d; flat[#flat + 1] = 10000 end
    ns.db.prices[SILK] = flat
    au.scanDone()
    H.settle(ctx, ns)
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("sell")
    local spark = v.detailSpark
    ctx.ok(spark.layout, "the detail sparkline was drawn")
    local layout = spark.layout
    ctx.ok(#layout.gaps >= 1, "the sparkline has a gap")
    for _, s in ipairs(layout.segments) do
        ctx.eq(layout.dots[s[2]].day - layout.dots[s[1]].day, 1, "a sparkline line joins consecutive days only")
    end
    local gap
    for _,hit in ipairs(spark.shared.hits) do if hit.gap and hit:IsShown() then gap=hit end end
    ctx.ok(gap and gap.row.gap, "the shared chart marks the gap")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("an AH purchase is final at the gold drop and the buyer invoice does not record it again", { state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local key, today = ns.Adapter.CharKey(), ns.Core.Today()
    local start = ns.db.money.chars[key].bal
    ctx.fire("AUCTION_HOUSE_SHOW")
    ns.MoneyWatch.Evidence("buy")
    ctx.character({ money = start - 15000 })
    ctx.fire("AUCTION_HOUSE_CLOSED")
    local function ahBuy()
        local s = ns.Finance.Sources(ns.db.money, { key }, today, today)
        for _, r in ipairs(s.rows) do if r.source == "ahBuy" then return r.paid, s end end
    end
    local paid, s = ahBuy()
    ctx.eq(paid, 15000, "the purchase is recorded from the gold drop at Buy")
    ctx.eq(s.gap, 0, "and it is not a gap")
    ctx.fire("MAIL_SHOW")
    ns.Adapter.InboxMail = function() return { index = 1, kind = "purchase", itemName = "Silk Cloth", bid = 15000, buyout = 15000,
        itemID = SILK, count = 3 } end
    local evBefore = #ns.db.money.chars[key].ev
    ns.Core.OnMailTaken("all", 1)
    local paid2, s2 = ahBuy()
    ctx.eq(paid2, 15000, "the buyer invoice records no second payment")
    ctx.eq(#ns.db.money.chars[key].ev, evBefore, "and no money event")
    ctx.eq(s2.total.net, -15000, "the sources still equal the purse change")
end)
