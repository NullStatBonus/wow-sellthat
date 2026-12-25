local H = require("tests.harness")
local ns = {}
H.load("Model/MailQueue.lua", ns)
H.load("Model/ActionQueue.lua", ns)
local MQ, AQ, eq = ns.MailQueue, ns.ActionQueue, H.eq

-- MailQueue orders highest inbox index first and totals pending gold accurately.
do
    local built = MQ.Build({
        { index = 1, kind = "sale", trusted = true, cod = 0, itemName = "Herb", money = 5000, items = 0 },
        { index = 2, kind = "expired", trusted = true, cod = 0, itemName = "Ore", money = 0, items = 1, count = 20 },
        { index = 3, kind = "purchase", trusted = true, cod = 0, itemName = "Cloth", money = 0, items = 1, count = 10 },
        { index = 4, kind = "sale", trusted = true, cod = 0, itemName = "Empty", money = 0, items = 0 }, -- already looted
        { index = 5, kind = "other", trusted = true, cod = 0, itemName = "Guild Note", money = 100, items = 0 }, -- non-AH mail ignored
        { index = 6, kind = "expired", trusted = false, cod = 0, itemName = "Spoofed Subject", money = 0, items = 1 }, -- player spoof rejected
        { index = 7, kind = "expired", trusted = true, cod = 50000, itemName = "COD Trap", money = 0, items = 1 }, -- COD mail rejected
    })
    eq(built.summary.total, 3, "three collectable AH mails")
    eq(built.summary.sales, 1, "one sale")
    eq(built.summary.purchases, 1, "one purchase")
    eq(built.summary.expired, 1, "one expired")
    eq(built.summary.pendingGold, 5000, "pending AH gold summed")
    eq(built.queue[1].index, 3, "highest index collected first")
    eq(built.queue[2].index, 2, "middle index second")
    eq(built.queue[3].index, 1, "lowest index last")
end

-- ActionQueue deterministic station priority: Mail > Cancel > Sell > Buy.
do
    local m, c, s, b = { index = 3 }, { itemID = 1 }, { itemID = 2 }, { itemID = 3 }
    eq(AQ.Next({ atMail = true, mailNext = m, atAH = true, cancelNext = c }).kind, "mail", "mail wins when mailbox open")
    eq(AQ.Next({ atMail = false, mailNext = m, atAH = true, cancelNext = c, sellNext = s, buyNext = b }).kind, "cancel", "cancel first at AH")
    eq(AQ.Next({ atAH = true, sellNext = s, buyNext = b }).kind, "sell", "sell second at AH")
    eq(AQ.Next({ atAH = true, buyNext = b }).kind, "buy", "buy third at AH")
    eq(AQ.Next({ atAH = false, atMail = false, sellNext = s }), nil, "nothing queued away from AH and mailbox")
end

H.done()
