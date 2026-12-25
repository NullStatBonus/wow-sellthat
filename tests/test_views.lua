-- The Sell and Buy pages as data (UI/Rows.lua): the reason groups and their order, the one trust exclusion (price days
-- seen < the player's requirement, equality passes) with its counted disclosure, the first-visit and empty-state copy,
-- and the buy plan with its other scan results. No frames.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
for _, f in ipairs({ "Locales/enUS.lua", "Model/Rules.lua", "Model/Format.lua", "Model/Money.lua", "Model/Finance.lua", "Model/Ledger.lua",
    "Model/Confidence.lua", "Model/Layout.lua", "Model/Prices.lua", "UI/Rows.lua" }) do H.load(f, ns) end
local Rows, C = ns.Rows, ns.Confidence
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
local function conf(points, need) return C.Rate({ points = points, lo = 100, hi = 100, scanDays = 3, minPoints = need or S.minPoints }) end
local function sell(id, t)
    t.itemID, t.kind, t.qty, t.age = id, "sell", t.qty or 1, t.age or 0
    t.conf = t.conf or conf(5)
    t.conf.factors = t.conf.factors or { { value = 5 }, { value = 100 }, {} }
    return t
end
local function ctxOf(rows, extra)
    local c = { settings = S, scan = { day = 100 }, today = 100, now = 100 * 86400, hasAuctionator = true, atAH = true, house = "faction",
        plan = { budget = 0, spent = 0, picks = {} }, rows = rows, open = {} }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function find(entries, pred) for _, e in ipairs(entries) do if pred(e) then return e end end end
local function rowsOf(entries) local out = {} for _, e in ipairs(entries) do if e.kind == "row" then out[#out + 1] = e.itemID end end return out end
local function heads(entries) local out = {} for _, e in ipairs(entries) do if e.kind == "header" or e.kind == "disclosure" then out[#out + 1] = e.text end end return out end
local function noteTexts(entries) local out = {} for _, e in ipairs(entries) do if e.kind == "note" then out[#out + 1] = e.text end end return out end

-- 1. Every owned row appears once, in the fixed group order; only the qualifying group offers an action.
local rows = {
    sell(1, { profit = 18000, marginBp = 9000, qualifies = true, shown = true, basisUnit = 10, basisSource = "vendor", expectedUnit = 1000 }),
    sell(2, { profit = 50000, marginBp = 9000, qualifies = true, shown = true }),
    sell(3, { profit = 20000, qualifies = true, hoard = true }),
    sell(4, { reason = "unknown basis" }),
    sell(5, { profit = 700, marginBp = 100, reason = "vendor pays more", vendorIsBetter = true }),
    sell(6, { profit = 500, marginBp = 100, reason = "below minimum profit" }),
    sell(7, { profit = 20000, marginBp = 900, reason = "below minimum margin" }),
    sell(8, { profit = 400000, marginBp = 9000, qualifies = true, shown = true, conf = conf(1) }),
    sell(9, { reason = "stale", conf = conf(0) }),
    sell(10, { profit = -300, marginBp = 0, reason = "below minimum profit" }),
}
local entries, info = Rows.Sell(ctxOf(rows))
local want = { "Meets your profit goals", "Sell to vendor instead", "Kept or unavailable to sell", "Needs a price or cost",
    "Below your profit goal", "Below your return goal", "Waiting for price days (2)" }
eq(table.concat(heads(entries), "|"), table.concat(want, "|"), "the groups in the fixed order, the disclosure last")
eq(table.concat(rowsOf(entries), ","), "2,1,5,3,4,6,10,7", "highest projection first inside a group, owned rows once, waiting rows collapsed")
eq(#rowsOf(entries) + info.waiting, #rows, "every owned row is counted once")
for _, e in ipairs(entries) do
    if e.kind == "row" then eq(e.action ~= nil, e.itemID == 1 or e.itemID == 2, "only a qualifying, trusted row offers an action: " .. e.itemID) end
end
local function row(id) return find(entries, function(e) return e.itemID == id end) end
eq(row(3).reason, "KeepThat keeps this item.", "kept")
eq(row(4).reason, "The purchase cost and vendor value are unknown.", "missing input")
eq(row(4).profit, "Profit unknown.", "unknown is a labeled dash, not zero")
eq(row(5).reason, "A vendor pays at least as much after auction fees.", "vendor")
eq(row(5).profit, H.coins("+7s"), "the signed projection still shows")
eq(row(6).reason, H.coins("Projected profit is 5s. Your goal is 1g 0s."), "profit goal with real amounts")
eq(row(10).reason, H.coins("Projected loss is 3s."), "a loss says so")
eq(row(7).reason, H.coins("Projected profit is 2g 0s. Return is 9.0% gain. Your goal is 30.0% gain."), "return goal")
eq(entries[info.blockIndex].text, "Sell to vendor instead", "Review lands on the first group that blocks")

-- 2. The disclosure opens on request: Low trust rows are inspection only, with their real counts, known profit first.
entries = Rows.Sell(ctxOf(rows, { open = { waiting = true } }))
local w8, w9 = find(entries, function(e) return e.itemID == 8 end), find(entries, function(e) return e.itemID == 9 end)
eq(w8.confText, "Low trust", "labeled Low trust")
eq(w8.action, nil, "no action even when the money passes")
eq(w8.enabled, false, "and nothing enabled")
eq(w8.reason, "Price seen on 1 day. Your setting requires 3 days.", "the count and the setting")
eq(w8.badgeText:find(H.coins("Projected profit: 40g 0s."), 1, true) ~= nil, true, "a valid projection is visible")
eq(w9.reason, "No price seen yet. Your setting requires 3 days.", "zero days")
eq(w9.profit, "Profit unknown.", "no projection from nothing")
eq(table.concat(rowsOf(entries), ","), "2,1,5,3,4,6,10,7,8,9", "known profit first inside the disclosure")
eq(find(entries, function(e) return e.kind == "disclosure" end).open, true, "the disclosure says it is open")

-- 3. One trust rule: price days >= the requirement passes (equality), one short does not; labels never hide.
local function trustOf(points, need) return Rows.SellGroup(sell(1, { profit = 20000, qualifies = true, conf = conf(points, need) })) end
eq(trustOf(3, 3), "meets", "equality passes")
eq(trustOf(2, 3), "waiting", "one day short waits")
eq(trustOf(0, 1), "waiting", "zero days wait")
eq(trustOf(1, 1), "meets", "one day passes a requirement of one")
eq(Rows.SellGroup(sell(1, { profit = 20000, qualifies = true, provisional = true, conf = conf(5) })), "meets", "provisional is a label")
eq(Rows.SellGroup(sell(1, { profit = 20000, qualifies = true, conf = C.Rate({ points = 5, lo = 100, hi = 900, scanDays = 5, minPoints = 3 }) })),
    "meets", "a wide spread is a label")
-- repeated same-day scans count once; a day that left the lookback no longer counts
local P = ns.Prices
local obs = P.Add(nil, 100, 500, 29)
obs = P.Add(obs, 100, 520, 29)
obs = P.Add(obs, 100, 510, 29)
eq(#P.Decode(obs), 1, "three scans on one day are one price day")
eq((C.Stats(P.Decode(obs), 100, 14)), 1, "counted once in the lookback")
obs = P.Add(P.Add(obs, 101, 500, 29), 102, 500, 29)
eq((C.Stats(P.Decode(obs), 102, 14)), 3, "three different days")
eq((C.Stats(P.Decode(obs), 114, 14)), 2, "day 100 left the 14-day lookback")

-- 4. Page notes: first visit, partial history, nothing meets goals, empty bags.
local function notes(rowsIn, extra) return noteTexts((Rows.Sell(ctxOf(rowsIn, extra)))) end
local fresh = { sell(1, { reason = "no data", conf = conf(0) }), sell(2, { reason = "no data", conf = conf(0) }) }
local n = notes(fresh)
eq(n[1], "None of your 2 bag items has prices on the 3 days you require.", "all waiting")
eq(n[2], "Run a full scan in Auctionator to check prices for your bag items.", "the first-scan prompt")
eq(#n, 2, "and no setting help while nothing was seen")
S.minPoints = 1
n = notes({ sell(1, { reason = "no data", conf = conf(0, 1) }) })
eq(n[1], "None of your 1 bag items has a price on the 1 day you require.", "Starter requirement")
eq(n[3], "SellThat learns prices from each full scan. Your setting needs a price from just 1 day.", "Starter explains itself")
S.minPoints = 3
n = notes({ sell(1, { reason = "no data", conf = conf(1) }) })
eq(n[2], "Your setting requires prices from 3 different days. Scan on another day or change Price days needed.", "one observed day, a higher setting")
eq(find(Rows.Sell(ctxOf(fresh)), function(e) return e.kind == "note" end).link, "days", "Change price days")
n = notes({ sell(1, { profit = 20000, qualifies = true, shown = true }), sell(2, { reason = "no data", conf = conf(1) }) })
eq(n[1], "1 of 2 bag items have enough price history.", "some waiting")
n = notes({ sell(1, { profit = 500, marginBp = 100, reason = "below minimum profit" }), sell(2, { profit = 300, marginBp = 100, reason = "below minimum profit" }) })
eq(n[1], "None of your 2 bag items meet your goals. Check the reason beside each item.", "all fall below goal")
n = notes({ sell(1, { reason = "no data" }) })
eq(n[1], "Your bags contain items, but none has enough price and cost data for an estimate.", "no usable estimates")
eq(notes({})[1], "Your bags are empty.", "empty bags")

-- 5. Buy: the plan, the budget line, and other scan results (budget exclusions and Low trust) in a counted disclosure.
local function flip(id, t) t.itemID, t.kind, t.qty, t.age, t.qualifies = id, "flip", 1, 0, true; t.conf = t.conf or conf(5); t.conf.factors = { { value = 5 }, { value = 100 }, {} }; return t end
local flips = {
    flip(11, { profit = 9000, marginBp = 4000, shown = true, buyUnit = 5000, sellUnit = 9500, pick = { qty = 2, profit = 18000, marginBp = 4000 } }),
    flip(12, { profit = 7000, marginBp = 4000, shown = true, buyUnit = 5000, sellUnit = 9500 }),
    flip(13, { profit = 8000, marginBp = 4000, buyUnit = 5000, sellUnit = 9500, conf = conf(1) }),
}
local plan = { budget = 86000, spent = 60000, picks = { {} } }
local buy, binfo = Rows.Buy(ctxOf(flips, { page = "buy", plan = plan }))
eq(buy[1].text, "Within your budget", "picks first")
eq(buy[1].right, H.coins("Budget: 8g 60s. Planned cost: 6g 0s. Source: Gold on hand today."), "budget line")
eq(table.concat(rowsOf(buy), ","), "11", "only planned purchases are rows before the disclosure")
eq(buy[#buy].text, "Other scan results (2)", "the rest, counted")
local open = Rows.Buy(ctxOf(flips, { page = "buy", plan = plan, open = { other = true } }))
eq(table.concat(rowsOf(open), ","), "11,13,12", "known profit first")
eq(find(open, function(e) return e.itemID == 12 end).reason, "This purchase does not fit the remaining budget.", "budget exclusion")
eq(find(open, function(e) return e.itemID == 13 end).confText, "Low trust", "Low trust scan item")
eq(find(open, function(e) return e.itemID == 13 end).action, nil, "inspection only")
eq(binfo.picks, 1, "pick count")
-- empty plans say why
local function buyNotes(rowsIn, plan2, extra) local c = ctxOf(rowsIn, { page = "buy", plan = plan2 }) for k, v in pairs(extra or {}) do c[k] = v end return noteTexts((Rows.Buy(c))) end
eq(buyNotes({}, { reason = "unknown gold", picks = {} })[1], "Your carried gold is unknown. Choose a fixed amount or wait for a gold reading.", "unknown gold")
eq(buyNotes({}, { budget = 0, picks = {} })[1], "Your buying budget is zero.", "zero budget")
eq(buyNotes({}, { budget = 5000, picks = {} })[1], "No checked purchases meet your profit goals.", "nothing qualifies")
eq(buyNotes({}, { budget = 5000, picks = {} }, { scanWaiting = 40 })[1],
    "Scan items waiting for more price days: 40. Your setting requires 3 days per item.", "scan items waiting")
eq(buyNotes({ flips[2] }, { budget = 5000, picks = {} })[1], H.coins("No qualifying purchase fits your 50s budget. Cheapest qualifying flip is 50s 0c."), "budget too small")
eq(buyNotes({ flips[2], flips[3] }, { budget = 5000, picks = {} })[1], "No purchase is ready. Review the reasons below.", "mixed exclusions")
eq(buyNotes({}, { budget = 5000, picks = {} }, { sweeping = true })[1], nil, "a sweep adds no empty-plan note")
eq(#buyNotes(flips, plan), 1, "with picks, only the quantity note")

-- 6. Gold Autopilot: Hold group (<85% trend), Vendor copper-saved header, and Overview totals.
local apRows = {
    sell(21, { profit = 25000, marginBp = 9000, qualifies = true, shown = true }),
    sell(22, { profit = 12000, marginBp = 4000, qualifies = true, shown = true, expectedUnit = 12000, trendUnit = 16500,
        suggest = { action = "hold", reason = "below 85% of trend" } }),
    sell(23, { profit = -5800, marginBp = -1000, reason = "vendor pays more", vendorIsBetter = true }),
    flips[1],
}
local apEntries, apInfo = Rows.Sell(ctxOf(apRows))
eq(table.concat(heads(apEntries), "|"),
    H.coins("Meets your profit goals|Hold — Wait for Rebound (1)|Sell to vendor instead (saves 58s 0c vs AH)"),
    "Hold and Vendor-saved groups appear right after ready items")
eq(find(apEntries, function(e) return e.itemID == 22 end).reason,
    H.coins("Hold: now 1g 20s 0c vs usual 1g 65s 0c (protects 45s 0c per item)."), "hold reason shows protected delta per item")
eq(find(apEntries, function(e) return e.itemID == 23 end).reason,
    H.coins("Vendor pays 58s 0c more than AH after fees."), "vendor reason shows copper saved")
eq(apInfo.hold, 1, "hold count")
eq(apInfo.vendor, 1, "vendor count")
eq(apInfo.vendorSaved, 5800, "vendor saved copper")
local ov = Rows.Overview(apRows, plan)
eq(ov.sellProfit, 25000, "overview sell profit sums ready items only")
eq(ov.sellReady, 1, "overview ready count")
eq(ov.sellHold, 1, "overview hold count")
eq(ov.sellVendor, 1, "overview vendor count")
eq(ov.buyProfit, 18000, "overview buy profit sums picks")
eq(ov.buyCount, 1, "overview buy count")

H.done()
