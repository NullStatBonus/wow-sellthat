-- The game's own Sell All Junk ignores every hold. SellThat warns while the game asks, and never answers.
local ct = ...
local H = require("helpers")
local ID = 70001

-- A stand-in for the event and the question of the client.
local function game()
    local g = { asks = false, data = {} }
    EventRegistry = EventRegistry or {}
    StaticPopup_Visible = function(which) return which == "GENERIC_CONFIRMATION" and g.asks and "StaticPopup1" or nil, { data = g.data } end
    C_MerchantFrame = C_MerchantFrame or {}
    C_MerchantFrame.SellAllJunkItems = function() g.sold = true end
    return g
end

local function setup(ctx, window)
    local g = game()
    local w = H.world(ctx, { { id = ID, quality = 0 }, { id = ID + 1, quality = 0 }, { id = ID + 2, quality = 2, class = 7 } })
    w.kept[ID + 1] = true
    w.settings.merchantWindow = window
    w.run()
    function g.click() g.asks = true; w.ns.Merchant.OnSweep(); w.advance(.3) end
    return w, g
end

ct.test("sell all junk: the window warns until the question closes", function(ctx)
    local w, g = setup(ctx, true)
    local status = w.ns.MerchantUI.status
    g.click()
    ctx.eq(status:GetText(), "The game will sell 1 held stack. Click Cancel to keep it.")
    ctx.eq(w.said("The game will sell"), 0, "one place only")
    g.asks = false
    w.advance(.5)
    ctx.ok(not status:GetText():find("The game will sell", 1, true), "the warning ends with the question")
    g.click()
    g.data = {} -- another question took its place
    w.advance(.5)
    ctx.ok(not status:GetText():find("The game will sell", 1, true), "the warning is only for its own question")
    ctx.eq(#w.sold, 0); ctx.eq(g.sold, nil, "SellThat never answers")
end)

ct.test("sell all junk: the warning goes to chat without the window", function(ctx)
    local w, g = setup(ctx, false)
    g.click()
    ctx.eq(w.said("The game will sell 1 held stack."), 1)
end)

ct.test("sell all junk: a bag that the player excluded does not count", function(ctx)
    local w, g = setup(ctx, false)
    C_Container.GetBackpackSellJunkDisabled = function() return true end
    g.click()
    ctx.eq(w.said("The game will sell"), 0)
end)

ct.test("sell all junk: a bound stack and a stack that still loads count too", function(ctx)
    local w, g = setup(ctx, false)
    local real = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(...)
        local info = real(...)
        if info and info.itemID == ID + 1 then info.isBound = true end
        return info
    end
    g.click()
    ctx.eq(w.said("The game will sell 1 held stack."), 1, "bound")
    w.cached[ID] = false
    g.click()
    ctx.eq(w.said("The game will sell 2 held stacks."), 1, "not loaded")
end)

ct.test("sell all junk: no held gray stack, no warning", function(ctx)
    local w, g = setup(ctx, false)
    w.kept[ID + 1] = nil
    g.click()
    ctx.eq(w.said("The game will sell"), 0)
end)

ct.test("sell all junk: SellThat listens to the game's own event", function(ctx)
    local heard
    EventRegistry = { RegisterCallback = function(_, name, fn) heard = { name, fn } end }
    ctx.ns.Adapter.OnSellAllJunk(print)
    ctx.eq(heard[1], "MerchantFrame.SellAllJunkButtonClicked")
    ctx.eq(heard[2], print)
end)
