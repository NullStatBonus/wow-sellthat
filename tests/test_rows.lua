-- What the report says (UI/Rows.lua, plain data): the design's copy, badges, reasons, ranking, and the finance
-- table; Confidence and Plot are pure too.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
for _, f in ipairs({ "Locales/enUS.lua", "Model/Rules.lua", "Model/Format.lua", "Model/Money.lua", "Model/Finance.lua",
    "Model/Ledger.lua", "Model/Flips.lua", "Model/Confidence.lua", "Model/Layout.lua", "Model/Plot.lua", "UI/Rows.lua" }) do H.load(f, ns) end
local Rows, C, Plot = ns.Rows, ns.Confidence, ns.Plot
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }

-- Confidence filters; it never changes a number.
local high = C.Rate({ points = 10, lo = 100, hi = 120, scanDays = 10 })
eq(high.level, "high", "many days, narrow spread, seen on every scan")
eq(C.Rate({ points = 10, lo = 100, hi = 120 }).level, "medium", "unknown scan record caps at Medium")
eq(C.Rate({ points = 10, lo = 100, hi = 120 }).capped, "unknown scans", "and says why")
eq(C.Rate({ points = 3, lo = 100, hi = 100, scanDays = 3 }).level, "low", "few price days")
eq(C.Rate({ points = 10, lo = 100, hi = 900, scanDays = 10 }).capped, "wide spread", "wide spread")
eq(C.Rate({ points = 10, lo = 100, hi = 100, scanDays = 10, worstCaseHouse = true }).level, "medium", "unknown house caps")
eq(C.SpreadPct(100, 150), 150, "spread percent")
eq(C.Rate({ points = 0, scanDays = 3, minPoints = 1 }).hide, "few points", "zero days hide")
eq(C.Rate({ points = 3, lo = 100, hi = 100, scanDays = 3, minPoints = 3 }).hide, nil, "equality passes")
eq(C.Rate({ points = 2, lo = 100, hi = 100, scanDays = 3, minPoints = 3 }).hide, "few points", "one day short hides")
eq(C.Rate({ points = 3, lo = 100, hi = 100, scanDays = 3 }).hide, "few points", "default requirement is 4")
eq(C.Rate({ points = 1, lo = 100, hi = 100, scanDays = 3, minPoints = 1 }).capped, nil, "meeting minPoints is not capped for few points")
eq(C.Rate({ points = 4, lo = 100, hi = 100, scanDays = 5, minPoints = 4 }).level, "medium", "under 7 points never rates High")
eq(C.Rate({ points = 10, lo = 100, hi = 120, scanDays = 10, unknownSupply = true }).level, "low", "unknown supply caps at Low")
eq(C.Rate({ points = 10, lo = 100, hi = 120, scanDays = 10, unknownSpeed = true }).level, "low", "unknown speed caps at Low")
eq(C.Rate({ points = 10, lo = 100, hi = 900, scanDays = 10, minPoints = 1 }).hide, nil, "a wide spread is a label only")
eq(C.Rate({ points = 10, lo = 100, hi = 100, scanDays = 10, provisional = true, minPoints = 1 }).hide, nil, "no trend is a label only")
eq(C.Rate({ points = 10, lo = 100, hi = 100, scanDays = 10, provisional = true, minPoints = 1 }).level, "low", "but labeled Low")
do -- a day expiring from the lookback, and repeated same-day observations (one per day in storage)
    local obs = { { day = 90, copper = 5 }, { day = 95, copper = 5 }, { day = 99, copper = 5 } }
    eq((C.Stats(obs, 100, 14)), 3, "three days in the window")
    eq((C.Stats(obs, 104, 14)), 2, "day 90 expired: 104 - 14 = 90 is out")
    eq(C.Rate({ points = (C.Stats(obs, 104, 14)), minPoints = 3 }).hide, "few points", "an expired day re-hides")
end

local function row(t) t.conf = t.conf or { level = "medium", factors = { { value = 10 }, { value = 100 }, {} } }; return t end
local ctx = { settings = S, scan = { day = 100 }, today = 100, now = 100 * 86400, hasAuctionator = true, atAH = true, house = "faction",
    plan = { budget = 100000, spent = 15000, picks = {} },
    rows = {
        row({ itemID = 1, kind = "sell", qty = 20, profit = 18000, marginBp = 9000, qualifies = true, shown = true, age = 0,
            basisUnit = 10, basisSource = "vendor", expectedUnit = 1000 }),
        row({ itemID = 2, kind = "sell", qty = 5, profit = 500, marginBp = 100, qualifies = false, reason = "below minimum profit", age = 0 }),
        row({ itemID = 3, kind = "flip", qty = 1, profit = 4000, marginBp = 4000, qualifies = true, shown = true, age = 0, buyUnit = 5000, sellUnit = 9500,
            pick = { qty = 3, profit = 12000, marginBp = 4000, partial = true } }),
        row({ itemID = 4, kind = "flip", qty = 1, profit = 9000, marginBp = 4000, qualifies = true, shown = true, age = 0, buyUnit = 5000, sellUnit = 9500 }),
        row({ itemID = 5, kind = "sell", qty = 1, qualifies = false, reason = "stale" }),
    } }
