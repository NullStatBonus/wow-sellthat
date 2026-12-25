-- Code review fixes in the report's plain data (UI/Rows.lua): exact copper for measured amounts, and the source of a
-- purchase cost in a row's detail.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
for _, f in ipairs({ "Locales/enUS.lua", "Model/Rules.lua", "Model/Format.lua", "Model/Money.lua", "Model/Finance.lua",
    "Model/Ledger.lua", "Model/Confidence.lua", "Model/Layout.lua", "Model/Plot.lua", "UI/Rows.lua" }) do H.load(f, ns) end
local Rows = ns.Rows

-- 1. Finance: a measured net is exact copper. Receive 99c and pay 1c under different sources.
local function finance(sources)
    return Rows.Finance({ from = 1, to = 1, mode = "chart", balances = {}, names = {}, dateText = tostring, sources = sources,
        flips = { flip = { matched = 0, projected = 0, realized = 0 }, matched = 0, projected = 0, realized = 0, noNumber = 0,
            limited = 0, unmatched = { count = 0, net = 0 }, open = 0 },
        postings = { done = {}, incomplete = {} }, lots = { qty = 0, cost = 0 } })
end
local function srcRows(extra)
    local list = {}
    for _, s in ipairs(ns.Money.SOURCES) do list[#list + 1] = { source = s, received = 0, paid = 0, net = 0, days = 0 } end
    for _, r in ipairs(list) do if extra[r.source] then for k, v in pairs(extra[r.source]) do r[k] = v end end end
    return list
end
local entries = finance({ first = 1, gap = 0, total = { received = 99, paid = 1, net = 98 },
    rows = srcRows({ quest = { received = 99, net = 99 }, vendorBuy = { paid = 1, net = -1 } }) })
local function line(text) for _, e in ipairs(entries) do if e.text == text then return e end end end
eq(line("Quest rewards").cols[3], H.coins("+99c"), "a realized net of 99c is not rounded down to 0s")
eq(line("Vendor purchases").cols[3], H.coins("-1c"), "a realized net of -1c is not rounded to -0s or -1s")
eq(line("Total").cols[3], H.coins("+98c"), "the total is the exact sum of the nets")
-- an unrecorded change (a gap) is exact too
entries = finance({ first = 1, gap = 7, total = { received = 0, paid = 0, net = 0 }, rows = srcRows({}) })
eq(line("Unrecorded change").cols[3], H.coins("+7c"), "a gap in copper")
eq(line("Total").cols[3], H.coins("+7c"), "the total includes the gap")
-- a projected amount keeps the silver rounding
eq(Rows.Signed(1234), H.coins("+12s"), "projected amounts stay rounded down")

-- 5. A purchase cost entered by hand says so; an invoice cost keeps its sentence.
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
local row = { itemID = 1, kind = "sell", qty = 20, profit = 18000, marginBp = 9000, qualifies = true, shown = true, age = 0,
    basisUnit = 100, basisSource = "purchase", expectedUnit = 1000,
    conf = { level = "medium", factors = { { value = 10 }, { value = 100 }, {} } } }
local ctx = { settings = S, scan = { day = 100 }, today = 100, now = 100 * 86400, hasAuctionator = true, atAH = true, house = "faction",
    plan = { budget = 0, spent = 0 }, rows = { row } }
local e = Rows.Opportunities(ctx)[2]
local function detail(source)
    return (Rows.Detail(e, ctx, { name = "Silk Cloth", obs = {}, dateText = function() return "2026-12-07" end,
        lot = { unit = 100, time = 100 * 86400, source = source } }))
end
eq(detail("manual"):find(H.coins("Purchase cost per item: 1s 0c (entered with /st bought, 2026-12-07)"), 1, true) ~= nil, true,
    "a manual cost says it was entered with /st bought")
eq(detail("invoice"):find(H.coins("Purchase cost per item: 1s 0c (from your purchase, 2026-12-07)"), 1, true) ~= nil, true, "an invoice cost keeps its text")
eq(detail(nil):find("(from your purchase, 2026-12-07)", 1, true) ~= nil, true, "an old lot without a source is an invoice cost")
-- 3. Two stacks of 20: the row counts 40 units but Sell stages one stack, and the row says so.
row.qty = 40
ctx.stacks = { [1] = { itemID = 1, qty = 40, spots = { { bag = 0, slot = 1, count = 20 }, { bag = 0, slot = 2, count = 20 } } } }
e = Rows.Opportunities(ctx)[2]
eq(e.stage.qty, 20, "the row keeps the slot and the quantity Sell stages")
eq(e.stage.slot, 1, "the first slot")
eq(e.badgeText:find("Stages one stack of 20", 1, true) ~= nil, true, "the badge says one stack of 20: " .. e.badgeText)
ctx.stacks[1].spots = { { bag = 0, slot = 1, count = 40 } }
e = Rows.Opportunities(ctx)[2]
eq(e.badgeText:find("Stages one stack", 1, true), nil, "no badge when the stack is the whole quantity")

H.done()
