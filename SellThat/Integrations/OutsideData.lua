-- Outside price data (optional): reads historical daily prices written by SellThat Companion into
-- Data/OutsidePrices.lua (loaded on login or /reload; never overwrites SavedVariables).
-- Live Auctionator / local observations ALWAYS win on any overlapping day; outside data only fills
-- missing historical days and carries full source attribution (e.g. "Data by Example").
local _, ns = ...

local function resolveGlobalOutside()
    if ns.Adapter and ns.Adapter.Resolve then
        return ns.Adapter.Resolve("SellThat_OutsideData")
    end
    return nil
end

local function pickInitialData(addonData, localData)
    local a = type(addonData) == "table" and (type(addonData.items) == "table" or type(addonData.markets) == "table") and addonData or nil
    local b = type(localData) == "table" and (type(localData.items) == "table" or type(localData.markets) == "table") and localData or nil
    if a and not b then return a end
    if b and not a then return b end
    if not a and not b then return nil end
    local ga = type(a.generatedAt) == "number" and a.generatedAt or 0
    local gb = type(b.generatedAt) == "number" and b.generatedAt or 0
    return ga >= gb and a or b
end

local initialLocal = ns.OutsideData
local rawData = pickInitialData(resolveGlobalOutside(), initialLocal)
local OD = {}
ns.OutsideData = OD

-- Capture any data table loaded by SellThat_Data (preferred, survives addon updates) or legacy Data/OutsidePrices.lua.
local rootData = type(rawData) == "table" and rawData or nil
local loadedData = (type(rawData) == "table" and type(rawData.items) == "table") and rawData or nil
local activeMarketKey = nil
local activeFaction = nil

local function selectBucket(root, marketKey, faction)
    if type(root) ~= "table" then return nil end
    if type(root.markets) == "table" then
        if type(marketKey) == "string" and marketKey ~= "" then
            local exact = root.markets[marketKey]
            if type(exact) == "table" and type(exact.items) == "table" then return exact end
            local lowerKey = marketKey:lower()
            for k, bucket in pairs(root.markets) do
                if type(bucket) == "table" and type(bucket.items) == "table" then
                    if type(k) == "string" and k:lower() == lowerKey then return bucket end
                    local m = bucket.market
                    if type(m) == "table" and type(m.key) == "string" and m.key:lower() == lowerKey then
                        return bucket
                    end
                end
            end
        end
        if type(faction) == "string" and faction ~= "" then
            local lf = faction:lower()
            local wantFlavor = (ns.Adapter and ns.Adapter.Has) and (ns.Adapter.Has("C_AuctionHouse.PostItem") and "forever" or "classic-era") or nil
            local match, count, flavorMatch, flavorCount = nil, 0, nil, 0
            for _, bucket in pairs(root.markets) do
                if type(bucket) == "table" and type(bucket.items) == "table" and type(bucket.market) == "table" then
                    local bf = type(bucket.market.faction) == "string" and bucket.market.faction:lower() or nil
                    if bf == lf then
                        match, count = bucket, count + 1
                        if wantFlavor and bucket.market.flavor == wantFlavor then
                            flavorMatch, flavorCount = bucket, flavorCount + 1
                        end
                    end
                end
            end
            if count == 1 and match then
                local mf = match.market.flavor
                if mf == nil or wantFlavor == nil or mf == wantFlavor then return match end
                return nil
            end
            if flavorCount == 1 and flavorMatch then return flavorMatch end
            if flavorCount > 1 or count > 1 then return nil end
            if type(root.items) == "table" and type(root.market) == "table" then
                local rf = type(root.market.faction) == "string" and root.market.faction:lower() or nil
                local rfl = root.market.flavor
                if (rf == nil or rf == lf) and (rfl == nil or wantFlavor == nil or rfl == wantFlavor) then
                    return root
                end
            end
            return nil
        end
    end
    if type(root.items) == "table" then return root end
    return nil
end

