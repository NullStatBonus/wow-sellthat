-- Review findings (docs/review-codex.md section 1): one scenario per finding, written before the fix.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Model/Flips.lua", ns)
H.load("Model/Format.lua", ns)
H.load("Model/Money.lua", ns)
H.load("Model/Ledger.lua", ns)
H.load("Model/Finance.lua", ns)
H.load("Model/Plot.lua", ns)
H.load("Model/Prices.lua", ns)
H.load("Core/Defaults.lua", ns)
H.load("Model/Audit.lua", ns)
local D, M, F, Fin = ns.Defaults, ns.Money, ns.Flips, ns.Finance

-- Defaults.lua:59 (blocker): a year of closes in gold.days from the previous build moves into the money store once.
do
    local days = {}
    for d = 100, 464 do days[d] = 10000 + d end
    local db = { gold = { days = { ["Ann-Realm"] = days }, last = {} } }
    D.Apply(db)
    eq(db.gold, nil, "the old table goes only after the move")
    local c = db.money.chars["Ann-Realm"]
    eq(c ~= nil, true, "the character is in the money store")
    local n = 0
    for _ in pairs(c.days) do n = n + 1 end
    eq(n, 365, "every close moved")
    eq(c.days[464].c, 10464, "close kept")
    eq(c.days[200].o, 10199, "opens at the day before's close")
    eq(c.days[200].u, 1, "the change has no source: unrecorded")
    eq(c.days[200].m, true, "marked as moved, sources unknown")
    eq(c.bal, 10464, "coverage continues from the last close")
    for day, d in pairs(c.days) do
        local net, change = M.DayNet(d)
        eq(net + 0, change, "day " .. day .. " adds up")
    end
    D.Apply(db)
    eq(db.goldMigration.moved, 365, "a second load moves nothing more")
    -- A day p12 already recorded wins; a failed move keeps the old table.
    local db2 = { gold = { days = { ["Bo-R"] = { [5] = 50 } } }, money = { chars = { ["Bo-R"] = { days = { [5] = { o = 1, c = 2, u = 0, i = {}, p = {} } }, ev = {}, bal = 2 } } } }
    D.Apply(db2)
    eq(db2.money.chars["Bo-R"].days[5].c, 2, "p12's own record is kept")
    local db3 = { gold = { days = { ["Cy-R"] = { [5] = 50 } } }, money = setmetatable({}, { __index = function() error("broken") end }) }
    local ok = pcall(D.MigrateGold, db3)
    eq(db3.gold ~= nil, true, "a failed move keeps the old table")
end

local R, Ledger, P, Plot, Audit = ns.Rules, ns.Ledger, ns.Prices, ns.Plot, ns.Audit
local DAY = 86400

-- Core.lua:394 / Ledger.lua:90: an estimated deposit is not a realized loss; a deposit from the purse is.
do
    local L = Ledger.New({})
    local id = L:Post({ itemID = 1, itemName = "Silk", qty = 1, buyout = 1000, basisUnit = 10, deposit = 100, depositSource = "estimate", house = "faction", time = 1 })
    L:Expire(id, DAY)
    eq(L:Find(id).realized, nil, "estimate: the loss stays unknown")
    L:SetDeposit(id, 75, "money")
    eq(L:Find(id).realized, -75, "the deposit the purse paid is the loss")
end

