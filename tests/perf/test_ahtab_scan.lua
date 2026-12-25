-- The AH-tab part of the performance gate (G1.9) and the tab placement (G5.4): after a full scan of 8,000 items
-- (2,000 not cached), opening the auction house, choosing the SellThat tab and scrolling the whole list keeps the row
-- frames at visible rows + 2 at most, asks item data only for bag items, plan picks and rows on screen, redraws the
-- view (not the model) when item data for a visible row arrives, and refreshes the model at most twice.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()

local FIRST, COUNT, UNCACHED, CHEAP = 20001, 8000, 2000, 300
local uncached = {}
for i = 0, UNCACHED - 1 do uncached[#uncached + 1] = FIRST + COUNT - UNCACHED + i end

ct.test("the AH tab opens after Auctionator's tabs and scrolls a long list with pooled rows", { uncachedItems = uncached }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = FIRST + 1, count = 5 } } } } })
    local ns = ctx.ns
    ns.db.settings.scanMin, ns.db.settings.flipQty, ns.db.settings.house = 1, 3, "faction"
    local prices, ids = {}, {}
    for id = FIRST, FIRST + COUNT - 1 do
        prices[id] = (id < FIRST + CHEAP or id >= FIRST + COUNT - 50) and 5000 or 9000
        ids[#ids + 1] = id
    end
    -- the cheap ones include 50 of the uncached items, so some rows on screen need item data
    ns.OutsideData.Speed = function() return 5000 end
    H.tiers(ctx, prices, 1, 10000)
    local au = H.market(ctx, prices, { dbUpdate = true })
    H.history(ctx, ids, 10000, 30)
    au.scanDone()
    H.settle(ctx, ns)
    ctx.ok(au.reads.price >= COUNT, "the sweep read the universe")
    ctx.ok(#ns.plan.picks > 50, "a long plan: " .. #ns.plan.picks)

    local asked, refreshes = {}, 0
    local details, refresh = ns.Adapter.ItemDetails, ns.Core.Refresh
    local itemInfo = ns.Adapter.ItemInfo
    ns.Adapter.ItemDetails = function(id) asked[id] = true; return details(id) end
    ns.Adapter.ItemInfo = function(id) asked[id] = true; return itemInfo(id) end
    ns.Core.Refresh = function() refreshes = refreshes + 1; return refresh() end

    local f = H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    local T = ns.AHTab
    ctx.ok(T.state == "paneltabs", "tab mechanism: " .. tostring(T.state))
    ctx.eq(T.id, 8, "the first free number after Blizzard's 3 and Auctionator's 4 tabs")
    ctx.eq(T.conflicts, 0, "no number shared")
    ctx.eq(SellThatAHPanel:IsShown(), false, "the host keeps its selected tab on entry")
    ctx.ok(ctx.ns.SellBar.frame and ctx.ns.SellBar.frame:IsShown(), "compact bar visible on a new profile")
    ns.db.settings.sellBar = false
    ns.Core.SettingChanged("sellBar")
    ctx.eq(ctx.ns.SellBar.frame:IsShown(), false, "saved bar setting takes effect on this visit")
    ns.db.settings.sellBar = true
    ns.Core.SettingChanged("sellBar")
    ctx.ok(ctx.ns.SellBar.frame:IsShown(), "restoring the bar takes effect on this visit")
    local tab = _G[(ctx.client == "era" and "AuctionFrameTab" or "AuctionHouseFrameTab") .. "8"]
    ctx.eq(tab:GetText(), "SellThat", "tab text")
    tab:Click()
    ctx.eq(SellThatAHPanel:IsShown(), true, "the tab shows the report")
    local v = ns.View.report
    ctx.eq(v.host, "ah", "the same report widget, in the AH host")
    ctx.ok(v.navigation.frame:GetFrameLevel() > SellThatAHPanel:GetFrameLevel(), "auction panel cannot intercept navigation")
    ctx.eq(v.page, "today", "Today on first use")
    v:SetPage("buy") -- the long list of the scan is the Buy page

    local list = v.oppList
    local seen = {}
    for k in pairs(list:VisibleItems({})) do seen[k] = true end
    local steps = 0
    for offset = 0, #list.entries, list.visible do
        list:EnsureVisible(math.max(1,offset))
        for k in pairs(list:VisibleItems({})) do seen[k] = true end
        steps = steps + 1
    end
    ctx.ok(steps > 10, "scrolled through the list: " .. steps .. " pages of " .. list.visible)
    ctx.ok(#list.rows <= list.visible + 2, "row frames " .. #list.rows .. " <= visible " .. list.visible .. " + 2")
    -- A late item arrival for a row on screen redraws the view only.
    list:EnsureVisible(#list.entries)
    local onScreen
    for k in pairs(list:VisibleItems({})) do if k >= FIRST + COUNT - UNCACHED then onScreen = k end end
    local before, redraws = refreshes, ns.View.redraws
    if onScreen then
        ctx.fire("GET_ITEM_INFO_RECEIVED", onScreen, true)
        ctx.advance(1)
        ctx.eq(ns.View.redraws, redraws + 1, "item data for a visible row redraws the view once")
    end
    ctx.fire("GET_ITEM_INFO_RECEIVED", FIRST + 5000, true) -- an item that is not on screen, not in the plan
    ctx.advance(2)
    ctx.eq(refreshes, before, "item data never refreshes the model for rows that are not watched")
    ctx.ok(refreshes <= 2, "at most 2 full refreshes for open and scroll, got " .. refreshes)
    local allowed = {}
    for _, p in ipairs(ns.plan.picks) do allowed[p.itemID] = true end
    for _, s in ipairs(ns.Adapter.BagStacks()) do allowed[s.itemID] = true end
    for k in pairs(seen) do allowed[k] = true end
    local bad = 0
    for id in pairs(asked) do if not allowed[id] then bad = bad + 1 end end
    ctx.eq(bad, 0, "no item data for flip-only items off screen")
    -- /st moves the report out and gives the AH body back to the tab the player had.
    ctx.slash("/st")
    ctx.eq(SellThatAHPanel:IsShown(), false, "the tab content is released")
    ctx.eq(ns.Window.IsShown(), true, "the standalone window has the report")
    ctx.eq(v.host, "window", "same widget")
    ctx.eq(v.overview:GetFrameLevel(), v.frame:GetFrameLevel() + 10, "navigation follows the standalone report")
    ctx.eq(f.selectedTab, 1, "the previous host tab is selected again")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.eq(ctx.ns.SellBar.frame == nil or not ctx.ns.SellBar.frame:IsShown(), true, "the bar stays closed with the auction house")
    ctx.eq(ctx.entry("ahtab"), "paneltabs;conflicts=0", "CheckThat entry")
end)