local entries, info = Rows.Opportunities(ctx)
local function kinds(list) local out = {} for _, e in ipairs(list) do out[#out + 1] = e.kind .. ":" .. (e.text or e.itemID) end return table.concat(out, " | ") end
eq(entries[1].kind, "note", "a coverage note leads: " .. kinds(entries))
eq(entries[1].text, "2 of 3 bag items have a profit estimate.", "bag items with a projection")
eq(entries[2].text, "Meets your profit goals", "the first group")
eq(entries[3].itemID, 1, "the qualifying sell row")
eq(entries[3].profit, H.coins("+1g 80s"), "signed, rounded down to the silver")
eq(entries[3].unitLabel, "Vendor value", "a vendor basis never looks like a purchase")
eq(entries[3].action, "sell", "Sell")
eq(entries[3].h, 40, "an item row is 40 high")
eq(entries[2].h, 24, "a group heading is 24 high")
eq(entries[3].confText, "Medium", "the second line in its three cells")
eq(entries[3].ageText, "Auctionator today", "age and source")
eq(entries[4].text, "Needs a price or cost", "groups follow the fixed order")
eq(entries[5].itemID, 5, "an item with no price")
eq(entries[5].profit, "Profit unknown.", "unknown is labeled, never zero")
eq(entries[5].action, nil, "no action without a projection")
eq(entries[6].text, "Below your profit goal", "then below goal")
eq(entries[7].line2:find(H.coins("Projected profit is 5s. Your goal is 1g 0s."), 1, true) ~= nil, true, "the real amounts: " .. entries[7].line2)
eq(info.waiting, 0, "nothing waits for price days")
eq(info.notice, nil, "no notice while rows show")
local buy = Rows.Opportunities({ page = "buy", settings = S, scan = { day = 100 }, hasAuctionator = true, atAH = true, house = "faction",
    plan = ctx.plan, rows = ctx.rows })
eq(buy[1].text, "Within your budget", "the plan first")
eq(buy[1].h, 52, "the heading carries the 28-high budget line")
eq(buy[1].budget, true, "and says so")
eq(buy[1].right, H.coins("Budget: 10g 0s. Planned cost: 1g 50s. Source: Gold on hand today."), "budget line with its source")
do
    local capped = { picks = ctx.plan.picks, spent = ctx.plan.spent, budget = 4000, budgetNote = "purse" }
    local unknown = { picks = ctx.plan.picks, spent = ctx.plan.spent, budget = 4000, budgetNote = "unknown" }
    local function line(plan) return Rows.Opportunities({ page = "buy", settings = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3, budgetCopper = 9000 },
        scan = { day = 100 }, hasAuctionator = true, atAH = true, house = "faction", plan = plan, rows = ctx.rows })[1].right end
    eq(line(capped), H.coins("Budget: 40s. Planned cost: 1g 50s. Source: Gold on hand today, below your fixed budget."), "a purse below the fixed budget says so")
    eq(line(unknown), H.coins("Budget: 40s. Planned cost: 1g 50s. Source: Fixed budget in Settings, gold on hand unknown."), "an unknown purse says so")