-- Flips.lua:82,104 / Report.lua:878: lots have an owner; another character's lot never gives basis or outstanding cost.
do
    local lots = {}
    F.AddLot(lots, { itemID = 9, qty = 5, unit = 100, time = 1, owner = "A-R" })
    eq(F.Basis(lots, 9, "B-R"), nil, "B has no basis from A's purchase")
    eq(F.Basis(lots, 9, "A-R"), 100, "A has")
    local took = F.Reserve(lots, 9, 5, "B-R")
    eq(took.qty, 0, "B's post reserves none of A's lot")
    local q, c = F.Outstanding(lots, { ["B-R"] = true })
    eq(q, 0, "B's outstanding")
    q, c = F.Outstanding(lots, { ["A-R"] = true })
    eq(c, 500, "A's outstanding cost")
    lots[#lots + 1] = { itemID = 9, qty = 2, unit = 7 } -- an old ownerless lot
    local _, _, legacy = F.Outstanding(lots, { ["A-R"] = true })
    eq(legacy, 2, "ownerless lots are counted apart")
end

-- Core.lua:101,390 / Flips.lua:108: one bought item at 1c and nine farmed items at 100c vendor: basis 901c, not 10c.
do
    local lots = {}
    F.AddLot(lots, { itemID = 9, qty = 1, unit = 1, time = 1, owner = "A-R" })
    local took = F.Reserve(lots, 9, 10, "A-R")
    eq(took.qty, 1, "one unit covered")
    eq(F.StackBasis(took, 10, 100), 901, "covered units at cost, the rest at the vendor price")
    eq(F.StackBasis(F.Reserve({}, 9, 3), 3, nil), nil, "unknown vendor price: unknown basis")
    local L = Ledger.New({})
    local id = L:Post({ itemID = 9, itemName = "X", qty = 10, buyout = 10000, basisTotal = 901, basisUnit = 91, deposit = 5, depositSource = "client", house = "faction", time = 1 })
    eq(L:Find(id).projected, 10000 - 500 - 901, "projection uses the stack's exact basis")
    L:Sale({ itemName = "X", bid = 10000, buyout = 10000, consignment = 500, qty = 10, time = 2 })
    eq(L:Find(id).realized, 10000 - 500 - 901, "and so does the realized result")
end

-- Core.lua:374 / Flips.lua:117: a returned stack keeps its purchase basis; age alone does not drop a held lot.
do
    local lots = {}
    F.AddLot(lots, { itemID = 9, qty = 1, unit = 10000, time = 1, owner = "A-R" })
    local took = F.Reserve(lots, 9, 1, "A-R")
    eq(F.Basis(lots, 9, "A-R"), nil, "units on a posting are not free")
    F.Release(lots, took.parts)
    eq(F.Basis(lots, 9, "A-R"), 10000, "the return frees them with their basis")
    F.Prune(lots, 1 + 31 * DAY)
    eq(F.Basis(lots, 9, "A-R"), 10000, "31 days later the held unit keeps its basis")
    local again = F.Reserve(lots, 9, 1, "A-R")
    F.Retire(lots, again.parts)
    F.Prune(lots, 1 + 32 * DAY)
    eq(#lots, 0, "a sold lot goes")
end

-- Money.lua:87: a missing cut or deposit never becomes 0.
do
    local parts = M.Attribute(100, { open = { mail = true }, invoice = { bid = 100 } })
    eq(#parts, 1, "one part")
    eq(parts[1][1], "other", "incomplete invoice: Other")
    -- Core/Money.lua:47: two seller invoices taken before one update are reconciled together.
    local p2, used = M.Attribute(4810 + 970, { open = { mail = true }, invoices = {
        { bid = 5000, consignment = 250, deposit = 60 }, { bid = 1000, consignment = 50, deposit = 20 } } })
    eq(p2[1][1], "ahSale", "both invoices explain the change")
    eq(p2[1][2], 6000, "gross of both")
    eq(used[1] and used[2], true, "both used")
    local p3, used3 = M.Attribute(970, { open = { mail = true }, invoices = {
        { bid = 5000, consignment = 250, deposit = 60 }, { bid = 1000, consignment = 50, deposit = 20 } } })
    eq(p3[1][2], 1000, "the one invoice that matches")
    eq(used3[1], nil, "the other waits for its own change")
    eq(used3[2], true, "this one is used")
end

-- Adapter_Money.lua:34 / Money.lua:81: a merchant debit with no repair evidence.
do
    eq(M.Attribute(-50, { open = { merchant = true }, repairMode = true })[1][1], "repair", "repair cursor on: repair")
    eq(M.Attribute(-50, { open = { merchant = true }, repairUnknown = true })[1][1], "other", "cannot tell: Other")
    eq(M.Attribute(-50, { open = { merchant = true } })[1][1], "vendorBuy", "cursor off: purchase")
end

-- Finance.lua:57,105 / Plot.lua:11: day 10 closes at 100c, day 11 logs in at 200c with no money event.
do
    local store = M.New({})
    M.Observe(store, "A-R", "A", "R", 10 * DAY, 100)
    M.Observe(store, "A-R", nil, nil, 11 * DAY, 200)
    local pts = Fin.Balances(store, { "A-R" }, 1, 20)
    eq(#pts, 2, "two days")
    local lay = Plot.Layout(pts, 100, 50)
    eq(#lay.segments, 0, "no line across the unrecorded change")
    eq(#lay.gaps, 1, "a gap marker instead")
    eq(lay.gaps[1].from, 11, "on day 11")
    -- realm aggregation: B's gap on day 11 breaks the realm line too
    M.Observe(store, "B-R", "B", "R", 10 * DAY, 50)
    M.Observe(store, "B-R", nil, nil, 11 * DAY, 50)
    local both = Fin.Balances(store, { "A-R", "B-R" }, 1, 20)
    eq(both[2].joined, false, "a character's gap breaks the realm series")
    local series = Fin.SourceSeries(store, { "A-R" }, "other", 1, 20)
    eq(series[#series].joined, false, "source series breaks on the gap day")
    -- downsampling keeps the break
    local many = {}
    for d = 1, 300 do many[d] = { day = d, value = d } end
    many[150].joined, many[150].gapFrom, many[150].gapTo = false, 150, 150
    local ds = Fin.Downsample(many, 20)
    local broken = 0
    for _, p in ipairs(ds) do if p.joined == false then broken = broken + 1 end end
    eq(broken, 1, "the downsampled series keeps the recorded gap")
    -- a moved day (earlier build) does not break
    local s2 = M.New({ chars = { ["C-R"] = { days = { [10] = { o = 1, c = 1, u = 0, i = {}, p = {}, m = true },
        [11] = { o = 1, c = 5, u = 4, i = {}, p = {}, m = true } }, ev = {} } } })
    eq(Plot.Layout(Fin.Balances(s2, { "C-R" }, 1, 20), 10, 10).segments[1] ~= nil, true, "moved closes join")
end

-- Prices.lua:74,86,96: age against today; old table values are counted and rewritten.
do
    local prices = { [1] = P.Encode({ { day = 100, copper = 5 } }), [2] = { 290, 7, 299, 8 }, [3] = P.Encode({ { day = 200, copper = 1 }, { day = 299, copper = 2 } }) }
    local total = P.Bytes(prices)
    eq(P.Bytes({ [2] = { 290, 7 } }), 0, "a table value counted nothing before")
    local new, cut, dropped, converted = P.Trim(prices, total, 10 ^ 9, 300 - 30, { today = 300, keepDays = 89 })
    eq(prices[1], nil, "a year-old item goes even under budget")
    eq(type(prices[2]), "string", "the table value is a string now")
    eq(converted, 1, "one converted")
    eq(#P.Decode(prices[3]), 1, "a day older than 89 days before today is cut")
    eq(new, P.Bytes(prices), "the byte total is what is stored")
end

-- Core.lua:49,270 / Prices.lua:111,156: a stale candidate that gets a new price before eviction is kept.
do
    local prices = {}
    for id = 1, 50 do prices[id] = P.Encode({ { day = 10, copper = 100000 + id } }) end
    local job = P.TrimJob(prices, P.Bytes(prices), 1, 100)
    for _ = 1, 50 do job:Step(1) end -- every item measured: all fifty are stale candidates
    prices[7] = P.Add(prices[7], 120, 9, 89) -- a write lands before the eviction step (the job must re-read it)
    while not job:Step(1) do end
    eq(prices[7] ~= nil, true, "the item priced today is not evicted")
end

-- Audit.lua:41,59,83: a missing raw debit and a receipt with no settlement are found.
do
    local store = M.New({})
    M.Observe(store, "A-R", "A", "R", 100 * DAY, 1000)
    M.Record(store, "A-R", 100 * DAY + 5, 950, { { "vendorBuy", -50 } })
    store.chars["A-R"].ev = {} -- the raw debit is lost
    local job = Audit.Start({ money = store, ledger = Ledger.New({}).s, lots = {}, today = 100 })
    while not Audit.Step(job, 3) do end
    eq(#job.problems > 0, true, "a stored total with no raw event is a problem")
    local L = Ledger.New({})
    L:Sale({ itemName = "Z", bid = 10, consignment = 1, time = 100 * DAY })
    L.s.receipts.total = L.s.receipts.total + 1 -- a receipt that settled nothing
    local j2 = Audit.Start({ money = M.New({}), ledger = L.s, lots = {}, today = 100 })
    while not Audit.Step(j2, 3) do end
    eq(#j2.problems, 1, "a receipt with no settlement is a problem")
end

-- Ledger.lua:31,60,157: finished postings fold into daily totals after DETAIL_DAYS; totals stay the same.
do
    local L = Ledger.New({})
    for i = 1, 100 do
        L:Post({ itemID = 1, itemName = "S", qty = 1, buyout = 1000, basisUnit = 100, deposit = 10, depositSource = "client", house = "faction", time = DAY, owner = "A-R", flip = true })
        L:Sale({ itemName = "S", bid = 1000, buyout = 1000, consignment = 50, qty = 1, time = 2 * DAY, owner = "A-R" })
    end
    local before = L:Summary({ owners = { ["A-R"] = true }, from = 0, to = 1000 })
    L:Prune(2 + Ledger.DETAIL_DAYS + 1)
    eq(#L.s.postings, 0, "detail folded")
    eq(#L.s.closed, 1, "into one daily total")
    local after = L:Summary({ owners = { ["A-R"] = true }, from = 0, to = 1000 })
    eq(after.matched, before.matched, "same count")
    eq(after.realized, before.realized, "same realized")
    eq(after.flip.projected, before.flip.projected, "same flip projection")
    local j = Audit.Start({ money = M.New({}), ledger = L.s, lots = {}, today = 200 })
    while not Audit.Step(j, 50) do end
    eq(#j.problems, 0, "receipts still reconcile after folding")
end

H.done()
