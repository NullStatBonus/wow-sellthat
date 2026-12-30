-- The SellThat tab (through LibAHTab, Auctionator's control, on Forever), chosen while the first sweep still runs: the report in the
-- tab follows every model refresh and every settings change without being opened again, logs one "[report] drawn"
-- line per change (G4.6), and an empty page says why. An empty flip plan says why in the log.
-- ct.test
local ct = ...
local H = require("helpers")

-- Like LibAHTab-1-0: buttons under a helper frame; selecting one clears the window's display mode and only Shows the
-- attached frame (no size is given to it).
local function fakeLibAHTab(f)
    local lib=LibStub:NewLibrary("LibAHTab-1-0",1)
    lib.created,lib.buttons={},{}
    local helper = CreateFrame("Frame", nil, f)
    function lib:DoesIDExist(id) return self.buttons[id] ~= nil end
    function lib:GetButton(id) return self.buttons[id] end
    function lib:CreateTab(id, frame, text)
        local b = CreateFrame("Button", "LibAHFrame-1.0-" .. id, helper)
        b:SetText(text); b.frameRef = frame
        b:SetScript("OnClick", function()
            f:SetDisplayMode({})
            for _, t in pairs(self.buttons) do t.frameRef:Hide() end
            b.frameRef:Show()
        end)
        self.buttons[id] = b
        frame:Hide()
    end
    return lib
end

local function count(v, kind, field)
    local n, hit = 0, nil
    for _, e in ipairs(v.entries or {}) do
        if e.kind == kind and (not field or e.empty == field) then n = n + 1; hit = e end
    end
    return n, hit
end

ct.test("the AH tab chosen during the first sweep shows the rows, follows settings and says why a section is empty", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    ns.db.settings.scanMin, ns.db.settings.flipQty, ns.db.settings.house = 1, 3, "faction"
    local lines, record = {}, ns.Log.Record
    ns.Log.Record = function(area, msg) lines[#lines + 1] = "[" .. area .. "] " .. msg; return record(area, msg) end
    local function logged(pattern)
        local n, last = 0, nil
        for _, l in ipairs(lines) do if l:find(pattern) then n = n + 1; last = l end end
        return n, last
    end
    local prices, ids = {}, {}
    for id = 30000, 30039 do prices[id] = 5000; ids[#ids + 1] = id end
    ns.OutsideData.Speed = function() return 5000 end
    H.tiers(ctx, prices, 1, 10000)
    local au = H.market(ctx, prices, { dbUpdate = true })
    H.history(ctx, ids, 10000, 30)
    -- Keep the synthetic market fixed while testing settings. An empty reply removes live picks.
    if ctx.client == "era" then
        H.legacyWindow({ "Browse", "Bids", "Auctions" })
    else
        C_AuctionHouse.SendSearchQuery = function() end
        fakeLibAHTab(H.modernWindow({ "Buy", "Sell", "Auctions" }))
    end
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.05)
    ctx.eq(ns.AHTab.state, ctx.client == "era" and "paneltabs" or "libahtab", "LibAHTab's tab on Forever, the window's own on Classic Era")
    ns.AHTab.button:Click() -- before the scan-done sweep, as in game
    local v = ns.View.report
    ctx.eq(v.host, "ah", "the report is in the tab")
    v:SetPage("buy")
    au.scanDone()
    H.settle(ctx, ns)
    local rows = count(v, "row")
    ctx.ok(rows > 0, "the tab shows the rows after the sweep without a reopen: " .. rows)
    ctx.ok(next(v:VisibleItems()) ~= nil, "rows are on screen")
    local n, last = logged("^%[report%] drawn host=ah rows=%d+ w=%d+ h=%d+$")
    ctx.ok(n >= 1, "drawn line: " .. tostring(last))
    ctx.ok(last:find("rows=" .. rows .. " ", 1, true) ~= nil, "the last drawn line counts the rows shown")
    local before = n
    ns.View.report:Redraw(); ns.View.report:Redraw()
    ctx.eq((logged("^%[report%] drawn")), before, "no line when nothing changed")

    -- A setting changed in the Settings window: the tab follows at once.
    ctx.ok(ns.Settings.SetText("minProfit", "1000g"), "minProfit set")
    H.settle(ctx, ns)
    ctx.eq((count(v, "row")), 0, "no row meets 1000g")
    local note
    for _, e in ipairs(v.entries) do if e.kind == "note" then note = e end end
    ctx.eq(note and note.text, "No checked purchases meet your profit goals.", "the empty Buy page says why")
    ctx.ok(select(2, logged("^%[report%] drawn")):find("rows=0", 1, true) ~= nil, "a drawn line for the empty list")
    ctx.ok(ns.Settings.SetText("minProfit", "10s"), "minProfit back")
    H.settle(ctx, ns)
    ctx.eq((count(v, "row")), rows, "the rows return without a reopen")

    -- A budget that fits nothing: the list line and the reason say so.
    ctx.ok(ns.Settings.SetText("budgetBp", "0"), "budget 0%")
    H.settle(ctx, ns)
    local buy
    for _, e in ipairs(v.entries) do if e.kind == "note" then buy = e end end
    ctx.eq(buy and buy.text, "Your buying budget is zero.", "the empty plan says why")
    local other
    for _, e in ipairs(v.entries) do if e.kind == "disclosure" then other = e end end
    ctx.eq(other and other.text, "Other scan results (40)", "the 40 scan rows wait in the disclosure")
    v:Toggle("other")
    local reasons = 0
    for _, e in ipairs(v.entries) do if e.reason == "This purchase does not fit the remaining budget." then reasons = reasons + 1 end end
    ctx.eq(reasons, 40, "each says why")
    ns.Core.ExportList()
    ctx.ok(logged("^%[flips%] list written searches=0 missing=0 picks=0 budget=0$") == 1, "list line names picks and budget")
    ctx.ok(logged("^%[flips%] plan empty: budget=0 fits none of 40 shown flips") == 1, "plan empty line: " .. tostring(select(2, logged("plan empty"))))
    ns.Log.Record = record
end)

ct.test("a bag row below the required price days waits in a counted disclosure and opens on request", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = 30100, count = 5 } } } } })
    local ns = ctx.ns
    ns.db.settings.scanMin, ns.db.settings.house, ns.db.settings.minPoints = 1, "faction", 3
    local au = H.market(ctx, { [30100] = 50000 }, { dbUpdate = true })
    H.history(ctx, { 30100 }, 50000, 1) -- one price day
    au.scanDone()
    H.settle(ctx, ns)
    ns.Window.Show(true)
    local v = ns.View.report
    v:SetPage("sell")
    local _, disclosure = count(v, "disclosure")
    ctx.eq(disclosure and disclosure.text, "Waiting for price days (1)", "the counted disclosure")
    ctx.eq((count(v, "row")), 0, "collapsed: no row")
    ctx.eq(v.entries[1].text, "None of your 1 bag items has prices on the 3 days you require.", "the page says so")
    v:Toggle("waiting")
    local _, row = count(v, "row")
    ctx.ok(row and row.waiting and row.action == nil, "opened: the row is inspection only")
    ctx.eq(row.confText, "Low trust", "labeled")
    ctx.eq(ns.db.settings.minPoints, 3, "expanding changes no setting")
    v:Toggle("waiting")
    ctx.eq((count(v, "row")), 0, "and closes")
end)

ct.test("the required price days setting decides whether one price day hides a bag row", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = 30100, count = 5 } } } } })
    local ns = ctx.ns
    local st = ns.db.settings
    st.scanMin, st.house, st.minProfit, st.minMarginBp = 1, "faction", 0, 0
    st.minPoints = 1
    local au = H.market(ctx, { [30100] = 50000 }, { dbUpdate = true })
    H.history(ctx, { 30100 }, 50000, 1) -- one price day
    au.scanDone()
    H.settle(ctx, ns)
    local function sellRow()
        for _, r in ipairs(ns.rows or {}) do if r.kind == "sell" and r.itemID == 30100 then return r end end
    end
    local r = sellRow()
    ctx.ok(r and r.shown, "one price day meets a requirement of one day: the row is shown")
    st.minPoints = 3
    ns.Core.Refresh()
    r = sellRow()
    ctx.ok(not r.shown, "the same day hides the row when three days are required, without a new scan")
    ctx.eq(r.conf.hide, "few points", "with the reason")
    st.minPoints = 1
    ns.Core.Refresh()
    ctx.ok(sellRow().shown, "and shows it again when the setting goes back")
end)
