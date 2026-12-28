-- The surfaces in the fake client: tooltip line, bag mark, standalone report, actions, reminder, empty states.
-- ct.test
local ct = ...
local H = require("helpers")

local SILK = 4306
local function setup(ctx, age)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.db.settings.house, ctx.ns.db.settings.scanMin = "faction", 1
    H.history(ctx, { SILK }, 10000)
    H.market(ctx, { [SILK] = 10000 }, { age = age })
    ctx.character({ money = 1000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 20 } } } } })
end

ct.test("a bag item that sells for a profit gets a tooltip line and a corner mark", function(ctx)
    setup(ctx, 0)
    ctx.ns.Core.Sweep()
    local text = ctx.ns.Tooltip.Text(SILK)
    ctx.ok(text and text:find("SellThat projects", 1, true), "line text: " .. tostring(text))
    ctx.ok(text:find("for 20 items", 1, true), "quantity")
    ctx.ok(text:find("Auctionator price today", 1, true), "data age shown")
    local lines = ctx.ns.Tooltip.Lines(SILK, true)
    ctx.ok(lines[2]:find("Medium", 1, true), "rating line")
    ctx.ok(lines[3]:find("Vendor value", 1, true), "shift shows the basis")
    ctx.eq(ctx.ns.Tooltip.Text(6948), nil, "no line for an item without an opportunity")
    ctx.ns.db.settings.tooltip = false
    ctx.eq(ctx.ns.Tooltip.Text(SILK), nil, "tooltip setting off")
    local button = CreateFrame("Button", nil, UIParent)
    ctx.ns.Overlay.Apply(button, SILK)
    local tex = ctx.ns.Overlay.TextureFor(button)
    ctx.ok(tex ~= nil, "mark made")
    ctx.eq(tex:IsShown(), true, "mark shown")
    ctx.eq(math.floor(tex:GetWidth() + 0.5), 8, "a small corner square, not a full-icon tint")
    ctx.ns.db.settings.mask = false
    ctx.ns.Overlay.Refresh()
    ctx.eq(tex:IsShown(), false, "mask setting off hides it")
end)

