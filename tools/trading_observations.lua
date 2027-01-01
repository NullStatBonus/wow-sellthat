-- Offline inputs for the Rego holdouts. Print observations only, one scalar per line.
local function emit(key, value)
    print(key .. "\t" .. (value == nil and "null" or tostring(value)))
end

local function noop() end
local run
local ns = {
    Adapter = {
        Clock = function() return 300 end, ServerTime = function() return 300 end,
        CharKey = function() return "A" end, Money = function() return 10000000 end,
        OnEvent = noop, CachedSellPrice = noop, AFK = noop, SelfFound = function() return false end,
        Resolve = function() return { ActiveRun = function() return run end } end,
    },
    Integrations = { Register = noop, Active = function() return true end },
    Layout = { SECTION_H = 20 }, state = {}, db = { lots = {}, trades = {}, flipPlan = {}, buys = {}, settings = {
        house = "faction", flipQty = 9, minProfit = 5000, minMarginBp = 2000, budgetBp = 10000,
    } },
}
for _, path in ipairs({ "Locales/enUS", "Model/Rules", "Model/Format", "Model/Ledger", "UI/Rows", "Model/Engine", "Model/Flips", "Model/Trades",
    "Core/Core", "Integrations/CheckThat", "Core/ActionQueue" }) do
    assert(loadfile("SellThat/" .. path .. ".lua"))("SellThat", ns)
end

-- Start with an already qualified historical opportunity. Run the live price,
-- deposit, quantity, budget and handoff decisions in the shipped controller.
local C, T, id = ns.Core, ns.Trades, 7082
C.Rate = noop
ns.Engine.Opportunities = function()
    return { { kind = "flip", itemID = id, qualifies = true, shown = true, route = "market",
        qty = 49, listedQty = 49, buyUnit = 8722, sellUnit = 18800, spreadBp = 0,
        vendorUnit = 0, house = "faction", cutBp = 500,
        speed = { source = "outside", soldPerDayMilli = 157122 } } }
end
local function plan(qty, nextPrice, age)
    C.books[id] = { price = 8722, qty = qty, nextPrice = nextPrice, at = 300 - age }
    C.riskOrder = C.FlipRows({}, 1)
    C.Plan()
    return #ns.plan.picks
end
-- One copper above a whole fee. Check rounding per unit for both house rates.
for _, house in ipairs({ "faction", "unknown" }) do
    local projection = ns.Rules.FlipProjection({ buyUnit = 8722, buyAge = 0, sellUnit = 12001,
        qty = 9, cutBp = ns.Rules.CutRateBp(house), depositBurn = 100 })
    emit(house .. "_profit", projection and projection.profit)
