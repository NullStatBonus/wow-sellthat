-- A Self-Found character cannot use the auction house. SellThat pauses those features and never changes the saved switch.
local ct = ...
local H = require("helpers")
local ID = 70001

local function solo(on) C_PlayerInfo = C_PlayerInfo or {}; C_PlayerInfo.IsSelfFoundActive = function() return on end end

ct.test("self-found: the auction features pause and the saved switch stays", function(ctx)
    solo(true)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.eq(ns.Core.AuctionsOn(), false)
    ctx.eq(ns.db.settings.auctionsEnabled, true, "the saved switch")
    ctx.eq(ns.Core.Sweep(), false, "no sweep")
    ctx.ok(ns.Slash.Run("scan")[1]:find("Self-Found", 1, true), "the command says why")
    ns.Settings.Open("home")
    for _ = 1, 5 do ctx.advance(.1) end
    ctx.ok(H.shows(ns.Settings.frame, "Paused for this Self-Found character. Your saved setting stays on."))
    solo(false)
    ctx.eq(ns.Core.AuctionsOn(), true, "a normal character")
    C_PlayerInfo.IsSelfFoundActive = function() error("not ready") end
    ctx.eq(ns.Core.AuctionsOn(), true, "an unknown answer is a normal character")
end)

ct.test("self-found: auction prices never hold Junk, and other holds stay", function(ctx)
    solo(true)
    local w = H.world(ctx, { { id = ID, quality = 0 }, { id = ID + 1, quality = 0 }, { id = ID + 2, quality = 2, class = 4 } })
    w.settings.autoSellGreys = true
    w.kept[ID + 1] = true
    w.ns.Rules.JunkSignal = function() return "market" end
    w.ns.OutsideData.GreyQuote = function() return nil, true end
    local v = w.run()
    ctx.eq(#w.sold, 1); ctx.eq(w.sold[1], ID)
    ctx.eq(#v.groups.held, 2)
    for _, r in ipairs(v.groups.held) do
        if r.itemID == ID + 1 then ctx.eq(r.lock, "keep") else ctx.eq(r.warning, "solo") end
    end
    ctx.eq(#v.groups.profit, 0)
    ctx.ok(w.ns.MerchantUI.status:GetText():find("Self-Found character", 1, true), w.ns.MerchantUI.status:GetText())
end)

ct.test("self-found control: the same market holds Junk for a normal character", function(ctx)
    solo(false)
    local w = H.world(ctx, { { id = ID, quality = 0 } })
    w.settings.autoSellGreys = true
    w.ns.Rules.JunkSignal = function() return "market" end
    w.run()
    ctx.eq(#w.sold, 0)
end)