ct.test("shared item tips order protection before the current price and refresh Shift", function(ctx)
    setup(ctx, 0)
    local ns = ctx.ns
    ns.Core.Sweep()
    ctx.eq(ns.Tooltip.path, "shared")
    local answer = false
    ns.Adapter.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = function() return answer end
    ns.Integrations.Start()
    local tips = ns.Libraries.Get("LibThatThat-1.0").ItemTooltips
    local remove = tips.Register("KeepThat", "materials", 10, function()
        return {heading = "KeepThat"}
    end)
    local detach = tips.Attach(GameTooltip)
    ctx.mock(ct.client == "forever" and "C_Item.GetItemInfo" or "GetItemInfo",
        {returns = {"Silk Cloth", "item:4306", 1, 1, 0, "", "", 20, "", 134400, 10}})
    local owner = CreateFrame("Button", nil, UIParent)
    local function line(i) return _G["GameTooltipTextLeft" .. i]:GetText() end
    ctx.ok(ns.Adapter.ShowItemTooltip(owner, SILK))
    local n = GameTooltip:NumLines()
    ctx.eq(line(n - 2), "KeepThat", "provider loaded second renders first")
    ctx.eq(line(n - 1), ns.Tooltip.Text(SILK))
    ctx.ok(line(n - 1):find("UI-GoldIcon", 1, true))
    ctx.modifier("shift", true)
    ctx.eq(GameTooltip:NumLines(), n + 2, "one price basis and one trend line")
    ctx.ok(line(n + 1):find("UI-CopperIcon", 1, true))
    ctx.eq(GameTooltip:GetOwner(), owner)
    ctx.modifier("shift", false)
    ctx.eq(GameTooltip:NumLines(), n)
    answer = true
    ns.Adapter.ShowItemTooltip(owner, SILK)
    ctx.eq(GameTooltip:NumLines(), n - 1)
    ctx.eq(line(n - 2), "KeepThat")
    ctx.eq(line(n - 1), "SellThat excludes this item from sale.")
    detach()
    remove()
    ctx.eq(#ns.Tooltip.Lines(SILK, true), 1, "removing a section cannot release a protected item")
    answer = nil
    ctx.eq(ns.Tooltip.Text(SILK), "Protection unknown. Check the item before selling.")
    ns.Integrations.SetEnabled("keepthat", false)
    ctx.eq(ns.Tooltip.Text(SILK), "KeepThat is off. Review Settings.")
end)

ct.test("shared item mark respects the icon, protection changes, recycled slots and zero opacity", function(ctx)
    setup(ctx, 0)
    local ns = ctx.ns
    ns.Core.Sweep()
    local button = CreateFrame("Button", nil, UIParent)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetTexture(134400)
    ns.Settings.SetValue("iconAlpha", 60)
    ns.Overlay.Apply(button, SILK, 0, 1)
    local anchor = ns.Overlay.TextureFor(button)
    local point, relative, other, x, y = anchor:GetPoint()
    ctx.eq(point, "BOTTOMLEFT")
    ctx.eq(relative, button.icon)
    ctx.eq(other, point)
    ctx.eq(x, 2)
    ctx.eq(y, 2)
    local mark
    for _, r in ipairs({button:GetRegions()}) do
        if r ~= anchor and r ~= button.icon and r:IsShown() then mark = r end
    end
    ctx.ok(mark and math.abs(mark:GetAlpha() - .6) < 1/255, "shared renderer paints the mark")
    ctx.eq(mark:GetWidth(), 8)
    ctx.eq(mark:GetHeight(), 8)
    button:Hide()
    ctx.eq(mark:IsShown(), false)
    button:Show()
    ctx.eq(mark:IsShown(), true, "an unchanged slot is repainted after a hide")
    button.IsProtected = function() return true end
    ctx.combat(true)
    ns.Overlay.Refresh()
    ctx.eq(mark:IsShown(), false)
    ctx.character({ bags = { [0] = { slots = { [1] = { id = 6948, count = 1 } } } } })
    ctx.combat(false)
    ctx.fire("PLAYER_REGEN_ENABLED")
    ctx.eq(mark:IsShown(), false, "combat recovery reads the replacement slot")
    ns.Overlay.Apply(button, 6948)
    ctx.eq(mark:IsShown(), false)
    ns.Overlay.Apply(button, SILK)
    ctx.eq(mark:IsShown(), true)
    ns.Adapter.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = function() return true end
    ns.Integrations.Start()
    ns.Overlay.Refresh()
    ctx.eq(mark:IsShown(), false)
    KeepThat_ShouldKeep = nil
    ns.Overlay.Refresh()
    ctx.eq(mark:IsShown(), false, "loss of provider cannot restore the price")
    KeepThat_ShouldKeep = function() return false end
    ns.Overlay.Refresh()
    ctx.eq(mark:IsShown(), true)
    ns.Settings.SetValue("iconAlpha", 0)
    ns.Overlay.Refresh()
    ctx.eq(mark:IsShown(), false)
end)

ct.test("missing shared item features retain only the native item", function(ctx)
    local get = ctx.ns.Libraries.Get
    ctx.ns.Libraries.Get = function(major)
        if major == "LibThatThat-1.0" then return {}, 12 end
        return get(major)
    end
    setup(ctx, 0)
    ctx.ns.Core.Sweep()
    local button = CreateFrame("Button", nil, UIParent)
    ctx.ns.Overlay.Apply(button, SILK)
    ctx.ok(not ctx.ns.Overlay.TextureFor(button):IsShown())
    -- Registration is session-wide. Simulate a fresh attempt without replacing a live hook.
    ctx.ns.Tooltip.path=nil
    ctx.eq(ctx.ns.Tooltip.Start(),nil)
    ctx.ok(ctx.ns.Adapter.ShowItemTooltip(button,SILK))
end)

ct.test("a stale price never gives a tooltip line, a number or a shown row", function(ctx)
    setup(ctx, 5)
    local today = ctx.ns.Core.Today()
    ctx.ns.db.prices[SILK] = { today - 8, 10000, today - 7, 10000, today - 6, 10000 }
    ctx.ns.Core.Sweep()
    ctx.eq(ctx.ns.Tooltip.Text(SILK), nil, "no line from a five day old price")
    local row
    for _, r in ipairs(ctx.ns.rows) do if r.itemID == SILK then row = r end end
    ctx.eq(row.profit, nil, "no profit")
    ctx.eq(row.shown, nil, "not shown")
    ctx.eq(ctx.ns.Rows.Reason(row, ctx.ns.db.settings), "The price is too old. Run a full scan in Auctionator.", "design copy")
    ctx.eq(ctx.ns.Core.NextSell(), nil, "nothing for the sell bar")
end)

ct.test("/st opens the report read-only outside the auction house; the Sell page lists every row with its reason", function(ctx)
    setup(ctx, 0)
    ctx.ns.Core.Sweep()
    ctx.slash("/st")
    ctx.eq(ctx.ns.Window.IsShown(), true, "window opens")
    local v = ctx.ns.View.report
    H.page(ctx,v,2)
    ctx.eq(v.host, "window", "mounted in the window")
    local row
    for _, e in ipairs(v.entries) do if e.kind == "row" then row = e end end
    ctx.eq(row.itemID, SILK, "silk row")
    ctx.eq(row.qty, 20, "quantity")
    ctx.eq(row.enabled, false, "the Sell button is off outside the auction house")
    ctx.ok(v.stepperText:IsVisible(), "the trade explanation is on screen")
    ctx.eq(v.stepperText:GetText(), "Open the auction house to trade.", "the stepper says why")
    local first
    for _, r in ipairs(v.oppList.rows) do if r.entry and r.entry.kind == "row" then first = first or r end end
    ctx.eq(first.name:GetText(), "Silk Cloth", "row shows the item name")
    ctx.eq(first.qty:GetText(), "x20", "quantity column")
    ctx.eq(first.conf:GetText(), "Medium", "confidence in the first cell of the second line")
    ctx.ok(first.age:GetText():find("Auctionator today", 1, true), "price source and age in the second")
    ctx.eq(ctx.ns.Widgets.Control(first.action).buttons[1]:IsEnabled(), false, "button disabled")
    ctx.ok(v:DetailText():find("Vendor value per item", 1, true), "detail shows the basis and its source")
    ctx.ok(v:DetailText():find("Faction house, 5% cut per item", 1, true), "and the cut")
    ctx.eq(Rules == nil, true, "nothing leaks")
    ctx.ns.db.settings.minProfit = 100000000
    ctx.ns.Core.Refresh()
    ctx.eq(v.info.notice, nil, "no state message: the scan is known")
    local note = v.entries[1]
    ctx.eq(note.text, "None of your 1 bag items meet your goals. Check the reason beside each item.", "nothing qualifies")
    ctx.eq(note.link, "goals", "with a link to the goals")
    ctx.eq(v.hidden, nil, "there is no Show hidden control")
    local below
    for _, e in ipairs(v.entries) do if e.kind == "row" then below = e end end
    ctx.ok(below and below.hidden, "the row stays listed, inspection only")
    ctx.ok(below.line2:find("Your goal is " .. ctx.ns.Format.Coins(100000000,"projected") .. ".", 1, true), "with its reason: " .. below.line2)
    ctx.ok(below.badgeText:find("Projected profit is", 1, true), "in the evidence cell, across the empty action slot")
    ctx.eq(below.action, nil, "no action below the goal")
    local group
    for _, e in ipairs(v.entries) do if e.kind == "header" then group = e.text end end
    ctx.eq(group, "Below your profit goal", "its group")
    v:SetPage("fin")
    ctx.eq(v.fin:IsShown(), true, "finance page")
    ctx.slash("/st")
    ctx.eq(ctx.ns.Window.IsShown(), false, "second /st closes it")
end)

ct.test("Sell rechecks the stack, stages it once and never posts", function(ctx)
    setup(ctx, 0)
    ctx.ns.Core.Sweep()
    local row = ctx.ns.Core.NextSell()
    ctx.eq(ctx.ns.Report.Sell(row), "Open the auction house to trade.", "outside the auction house")
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ctx.ns)
    row = ctx.ns.Core.NextSell()
    local msg = ctx.ns.Report.Sell(row)
    ctx.ok(msg:find("staged", 1, true) or msg:find("Open Selling in Auctionator", 1, true), "the player is told what to click next: " .. msg)
    if msg:find("staged", 1, true) then
        ctx.eq(ctx.ns.Report.Sell(row), "This stack is already staged. Check the price in Selling.", "not staged twice")
    end
    ctx.eq(#ctx.ns.ledger.s.postings, 0, "nothing posted")
    ctx.character({ bags = { [0] = { slots = { [1] = { id = SILK, count = 7 } } } } })
    ctx.eq(ctx.ns.Report.Sell({ itemID = SILK, qty = 20 }), "The stack changed. Select the stack again.", "a moved stack")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.eq(ctx.ns.Core.IsStaged(SILK), false, "closing the auction house drops the staging")
end)

ct.test("opening the auction house reminds once per visit, with the design's copy", function(ctx)
    setup(ctx, 0)
    ctx.ns.db.scan, ctx.ns.db.settings.scanMin = {}, 100 -- one priced item is not a full scan
    ctx.fire("AUCTION_HOUSE_SHOW")
    ctx.eq(ctx.ns.state.reminder, "never", "reminder because no scan is known")
    ctx.ok(H.said(ctx, "SellThat has no full scan on record. Run a full scan in Auctionator."), "no-scan copy")
    ctx.fire("AUCTION_HOUSE_SHOW")
    local n = 0
    for _ in table.concat(ctx.said(), "\n"):gmatch("no full scan on record") do n = n + 1 end
    ctx.eq(n, 1, "once per visit")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.fire("AUCTION_HOUSE_SHOW")
    n = 0
    for _ in table.concat(ctx.said(), "\n"):gmatch("no full scan on record") do n = n + 1 end
    ctx.eq(n, 2, "again on the next visit")
end)

ct.test("without Auctionator the report says so and Finance stays readable", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local v = ctx.ns.View.report
    H.page(ctx,v,2)
    ctx.eq(v.info.notice, "SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade.", "design copy")
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.ok(v.headline:GetText():find("On hand at end of range", 1, true), "finance works: " .. tostring(v.headline:GetText()))
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)
