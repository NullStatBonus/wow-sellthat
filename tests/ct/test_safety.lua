-- What the merchant may sell: every window and channel setting over mixed bags, each provider missing or
-- failing, and a profile switch or combat while an automatic batch waits for its next stack.
local ct = ...
local H = require("helpers")

local GRAY, WHITE, TOOL, SET_WHITE, UNCOLLECTED, QUEST, KEPT, IGNORED, UNKNOWN, WORTHLESS, SET_GRAY, VALUABLE, GEAR =
    70001, 70002, 2901, 70004, 70005, 70006, 70007, 70008, 70009, 70010, 70011, 70012, 70013

local PROTECTED = { TOOL, SET_WHITE, SET_GRAY, UNCOLLECTED, QUEST, KEPT, IGNORED, UNKNOWN }

local function armor(id, quality) return { id = id, quality = quality, class = 4, subclass = 1, loc = "INVTYPE_CHEST" } end
local function cloth(id) return { id = id, quality = 1, class = 7, subclass = 5 } end
local function gray(id) return { id = id, quality = 0 } end

local function yesterday(w, id, copper) w.ns.db.prices[id] = { w.ns.Core.Today() - 1, copper } end

local function mixed(ctx, settings)
    local w = H.world(ctx, { gray(GRAY), { id = WHITE, quality = 1 },
        { id = TOOL, quality = 1, class = 2, subclass = 0, loc = "INVTYPE_WEAPON" }, armor(SET_WHITE, 1),
        armor(UNCOLLECTED, 0), gray(QUEST), gray(KEPT), gray(IGNORED), gray(UNKNOWN), cloth(WORTHLESS),
        armor(SET_GRAY, 0), cloth(VALUABLE), armor(GEAR, 1) })
    w.settings.junkGear = true -- white gear is admitted, so the tool, set and appearance checks must hold it
    for k, v in pairs(settings) do w.settings[k] = v end
    w.appearance[UNCOLLECTED] = "missing"
    w.quest[QUEST] = true
    w.kept[KEPT] = true
    w.ns.db.ignored[IGNORED] = true
    w.cached[UNKNOWN] = false
    w.quotes[WORTHLESS] = { 50, 0 }
    w.quotes[VALUABLE] = { 500, 0 }
    yesterday(w, WORTHLESS, 50)
    yesterday(w, VALUABLE, 500)
    C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end,
        GetItemIDs = function() return { [5] = SET_WHITE, [6] = SET_GRAY } end }
    return w
end

local function set(list)
    local copy = {}
    for i, v in ipairs(list) do copy[i] = v end
    table.sort(copy)
    return table.concat(copy, ",")
end

local function protected(ctx, w)
    for _, id in ipairs(PROTECTED) do
        for _, sold in ipairs(w.sold) do ctx.ok(sold ~= id, "protected item sold: " .. id) end
    end
end

local function onOff(b) return b and "on" or "off" end

