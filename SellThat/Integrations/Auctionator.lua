-- Auctionator: prices and ages and the shopping list go through Auctionator.API.v1 (official).
-- Auctionator.Database (the list of items a scan saw) and the AH tab click are NOT official: they are read only
-- here, guarded, with a fallback (DESIGN-NOTES.md, "Unverified assumptions"). Every call is in pcall; an error
-- turns the integration off for the session.
local _, ns = ...
local A, R, L = ns.Adapter, ns.Rules, ns.L

local Au = { CALLER = "SellThat", UNIVERSE_MAX = 8000 }
ns.Auctionator = Au

local function api()
    local v1 = A.Resolve("Auctionator.API.v1")
    return type(v1) == "table" and v1 or nil
end

local function active() return ns.Integrations.Active("auctionator") end

local function packApi(name, ok, ...)
    if not ok then
        ns.Integrations.Fail("auctionator", name .. ": " .. tostring((...)))
        return nil
    end
    return ...
end

local function call(name, ...)
    local v1 = api()
    if not (active() and v1 and type(v1[name]) == "function") then return nil end
    return packApi(name, pcall(v1[name], Au.CALLER, ...))
end

function Au.Detect() return api() ~= nil end

-- Distinguish an unavailable quote from a failed check. Keep this separate
-- from Price(), which requires an age for all trading projections.
function Au.GreyQuote(itemID)
    if not active() then
        local missing = ns.Integrations.Status("auctionator") == "not detected" and not A.IsAddOnLoaded("Auctionator")
        return nil, nil, not missing
    end
    local v1 = api()
    if not v1 or type(v1.GetAuctionPriceByItemID) ~= "function" then return nil, nil, true end
    local raw = call("GetAuctionPriceByItemID", itemID)
    if not active() then return nil, nil, true end
    if raw == nil then return end
    local price = R.Price(raw)
    if not price then return nil, nil, true end
    local age = call("GetAuctionAgeByItemID", itemID)
    return price, type(age) == "number" and age >= 0 and age == math.floor(age) and age or nil, not active()
end

-- The last price without its age: the cheap first look at every item. Never a price of today by itself.
function Au.Quote(itemID) return R.Price(call("GetAuctionPriceByItemID", itemID)) end

-- Current unit price and its age in days (0 = seen today), or nil when either is unknown.
function Au.Price(itemID)
    local price = R.Price(call("GetAuctionPriceByItemID", itemID))
    if not price then return nil end
    local age = call("GetAuctionAgeByItemID", itemID)
    if type(age) ~= "number" or age < 0 or age ~= math.floor(age) then return nil end
    return price, age
end

-- No vendor price here: API.v1 GetVendorPriceByItemID returns Auctionator's cache of MERCHANT BUY prices, not what a vendor pays.