end
eq(buy[2].itemID, 3, "a picked flip, with the plan quantity")
eq(buy[2].qty, 3, "plan quantity")
eq(buy[2].line2:find("Quantity assumed", 1, true) ~= nil, true, "quantity is assumed")
eq(buy[2].line2:find("Limited by budget", 1, true) ~= nil, true, "a partial pick says so")
eq(buy[#buy].kind, "disclosure", "the other scan results close the list")
eq(buy[#buy].text, "Other scan results (1)", "counted")
eq(Rows.Reason(ctx.rows[4], S), "This purchase does not fit the remaining budget.", "budget exclusion")
eq(Rows.Reason(ctx.rows[1], S), "No number is available.", "no reason for a qualifying row")
eq(Rows.Reason(ctx.rows[2], S), H.coins("Projected profit is 5s. Your goal is 1g 0s."), "profit goal")
eq(Rows.Reason({ kind = "sell", profit = 1000, marginBp = 1000, reason = "below minimum margin" }, S), H.coins("Projected profit is 10s. Return is 10.0% gain. Your goal is 30.0% gain."), "margin goal formatted as percent gain")
eq(Rows.Reason({ kind = "sell", profit = 1000, marginBp = nil, reason = "below minimum margin" }, S), "Margin unknown (zero cost).", "nil margin handled cleanly")
eq(Rows.Reason(ctx.rows[5], S), "The price is too old. Run a full scan in Auctionator.", "stale copy without the age")
eq(Rows.Reason(ctx.rows[5], S, { today = 100, lastDay = function() return 97 end }), "The latest price is 3 days old. Your limit is 1 days.", "stale copy with the age")
eq(Rows.Status(ctx), "Full scan today. Time unknown.  ·  Faction house, 5% cut", "status line")
eq(Rows.Notice({ hasAuctionator = false }), "SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade.", "copy")
eq(Rows.Notice({ hasAuctionator = true, sweeping = true, page = "buy", scan = { day = 1 } }), "SellThat is reading prices. The buying plan will update when the scan is ready.", "copy")
eq(Rows.Notice({ hasAuctionator = true, sweeping = true, page = "sell", scan = { day = 1 } }), nil, "a sweep never blocks Sell")
eq(Rows.Notice({ hasAuctionator = true, scan = {} }), "SellThat has no full scan on record. Run a full scan in Auctionator.", "copy")
local b = Rows.Badges({ kind = "sell", bought = true, currentIgnored = true, worstCaseHouse = true, provisional = true })
eq(table.concat(b, ","), "Bought to resell,Provisional,15% cut assumed,Price from before you bought", "badges")
local detail = Rows.Detail(entries[3], ctx, { name = "Silk Cloth", quality = "Common", obs = { { day = 99, copper = 1000 } }, dateText = tostring })
eq(detail:find(H.coins("Vendor value per item: 10c (game vendor price)"), 1, true) ~= nil, true, "basis with its source")
eq(detail:find("Faction house, 5% cut per item", 1, true) ~= nil, true, "cut with its source")
eq(detail:find(H.coins("Daily prices: 99: 10s 0c"), 1, true) ~= nil, true, "dated prices")
local _, parts = Rows.Detail(entries[3], ctx, { name = "Silk Cloth", quality = "Common", obs = {}, dateText = tostring })
eq(parts.head:find("Silk Cloth", 1, true) ~= nil, true, "detail head is the name line")
eq(parts.prices:find("Vendor value per item", 1, true) ~= nil, true, "unit prices in their own block")
eq(parts.prices:find("Projected stack profit", 1, true), nil, "and nothing else in it")
eq(parts.body:find("Projected stack profit", 1, true) ~= nil, true, "the rest follows")

-- Suggested price, sale speed and the Buy order (spec: Suggested price, Sale speed gate, Profit per gold at risk).
do
    local post = row({ itemID = 11, kind = "sell", qty = 2, profit = 18000, marginBp = 9000, qualifies = true, shown = true, age = 0,
        basisUnit = 10, basisSource = "vendor", expectedUnit = 1000, suggest = { action = "post", unit = 999, floorUnit = 58, total = 1998 } })
    eq(Rows.Suggest(post), H.coins("Suggested price 9s 99c each"), "short suggestion for the sell bar")
    eq(Rows.Suggest(post, true), H.coins("Suggested price: 9s 99c each, 19s 98c for the stack. SellThat does not post."), "long suggestion for the detail")
    local crash = { suggest = { action = "hold", reason = "below 85% of trend" } }
    eq(Rows.Suggest(crash), "Hold: the price fell below 85% of the usual price", "a crash is held")
    eq(Rows.Suggest(crash, true):find("A crash is more often a dump", 1, true) ~= nil, true, "the reason is a sentence")
    eq(Rows.Suggest({ suggest = { action = "hold", reason = "floor above trend", floorUnit = 500 } }), "Hold: the usual price is below your profit goal", "floor above the trend")
    eq(Rows.Suggest({}), nil, "no suggestion without a trend")
    local e = { row = post, qty = 2, profit = H.coins("+1g 80s"), margin = "90.0%", level = "medium", confText = "Medium" }
    eq(Rows.Detail(e, ctx, { name = "Silk", quality = "Common", obs = {}, dateText = tostring }):find(H.coins("Suggested price: 9s 99c each"), 1, true) ~= nil, true, "the detail shows the suggestion")

    local unknown = row({ itemID = 12, kind = "flip", qty = 1, profit = 4000, marginBp = 4000, qualifies = true, shown = true, age = 0, buyUnit = 5000,
        sellUnit = 9500, route = "market", priceDays = 11, speed = { passes = true, source = "days" } })
    eq(Rows.Speed(unknown), "Sale speed unknown. A price was seen on 11 of the last 14 days.", "unknown speed is a labeled state")
    eq(table.concat(Rows.Badges(unknown), ","), "Quantity assumed,Sale speed unknown", "badge for unknown speed")
    local own = { speed = { passes = true, source = "own", soldPerDayMilli = 142 } }
    eq(Rows.Speed(own), "Sale speed: 0.14 sold per day, from your own auctions.", "own speed in sold per day")
    eq(Rows.Speed({}), nil, "no speed on a vendor flip")
    eq(Rows.Reason({ kind = "flip", reason = "slow seller" }, S), "Your own auctions of this item sell less than 0.1 a day.", "slow seller reason")
    eq(Rows.Reason({ kind = "flip", reason = "few price days" }, S), "This item has a price on fewer than 10 of the last 14 days.", "few price days reason")
    local ed = { row = unknown, qty = 1, profit = H.coins("+4s"), margin = "40.0%", level = "medium", confText = "Medium" }
    local text = Rows.Detail(ed, ctx, { name = "Herb", quality = "Common", obs = {}, dateText = tostring })
    eq(text:find(H.coins("Profit per 1g at risk is unknown. The vendor price is unknown."), 1, true) ~= nil, true, "unknown risk is labeled")
    unknown.riskBp = 2857
    eq(Rows.Detail(ed, ctx, { name = "Herb", quality = "Common", obs = {}, dateText = tostring }):find(H.coins("Profit per 1g at risk (cost plus deposit): 28s"), 1, true) ~= nil, true, "risk score shown as silver per 1g")

    -- Buy picks: the best profit per gold at risk first; the profit does not decide.
    local function pickRow(id, profit, risk) return row({ itemID = id, kind = "flip", qty = 1, profit = profit, marginBp = 4000, qualifies = true, shown = true,
        age = 0, buyUnit = 5000, sellUnit = 9500, pick = { qty = 1, profit = profit, marginBp = 4000, riskBp = risk } }) end
    local b2 = Rows.Opportunities({ page = "buy", settings = S, scan = { day = 100 }, hasAuctionator = true, atAH = true, house = "faction",
        plan = ctx.plan, rows = { pickRow(21, 9000, 1000), pickRow(22, 100, 3000), pickRow(23, 5000, 3000), pickRow(24, 8000, nil), pickRow(25, 7000, nil) } })
    local ids = {}
    for _, en in ipairs(b2) do if en.kind == "row" then ids[#ids + 1] = en.itemID end end
    eq(table.concat(ids, ","), "22,23,21,24,25", "equal scores by item ID, then lower scores, then unscored by profit")
end

-- Plot: at most 30 points for a sparkline; gaps break the line.
local obs = {}
for d = 1, 40 do if d ~= 35 then obs[#obs + 1] = { day = d, copper = 100 + d } end end
local pts = Plot.Spark(obs, 40, 30)
H.n = H.n + 1
assert(#pts <= 30, "sparkline points")
local lay = Plot.Layout(pts, 64, 18)
eq(#lay.dots, #pts, "one dot per observation")
eq(#lay.segments, #pts - 2, "a missing day breaks the line")
eq(Plot.Layout({ { day = 1, value = 5 }, { day = 2, value = 5 } }, 64, 18).dots[1].y, 9, "a flat series is centered")

-- Finance rows: no coverage says so; covered rows have three columns.
local M = ns.Money
local store = M.New({})
M.Observe(store, "A-R", "A", "R", 100 * 86400, 1000)
M.Record(store, "A-R", 100 * 86400 + 5, 1500, M.Attribute(500, { quest = true }))
local L2 = ns.Ledger.New({})
local f = { from = 98, to = 100, sources = ns.Finance.Sources(store, { "A-R" }, 98, 100), balances = ns.Finance.Balances(store, { "A-R" }, 98, 100),
    flips = L2:Summary({ owners = { ["A-R"] = true }, from = 98, to = 100 }), lots = { qty = 0, cost = 0 }, names = { ["A-R"] = "A" },
    dateText = tostring, mode = "values" }
local fe = Rows.Finance(f)
local texts = {}
for _, e in ipairs(fe) do texts[#texts + 1] = e.text end
local all = table.concat(texts, "|")
eq(all:find("Source records start on 100.", 1, true) ~= nil, true, "partial coverage named")
eq(all:find("No flips finished in this period.", 1, true) ~= nil, true, "empty flips copy")
eq(all:find("Included characters (1)", 1, true) ~= nil, true, "included characters")
eq(all:find("Daily balances", 1, true) ~= nil, true, "daily values")
-- Finished flip postings are selectable ledger rows: item, dates, cost, deposit with its source, projected and realized.
local L3 = ns.Ledger.New({})
local id1 = L3:Post({ itemID = 7, itemName = "Silk Cloth", qty = 2, buyout = 1000, basisUnit = 100, deposit = 30, depositSource = "client",
    house = "faction", time = 99 * 86400, flip = true, owner = "A-R" })
L3:Sale({ mailKey = "x", itemName = "Silk Cloth", bid = 1000, buyout = 1000, consignment = 50, qty = 2, time = 100 * 86400, owner = "A-R" })
local id2 = L3:Post({ itemID = 8, itemName = "Wool", qty = 1, bid = 500, basisUnit = nil, deposit = nil, house = "faction", time = 99 * 86400, flip = true, owner = "A-R" })
L3:Sale({ mailKey = "y", itemName = "Wool", bid = 500, buyout = 0, consignment = 25, time = 100 * 86400, owner = "A-R" })
local fin = L3:Finished({ owners = { ["A-R"] = true }, from = 98, to = 100 })
eq(#fin.done, 1, "one complete flip")
eq(#fin.incomplete, 1, "one without a deposit")
eq(fin.done[1].id, id1, "the complete one")
local f2 = { from = 98, to = 100, sources = f.sources, balances = f.balances, flips = L3:Summary({ owners = { ["A-R"] = true }, from = 98, to = 100 }),
    postings = fin, lots = f.lots, names = f.names, dateText = tostring, mode = "chart", selPost = id1 }
local fe2 = Rows.Finance(f2)
local flipRow, incompleteRow
for _, e in ipairs(fe2) do if e.kind == "flip" then if e.id == id1 then flipRow = e else incompleteRow = e end end end
eq(flipRow.text, "Silk Cloth", "item")
eq(flipRow.qtyText, "x2", "quantity")
eq(flipRow.cols[1], "100", "finish date")
eq(flipRow.line2:find("Posted 99.", 1, true) ~= nil, true, "posting date: " .. flipRow.line2)
eq(flipRow.line2:find(H.coins("Cost 1s 0c each."), 1, true) ~= nil, true, "cost per item: " .. flipRow.line2)
eq(flipRow.line2:find(H.coins("Deposit 30c (quoted by the game)."), 1, true) ~= nil, true, "deposit with its source: " .. flipRow.line2)
eq(flipRow.line3 ~= nil and flipRow.line3:find("Exact realized", 1, true) ~= nil, true, "the selected row shows the exact figures")
eq(flipRow.h, 56, "selected rows are taller")
eq(incompleteRow.line2:find("Deposit unknown (source unknown).", 1, true) ~= nil, true, "unknown stays unknown: " .. incompleteRow.line2)
eq(incompleteRow.line2:find("Minimum bid used.", 1, true) ~= nil, true, "bid-only is labeled")
eq(incompleteRow.cols[3], "unknown", "no realized number")
local seen = {}
for _, e in ipairs(fe2) do seen[#seen + 1] = e.text or "" end
eq(table.concat(seen, "|"):find("Incomplete results", 1, true) ~= nil, true, "incomplete rows sit under their own heading")
local none = Rows.Finance({ from = 1, to = 2, sources = ns.Finance.Sources(store, { "A-R" }, 1, 2), balances = {}, flips = f.flips,
    lots = f.lots, names = {}, dateText = tostring })
local t2 = {}
for _, e in ipairs(none) do t2[#t2 + 1] = e.text end
eq(table.concat(t2, "|"):find("No source records for these dates.", 1, true) ~= nil, true, "no coverage copy")
eq(table.concat(t2, "|"):find("SellThat has no gold record for this character.", 1, true) ~= nil, true, "no gold copy")

-- Gaps (G5.9): a series splits into runs at missing days; no segment joins across one; each gap is marked with the
-- missing days; a carried value is never a point.
local series = {}
for _, d in ipairs({ 1, 2, 3, 6, 7, 10 }) do series[#series + 1] = { day = d, value = d * 10 } end
local runs = Plot.Runs(series)
eq(#runs, 3, "three runs: 1-3, 6-7, 10")
eq(runs[1].first .. "-" .. runs[1].last .. "," .. runs[2].first .. "-" .. runs[2].last .. "," .. runs[3].first .. "-" .. runs[3].last,
    "1-3,4-5,6-6", "run indexes")
local gl = Plot.Layout(series, 100, 20)
eq(#gl.segments, 3, "segments only inside runs")
for _, s in ipairs(gl.segments) do
    H.n = H.n + 1
    assert(series[s[2]].day - series[s[1]].day == 1, "a segment spans consecutive days only")
end
eq(#gl.gaps, 2, "two gaps marked")
eq(gl.gaps[1].from .. "-" .. gl.gaps[1].to, "4-5", "first gap days")
eq(gl.gaps[2].from .. "-" .. gl.gaps[2].to, "8-9", "second gap days")
H.n = H.n + 1
assert(gl.gaps[1].x0 < gl.gaps[1].x1, "a gap lies between its two dots")
eq(#Plot.Layout({ { day = 1, value = 1 }, { day = 2, value = 1 } }, 10, 10).gaps, 0, "no gap in a full series")
eq(#Plot.Runs({}), 0, "empty series")
-- Downsampling must neither hide a gap nor invent one.
local Fin = ns.Finance
local long = {}
for d = 1, 300 do if d < 100 or d > 130 then long[#long + 1] = { day = d, value = d } end end
local ds = Fin.Downsample(long, 40)
local dl = Plot.Layout(ds, 100, 20)
local crosses = 0
for _, s in ipairs(dl.segments) do
    if ds[s[1]].day <= 99 and ds[s[2]].day >= 131 then crosses = crosses + 1 end
end
eq(crosses, 0, "no segment crosses the missing days 100-130 after downsampling")
eq(#dl.gaps, 1, "the gap survives downsampling")
eq(dl.gaps[1].from .. "-" .. dl.gaps[1].to, "100-130", "with its days")
local dense = {}
for d = 1, 300 do dense[d] = { day = d, value = d % 7 } end
eq(#Plot.Layout(Fin.Downsample(dense, 40), 100, 20).gaps, 0, "downsampling a full series invents no gap")

-- The Unrecorded change line: sources plus it add up to the day's change.
local gstore = M.New({})
M.Observe(gstore, "G-R", "G", "R", 86400 * 10, 1000)
M.Record(gstore, "G-R", 86400 * 10 + 5, 1500, { { "quest", 500 } })
M.Observe(gstore, "G-R", "G", "R", 86400 * 10 + 9, 1300)   -- 200 lost while the addon was off
local gsrc = Fin.Sources(gstore, { "G-R" }, 10, 10)
local ge = Rows.Finance({ from = 10, to = 10, sources = gsrc, balances = Fin.Balances(gstore, { "G-R" }, 10, 10), flips = f.flips,
    lots = { qty = 0, cost = 0 }, names = {}, dateText = tostring, mode = "chart" })
local unrec, total
for _, e in ipairs(ge) do
    if e.unrecorded then unrec = e end
    if e.total then total = e end
end
eq(unrec ~= nil, true, "an Unrecorded change line")
eq(unrec.text, "Unrecorded change", "named")
eq(unrec.cols[2], ns.Format.Coins(200), "the loss is in Paid")
eq(total.cols[3], ns.Rows.SignedExact(300), "the total row includes the unrecorded change, in exact copper")
eq(gsrc.total.net + gsrc.gap, 300 , "sources plus the unrecorded change equal the closing minus opening balance")

-- Search, category filter, ignore list, and itemStats detail line.
do
    eq(Rows.CategoryOf(7), "trade", "class 7 is trade goods")
    eq(Rows.CategoryOf(0), "consumable", "class 0 is consumables")
    eq(Rows.CategoryOf(2), "gear", "class 2 is gear")
    eq(Rows.CategoryOf(4), "gear", "class 4 is gear")
    eq(Rows.CategoryOf(9), "recipe", "class 9 is recipes")
    eq(Rows.CategoryOf(nil), "other", "unknown class falls into other")

    local names = { [101] = "Linen Cloth", [102] = "Major Healing Potion", [103] = "Copper Shortsword" }
    local classes = { [101] = 7, [102] = 0, [103] = 2 }
    local rows = {
        { kind = "sell", itemID = 101, qty = 20, profit = 5000, marginBp = 2000, shown = true, qualifies = true, conf = { level = "high", points = 5 } },
        { kind = "sell", itemID = 102, qty = 5, profit = 8000, marginBp = 3000, shown = true, qualifies = true, conf = { level = "high", points = 5 } },
        { kind = "sell", itemID = 103, qty = 1, profit = 3000, marginBp = 1500, shown = true, qualifies = true, conf = { level = "high", points = 5 } },
    }
    local base = {
        page = "sell", rows = rows, settings = { minProfit = 1000, minMarginBp = 1000, minPoints = 3, windowDays = 14 },
        itemName = function(id) return names[id] end,
        itemClass = function(id) return classes[id] end,
    }
    -- Search filter
    base.search = "potion"
    local e1, i1 = Rows.Sell(base)
    eq(i1.total, 1, "search matches only Major Healing Potion")
    eq(i1.filteredOut, 2, "two rows filtered out by search")
    -- Category filter
    base.search, base.category = "", "gear"
    local e2, i2 = Rows.Sell(base)
    eq(i2.total, 1, "category filter matches only Gear item")
    -- Ignore list hides item completely
    base.category, base.ignored = "all", { [101] = "Linen Cloth" }
    local e3, i3 = Rows.Sell(base)
    eq(i3.total, 2, "ignored item hidden from Sell")
    eq(i3.ignoredCount, 1, "ignored count tracked")
    -- Empty search result shows clear filter note
    base.search = "zzzznotfound"
    local e4, i4 = Rows.Sell(base)
    eq(i4.total, 0, "no matches for bogus query")
    eq(e4[1].text, "No items match your search or category filter.", "filter empty-state note")

    -- Detail pane includes player's own ledger history when itemStats is supplied
    local det = Rows.Detail(
        { row = { kind = "sell", itemID = 101, qty = 20, profit = 5000, marginBp = 2000 }, qty = 20, profit = H.coins("+50s"), margin = "20%", level = "high" },
        base,
        { name = "Linen Cloth", obs = {}, itemStats = { posts = 4, sold = 3, expired = 1, realized = 12000, avgSaleHours = 5 } }
    )
    eq(det:find("Your ledger: 4 posted (3 sold, 1 expired)", 1, true) ~= nil, true, "detail shows item ledger counts")
    eq(det:find("Avg sale 5h", 1, true) ~= nil, true, "detail shows average sale time")

    -- Buy budget note names cheapest qualifying flip and shows exact copper for sub-1s budgets
    local buyRows = {
        { kind = "flip", itemID = 10554, qty = 1, buyUnit = 200, profit = 1700, marginBp = 8500, qualifies = true, shown = true },
        { kind = "flip", itemID = 2054, qty = 1, buyUnit = 599, profit = 8900, marginBp = 14800, qualifies = true, shown = true },
    }
    local buyEntries = Rows.Buy({
        page = "buy", rows = buyRows, plan = { budget = 58, spent = 0, picks = {} },
        settings = { minProfit = 1000, minMarginBp = 1000, minPoints = 3, windowDays = 10 },
    })
    eq(buyEntries[2].text, H.coins("No qualifying purchase fits your 58c budget. Cheapest qualifying flip is 2s 0c."), "budget note shows sub-1s budget and cheapest flip")

    -- Multi-select quality filter: filters Sell & Buy rows by any combination of qualities
    local qMap = { [101] = 1, [102] = 2, [103] = 3 }
    local qRows = {
        { kind = "sell", itemID = 101, qty = 1, profit = 5000, marginBp = 2000, qualifies = true, shown = true },
        { kind = "sell", itemID = 102, qty = 1, profit = 6000, marginBp = 2000, qualifies = true, shown = true },
        { kind = "sell", itemID = 103, qty = 1, profit = 7000, marginBp = 2000, qualifies = true, shown = true },
    }
    local _, qiAll = Rows.Sell({ page = "sell", rows = qRows, settings = S, qualities = {}, itemQuality = function(id) return qMap[id] end })
    eq(qiAll.total, 3, "empty quality map matches all items")
    local _, qiMulti = Rows.Sell({ page = "sell", rows = qRows, settings = S, qualities = { [2] = true, [3] = true }, itemQuality = function(id) return qMap[id] end })
    eq(qiMulti.total, 2, "multi-select quality filter keeps Uncommon + Rare only")

    -- Buy strategy filter (All / Vendor / Dips / Rising) and Rising badges
    local stratRows = {
        { kind = "flip", route = "market", itemID = 201, qty = 1, buyUnit = 1000, profit = 5000, marginBp = 5000, qualifies = true, shown = true, pick = { qty = 1, profit = 5000 } },
        { kind = "flip", route = "rising", risingGainBp = 4500, speculative = true, itemID = 202, qty = 1, buyUnit = 1000, profit = 1500, marginBp = 1500, qualifies = true, shown = true, pick = { qty = 1, profit = 1500 } },
        { kind = "flip", route = "vendor", itemID = 203, qty = 1, buyUnit = 15000, sellUnit = 15300, profit = 300, marginBp = 200, qualifies = true, shown = true, pick = { qty = 1, profit = 300 } },
    }
    local bDips = Rows.Buy({ page = "buy", rows = stratRows, buyMode = "dips", plan = { budget = 100000, spent = 1000, picks = { { itemID = 201 } } }, settings = S })
    local bRise = Rows.Buy({ page = "buy", rows = stratRows, buyMode = "rising", plan = { budget = 100000, spent = 1000, picks = { { itemID = 202 } } }, settings = S })
    local bVend = Rows.Buy({ page = "vendor", rows = stratRows, vendorPlan = { budget = 100000, spent = 15000, picks = { { itemID = 203 } } }, settings = S })
    local bBuyAll = Rows.Buy({ page = "buy", rows = stratRows, buyMode = "all", plan = { budget = 100000, spent = 2000, picks = { { itemID = 201 }, { itemID = 202 } } }, settings = S })
    local bWatch = Rows.Buy({ page = "buy", rows = stratRows, buyMode = "watchlist", watchlist = { [201] = true, [203] = true }, plan = { budget = 100000, spent = 16000, picks = { { itemID = 201 }, { itemID = 203 } } }, settings = S })
    local dipCount, riseCount, vendCount, buyAllCount, watchCount = 0, 0, 0, 0, 0
    for _, e in ipairs(bDips) do if e.kind == "row" then dipCount = dipCount + 1 end end
    for _, e in ipairs(bRise) do if e.kind == "row" then riseCount = riseCount + 1 end end
    for _, e in ipairs(bVend) do if e.kind == "row" then vendCount = vendCount + 1 end end
    for _, e in ipairs(bBuyAll) do if e.kind == "row" then buyAllCount = buyAllCount + 1 end end
    for _, e in ipairs(bWatch) do if e.kind == "row" then watchCount = watchCount + 1 end end
    eq(dipCount, 1, "dips mode shows only dip flips")
    eq(riseCount, 1, "rising mode shows only rising flips")
    eq(vendCount, 1, "dedicated vendor page shows only vendor flips")
    eq(buyAllCount, 1, "Picks excludes speculative and vendor flips")
    eq(watchCount, 2, "watchlist mode shows only pinned items")
    local ov4 = Rows.Overview(stratRows, { budget = 100000, spent = 2000 }, nil, { budget = 100000, spent = 15000 })
    eq(ov4.buyCount, 2, "Overview counts market flips separately")
    eq(ov4.vendorCount, 1, "Overview counts vendor flips separately")
    eq(ov4.vendorProfit, 300, "Overview sums vendor flip profit separately")

    -- Sort modes across reports: default profit desc on Vendor, plus margin, price, and name sorting.
    local vSortRows = {
        { kind = "flip", route = "vendor", itemID = 301, qty = 1, buyUnit = 5000, sellUnit = 5200, profit = 200, marginBp = 400, qualifies = true, shown = true, vendorPick = { qty = 1, profit = 200, marginBp = 400 } },
        { kind = "flip", route = "vendor", itemID = 302, qty = 1, buyUnit = 2000, sellUnit = 2900, profit = 900, marginBp = 4500, qualifies = true, shown = true, vendorPick = { qty = 1, profit = 900, marginBp = 4500 } },
        { kind = "flip", route = "vendor", itemID = 303, qty = 1, buyUnit = 500, sellUnit = 1000, profit = 500, marginBp = 10000, qualifies = true, shown = true, vendorPick = { qty = 1, profit = 500, marginBp = 10000 } },
    }
    local function pickIDs(entries)
        local ids = {}
        for _, e in ipairs(entries) do if e.kind == "row" then ids[#ids + 1] = e.itemID end end
        return ids
    end
    local vDef = pickIDs(Rows.Buy({ page = "vendor", rows = vSortRows, vendorPlan = { budget = 100000, spent = 7500, picks = {} }, settings = S }))
    eq(vDef[1], 302, "Buy to Vendor defaults to highest profit gained first (900c)")
    eq(vDef[2], 303, "Buy to Vendor second highest profit (500c)")
    eq(vDef[3], 301, "Buy to Vendor third highest profit (200c)")
    local vMarg = pickIDs(Rows.Buy({ page = "vendor", sortBy = "margin", rows = vSortRows, vendorPlan = { budget = 100000, spent = 7500, picks = {} }, settings = S }))
    eq(vMarg[1], 303, "sortBy=margin puts 100% margin first")
    local vPrice = pickIDs(Rows.Buy({ page = "vendor", sortBy = "price", rows = vSortRows, vendorPlan = { budget = 100000, spent = 7500, picks = {} }, settings = S }))
    eq(vPrice[1], 303, "sortBy=price puts lowest buy price (500c) first")
    local vName = pickIDs(Rows.Buy({ page = "vendor", sortBy = "name", rows = vSortRows, vendorPlan = { budget = 100000, spent = 7500, picks = {} }, settings = S,
        itemName = function(id) return ({ [301] = "Alpha", [302] = "Zeta", [303] = "Beta" })[id] end }))
    eq(vName[1], 301, "sortBy=name puts Alpha first")
    eq(vName[2], 303, "sortBy=name puts Beta second")
    eq(vName[3], 302, "sortBy=name puts Zeta third")
    local vGone = pickIDs(Rows.Buy({ page = "vendor", rows = vSortRows, gone = { [302] = true }, vendorPlan = { budget = 100000, spent = 5500, picks = {} }, settings = S }))
    eq(#vGone, 2, "gone item 302 hidden from Buy to Vendor")
    eq(vGone[1], 303, "next highest profit item becomes first")

    -- Qualifying flip in Other scan results still carries a working Buy action button.
    local bOther = Rows.Buy({
        page = "buy",
        open = { other = true },
        rows = {
            { kind = "flip", route = "market", itemID = 401, qty = 1, buyUnit = 60000, sellUnit = 120000, profit = 54000, marginBp = 9000, qualifies = true, shown = true },
        },
        plan = { budget = 50000, spent = 0, picks = {} },
        settings = S,
    })
    local foundOtherBuy = false
    for _, e in ipairs(bOther) do if e.kind == "row" and e.itemID == 401 and e.action == "buy" then foundOtherBuy = true end end
    eq(foundOtherBuy, true, "qualifying flip in Other scan results still offers Buy button")

    -- NPC -> AH mode renders limited-stock NPC restock picks sorted by profit.
    local npcEntries, npcInfo = Rows.Opportunities({
        page = "vendor",
        vendorMode = "npc",
        npcPicks = {
            { itemID = 501, name = "Recipe: Cheap", npcBuy = 1000, marketUnit = 5000, profit = 3750, marginBp = 37500, npc = "Vendor A", zone = "Feralas", faction = "both" },
            { itemID = 502, name = "Formula: Big", npcBuy = 20000, marketUnit = 250000, profit = 217500, marginBp = 108750, npc = "Vendor B", zone = "Moonglade", faction = "both" },
        },
        npcSkipped = 1,
        settings = S,
    })
    eq(npcInfo.total, 2, "two NPC restock recipes rendered")
    eq(npcEntries[2].itemID, 502, "highest profit NPC recipe first")
    local badges = Rows.Badges(stratRows[2])
    eq(badges[1], "Rising +45%", "rising badge shows observed climb")
    eq(badges[2], "Speculative", "rising row carries Speculative badge")

    -- Finance performance leaderboard (ST-010): Format.Duration, Fin.Performance, Top performers & Capital traps.
    eq(ns.Format.Duration(nil), "unknown", "nil duration is unknown")
    eq(ns.Format.Duration(0), "0h", "zero hours")
    eq(ns.Format.Duration(18), "18h", "under 48h stays in hours")
    eq(ns.Format.Duration(72), "3d", "48h+ formats in days")

    local PL = ns.Ledger.New({})
    local t0 = 100 * 86400
    -- Winner: acquired 12h before sale, sold for 2000 profit on 1000 basis
    PL:Post({ itemID = 301, itemName = "Swiftthistle", qty = 1, buyout = 3158, basisUnit = 1000, deposit = 50,
        depositSource = "client", house = "faction", time = t0, acquiredTime = t0 - 12 * 3600, flip = true, owner = "A-R" })
    PL:Sale({ mailKey = "st10-1", itemName = "Swiftthistle", bid = 3158, buyout = 3158, consignment = 158, qty = 1,
        time = t0 + 3600, owner = "A-R" })
    -- Capital trap: 2 expired postings burning 200c deposit each
    local ex1 = PL:Post({ itemID = 302, itemName = "Heavy BoE", qty = 1, buyout = 5000, basisUnit = 1000, deposit = 200,
        depositSource = "client", house = "faction", time = t0, flip = true, owner = "A-R" })
    PL:Expire(ex1, t0 + 86400)
    local ex2 = PL:Post({ itemID = 302, itemName = "Heavy BoE", qty = 1, buyout = 5000, basisUnit = 1000, deposit = 200,
        depositSource = "client", house = "faction", time = t0, flip = true, owner = "A-R" })
    PL:Expire(ex2, t0 + 86400)

    local perf = ns.Finance.Performance(PL, { "A-R" }, 98, 102)
    eq(#perf.winners, 1, "one top performer")
    eq(#perf.traps, 1, "one capital trap")
    local pEntries = Rows.Finance({ from = 98, to = 102, sources = f.sources, balances = f.balances,
        flips = PL:Summary({ owners = { ["A-R"] = true }, from = 98, to = 102 }),
        performance = perf, isIgnored = function(id) return false end,
        lots = { qty = 0, cost = 0 }, names = f.names, dateText = tostring, mode = "chart" })
    local winRow, trapRow, hasWinHead, hasTrapHead
    for _, e in ipairs(pEntries) do
        if e.kind == "header" and e.text == "Top performers" then hasWinHead = true end
        if e.kind == "header" and e.text == "Capital traps" then hasTrapHead = true end
        if e.kind == "perf" and e.perfKind == "winner" then winRow = e end
        if e.kind == "perf" and e.perfKind == "trap" then trapRow = e end
    end
    eq(hasWinHead, true, "top performers header present")
    eq(hasTrapHead, true, "capital traps header present")
    eq(winRow.text, "Swiftthistle", "winner name")
    eq(winRow.cols[1], "100.0%", "winner win rate")
    eq(winRow.cols[2]:find("/d", 1, true) ~= nil, true, "winner RoC/day formatted: " .. winRow.cols[2])
    eq(winRow.line2:find("Hold 13h", 1, true) ~= nil, true, "winner hold time: " .. winRow.line2)
    eq(winRow.canIgnore, false, "winners do not show Ignore button")
    eq(trapRow.text, "Heavy BoE", "trap name")
    eq(trapRow.cols[1], "0.0%", "trap win rate")
    eq(trapRow.cols[2], H.coins("4s 0c"), "trap deposits lost")
    eq(trapRow.cols[3], H.coins("-4s 0c"), "trap realized loss")
    eq(trapRow.canIgnore, true, "unignored trap enables 1-click Ignore")
    local ignTrap = Rows.PerfEntry(perf.traps[1], "trap", true)
    eq(ignTrap.canIgnore, false, "already-ignored trap hides Ignore button")
    eq(ignTrap.line2:find("Ignored", 1, true) ~= nil, true, "ignored trap labeled")
end

do
    local args = { buyUnit = 80000, buyAge = 0, trend = 100000, spreadBp = 100, cutBp = 500,
        minMarginBp = 1000, soldPerDayMilli = 10000 }
    local route, target, _, limit = ns.Rules.BuyRoute(args)
    local row = { kind = "flip", route = route, sellUnit = target, maxBuy = limit, speed = { source = "outside" } }
    eq(Rows.ChartZone(row).zoneCopper, 82608, "liquid chart uses margin and slippage")
    eq(Rows.Badges(row)[1], "Market sales", "external evidence")
    row.speed.source = "own"
    eq(Rows.Badges(row)[1], "Your sales", "personal evidence")
    args.buyUnit, args.soldPerDayMilli = 70000, nil
    row.maxBuy = select(4, ns.Rules.BuyRoute(args))
    eq(Rows.ChartZone(row).zoneCopper, 70000, "slow item uses 70 percent")
    row.route = "vendor"
    eq(Rows.ChartZone(row), nil, "vendor has no market ceiling")
end

H.done()
