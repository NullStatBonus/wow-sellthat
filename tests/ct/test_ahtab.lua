-- The SellThat tab in the auction house window (G5.4): placement, reuse and other tab systems. The 8,000 item scan is in
-- tests/perf/test_ahtab_scan.lua.
local ct = ...
local H = require("helpers")

ct.test("a second visit adds no second tab, and a tab system gets our panel when the host has one", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = H.ahWindow(ctx)
    if ctx.client == "forever" then
        f.tabsAdded = {}
        function f:AddNamedTab(name, content) self.tabsAdded[#self.tabsAdded + 1] = { name = name, content = content }; return 20 end
        function f:SetTab(id) self.selected = id end
    end
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    if ctx.client == "forever" then
        ctx.eq(ctx.ns.AHTab.state, "tabsystem", "the host's tab system")
        ctx.eq(#f.tabsAdded, 1, "one tab")
        ctx.eq(f.tabsAdded[1].content, SellThatAHPanel, "our panel as its content")
    else
        ctx.eq(f.numTabs, 8, "one SellThat tab")
        ctx.eq(AuctionFrameTab9, nil, "no second button")
    end
end)

ct.test("with no tab mechanism a SellThat button opens the standalone report", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = CreateFrame("Frame", ctx.client == "era" and "AuctionFrame" or "AuctionHouseFrame", UIParent)
    f:SetSize(800, 500); f:Show()
    PanelTemplates_SetNumTabs = nil
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(ctx.ns.AHTab.state, "button", "fallback")
    H.click(ctx,ctx.ns.AHTab.button)
    ctx.eq(ctx.ns.Window.IsShown(), true, "standalone report opened")
end)

-- Auctionator's tabs (LibAHTab) are buttons of a helper frame under the window: not in frame.Tabs, numbered of their own.
local function foreignTabs(f, ids)
    local helper = CreateFrame("Frame", nil, f)
    helper.Tabs = {}
    for i, id in ipairs(ids) do
        local b = CreateFrame("Button", "LibAHFrame-1.0-AuctionatorTabs_" .. i, helper)
        b:SetID(id); b:SetText("Auctionator " .. i)
        helper.Tabs[i] = b
    end
    return helper
end

-- Three Blizzard tabs in the auction house window of the running client.
local function blizzardWindow(ctx)
    if ctx.client == "era" then return H.legacyWindow({ "Browse", "Bids", "Auctions" }) end
    return H.modernWindow({ "Buy", "Sell", "Auctions" })
end

-- Tabs of another addon. On Classic Era they are the window's own numbered tabs.
local function addonTabs(ctx, f, ids)
    if ctx.client ~= "era" then return foreignTabs(f, ids) end
    for _, id in ipairs(ids) do
        local b = CreateFrame("Button", "AuctionFrameTab" .. id, f)
        b:SetID(id); b:SetText("Auctionator " .. id)
        PanelTemplates_SetNumTabs(f, id)
    end
end

ct.test("the SellThat tab takes the first free number after Auctionator's tabs that exist at install", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = blizzardWindow(ctx)
    addonTabs(ctx, f, { 4, 5 })
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    local T = ctx.ns.AHTab
    ctx.eq(T.state, "paneltabs", "a tab, not the button")
    ctx.eq(T.id, 6, "after Blizzard's 3 and Auctionator's 4 and 5")
    ctx.eq(T.button:GetID(), 6, "the button holds it")
    ctx.eq(T.Verify(), 0, "no conflicts")
end)

ct.test("tabs another addon adds later never move or break ours", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = blizzardWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    local T = ctx.ns.AHTab
    ctx.eq(T.id, 4, "first free at install")
    -- Auctionator's frame shows after ours. On Forever its tabs have another parent and their own numbers.
    addonTabs(ctx, f, ctx.client == "era" and { 5, 6 } or { 4, 5 })
    ctx.advance(1) -- the delayed look
    ctx.eq(T.state, "paneltabs", "still a tab")
    ctx.eq(T.id, 4, "not moved")
    ctx.eq(T.Verify(), 0, "no conflicts")
    ctx.fire("AUCTION_HOUSE_CLOSED"); ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(T.id, 4, "a second visit keeps it")
end)

ct.test("Blizzard's tabs without numbers do not count as conflicts", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    f:SetSize(900, 600); f:Show()
    f.Tabs = {}
    for i, text in ipairs({ "Buy", "Sell", "Auctions" }) do
        local b = CreateFrame("Button", "AuctionHouseFrameTab" .. i, f)
        b:SetText(text); f.Tabs[i] = b -- no SetID: GetID is 0
    end
    f.numTabs = 3
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(ctx.ns.AHTab.state, "paneltabs", "a tab")
    ctx.eq(ctx.ns.AHTab.conflicts, 0, "no conflicts")
end)

-- A fake LibAHTab registered through LibStub, like Auctionator's: buttons under a helper frame, no numbers, the attached
-- frame is only Shown on select.
local function fakeLibAHTab(f)
    local lib=LibStub:NewLibrary("LibAHTab-1-0",1)
    lib.created,lib.buttons={},{}
    local helper = CreateFrame("Frame", nil, f)
    function lib:DoesIDExist(id) return self.buttons[id] ~= nil end
    function lib:GetButton(id) return self.buttons[id] end
    function lib:CreateTab(id, frame, text)
        if self.buttons[id] then error("The tab id already exists") end
        local b = CreateFrame("Button", "LibAHFrame-1.0-" .. id, helper)
        b:SetText(text); b.frameRef = frame
        b:SetScript("OnClick", function() b.frameRef:Show() end)
        self.buttons[id] = b; self.created[#self.created + 1] = id
        frame:Hide()
    end
    return lib
end

ct.test("with LibAHTab the SellThat tab is created through it, with no tab numbers", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local lines, record = {}, ctx.ns.Log.Record
    ctx.ns.Log.Record = function(area, msg) lines[#lines + 1] = "[" .. area .. "] " .. msg; return record(area, msg) end
    local f = H.modernWindow({ "Buy", "Sell", "Auctions" })
    for _, b in ipairs(f.Tabs) do b:SetID(0) end
    local lib = fakeLibAHTab(f)
    lib:CreateTab("Auctionator", CreateFrame("Frame", nil, f), "Auctionator")
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    local T = ctx.ns.AHTab
    ctx.eq(T.state, "libahtab", "state")
    ctx.eq(T.conflicts, 0, "no conflicts")
    ctx.eq(#lib.created, 2, "one SellThat tab, created once")
    ctx.eq(lib.buttons.SellThat:GetText(), "SellThat", "text")
    ctx.eq(table.concat(lines, "\n"):find("[ah-tab] installed libahtab on modern window", 1, true) ~= nil, true, "install line")
    ctx.eq(ctx.entry("ahtab"), "libahtab;conflicts=0", "CheckThat entry")
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(6)
    ctx.eq(#lib.created, 2, "not created again")
    ctx.eq(T.state, "libahtab", "stays")
    lib.buttons.SellThat:Click()
    ctx.eq(T.IsShown(), true, "selecting the tab shows the panel")
    ctx.eq(T.panel:GetNumChildren() > 0 or T.panel:GetNumRegions() > 0, true, "report mounted in the panel")
    ctx.ns.Log.Record = record
end)

ct.test("on Classic Era SellThat keeps its numbered tab when LibAHTab is loaded", { clients = { "era" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local lib = fakeLibAHTab(blizzardWindow(ctx))
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    local T = ctx.ns.AHTab
    ctx.eq(T.state, "paneltabs", "the window's own tabs")
    ctx.eq(T.id, 4, "after Blizzard's 3")
    ctx.eq(#lib.created, 0, "nothing made through the library")
    T.button:Click()
    ctx.eq(T.IsShown(), true, "selecting the tab shows the panel")
    AuctionFrameTab1:Click()
    ctx.eq(T.IsShown(), false, "another tab hides it")
end)

ct.test("a tab SellThat made earlier through LibAHTab is reused, not created twice", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = H.modernWindow({ "Buy", "Sell", "Auctions" })
    local lib = fakeLibAHTab(f)
    lib:CreateTab("SellThat", CreateFrame("Frame", nil, f), "SellThat")
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(ctx.ns.AHTab.state, "libahtab", "state")
    ctx.eq(#lib.created, 1, "no second tab")
end)

ct.test("LibAHTab tabs under a child frame never conflict with Blizzard's numbering", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    f:SetSize(900, 600); f:Show()
    f.Tabs = {}
    for i, text in ipairs({ "Buy", "Sell", "Auctions" }) do
        local b = CreateFrame("Button", "AuctionHouseFrameTab" .. i, f)
        b:SetText(text); f.Tabs[i] = b
    end
    f.numTabs = 3
    foreignTabs(f, { 1, 2, 3 }) -- numbers that look like Blizzard's, in another parent
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(ctx.ns.AHTab.conflicts, 0, "no conflicts")
    ctx.eq(ctx.ns.AHTab.Verify(), 0, "verify")
end)
