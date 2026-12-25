-- SellThat after a real load and login on both clients.
local ct = ...

ct.test("the addon loads, logs in and registers its entries", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.db ~= nil, true, "saved variables exist")
    ctx.eq(ctx.ns.CheckThat.registered, #ctx.ns.CheckThat.ORDER, "every entry registered")
    ctx.eq(ctx.entry("version"), 10000, "version entry reports the current build")
    ctx.eq(ctx.entry("setting", "budgetpercent"), "5.0%", "budget share setting: Starter on a new account")
    ctx.eq(ctx.entry("integration", "auctionator"), "not detected", "no Auctionator, no error")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("the money record starts at login with no income, and the G3 demo adds up", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.entry("money"), "days:1;raw:0", "one day, no raw event: the first balance is not income")
    ctx.ok(ctx.entry("goldBySource"):find("^days:%d+;mismatch:0;"), "sources add up on every day")
end)
