-- A bait listing on a bag stack: the detail names it, and the stack still stages at the suggested price.
local ct = ...
local H = require("helpers")
local ID = 4306

ct.test("bait: the row names the skipped listing and today's search decides", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.market(ctx, { [ID] = 200 })
    H.history(ctx, { ID }, 1400, 10)
    ns.Adapter.BagStacks = function() return { { itemID = ID, qty = 1, spots = { { bag = 0, slot = 1, count = 1 } } } }, true end
    ns.Core.Observe(ID, ns.Core.Today(), 200)
    ns.db.settings.minProfit, ns.db.settings.minMarginBp = 1, 0
    local function row(depth)
        ns.db.junkDepth[ns.Core.Today()] = { [ID] = depth }
        ns.Core.Refresh()
        for _, r in ipairs(ns.rows) do if r.itemID == ID and r.kind == "sell" then return r end end
    end
    local r = row({ 200, 3, 1450, 18 })
    ctx.eq(r.suggest.action, "hold", "real supply holds")
    r = row({ 200, 1, 1450, 18 })
    ctx.eq(r.suggest.unit, 1400)
    ctx.eq(r.baitUnit, 200)
    local badges = table.concat(ns.Rows.Badges(r), " ")
    ctx.ok(badges:find("Bait skipped", 1, true), badges)
    ns.state.atAH = true
    local staged
    ns.Adapter.StageForSale = function(id) staged = id; return 1 end
    ns.Report.Sell(r)
    ctx.eq(staged, ID, "the skipped price is the live price, so the stack stages")
    ns.Core.staged, staged = {}, nil
    ns.db.junkDepth[ns.Core.Today()][ID] = { 200, 10, 1450, 18 }
    ns.Report.Sell(r)
    ctx.eq(staged, nil, "real supply at the low price since then stops the stage")
end)