-- Item IDs Auctionator has prices for (UNOFFICIAL: Auctionator.Database.db keyed by item ID), and true when more
-- than UNIVERSE_MAX were there (the list is cut, so the coverage is partial). Empty when it is not there; the sweep
-- then uses the items SellThat already tracks.
-- The same keys in slices: the returned function(n) visits at most n keys and returns their item IDs, whether the
-- table is done, how many keys it visited, and whether the list was cut at UNIVERSE_MAX with more IDs left (partial
-- coverage). The sweep spreads discovery over frames this way. A failure ends it with what it has.
function Au.UniverseIter()
    local db = active() and A.Resolve("Auctionator.Database.db")
    if type(db) ~= "table" then return function() return {}, true, 0, false end end
    local key, count, finished, truncated = nil, 0, false, false
    return function(n)
        local out, visited = {}, 0
        if finished then return out, true, 0, truncated end
        local ok, err = pcall(function()
            for _ = 1, n do
                local k = next(db, key)
                if k == nil then finished = true; return end
                key, visited = k, visited + 1
                local id = type(k) == "string" and k:match("^(%d+)$")
                if id then
                    if count >= Au.UNIVERSE_MAX then truncated, finished = true, true; return end
                    out[#out + 1] = tonumber(id); count = count + 1
                end
            end
        end)
        if not ok then
            finished = true
            ns.Log.Failure("auctionator", "Database.db iter: " .. tostring(err))
        end
        return out, finished, visited, truncated
    end
end

function Au.Universe()
    local out, truncated = {}, false
    if not active() then return out, false end
    local db = A.Resolve("Auctionator.Database.db")
    if type(db) ~= "table" then return out, false end
    local ok, err = pcall(function()
        for key in pairs(db) do
            local id = type(key) == "string" and key:match("^(%d+)$")
            if id then
                if #out >= Au.UNIVERSE_MAX then truncated = true; break end
                out[#out + 1] = tonumber(id)
            end
        end
    end)
    if not ok then
        ns.Log.Failure("auctionator", "Database.db: " .. tostring(err))
        return {}, false
    end
    return out, truncated
end

-- Replaces the Auctionator shopping list (default "SellThat: Flips") with one search per pick (quantity = what the
-- budget allows). Returns searches written, left out (name not loaded) and picks written; or nil, reason.
function Au.Export(plan, listName)
    if ns.db and not ns.Core.AuctionsOn() then return nil, "disabled" end
    if not active() then return nil, "Auctionator is not available" end
    local v1 = api()
    if not (v1 and type(v1.CreateShoppingList) == "function" and type(v1.ConvertToSearchString) == "function") then
        return nil, "Auctionator has no shopping list function"
    end
    local searches, missing, written = {}, 0, {}
    for _, pick in ipairs(plan.picks) do
        local name = ns.Core.ItemName(pick.itemID)
        local s = name and call("ConvertToSearchString", { searchString = name, isExact = true, quantity = pick.qty })
        if s then searches[#searches + 1] = s; written[#written + 1] = pick else missing = missing + 1 end
    end
    local target = listName or L["SellThat: Flips"]
    if call("CreateShoppingList", target, searches) == nil and not active() then
        return nil, "Auctionator failed"
    end
    return #searches, missing, written
end

-- One search for one item (the Buy button): uses official API.v1 MultiSearchExact when available (switches to
-- Auctionator Shopping and runs the exact search right away), else writes "SellThat: Pick" and clicks Shopping.
function Au.SearchOne(itemID, qty)
    if ns.db and not ns.Core.AuctionsOn() then return false end
    local name = ns.Core.ItemName(itemID)
    if not (name and active()) then return false end
    local v1 = api()
    if v1 and type(v1.MultiSearchExact) == "function" then
        call("MultiSearchExact", { name })
        if active() then return true, "searched" end
        return false
    end
    local s = call("ConvertToSearchString", { searchString = name, isExact = true, quantity = qty })
    if not s then return false end
    call("CreateShoppingList", L["SellThat: Pick"], { s })
    if active() then
        A.ClickAHTab("[Ss]hopping")
        return true, "list"
    end
    return false
end

-- Calls fn() when Auctionator's database changes (a scan finished). RegisterForDBUpdate is UNCONFIRMED, so
-- this returns false when it is missing and the sweep falls back to the auction house opening.
function Au.OnDBUpdate(fn)
    local v1 = api()
    if not (v1 and type(v1.RegisterForDBUpdate) == "function") then return false end
    return call("RegisterForDBUpdate", fn) ~= nil or active()
end

-- Both Auctionator scan buttons use this frame. Only full-scan events carry
-- progress and distinguish completion from incremental database updates.
local scanBus
local function observeScan()
    local bus = A.Resolve("Auctionator.EventBus")
    if not bus then return false end
    if scanBus == bus then return true end
    local e = A.Resolve("Auctionator.FullScan.Events")
    if type(bus) ~= "table" or type(bus.Register) ~= "function" or type(e) ~= "table"
        or not (e.ScanStart and e.ScanProgress and e.ScanComplete and e.ScanFailed) then return false end
    -- WoW Forever also stores the prices of every shopping search, and of a full scan through the browse list.
    local b = A.Resolve("Auctionator.IncrementalScan.Events")
    if type(b) ~= "table" or not (b.ScanStart and b.ScanComplete and b.ScanFailed and b.PricesProcessed) then b = nil end
    local search = not b and A.Resolve("Auctionator.Search.Events.PricesProcessed") or nil
    local events = { e.ScanStart, e.ScanProgress, e.ScanComplete, e.ScanFailed }
    for _, event in ipairs(b and { b.ScanStart, b.ScanComplete, b.ScanFailed, b.PricesProcessed } or { search }) do events[#events + 1] = event end
    local function receive(_, event, fraction)
        if scanBus ~= bus or not active() then return end
        local C = ns.Core
        if b and event == b.ScanStart then C.browseScan = true; return end
        if b and event == b.ScanFailed then C.browseScan, C.sweptFor = nil, nil; C.ForgetBrowse(); return end -- it stored nothing
        if b and event == b.ScanComplete then C.browseDone = true; return end -- PricesProcessed follows
        -- Auctionator drops a full scan that it still stores when a search stores its prices.
        if C.fullScan and C.fullScan.percent == 99 and (b and event == b.PricesProcessed or search and event == search) then
            C.fullScan, C.sweptFor = nil, nil
            C.scanError = L["Full scan failed. Try again."]
        end
        if b and event == b.PricesProcessed then
            local full = C.browseDone
            -- Without ScanComplete a search replaced the full scan: its items still count, the scan does not.
            if C.browseScan and not full then C.sweptFor = nil end
            C.browseScan, C.browseDone = nil, nil
            if full then C.ForgetBrowse(); C.StampScan() end
            if full or not C.AuctionsOn() then C.OnScanDone(true) else C.PricesProcessed() end
            return
        end
        if search and event == search then -- Classic Era reports a search before its prices are stored
            if C.AuctionsOn() then A.After(1, C.PricesProcessed) end
            return
        end
        if not C.AuctionsOn() then
            if event == e.ScanComplete and not Au.hasDBUpdate then C.OnScanDone(true) end
            return
        end
        if event == e.ScanStart then
            C.scanError = nil
            C.fullScan = { percent = 0 }
        elseif event == e.ScanProgress and C.fullScan and type(fraction) == "number" and fraction >= 0 then
            C.fullScan.percent = math.max(C.fullScan.percent, math.min(99, math.floor(fraction * 100)))
        elseif event == e.ScanComplete then
            C.FullScanComplete()
            if not Au.hasDBUpdate then C.OnScanDone(true) end
        elseif event == e.ScanFailed then
            C.fullScan, C.sweptFor = nil, nil
            C.scanError = L["Full scan failed. Try again."]
        end
    end
    bus:Register({ ReceiveEvent = function(...)
        local ok, err = pcall(receive, ...)
        if not ok then ns.Log.Failure("auctionator", err) end
    end }, events)
    scanBus = bus
    return true
end

local function startScan()
    local frame = A.Resolve("Auctionator.State.FullScanFrameRef")
    if type(frame) ~= "table" or type(frame.InitiateScan) ~= "function" or not observeScan() then return false end
    if type(frame.CanInitiate) ~= "function" then return false end
    if frame.inProgress or not frame:CanInitiate() then
        return false, L["Auctionator is busy. Try again later."]
    end
    frame:InitiateScan()
    return ns.Core.fullScan ~= nil
end

function Au.RunFullScan()
    if ns.db and not ns.Core.AuctionsOn() then return false end
    local C = ns.Core
    if not (active() and C.AtAH()) or C.fullScan then return end
    local ok, started, reason = pcall(startScan)
    if not ok then ns.Log.Failure("auctionator", started) end
    if not ok or not started then
        C.fullScan = nil
        C.scanError = reason or L["Run Full Scan in Auctionator."]
    end
end

-- Unofficial: fills Auctionator's Selling price box when active and shown. Guarded; never posts.
function Au.SetSellPrice(unitCopper)
    if ns.db and not ns.Core.AuctionsOn() then return false end
    if not (active() and type(unitCopper) == "number" and unitCopper > 0) then return false end
    local atr = A.Resolve("AuctionatorSellingFrame")
    if type(atr) ~= "table" or not A.Method(atr, "IsShown") then return false end
    local price = A.Resolve("SaleItemFrame.Price", atr)
    if type(price) ~= "table" or type(price.SetAmount) ~= "function" then return false end
    local ok, err = pcall(price.SetAmount, price, unitCopper)
    if not ok then
        ns.Log.Failure("auctionator", "SetSellPrice fallback: " .. tostring(err))
        return false
    end
    return true
end

function Au.HasCallback() return Au.hasDBUpdate or scanBus ~= nil end

function Au.OpenScan()
    if ns.db and not ns.Core.AuctionsOn() then return false end
    if ns.Integrations.Status("auctionator"):sub(1, 6) == "failed" then return false end
    return A.ClickAHTab("[Ss]can")
end

ns.Integrations.Register("auctionator", {
    detect = Au.Detect,
    start = function()
        local ok, err = pcall(observeScan)
        if not ok then ns.Log.Failure("auctionator", err) end
        -- The public callback cannot tell a full scan from a shopping search. Use it only without the events.
        Au.hasDBUpdate = not scanBus and Au.OnDBUpdate(function() ns.Core.OnScanDone(true) end)
    end,
})