end
emit("loss_picks", plan(9, 8925, 0))
emit("low_margin_picks", plan(9, 10000, 0))
emit("partial_clearance_picks", plan(10, 12000, 0))
emit("no_exit_picks", plan(9, nil, 0))
emit("expired_picks", plan(9, 12000, 120))
emit("fresh_picks", plan(9, 12000, 119))
local pick = ns.plan.picks[1] or {}
emit("units", pick.qty)
emit("target", pick.sellUnit)
emit("burn", pick.depositBurn)
emit("profit", pick.profit)
C.books[id].qty = 10
emit("changed_depth_picks", #C.EnsurePlan().picks)

-- Count dispatches, including the normal path after the named run closes.
local exports, actions = 0, 0
C.ExportList = function() exports = exports + 1 end
ns.Adapter.MailOpen = noop
ns.ActionQueue = { Next = function() actions = actions + 1 end }
run = "SellThat foundation plan"
C.AutoList("probe")
ns.ActionRunner.Step()
C.Activity()
C.RememberPick(pick)
emit("test_exports", exports)
emit("test_dispatches", actions)
emit("test_sessions", #(ns.db.trades.sessions or {}))
emit("test_signals", #ns.db.trades)
emit("test_marks", next(ns.db.flipPlan) ~= nil)
run = nil
C.AutoList("probe")
ns.ActionRunner.Step()
emit("play_exports", exports)
emit("play_dispatches", actions)

-- An export between click and collection must not replace the original source.
C.Refresh, C.VendorSellPrice = noop, noop
ns.Log = { Record = noop }
local db = ns.db.trades
C.RememberPick(pick)
C.OnBuy({ itemID = id, qty = 9 })
C.RememberPick(pick, nil, nil, "auto")
C.CommitTake({ mail = { kind = "purchase", itemID = id, count = 9, bid = 78498 } })
local function results(posts, lots, bags)
    return T.Results(db, posts or {}, lots or {}, { A = true }, 0, 1, 22000, "A", bags)
end
local lot = ns.db.lots[1]
lot.reserved = 3
local inventory = results(nil, { lot }, { [id] = 5 })
emit("find_matches", inventory.via.find)
emit("bag_gap", inventory.gaps[id])
emit("removed_units", results().details[1].missing)
emit("removed_closed", results().rows.outside.closed)
local sale = { owner = "A", itemID = id, status = "sold", day = 0, qty = 9, lots = { { lot.id, 9 } } }
local unknown = results({ sale })
emit("uncosted_closed", unknown.rows.outside.closed)
emit("uncosted_net", unknown.rows.outside.net)
sale.realized = 80
local expiry = { owner = "A", itemID = id, status = "expired", day = 0, qty = 9,
    lots = sale.lots, realized = -100 }
local closed = results({ expiry, sale }).rows.outside
emit("relist_net", closed.net)
emit("relist_wins", closed.wins)
sale.qty = 10
emit("mixed_closed", results({ sale }).rows.outside.closed)

T.Observe(db, "A", C.marketKey, 3900, id, 18800, "own")
T.Observe(db, "A", C.marketKey, 21900, id, 18800, "partial")
local rejected = results().rows.outside
emit("rejected_hits", rejected.hit)
emit("rejected_checks", rejected.checked)
T.Observe(db, "A", C.marketKey, 21901, id, 12500)
local retried = results().rows.outside
emit("retried_hits", retried.hit)
emit("first_seen", retried.coverage[1].seen)
emit("six_seen", retried.coverage[6].seen)
emit("future_due", retried.coverage[24].due)

local notes = {}
for _, e in ipairs(ns.Rows.Finance({ results = inventory, sources = {}, balances = {},
    flips = ns.Ledger.New({}):Summary(), lots = { qty = 9, cost = 78498 } })) do
    if e.kind == "note" then notes[#notes + 1] = e.text end
end
local text = table.concat(notes, " ")
emit("sample_warning", text:find("Small sample", 1, true) ~= nil)
emit("mail_delay", text:find("mail delay", 1, true) ~= nil)

-- Replay the two result shapes independently of the follow-up model.
local function reply(modern, own, complete)
    local events, api = {}, {}
    local adapter = {
        Has = function(name) return api[name] ~= nil end,
        Call = function(name, ...) if api[name] then return api[name](...) end end,
        OnEvent = function(event, fn) events[event] = fn end,
        CharKey = ns.Adapter.CharKey, PlayerName = ns.Adapter.CharKey,
    }
    if modern then
        api["C_AuctionHouse.GetBrowseResults"] = noop
        api["C_AuctionHouse.HasFullCommoditySearchResults"] = function() return complete end
        api["C_AuctionHouse.GetNumCommoditySearchResults"] = function() return 1 end
        api["C_AuctionHouse.GetCommoditySearchResultInfo"] = function()
            return { quantity = 2, unitPrice = 9000, numOwnerItems = own and 1 or 0 }
        end
    else
        api.GetNumAuctionItems = function() return 1, complete and 1 or 2 end
        api.GetAuctionItemInfo = function()
            return "Item", nil, 2, nil, nil, nil, nil, nil, nil, 18000, nil, nil, nil, own and "A" or "B", nil, nil, id
        end
    end
    assert(loadfile("SellThat/Core/Adapter_AH.lua"))("SellThat", { Adapter = adapter, Rules = ns.Rules })
    local observed
    adapter.HookBrowseQty(function(item, _, price, _, _, _, _, issue)
        if item == id then observed = issue or price end
    end)
    if modern then events.COMMODITY_SEARCH_RESULTS_UPDATED(nil, id) else events.AUCTION_ITEM_LIST_UPDATE() end
    return observed
end
for _, client in ipairs({ "era", "forever" }) do
    local modern = client == "forever"
    emit(client .. "_own", reply(modern, true, true) == "own")
    emit(client .. "_partial", reply(modern, false, false) == "partial")
    emit(client .. "_unit", reply(modern, false, true))
end
