-- Synthetic notifications only. The two player verdicts stay in the live plan.
local ct = ...
local H = require("helpers")
local predicts = { "st.p1.1", "st.p2.1", "st.p3.1", "st.p3.2", "st.p3.3", "st.p3.4", "st.p3.5", "st.p4.2", "st.p5.1" }
if ct.client == "forever" then
    predicts[#predicts + 1] = "st.p2.2"
    predicts[#predicts + 1] = "st.p4.3"
end

ct.test("probe review observes synthetic updates without initiating transactions", {
    scenario = "probes", predicts = predicts, state = { money = 100000 }, clientState = H.CLIENT,
}, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    H.loginFallbacks(ctx)
    local ns = ctx.ns
    local function log() return table.concat(ns.db.log, "\n") end
    local function balance(copper, source)
        ctx.character({ money = copper })
        ctx.ok(table.concat(ctx.reports(), "\n"):find("money.source=" .. source, 1, true), source)
    end
    ns.db.settings.autoList, ns.db.settings.autoSellGreys, ns.db.settings.merchantWindow = false, false, false
    local market = H.market(ctx, { [25] = 5000 }, { dbUpdate = true })
    ctx.run("start", { plan = "SellThat live probes" })
    ctx.ok(ctx.entry("version") >= 3501, "version")
    ctx.slash("/st settings")
    ctx.ok(ns.Settings.IsShown(), "settings opened")
    ns.Settings.Close()

    ctx.character({ merchant = { canRepair = true } })
    ctx.eq(ns.Adapter.InRepairMode(), false, "idle repair cursor")
    balance(101500, "vendorSale")
    balance(101200, "vendorBuy")
    ShowRepairCursor()
    ctx.eq(ns.Adapter.InRepairMode(), true, "active repair cursor")
    balance(100700, "repair")
    HideRepairCursor()
    ctx.eq(ns.Adapter.InRepairMode(), false, "repair cursor cleared")
    ctx.character({ merchant = false })
    ctx.fire("QUEST_TURNED_IN", 1, 100, 800)
    balance(101500, "quest")
    if ctx.client == "forever" then ctx.fire("LOOT_OPENED", false, false) else ctx.fire("LOOT_OPENED", false) end
    balance(101600, "loot")
    ctx.fire("LOOT_CLOSED")

    H.openAH(ctx)
    H.settle(ctx, ctx.ns)
    H.auctionFallbacks(ctx)
    H.settle(ctx, ns)
    market.scanDone()
    ctx.ok(log():match("%[probe%] scan [%d.]+ callback"), "scan")
    local first
    if ctx.client == "forever" then
        -- Supply the passive post-hook input, then deliver two server acknowledgments.
        ns.Core.OnPostRequested({ api = "PostItem", itemID = 25, itemName = "Worn Shortsword", qty = 1, stacks = 2, buyout = 5000 })
        ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 11)
        ctx.eq(log():match("%[probe%] PostItem "), nil, "one acknowledgment pending")
        ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 12)
        local second
        first, second = log():match("%[probe%] PostItem [%d.]+ 2 5000 (%d+),(%d+)")
        ctx.ok(first and second and first ~= second, "postings")
    end
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.advance(11)
    ctx.character({ mail = { {
        sender = "Auction House", subject = "Auction successful: Worn Shortsword", money = 4810,
        invoice = { invoiceType = "seller", itemName = "Worn Shortsword", playerName = "Buyer",
            bid = 5000, buyout = 5000, deposit = 60, consignment = 250, count = 1 },
    } } })
    -- Feed the observer a synthetic invoice. Only the fake client's inbox changes.
    ns.Core.OnMailTaken("money", 1)
    ctx.ok(log():match("%[probe%] invoice [%d.]+"), "invoice")
    balance(106410, "ahSale")
    ctx.character({ mail = {} })
    local settled = log():match("%[probe%] sale [%d.]+ 5000 (%w+) 1")
    ctx.eq(settled ~= nil, true, "sale")
    if ctx.client == "forever" then ctx.eq(settled, first, "oldest") end
    ctx.character({ mail = { open = false } })
    ctx.eq(ctx.entry("failures"), "none", "clean")
    ctx.run("end")
end)
