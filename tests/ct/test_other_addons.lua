-- Another addon can hold an item with LibThatThat's "keep-item" question. KeepThat stays with its own check.
local ct = ...
local H = require("helpers")
local BAR = 12360

local function peer(ctx, id, answer)
    local bus = assert(ctx.ns.Libraries.Get("LibThatThat-1.0").RegisterMessages(id))
    assert(bus.Answer("keep-item", answer))
    return bus
end

local function grays(ctx, n)
    local items = {}
    for i = 1, n do items[i] = { id = 70001, quality = 0, name = "Rag" } end
    local w = H.world(ctx, items)
    w.settings.autoSellGreys = true
    return w
end

-- LibThatThat reports the error of the other addon. Collect it, so it does not fail the test.
local function collect()
    local errors = {}
    geterrorhandler = function() return function(why) errors[#errors + 1] = tostring(why) end end
    return errors
end

local function held(w)
    for _, r in ipairs(w.ns.Merchant.visit.groups.held) do if r.lock == "other" then return r end end
end

ct.test("other addons: a keep answer blocks the merchant sale and shows the addon and its reason", function(ctx)
    local w = grays(ctx, 2)
    peer(ctx, "Stops", function(q) if q.itemID == 70001 then return { keep = true, reason = "Needed for the next stop" } end end)
    local v = w.run()
    ctx.eq(#w.sold, 0, "nothing sells")
    local r = held(w)
    ctx.ok(r and r.tab == "held", "in Held")
    ctx.ok(H.shows(UIParent, "Held by Stops"), "the row names the addon")
    ctx.eq(r.hold.text, "Stops holds this item: Needed for the next stop")
    v.tab, v.detail = "held", r
    w.ns.MerchantUI.Draw(v)
    ctx.ok(H.shows(UIParent, r.hold.text), "the detail shows the reason")
    w.ns.Merchant.Sell(r)
    w.advance(2)
    ctx.eq(#w.sold, 0, "a click cannot sell it")
end)

ct.test("other addons: no answer, a no and no message bus do not block a sale", function(ctx)
    local w = grays(ctx, 1)
    w.run()
    ctx.eq(#w.sold, 1, "nobody answers")
    peer(ctx, "Silent", function() end)
    peer(ctx, "Clear", function() return { keep = false } end)
    ctx.eq(w.ns.OtherAddons.Hold(70001), nil, "no answer and a no")
    ctx.ns.Libraries.Get("LibThatThat-1.0").RegisterMessages = nil
    ctx.eq(w.ns.OtherAddons.Hold(70001), nil, "an older library")
end)

ct.test("other addons: an addon that fails blocks the sale", function(ctx)
    local errors = collect()
    local w = grays(ctx, 1)
    peer(ctx, "Broken", function() error("boom") end)
    w.run()
    ctx.eq(#w.sold, 0, "nothing sells")
    ctx.eq(held(w).hold.text, "Broken could not check this item.")
    ctx.ok(#errors > 0 and errors[1]:find("boom", 1, true), "the error names its own addon")
end)

ct.test("other addons: a question that cannot be asked blocks the sale", function(ctx)
    local w = grays(ctx, 1)
    local lib = ctx.ns.Libraries.Get("LibThatThat-1.0")
    lib.RegisterMessages = function() return { AskAll = function() return nil, "protected" end } end
    w.run()
    ctx.eq(#w.sold, 0, "nothing sells")
    ctx.eq(held(w).hold.text, "Protection unknown. Check the item before selling.")
end)

for _, mode in ipairs({ "keeps", "fails" }) do
    ct.test("other addons: KeepThat on the bus does not count when it " .. mode, function(ctx)
        collect()
        local w = grays(ctx, 1)
        peer(ctx, "KeepThat", function() if mode == "fails" then error("boom") end; return { keep = true, reason = "bus" } end)
        ctx.eq(w.ns.OtherAddons.Hold(70001), nil, "left out")
        w.run()
        ctx.eq(#w.sold, 1, "only the direct check decides")
        w.ns.Integrations.SetEnabled("keepthat", false)
        ctx.eq(w.ns.KeepThat.AuctionLock(70001), nil, "KeepThat off")
        ctx.eq(w.ns.OtherAddons.Hold(70001), nil, "the switch stays the only word")
    end)
end

ct.test("other addons: the list asks once for each item ID, and each sale asks again", function(ctx)
    local w = grays(ctx, 4)
    w.settings.autoSellGreys = false
    local asked = 0
    peer(ctx, "Counter", function() asked = asked + 1; return { keep = false } end)
    w.run(2)
    ctx.eq(#w.ns.Merchant.visit.groups.grey, 4, "four stacks")
    ctx.eq(asked, 1, "one question for the list")
    w.ns.Merchant.Sell(w.ns.Merchant.visit.groups.grey[1])
    ctx.eq(asked, 2, "a fresh question before the sale")
end)

ct.test("other addons: an answer that changes after the list stops the sale", function(ctx)
    local w = grays(ctx, 2)
    w.settings.autoSellGreys = false
    local keep = false
    peer(ctx, "Stops", function() return { keep = keep } end)
    w.run(2)
    local r = w.ns.Merchant.visit.groups.grey[1]
    ctx.ok(r and not r.lock, "listed for sale")
    keep = true
    w.ns.Merchant.Sell(r)
    w.advance(2)
    ctx.eq(#w.sold, 0, "stopped")
    ctx.eq(held(w).hold.text, "Stops holds this item.")
end)

ct.test("other addons: names and reasons are plain, short text", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, reason = ctx.ns, nil
    ns.Adapter.AddOnTitle = function() return "|cffff0000Red|r Stops" end
    peer(ctx, "Stops", function() return { keep = true, reason = reason } end)
    reason = "a|b\nc"
    ctx.eq(ns.OtherAddons.Hold(1).text, "Red Stops holds this item: a||b c")
    reason = ("é"):rep(200)
    ctx.eq(ns.OtherAddons.Hold(1).text, "Red Stops holds this item: " .. ("é"):rep(79) .. "…")
    reason = 5
    ctx.eq(ns.OtherAddons.Hold(1).text, "Red Stops holds this item.")
end)

local function auction(ctx, keepthat)
    local ns, state = ctx.ns, { staged = 0 }
    local loaded = ns.Adapter.IsAddOnLoaded
    ns.Adapter.IsAddOnLoaded = function(name) if name == "KeepThat" then return keepthat == true end; return loaded(name) end
    KeepThat_ShouldKeep = function() return false end
    ctx.fire("PLAYER_LOGIN")
    ns.db.settings.house, ns.db.settings.scanMin = "faction", 1
    H.history(ctx, { BAR }, 10000)
    H.market(ctx, { [BAR] = 10000 })
    ctx.character({ bags = { [0] = { slots = { [1] = { id = BAR, count = 20 } } } } })
    peer(ctx, "Stops", function() return state.keep and { keep = true, reason = "Next stop" } or { keep = false } end)
    peer(ctx, "KeepThat", function() return { keep = true } end)
    ns.Core.Sweep()
    ns.state.atAH = true
    ns.Adapter.StageForSale = function(_, _, _, count) state.staged = state.staged + 1; return count end
    return ns, state
end

for _, mode in ipairs({ "alone", "with KeepThat", "with KeepThat off" }) do
    ct.test("other addons: a changed answer stops auction staging " .. mode, function(ctx)
        local ns, state = auction(ctx, mode ~= "alone")
        if mode == "with KeepThat off" then ns.Integrations.SetEnabled("keepthat", false) end
        local row = ns.Core.NextUnstagedSell()
        ctx.ok(row and row.itemID == BAR, "listed")
        state.keep = true
        ctx.eq(ns.Report.Sell(row), "Stops holds this item: Next stop")
        ctx.eq(state.staged, 0, "not staged")
        ctx.eq(ns.Core.NextUnstagedSell(), nil, "no longer offered")
        ctx.eq(ns.Tooltip.Text(BAR), "Stops holds this item: Next stop")
        state.keep = false
        ns.Core.Refresh()
        ns.Report.Sell(ns.Core.NextUnstagedSell())
        ctx.eq(state.staged, 1, "released")
    end)
end
