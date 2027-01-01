-- The screens for bait listings, Self-Found characters, the game's own Sell All Junk and shared notices.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()
local ID = 70001

local function wait(ctx) for _ = 1, 8 do ctx.advance(.1) end end
local function capturer(ctx) return ctx.capture or function() return false end end
local function fits(ctx, text) ctx.ok(text:GetStringWidth() <= text:GetWidth() + .5, text:GetText()) end

ct.test("Merchant warning browser journey", function(ctx)
    local capture, data = capturer(ctx), {}
    local asks = false
    StaticPopup_Visible = function(which) return which == "GENERIC_CONFIRMATION" and asks and "StaticPopup1" or nil, { data = data } end
    local w = H.world(ctx, { { id = ID, quality = 0 }, { id = ID + 1, quality = 0, count = 5 }, { id = ID + 2, quality = 0 }, { id = ID + 3, quality = 2, class = 4 } })
    w.kept[ID + 1], w.kept[ID + 2] = true, true
    w.run()
    local u = w.ns.MerchantUI
    asks = true
    w.ns.Merchant.OnSweep()
    wait(ctx)
    ctx.eq(u.status:GetText(), "The game will sell 2 held stacks. Click Cancel to keep them.")
    fits(ctx, u.status)
    if not capture("sweep-warning") then ctx.click(u.strip.buttons[3]) end
    wait(ctx)
    ctx.eq(w.ns.Merchant.visit.tab, "held", "the Held tab shows the stacks and reasons")
    ctx.ok(u.status:GetText():find("The game will sell", 1, true), "the warning stays while the question is open")
    capture("sweep-held")
    asks = false
    wait(ctx)
    ctx.ok(not u.status:GetText():find("The game will sell", 1, true))
    capture("sweep-closed")
end)

ct.test("Self-Found browser journey", function(ctx)
    local capture = capturer(ctx)
    C_PlayerInfo = C_PlayerInfo or {}
    C_PlayerInfo.IsSelfFoundActive = function() return true end
    local w = H.world(ctx, { { id = ID, quality = 0 }, { id = ID + 1, quality = 0 }, { id = ID + 2, quality = 2, class = 4 } })
    w.kept[ID + 1] = true
    w.run()
    local u = w.ns.MerchantUI
    ctx.ok(u.status:GetText():find("Self-Found character", 1, true), u.status:GetText())
    if not capture("solo-merchant") then ctx.click(u.strip.buttons[3]) end
    wait(ctx)
    local shown = {}
    for _, row in ipairs(u.rows) do if row.data then shown[row.data.itemID] = row.reason:GetText() end end
    ctx.eq(shown[ID + 2], "Not junk")
    capture("solo-held")
    MerchantFrame:Hide()
    ctx.fire("MERCHANT_CLOSED")
    w.ns.Settings.Open("home")
    wait(ctx)
    ctx.ok(H.shows(w.ns.Settings.frame, "Paused for this Self-Found character. Your saved setting stays on."))
    capture("solo-home")
end)

ct.test("Bait listing browser journey", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, capture, id = ctx.ns, capturer(ctx), 4306
    H.market(ctx, { [id] = 200 })
    H.history(ctx, { id }, 1400, 10)
    ns.Adapter.BagStacks = function() return { { itemID = id, qty = 20, spots = { { bag = 0, slot = 1, count = 20 } } } }, true end
    ns.db.settings.minProfit, ns.db.settings.minMarginBp = 100, 0
    ns.Core.Observe(id, ns.Core.Today(), 200)
    ns.db.junkDepth[ns.Core.Today()] = { [id] = { 200, 1, 1450, 18 } }
    ns.Core.Refresh()
    ns.Window.Show(true)
    local view = ns.View.report
    view:SetPage("sell")
    wait(ctx)
    local row
    for _, r in ipairs(view.oppList.rows) do if r.entry and r.entry.itemID == id then row = r end end
    if not capture("bait-row") then ctx.click(assert(row, "the stack has a row"):GetParent()) end
    wait(ctx)
    local text = view:DetailText()
    ctx.ok(text:find("Skipped 1 item listed at", 1, true), text)
    capture("bait-detail")
end)

ct.test("Notices browser journey", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, capture = ctx.ns, capturer(ctx)
    ns.Notices.Show("flip_arrived", "flip-4306", "Silk Cloth", "From your flips. Open the auction house to sell it.", "", 132905)
    ns.Notices.Show("listings_changed", "listings", "Listings changed", "Run Quick Scan before buying.", "")
    wait(ctx)
    capture("notices-shown")
    local S = ns.Settings
    S.Open("appearance")
    wait(ctx)
    ctx.click(S.shared.tabs.buttons[2])
    wait(ctx)
    ctx.ok(H.shows(S.frame, "Show in its own group"))
    capture("notices-tab")
    ctx.eq(ctx.entry("failures"), "none")
end)