-- Whether the loaded bucket is the one for this exact market. A bucket chosen by faction fallback is not.
local function exactMarket(bucket, root, marketKey)
    if type(bucket) ~= "table" or type(marketKey) ~= "string" or marketKey == "" then return false end
    local want = marketKey:lower()
    if type(root) == "table" and type(root.markets) == "table" then
        for k, b in pairs(root.markets) do
            if b == bucket and type(k) == "string" and k:lower() == want then return true end
        end
    end
    local m = bucket.market
    return type(m) == "table" and type(m.key) == "string" and m.key:lower() == want
end

local function refreshGlobalRoot()
    if rootData == nil then
        local ext = resolveGlobalOutside()
        if type(ext) == "table" and (type(ext.items) == "table" or type(ext.markets) == "table") then
            rootData = ext
            loadedData = selectBucket(rootData, activeMarketKey, activeFaction)
        end
    end
end

function OD.Attach(data)
    if type(data) == "table" and (type(data.items) == "table" or type(data.markets) == "table") then
        rootData = data
        loadedData = selectBucket(rootData, activeMarketKey, activeFaction)
    else
        rootData = nil
        loadedData = nil
    end
end

function OD.SetMarket(marketKey, faction)
    activeMarketKey = marketKey
    activeFaction = faction
    refreshGlobalRoot()
    if type(rootData) == "table" then
        loadedData = selectBucket(rootData, activeMarketKey, activeFaction)
    end
    return loadedData
end

function OD.MarketCount()
    if type(rootData) ~= "table" then return 0 end
    if type(rootData.markets) == "table" then
        local n = 0
        for _, b in pairs(rootData.markets) do
            if type(b) == "table" and type(b.items) == "table" then n = n + 1 end
        end
        if n > 0 then return n end
    end
    return OD.Detect() and 1 or 0
end

function OD.Data()
    return loadedData
end

function OD.Detect()
    refreshGlobalRoot()
    return type(loadedData) == "table" and type(loadedData.items) == "table" and next(loadedData.items) ~= nil
end

local function active()
    return (not ns.Integrations or ns.Integrations.Active("outside")) and OD.Detect()
end

-- Whether outside data is on and loaded. Core applies "Require market supply count" only then.
function OD.Active()
    return active()
end

local function safeRead(fn, default)
    local ok, res = pcall(fn)
    if not ok then
        if ns.Integrations then ns.Integrations.Fail("outside", res) end
        return default
    end
    return res
end

-- Decodes outside daily observations { { day, copper }, ... } for itemID, or empty table.
function OD.PriceObs(itemID)
    if not active() then return {} end
    local ok, out = pcall(function()
        local entry = loadedData.items[itemID]
        if type(entry) ~= "table" or type(entry.p) ~= "string" then return {} end
        return ns.Prices.Decode(entry.p)
    end)
    if not ok then
        if ns.Integrations then ns.Integrations.Fail("outside", out) end
        return {}
    end
    return out
end

-- A failed read must never look like an empty market for auto-sales.
function OD.GreyQuote(itemID)
    if ns.Integrations.Status("outside"):sub(1,6) == "failed" then return nil, true end
    -- Validate available data independently of the projection setting.
    if not OD.Detect() then return end
    local entry = safeRead(function() return loadedData.items[itemID] end)
    if ns.Integrations.Status("outside"):sub(1,6) == "failed" then return nil, true end
    if entry == nil then return end
    if type(entry) ~= "table" then return nil, true end
    if ns.Rules.Price(entry.v15) then return true end
    if entry.p == nil or entry.p == "" then return end
    if type(entry.p) ~= "string" or not ns.Prices.Last(entry.p) and #ns.Prices.Decode(entry.p) == 0 then return nil, true end
    return true
end