for _, window in ipairs({ true, false }) do
    for _, ledger in ipairs({ true, false }) do
        for _, chat in ipairs({ true, false }) do
            for _, auto in ipairs({ true, false }) do
                -- With automatic sales off, Sold and chat change nothing: one case for each window setting is enough.
                if auto or (ledger and chat) then
                    local name = ("safety119 window %s Sold %s chat %s auto %s"):format(onOff(window), onOff(ledger),
                        onOff(chat), onOff(auto))
                    ct.test(name, function(ctx)
                        local w = mixed(ctx, { merchantWindow = window, merchantLedger = ledger, merchantChat = chat,
                            autoSellGreys = auto })
                        local v = w.run(8)
                        local want = {}
                        if auto then
                            want = { GRAY, WHITE, GEAR }
                            -- A judged sale needs somewhere to report it.
                            if chat or (window and ledger) then want[#want + 1] = WORTHLESS end
                        end
                        ctx.eq(set(w.sold), set(want), "automatic sales")
                        protected(ctx, w)
                        local judged = auto and (chat or (window and ledger))
                        ctx.eq(w.said("Check 1 sale."), (judged and chat) and 1 or 0, "the judged warning")
                        if not chat then ctx.eq(#w.chat, 0, "chat off prints nothing") end
                        if not window then ctx.eq(v, nil, "no window, no visit left"); return end

                        -- Sell All on every tab the player has, confirmed. It may add the Junk and no protected item.
                        local m = w.ns.Merchant
                        for _, tab in ipairs({ "grey", "profit", "held" }) do
                            if m.visit.tabs[tab] then
                                m.Select(tab)
                                for _, r in ipairs(m.Selection(m.visit)) do
                                    for _, id in ipairs(PROTECTED) do ctx.ok(r.itemID ~= id, "in Sell All: " .. id) end
                                end
                                m.Sell()
                                if m.visit.pending then m.Confirm(m.visit.pending) end
                                w.advance(5)
                            end
                        end
                        protected(ctx, w)
                        for _, id in ipairs({ GRAY, WHITE, GEAR, WORTHLESS }) do
                            local n = 0
                            for _, sold in ipairs(w.sold) do if sold == id then n = n + 1 end end
                            ctx.eq(n, 1, "Junk sold exactly once: " .. id)
                        end
                    end)
                end
            end
        end
    end
end

-- Provider states. UNQUOTED is a trade good that only stale Companion data calls worthless.
local UNQUOTED = 70014

local function providers(ctx)
    local w = H.world(ctx, { gray(GRAY), { id = WHITE, quality = 1 }, gray(KEPT), cloth(WORTHLESS), cloth(VALUABLE),
        cloth(UNQUOTED) })
    w.settings.autoSellGreys = true
    w.kept[KEPT] = true
    w.quotes[WORTHLESS] = { 50, 0 }
    w.quotes[VALUABLE] = { 500, 0 }
    yesterday(w, WORTHLESS, 50) -- the no-value proof needs two price days
    yesterday(w, VALUABLE, 500)
    return w
end

local function outcome(ctx, w, want)
    w.run(8)
    ctx.eq(set(w.sold), set(want))
end

local BASE = { GRAY, WHITE, WORTHLESS }

ct.test("safety119 providers: Companion absent", function(ctx)
    local w = providers(ctx)
    ctx.eq(w.ns.OutsideData.Detect(), false)
    outcome(ctx, w, BASE)
end)

ct.test("safety119 providers: Companion stale", function(ctx)
    local w = providers(ctx)
    local ns = w.ns
    local key, old = ns.Core.marketKey, ns.Core.Today() - 60
    local function quote(price) return { p = ns.Prices.Encode({ { day = old, copper = price } }) } end
    ns.OutsideData.Attach({ markets = { [key] = { market = { key = key, faction = "Alliance" },
        items = { [GRAY] = quote(999999), [UNQUOTED] = quote(50), [VALUABLE] = quote(50) } } } })
    ns.OutsideData.SetMarket(key, "Alliance")
    ns.Integrations.Start()
    ctx.ok(ns.OutsideData.Detect(), "the data loads")
    outcome(ctx, w, BASE)
end)

ct.test("safety119 providers: Auctionator absent", function(ctx)
    local w = providers(ctx)
    Auctionator = nil
    w.ns.Integrations.entries.auctionator.state = nil
    -- Nothing proves a trade good worthless without a quote.
    outcome(ctx, w, { GRAY, WHITE })
end)

ct.test("safety119 providers: Auctionator erroring", function(ctx)
    local w = providers(ctx)
    Auctionator.API.v1.GetAuctionPriceByItemID = function() error("boom") end
    outcome(ctx, w, {})
    ctx.ok(w.ns.Integrations.Status("auctionator"):find("^failed: "), "turned off with the reason")
end)

ct.test("safety119 providers: KeepThat absent", function(ctx)
    local w = providers(ctx)
    w.ns.Adapter.IsAddOnLoaded = function() return false end
    KeepThat_ShouldKeep = nil
    -- Without KeepThat there is no mark to respect.
    outcome(ctx, w, { GRAY, WHITE, WORTHLESS, KEPT })
end)

ct.test("safety119 providers: KeepThat erroring", function(ctx)
    local w = providers(ctx)
    KeepThat_ShouldKeep = function() error("boom") end
    outcome(ctx, w, {})
    ctx.ok(w.ns.Integrations.Status("keepthat"):find("^failed: "), "turned off with the reason")
end)

-- Three gray stacks. Stop either after the first request (its confirmation is outstanding) or after the first sale is
-- counted (the next stack is waiting).
local function batch(ctx, stage)
    local w = H.world(ctx, { gray(70101), gray(70102), gray(70103) })
    w.settings.autoSellGreys = true
    ctx.fire("MERCHANT_SHOW")
    for _ = 1, 600 do
        local v = w.ns.Merchant.visit
        if #w.sold == 1 and v and (stage == "confirming" or v.sold == 1) then break end
        ctx.advance(0.01)
    end
    local v = w.ns.Merchant.visit
    ctx.eq(#w.sold, 1, "one request sent")
    ctx.eq(v.sold, stage == "confirming" and 0 or 1, stage)
    ctx.eq(v.job, "sell", "the batch is still running")
    return w
end

local function once(ctx, w)
    ctx.eq(#w.sold, 1, "no sale after the stop")
    ctx.eq(w.said("[Item 70101]"), 1, "one receipt")
    ctx.eq(w.said("Junk sales stopped · 1 stack · 1 item"), 1, "one summary, for one stack")
    ctx.eq(w.said("Junk ·"), 0, "no second summary")
    ctx.eq(next(w.ns.Log.failures), nil, "no error")
end

for _, stage in ipairs({ "confirming", "waiting" }) do
    ct.test("safety119 a profile switch while " .. stage .. " stops the automatic batch", function(ctx)
        local w = batch(ctx, stage)
        local prior = w.ns.Core.ActiveProfile()
        -- The new profile is a copy, so it also has auto-sell on: the old batch still may not continue.
        ctx.ok(w.ns.Core.SaveAsProfile("Other"))
        ctx.eq(w.ns.db.settings.autoSellGreys, true)
        w.advance(6)
        once(ctx, w)
        ctx.eq(w.ns.Merchant.visit.sold, 1)
        ctx.eq(w.ns.Merchant.visit.received, 100)
        ctx.eq(w.ns.Merchant.visit.autoCount, 1)
        ctx.eq(#w.ns.Merchant.visit.ledger, 1)
        ctx.ok(w.ns.Core.SwitchProfile(prior))
        w.advance(6)
        once(ctx, w)
    end)

    ct.test("safety119 combat while " .. stage .. " stops the automatic batch", function(ctx)
        local w = batch(ctx, stage)
        w.ns.Adapter.InCombat = function() return true end
        ctx.fire("PLAYER_REGEN_DISABLED")
        ctx.eq(w.ns.Merchant.visit, nil, "combat ends the visit")
        w.advance(6)
        once(ctx, w)
        w.ns.Adapter.InCombat = function() return false end
        ctx.fire("PLAYER_REGEN_ENABLED")
        w.advance(6)
        once(ctx, w)
    end)
end
