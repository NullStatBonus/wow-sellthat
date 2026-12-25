-- Gold by source in the fake client (G3): game events set the context, the money change is recorded once with its
-- source, the sources of the day add up to the purse change, a gap at login is not income, and /st audit agrees.
-- ct.test
local ct = ...
local H = require("helpers")

local function sources(ctx)
    local ns = ctx.ns
    local today = ns.Core.Today()
    local s = ns.Finance.Sources(ns.db.money, { ns.Adapter.CharKey() }, today, today)
    local by = {}
    for _, r in ipairs(s.rows) do by[r.source] = r end
    return by, s
end

ct.test("each money change gets the source the game shows, and the day adds up", { state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local start = ns.db.money.chars[ns.Adapter.CharKey()].bal
    local function money(v) ctx.character({ money = v }) end
    ctx.fire("MERCHANT_SHOW")
    money(start + 1500)                         -- sold to a vendor
    RepairAllItems()
    money(start + 1000)                         -- paid a repair
    money(start + 700)                          -- bought from the vendor
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("QUEST_TURNED_IN", 1, 100, 800)
    money(start + 1500)                         -- quest reward in the same frame
    ctx.fire("MAIL_SHOW")
    ns.Adapter.InboxMail = function() return { index = 1, kind = "sale", itemName = "Silk Cloth", bid = 5000, buyout = 5000,
        deposit = 60, consignment = 250, count = 1 } end
    ns.Core.OnMailTaken("money", 1)
    money(start + 1500 + 4810)                  -- the invoice money: 5000 - 250 + 60
    ctx.fire("MAIL_CLOSED")
    money(start + 1500 + 4810 - 33)             -- nothing open: unknown
    local by, s = sources(ctx)
    ctx.eq(by.vendorSale.received, 1500, "vendor sale")
    ctx.eq(by.repair.paid, 500, "repair")
    ctx.eq(by.vendorBuy.paid, 300, "vendor purchase")
    ctx.eq(by.quest.received, 800, "quest reward")
    ctx.eq(by.ahSale.received, 5000, "auction sale, gross from the invoice")
    ctx.eq(by.ahFee.paid, 250, "the cut")
    ctx.eq(by.ahFee.received, 60, "the returned deposit")
    ctx.eq(by.other.paid, 33, "a change with no context is Other")
    local final = ns.db.money.chars[ns.Adapter.CharKey()].bal
    ctx.eq(s.total.net, final - start, "the sources add up to the purse change exactly")
    ctx.eq(ns.Ledger and #ns.ledger.s.postings, 0, "no posting invented")
    ctx.slash("/st audit")
    ctx.advance(1)
    ctx.ok(H.said(ctx, "problems."), "the audit reported")
    ctx.ok(H.said(ctx, ", 0 problems."), "with no problem")
end)

ct.test("merchant losses use Other when the repair cursor cannot be read", { state = { money = 10000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ merchant = { canRepair = true } })
    local A = ctx.ns.Adapter
    local original = A.env
    A.env = setmetatable({}, { __index = function(_, key)
        if key ~= "InRepairMode" then return original[key] end
    end })
    local events = ctx.ns.db.money.chars[A.CharKey()].ev
    local function change(read, expected, balance, source)
        local before = #events
        A.env.InRepairMode = read
        ctx.eq(A.InRepairMode(), expected, "cursor before " .. balance)
        ctx.character({ money = balance })
        ctx.eq(#events, before + 1, "one recorded loss")
        ctx.eq(events[#events].s, source, "source at " .. balance)
    end
    change(nil, nil, 9900, "other")
    change(function() error("unavailable") end, nil, 9800, "other")
    change(function() return "bad" end, nil, 9700, "other")
    change(function() return 0 end, nil, 9600, "other")
    change(function() return false end, false, 9500, "vendorBuy")
    change(function() return true end, true, 9400, "repair")
    A.env = original
end)

ct.test("a balance that changed while logged out is a gap, never income", { state = { money = 5000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.reload()
    ctx.mock("GetMoney", { returns = { 9000 } })
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local by, s = sources(ctx)
    ctx.eq(s.total.net, 0, "no source got the difference")
    ctx.eq(s.gap, 4000, "the gap is shown apart")
    ctx.eq(ns.db.money.chars[ns.Adapter.CharKey()].bal, 9000, "the new balance continues coverage")
end)

ct.test("a logout that reads 0 gold records nothing", { state = { money = 5000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.mock("GetMoney", { returns = { 0 } })
    ctx.fire("PLAYER_LOGOUT")
    local _, s = sources(ctx)
    ctx.eq(ns.db.money.chars[ns.Adapter.CharKey()].bal, 5000, "the balance is unchanged")
    ctx.eq(s.gap, 0, "no gap recorded")
end)

ct.test("PLAYER_MONEY never refreshes the opportunity model", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, n = ctx.ns, 0
    local refresh = ns.Core.Refresh
    ns.Core.Refresh = function() n = n + 1; return refresh() end
    for i = 1, 20 do ctx.character({ money = 1000 + i }) end
    ctx.advance(2)
    ctx.eq(n, 0, "no refresh from money changes")
end)

-- WoW Forever (1.60.1) has regionally unique names: GetRealmName gives no realm and UnitName gives the name and the
-- surname. In game the record stayed empty (SellThatDB.money.chars = {}, entry money=none, no money.source fact) and
-- the lots and buys of that session carried no owner: A.CharKey() was nil, so every money path returned silently.
-- The saved table is the shape of the real file (evidence run2): an older build's data, gold already migrated.
local function forever(realm)
    return {
        savedVariables = { SellThatDB = { v = 1, goldMigration = { moved = 0 }, agedDay = 20795,
            settings = { maxAgeDays = 1, minProfit = 10000, house = "auto" }, money = { chars = {} },
            lots = { seq = 1, { id = 1, itemID = 10237, qty = 1, unit = 18100, time = 1796699414, source = "invoice" } },
            buys = { { itemID = 13146, t = 1796699335 } }, ledger = {}, prices = {}, names = {}, scanDays = {}, log = {} } },
        mocks = { GetRealmName = { returns = { realm } }, GetNormalizedRealmName = { returns = { realm } },
            UnitName = { returns = { "Banksy", "Copperpinch" } }, UnitFullName = { returns = { "Banksy", "Copperpinch" } },
            RegionalUniqueNamesEnabled = { returns = { true } } },
        state = { money = 250000 },
        clients = { "forever" },
    }
end

for _, realm in ipairs({ "", false }) do
    ct.test("a character with no realm name (regional unique names) gets its gold recorded, realm=" .. tostring(realm),
        forever(realm or nil), function(ctx)
        ctx.run("start")
        ctx.fire("PLAYER_LOGIN")
        local ns = ctx.ns
        ctx.ok(ns.Adapter.CharKey() ~= nil, "the character has a key")
        ctx.ok(ns.db.money.chars[ns.Adapter.CharKey() or ""] ~= nil, "login starts the record")
        ctx.fire("MERCHANT_SHOW")
        ctx.character({ money = 251500 })            -- sold to a vendor
        ctx.fire("MERCHANT_CLOSED")
        local by = sources(ctx)
        ctx.eq(by.vendorSale and by.vendorSale.received, 1500, "the vendor sale is booked")
        ctx.ok(table.concat(ctx.reports(), "\n"):find("money.source=vendorSale", 1, true) ~= nil, "the fact is reported")
        ctx.ok(ctx.entry("money") ~= "none", "the money entry sees the record")
        ctx.reload()
        ctx.fire("PLAYER_LOGIN")
        ctx.ok(ctx.entry("money") ~= "none", "the record survives the reload")
        ctx.eq(ctx.ns.db.money.chars[ctx.ns.Adapter.CharKey()].bal, 251500, "the balance continues")
    end)
end

ct.test("a money change that cannot be recorded says why in the debug log, once", {
    mocks = { UnitName = { returns = { nil } }, UnitFullName = { returns = { nil } } },
}, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    for i = 1, 3 do ctx.character({ money = 1000 + i }) end
    local n = 0
    for _, line in ipairs(ctx.ns.db.log) do if line:match("^%d%d:%d%d:%d%d %[SellThat%] %[INFO%] %[money%] not recorded: no character key$") then n = n + 1 end end
    ctx.eq(n, 1, "one line for the reason")
end)

ct.test("live probes record event order and confirmed invoice IDs only in the probe run", { state = { money = 10000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local function log() return table.concat(ns.db.log, "\n") end
    ctx.fire("MERCHANT_SHOW")
    ctx.ok(not log():find("[probe]", 1, true), "idle")
    ctx.run("start", { plan = "SellThat live probes" })
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("QUEST_TURNED_IN", 1, 0, 100)
    ctx.advance(2)
    ctx.character({ money = 10100 })
    local q, gain = log():match("%[probe%] quest ([%d.]+).-%[probe%] PLAYER_MONEY ([%d.]+) gain")
    ctx.ok(q and tonumber(gain) - tonumber(q) >= 2, "late reward stays measurable")
    ctx.ok(log():find("[probe] MERCHANT_CLOSED ", 1, true), "window edge")
    ctx.fire("MERCHANT_SHOW")
    ctx.character({ money = 10000 })
    ctx.ok(log():match("%[probe%] PLAYER_MONEY [%d.]+ loss"), "purchase sign")
    ctx.ok(table.concat(ctx.reports(), ";"):find("money.source=vendorBuy", 1, true), "vendor purchase fact")
    ctx.fire("MERCHANT_CLOSED")
    ns.Core.OnPostRequested({ api = "PostItem", itemID = 4306, itemName = "Silk Cloth", qty = 1, stacks = 2, buyout = 5000 })
    ns.Core.OnPostConfirmed("multisell", 2)
    local id = log():match("%[probe%] PostItem [%d.]+ 2 5000 (%d+),%d+")
    ctx.ok(id, "both confirmed postings")
    ns.Core.CommitTake({ mail = { kind = "sale", itemName = "Silk Cloth", count = 1, invoiceCount = 1,
        buyout = 5000, bid = 5000, consignment = 250 } })
    ctx.ok(log():match("%[probe%] sale [%d.]+ 5000 " .. id .. " 1"), "same ledger ID and invoice price")
    ctx.run("end")
    ctx.fire("MAIL_SHOW")
    ctx.ok(not log():find("[probe] MAIL_SHOW", 1, true), "run ended")
end)

for _, callback in ipairs({ true, false }) do
    ct.test("live probes distinguish Auctionator " .. (callback and "callback" or "fallback"), function(ctx)
        ctx.fire("PLAYER_LOGIN")
        local ns = ctx.ns
        local au = H.market(ctx, { [4306] = 5000 }, { dbUpdate = callback })
        H.ahWindow(ctx)
        ctx.run("start", { plan = "SellThat live probes" })
        ctx.fire("AUCTION_HOUSE_SHOW")
        H.settle(ctx, ns)
        local function path() return table.concat(ns.db.log, "\n"):match("%[probe%] scan [%d.]+ (%a+)") end
        if callback then ctx.eq(path(), nil, "registration alone does not prove delivery") end
        au.scanDone()
        ctx.eq(path(), callback and "callback" or "fallback", "observed path")
    end)
end

ct.test("delayed loot needs one close, one money notification and one independent gain", { state = { money = 10000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, balance, t = ctx.ns, 10000, 100
    local c = ns.db.money.chars[ns.Adapter.CharKey()]
    ns.Adapter.Clock = function() return t end
    -- CHAT_MSG_MONEY has 17 fields on Era, 18 on Forever. The addon ignores the entire payload.
    local function coin() ctx.fire("CHAT_MSG_MONEY", unpack({}, 1, ctx.client == "era" and 17 or 18)) end
    local function close()
        t = t + 1
        ctx.fire("LOOT_CLOSED")
        ctx.fire("LOOT_CLOSED")
    end
    local function change(amount, expected)
        balance = balance + amount
        ctx.character({ money = balance })
        ctx.eq(c.ev[#c.ev].s, expected, "balance change " .. #c.ev)
    end
    ctx.run("start", { plan = "SellThat live probes" })
    close()
    coin()
    t = t + 0.114
    change(11, "loot")
    ctx.fire("LOOT_CLOSED")
    coin()
    change(12, "other")
    close()
    t = t + 0.144
    change(13, "other")
    coin()
    coin()
    ctx.eq(c.ev[3].s, "loot", "late confirmation")
    ctx.eq(#c.ev, 3, "no second receipt")
    local d = c.days[ns.Core.Today()]
    ctx.eq(d.i.loot, 24, "both loot payments")
    ctx.eq(d.i.other, 12, "unrelated gain stays unknown")
    ctx.eq(c.bal, balance, "unchanged purse")
    ctx.ok(table.concat(ctx.reports(), ";"):find("money.source=loot", 1, true), "classified loot fact")
    close()
    t = t + 0.1
    ctx.fire("LOOT_CLOSED")
    change(14, "other")
    t = t + 0.2
    coin()
    ctx.eq(c.ev[4].s, "other", "duplicate close did not renew evidence")
    close()
    coin()
    t = t + 0.251
    change(15, "other")
    close()
    coin()
    change(-1, "other")
    change(16, "other")
    close()
    change(17, "other")
    change(18, "other")
    coin()
    ctx.eq(c.ev[#c.ev].s, "other", "second change cancels late confirmation")
    close()
    coin()
    ctx.fire("QUEST_TURNED_IN", 1, 0, 19)
    change(19, "quest")
    close()
    ctx.fire("MERCHANT_SHOW")
    change(20, "vendorSale")
    coin()
    ctx.fire("MERCHANT_CLOSED")
    close()
    coin()
    ctx.fire("LOOT_READY", true)
    change(21, "other")
    close()
    change(22, "other")
    ns.MoneyWatch.Login()
    coin()
    ctx.eq(c.ev[#c.ev].s, "other", "login clears pending receipts")
    ctx.eq(d.i.loot, 24, "no false loot")
    ctx.ok(table.concat(ns.db.log, "\n"):find("[probe] CHAT_MSG_MONEY ", 1, true), "money event timing")
end)