-- The exact market's daily prices for the no-auction-value proof: observations, false when a read failed,
-- or nil when this source has nothing to say (off, no data, or a faction fallback bucket).
function OD.ProofObs(itemID)
    if ns.Integrations.Status("outside"):sub(1,6) == "failed" then return false end
    if not (active() and exactMarket(loadedData, rootData, activeMarketKey)) then return nil end
    local obs = OD.PriceObs(itemID)
    if ns.Integrations.Status("outside"):sub(1,6) == "failed" then return false end
    return obs
end

-- Local observations win on overlapping days. Outside data fills gaps.
function OD.Merge(localObs, itemID)
    local outside = OD.PriceObs(itemID)
    if #outside == 0 then return localObs or {} end
    local byDay = {}
    for _, o in ipairs(outside) do
        if type(o.day) == "number" and type(o.copper) == "number" and o.copper > 0 then
            byDay[o.day] = o.copper
        end
    end
    for _, o in ipairs(localObs or {}) do
        if type(o.day) == "number" and type(o.copper) == "number" and o.copper > 0 then
            byDay[o.day] = o.copper
        end
    end
    local days, out = {}, {}
    for d in pairs(byDay) do days[#days + 1] = d end
    table.sort(days)
    for _, d in ipairs(days) do out[#out + 1] = { day = d, copper = byDay[d] } end
    return out
end

-- Data source plugins for the Companion cover WoW Forever only. False on the legacy auction house
-- (Classic Era), where advice to run or rerun the Companion would be wrong.
function OD.CompanionCovers()
    local A = ns.Adapter
    if not (A and A.Has) then return true end
    return A.Has("C_AuctionHouse.PostItem") and true or false
end

-- Player-facing advice about outside data. `since` is the formatted age of the loaded file.
function OD.LoadAdvice()
    local L = ns.L
    if not OD.CompanionCovers() then return L["The SellThat Companion has no price data for Classic Era."] end
    return L["Run SellThat Companion and /reload to load outside price history."]
end

function OD.StaleAdvice(since)
    local L = ns.L
    if not OD.CompanionCovers() then
        return L["Outside price data is old (%s). The SellThat Companion cannot refresh Classic Era data."]:format(since)
    end
    return L["Outside price data is old (%s). Run SellThat Companion and /reload to refresh."]:format(since)
end

function OD.MissingAdvice()
    local L = ns.L
    if not OD.CompanionCovers() then
        return L["Outside price data is missing. The SellThat Companion cannot write new Classic Era data."]
    end
    return L["Outside price data is missing. If you just updated SellThat, run SellThat Companion and /reload."]
end

function OD.SupplyAdvice()
    local L = ns.L
    if not OD.CompanionCovers() then return L["Market supply count is unknown. Browse the AH first."] end
    return L["Market supply count is unknown. Run SellThat Companion or browse the AH first."]
end

-- Returns source metadata list from the loaded outside dataset.
function OD.Sources()
    if not OD.Detect() then return {} end
    return type(loadedData.sources) == "table" and loadedData.sources or {}
end

-- Returns a single attribution line for all contributing sources (e.g. "Data by Example (https://example.invalid)").
function OD.CreditLine()
    if not active() then return nil end
    local parts, seen = {}, {}
    for _, s in ipairs(OD.Sources()) do
        if type(s) == "table" and (s.items or 0) > 0 and type(s.credit) == "string" and s.credit ~= "" and not seen[s.credit] then
            seen[s.credit] = true
            if type(s.url) == "string" and s.url ~= "" then
                parts[#parts + 1] = s.credit .. " (" .. s.url .. ")"
            else
                parts[#parts + 1] = s.credit
            end
        end
    end
    return #parts > 0 and table.concat(parts, " · ") or nil
end

-- Returns the attribution string for the specific sources that contributed to `itemID`, or nil.
function OD.ItemCredits(itemID)
    if not active() then return nil end
    local entry = loadedData.items[itemID]
    if type(entry) ~= "table" or type(entry.s) ~= "string" or entry.s == "" then return nil end
    local byCode = {}
    for _, s in ipairs(OD.Sources()) do
        if type(s) == "table" and type(s.code) == "string" then byCode[s.code] = s end
    end
    local parts, seen = {}, {}
    for code in entry.s:gmatch("[^,]+") do
        local s = byCode[code]
        if s and type(s.credit) == "string" and not seen[s.credit] then
            seen[s.credit] = true
            if type(s.url) == "string" and s.url ~= "" then
                parts[#parts + 1] = s.credit .. " (" .. s.url .. ")"
            else
                parts[#parts + 1] = s.credit
            end
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

function OD.MarketLabel()
    if not OD.Detect() or type(loadedData.market) ~= "table" then return nil end
    return loadedData.market.label
end

function OD.GeneratedAt()
    if not OD.Detect() then return nil end
    return type(loadedData.generatedAt) == "number" and loadedData.generatedAt or nil
end

-- Returns true, ageSeconds when active outside data is older than remindHours (default 24); false, ageSeconds otherwise.
function OD.IsStale(now, remindHours)
    local gen = OD.GeneratedAt()
    if not (active() and gen and type(now) == "number") then return false, nil end
    local age = math.max(0, now - gen)
    local limit = (type(remindHours) == "number" and remindHours > 0 and remindHours or 24) * 3600
    return age > limit, age
end

-- O(1) check for today's price in OutsidePrices.lua without decoding the full history string.
function OD.FreshPrice(itemID, today)
    if not (active() and type(today) == "number") then return nil end
    return safeRead(function()
        local entry = loadedData.items[itemID]
        if type(entry) ~= "table" or type(entry.p) ~= "string" then return nil end
        local lastDay, lastCopper = ns.Prices.Last(entry.p)
        if lastDay == today and lastCopper and lastCopper > 0 then return lastCopper end
        return nil
    end, nil)
end

local function priceFresh(entry, today, maxAgeDays)
    if type(today) ~= "number" then return true end
    local limit = (type(maxAgeDays) == "number" and maxAgeDays >= 0) and maxAgeDays or 14
    if type(entry.p) == "string" and ns.Prices and ns.Prices.Last then
        local lastDay = ns.Prices.Last(entry.p)
        if type(lastDay) == "number" then return lastDay <= today + 1 and (today - lastDay) <= limit end
    end
    return false
end

local function snapshotFresh(entry, today, maxAgeDays)
    if type(today) ~= "number" then return true end
    local limit = (type(maxAgeDays) == "number" and maxAgeDays >= 0) and maxAgeDays or 14
    -- Check the Companion export timestamp first (entry.q and entry.spd come from the export snapshot).
    local gen = OD.GeneratedAt()
    if gen and ns.Rules and ns.Rules.Day then
        local genDay = ns.Rules.Day(gen)
        if type(genDay) == "number" then return genDay <= today + 1 and (today - genDay) <= limit end
    end
    return priceFresh(entry, today, maxAgeDays)
end

-- Whether the loaded data for this market is current: its export day is at most maxAgeDays before today. Only
-- then does Buy require a listed count.
function OD.Current(today, maxAgeDays)
    if not (active() and type(today) == "number") then return false end
    return safeRead(function()
        local gen = OD.GeneratedAt()
        local genDay = gen and ns.Rules.Day(gen)
        local limit = (type(maxAgeDays) == "number" and maxAgeDays >= 0) and maxAgeDays or 14
        return type(genDay) == "number" and genDay <= today + 1 and today - genDay <= limit
    end, false)
end

-- External sale speed in thousandths sold per day (entry.spd from Companion), or nil when unknown or stale.
function OD.Speed(itemID, today, maxAgeDays)
    if not active() then return nil end
    return safeRead(function()
        local entry = loadedData.items[itemID]
        if type(entry) ~= "table" or not snapshotFresh(entry, today, maxAgeDays) then return nil end
        local spd = entry.spd
        if ns.Rules and ns.Rules.IsCopper(spd) then return spd end
        if type(spd) == "number" and spd >= 0 and spd == math.floor(spd) and spd < 9007199254740992 then return spd end
        return nil
    end, nil)
end

-- Latest listed market quantity (entry.q from Companion), or nil when unknown or stale. The export takes the
-- count from the item's newest price day, so both that day and the export day must be fresh.
function OD.ListedQty(itemID, today, maxAgeDays)
    if not active() then return nil end
    return safeRead(function()
        local entry = loadedData.items[itemID]
        if type(entry) ~= "table" or not snapshotFresh(entry, today, maxAgeDays)
            or not priceFresh(entry, today, maxAgeDays) then return nil end
        local q = entry.q
        if type(q) == "number" and q > 0 and q == math.floor(q) and q < 9007199254740992 then return q end
        return nil
    end, nil)
end

-- Order-book depth and anti-bait summary (ST-012: entry.v15, entry.d20, entry.bait from Companion), or nil when absent/stale.
function OD.OrderBook(itemID, today, maxAgeDays)
    if not active() then return nil end
    return safeRead(function()
        local entry = loadedData.items[itemID]
        if type(entry) ~= "table" or not snapshotFresh(entry, today, maxAgeDays) then return nil end
        if type(entry.p) == "string" and not priceFresh(entry, today, maxAgeDays) then return nil end
        if type(entry.v15) ~= "number" or entry.v15 <= 0 then return nil end
        return {
            vwap15 = entry.v15,
            depth20 = (type(entry.d20) == "number" and entry.d20 >= 0) and entry.d20 or nil,
            bait = entry.bait == 1 or entry.bait == true,
        }
    end, nil)
end

-- Chunked iterator over loadedData.items (same contract as Auctionator.UniverseIter) so Core.Sweep stays within
-- its per-frame chunk budget without blocking the client.
function OD.UniverseIter()
    if not active() then return function() return {}, true, 0, false end end
    local items, key, finished = loadedData.items, nil, false
    return function(n)
        local out, visited = {}, 0
        if finished then return out, true, 0, false end
        local ok, err = pcall(function()
            for _ = 1, n do
                local k = next(items, key)
                if k == nil then finished = true; return end
                key, visited = k, visited + 1
                if type(k) == "number" then out[#out + 1] = k end
            end
        end)
        if not ok then
            finished = true
            ns.Integrations.Fail("outside", "universe iter: " .. tostring(err))
        end
        return out, finished, visited, false
    end
end

function OD.ItemCount()
    if not OD.Detect() then return 0 end
    if type(loadedData.stats) == "table" and type(loadedData.stats.items) == "number" then
        return loadedData.stats.items
    end
    local n = 0
    for _ in pairs(loadedData.items) do n = n + 1 end
    return n
end

-- Optional intraday/weekly seasonality timing hint written by SellThat Companion (ST-017).
-- Informational only; never inflates base price projections.
-- Returns { discountBp, peakWeekday (0=Sun..6=Sat), peakHourUtc (0..23), spreadBp } or nil.
function OD.TimingHint(itemID)
    if not active() then return nil end
    return safeRead(function()
        local entry = loadedData.items[itemID]
        local sea = type(entry) == "table" and type(entry.sea) == "table" and entry.sea or nil
        if not sea then return nil end
        if type(sea.w) ~= "number" or sea.w < 0 or sea.w > 6 then return nil end
        if type(sea.h) ~= "number" or sea.h < 0 or sea.h > 23 then return nil end
        if type(sea.s) ~= "number" or sea.s < 1500 then return nil end
        return {
            discountBp = type(sea.d) == "number" and sea.d >= 0 and sea.d or 0,
            peakWeekday = sea.w,
            peakHourUtc = sea.h,
            spreadBp = sea.s,
        }
    end, nil)
end

if ns.Integrations then
    ns.Integrations.Register("outside", { setting = "outsideData", detect = OD.Detect, dynamic = true })
end
