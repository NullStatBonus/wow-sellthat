-- Saved variables (SellThatDB) and the player's settings. Settings are typed: Set() parses text the way /st set
-- gives it, so a money setting accepts "5g", "50s" or "12g 5s" and a percent accepts "30" (30%).
local _, ns = ...
local R, F, L = ns.Rules, ns.Flips, ns.L
local D = { DB_VERSION = 1 }
ns.Defaults = D

-- Starter (Model/Draft.lua D.PRESETS) is the settings profile of a new account. It is passed to Rules as settings: the
-- calculator's own fallback defaults (Rules.DEFAULTS, 1g and 30%) stay for callers that give no settings. Apply fills only
-- keys that are missing, so a saved account keeps every value it holds.
local starter = ns.Draft and ns.Draft.PRESETS and ns.Draft.PRESETS.starter or {}
D.STARTER = starter

D.settings = {
    minProfit = starter.minProfit or R.DEFAULTS.minProfit,
    minMarginBp = starter.minMarginBp or R.DEFAULTS.minMarginBp,
    maxAgeDays = R.DEFAULTS.maxAgeDays,
    windowDays = R.DEFAULTS.windowDays,
    minPoints = starter.minPoints or R.DEFAULTS.minPoints,
    remindHours = R.DEFAULTS.remindHours,
    budgetBp = starter.budgetBp or 1000, -- share of the gold carried, per scan
    flipQty = 1,           -- units per flip when the scan gives no quantity
    scanMin = 100,         -- items seen today before the data counts as a full scan
    house = "auto",
    autoList = true,
    staging = true,
    ahTab = true,
    scanRemind = true,
    keepThat = true,
    checkThat = true,
    outsideData = true,
    requireSupply = true,
    allowRising = false,
    autoIgnoreLosers = true,
    maxCancelsPerDay = 2,
    minUndercutBp = 100,
    minCancelDepth = 2,
    skipCancels = false,
    sellVendorBetter = false,
    vendorsEnabled = true,
    auctionsEnabled = true,
    merchantWindow = true,
    merchantProfit = true,
    merchantHeld = true,
    merchantLedger = true,
    merchantChat = true,
    autoSellGreys = false,
    junkGreyGear = true, junkWhites = true, junkGear = false,
    junkWindow = 14, junkDays = 5, junkUnits = 5, junkListings = 3,
    junkBand = 30, junkMargin = 20, junkShare = 60,
    confirmSellAll = true,
    merchantTotals = true,
    greySales = 3,
    greySaleDays = 2,
    greyWindow = 14,
    greyAdvantage = 500,
    merchantDays = 14,
    tooltip = true,
    mask = true,
    sellBar = true,
    minimap = true,
    minimapAngle = 220,
    theme = "classic",     -- LTT theme id. "surface" is the player's own window color; nil follows the theme.
    windowLocked = false,
    reportScale = 100,
    priceReference = "auction",
    bgAlpha = 100,         -- percent; 0 hides every SellThat-owned fill
    textAlpha = 100,
    iconAlpha = 100,       -- icons and charts
}

-- type: money (copper), percent (stored as basis points), int, bool, enum.
D.meta = {
    minProfit = { type = "money" },
    minMarginBp = { type = "percent", max = 100000 },
    maxAgeDays = { type = "int", min = 0, max = 21 },
    windowDays = { type = "int", min = 1, max = 30 },
    minPoints = { type = "int", min = 1, max = 30 },
    remindHours = { type = "int", min = 1, max = 720 },
    budgetBp = { type = "percent", max = 10000 },
    budgetCopper = { type = "money", clearable = true },
    flipQty = { type = "int", min = 1, max = 1000 },
    scanMin = { type = "int", min = 1, max = 100000 },
    house = { type = "enum", values = { auto = true, faction = true, neutral = true, unknown = true } },
    autoList = { type = "bool" },
    staging = { type = "bool" },
    ahTab = { type = "bool" },
    scanRemind = { type = "bool" },
    keepThat = { type = "bool" },
    checkThat = { type = "bool" },
    outsideData = { type = "bool" },
    requireSupply = { type = "bool" },
    allowRising = { type = "bool" },
    autoIgnoreLosers = { type = "bool" },
    maxCancelsPerDay = { type = "int", min = 0, max = 50 },
    minUndercutBp = { type = "percent", max = 10000 },
    minCancelDepth = { type = "int", min = 1, max = 100 },
    skipCancels = { type = "bool" },
    sellVendorBetter = { type = "bool" },
    vendorsEnabled = { type = "bool" },
    auctionsEnabled = { type = "bool" },
    merchantWindow = { type = "bool" },
    merchantProfit = { type = "bool" },
    merchantHeld = { type = "bool" },
    merchantLedger = { type = "bool" },
    merchantChat = { type = "bool" },
    autoSellGreys = { type = "bool" },
    junkGreyGear = { type = "bool" }, junkWhites = { type = "bool" }, junkGear = { type = "bool" },
    junkWindow = { type = "int", min = 5, max = 30 },
    junkDays = { type = "int", min = 2, max = 30 },
    junkUnits = { type = "int", min = 1, max = 100000 },
    junkListings = { type = "int", min = 1, max = 200 },
    junkBand = { type = "int", min = 0, max = 100 },
    junkMargin = { type = "int", min = 0, max = 1000 },
    junkShare = { type = "int", min = 1, max = 100 },
    confirmSellAll = { type = "bool" },
    merchantTotals = { type = "bool" },
    greySales = { type = "int", min = 1, max = 100 },
    greySaleDays = { type = "int", min = 1, max = 30 },
    greyWindow = { type = "int", min = 1, max = 30 },
    greyAdvantage = { type = "money" },
    merchantDays = { type = "int", min = 3, max = 30 },
    tooltip = { type = "bool" },
    mask = { type = "bool" },
    sellBar = { type = "bool" },
    minimap = { type = "bool" },
    minimapAngle = { type = "int", min = 0, max = 360 },
    bgAlpha = { type = "int", min = 0, max = 100 },
    textAlpha = { type = "int", min = 0, max = 100 },
    iconAlpha = { type = "int", min = 0, max = 100 },
}

-- Earlier builds kept daily closes in db.gold.days[key][day] = copper. p12 keeps them in db.money. The closes move
-- once, as days whose sources are unknown (m = true): the change from the day before is an unrecorded change (u), so
-- the sources still add up. A day p12 already recorded is kept. db.gold is dropped only after every close moved;
-- on an error it stays for the next load and db.goldMigration says why. Only table moves and copper subtraction.
function D.MigrateGold(db)
    local gold = db.gold
    if type(gold) ~= "table" then db.gold = nil; return 0 end
    local ok, moved = pcall(function()
        local chars, n = db.money.chars or {}, 0
        db.money.chars = chars
        for key, days in pairs(type(gold.days) == "table" and gold.days or {}) do
            if type(key) == "string" and type(days) == "table" then
                local list = {}
                for day, copper in pairs(days) do
                    if type(day) == "number" and type(copper) == "number" and copper >= 0 and copper % 1 == 0 then list[#list + 1] = day end
                end
                table.sort(list)
                local c = chars[key]
                local fresh = c == nil
                if fresh then
                    c = { name = key:match("^([^-]+)%-") or key, realm = key:match("^[^-]+%-(.+)$"), days = {}, ev = {} }
                    chars[key] = c
                end
                local prev
                for _, day in ipairs(list) do
                    local close = days[day]
                    if not c.days[day] then
                        local open = prev or close
                        c.days[day] = { o = open, c = close, u = close - open, i = {}, p = {}, m = true }
                        n = n + 1
                    end
                    prev = c.days[day].c
                end
                if fresh and prev then c.bal = prev end
            end
        end
        return n
    end)
    if ok then
        db.gold, db.goldMigration = nil, { moved = moved }
        return moved
    end
    db.goldMigration = { failed = tostring(moved) }
    return nil, moved
end

D.MARKET_KEYS = { junkDepth = true, prices = true, scanSet = true, scanDays = true, scan = true, agedDay = true, listedFor = true }
D.DEFAULT_PROFILE = "Default"

function D.FillSettings(target)
    target = type(target) == "table" and target or {}
    -- Only a new profile gets the white option. A saved profile without it keeps the old behavior.
    if next(target) ~= nil and target.junkWhites == nil then target.junkWhites = false end
    for k, v in pairs(D.settings) do
        if target[k] == nil then target[k] = type(v) == "table" and { r = v.r, g = v.g, b = v.b } or v end
    end
    -- Older presets could require more distinct price days than fit in
    -- the lookback. Preserve the player's minimum when repairing a profile.
    if type(target.minPoints) == "number" and type(target.windowDays) == "number"
        and target.minPoints > target.windowDays and target.minPoints <= D.meta.minPoints.max then
        target.windowDays = target.minPoints
    end
    -- A merchant review needs max(3, minPoints) price days inside Vendor history. Raise the history;
    -- never lower the minimum.
    if type(target.minPoints) == "number" and type(target.merchantDays) == "number"
        and target.minPoints <= D.meta.minPoints.max then
        target.merchantDays = math.max(target.merchantDays, 3, target.minPoints)
    end
    return target
end

local function clone(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = clone(x) end
    return out
end

function D.CopySettings(src)
    return D.FillSettings(type(src) == "table" and clone(src) or {})
end

function D.ActiveProfileName(db, charKey)
    if type(db) == "table" and type(db.profileKeys) == "table" and charKey and type(db.profileKeys[charKey]) == "string" and db.profileKeys[charKey] ~= "" then
        return db.profileKeys[charKey]
    end
    return D.DEFAULT_PROFILE
end

function D.EnsureProfile(db, name)
    name = (type(name) == "string" and name ~= "") and name or D.DEFAULT_PROFILE
    db.profiles = type(db.profiles) == "table" and db.profiles or {}
    db.profiles[name] = D.FillSettings(db.profiles[name])
    return db.profiles[name]
end

-- Moves pre-profile account-wide db.settings into db.profiles["Default"] once without changing any value,
-- clearing top-level db.settings so SavedVariables never serializes settings twice.
function D.MigrateProfiles(db, charKey)
    db.profiles = type(db.profiles) == "table" and db.profiles or {}
    db.profileKeys = type(db.profileKeys) == "table" and db.profileKeys or {}
    if type(db.settings) == "table" then
        if type(db.profiles[D.DEFAULT_PROFILE]) ~= "table" then
            db.profiles[D.DEFAULT_PROFILE] = db.settings
        end
        db.settings = nil
    end
    D.EnsureProfile(db, D.DEFAULT_PROFILE)
    local active = D.ActiveProfileName(db, charKey)
    if charKey then db.profileKeys[charKey] = active end
    return D.EnsureProfile(db, active)
end

function D.ListProfiles(db)
    local out, seen = {}, {}
    if type(db) == "table" and type(db.profiles) == "table" then
        for name in pairs(db.profiles) do
            if type(name) == "string" and name ~= "" then out[#out + 1] = name; seen[name] = true end
        end
    end
    if not seen[D.DEFAULT_PROFILE] then out[#out + 1] = D.DEFAULT_PROFILE end
    table.sort(out, function(a, b)
        if a == D.DEFAULT_PROFILE then return true end
        if b == D.DEFAULT_PROFILE then return false end
        return a:lower() < b:lower()
    end)
    return out
end

function D.EnsureMarket(db, key)
    key = key or "default"
    db.markets = db.markets or {}
    local m = db.markets[key]
    if type(m) ~= "table" then m = {}; db.markets[key] = m end
    m.junkDepth = m.junkDepth or {}
    m.prices = m.prices or {}
    m.scanSet = m.scanSet or {}
    m.scanDays = m.scanDays or {}
    m.scan = m.scan or {}
    return m
end

-- Moves pre-0.2 flat account-wide price/scan tables into db.markets[key] once, clearing the top-level keys so
-- SavedVariables never serialize them twice.
function D.MigrateMarkets(db, key)
    local hasFlat = false
    for k in pairs(D.MARKET_KEYS) do
        if db[k] ~= nil then hasFlat = true; break end
    end
    local m = D.EnsureMarket(db, key)
    if not hasFlat then return false end
    if type(db.prices) == "table" and next(m.prices) == nil then m.prices = db.prices end
    if type(db.scanSet) == "table" and #m.scanSet == 0 then m.scanSet = db.scanSet end
    if type(db.scanDays) == "table" and #m.scanDays == 0 then m.scanDays = db.scanDays end
    if type(db.scan) == "table" and next(m.scan) == nil then m.scan = db.scan end
    if db.agedDay ~= nil and m.agedDay == nil then m.agedDay = db.agedDay end
    if db.listedFor ~= nil and m.listedFor == nil then m.listedFor = db.listedFor end
    for k in pairs(D.MARKET_KEYS) do db[k] = nil end
    return true
end

-- Returns a runtime proxy view over db: market-scoped keys route to db.markets[key], settings routes to the
-- active profile in db.profiles[profileName], and all other keys (money, lots, ledger, names, log) stay
-- account-wide on db. SavedVariables only persists db, never the proxy.
function D.MarketView(db, key, charKey)
    local pname = D.ActiveProfileName(db, charKey)
    local state = {
        db = db,
        market = D.EnsureMarket(db, key),
        key = key or "default",
        charKey = charKey,
        profileName = pname,
        profile = D.EnsureProfile(db, pname),
    }
    local view = {}
    setmetatable(view, {
        __index = function(_, k)
            if k == "settings" then return state.profile end
            if D.MARKET_KEYS[k] then return state.market[k] end
            return state.db[k]
        end,
        __newindex = function(_, k, v)
            if k == "settings" then
                state.db.profiles = state.db.profiles or {}
                state.db.profiles[state.profileName] = v
                state.profile = v
            elseif D.MARKET_KEYS[k] then
                state.market[k] = v
            else
                state.db[k] = v
            end
        end,
    })
    D._views = D._views or setmetatable({}, { __mode = "k" })
    D._views[view] = state
    return view
end

function D.SwitchMarket(view, db, key, charKey)
    local state = D._views and D._views[view]
    if not state then return D.MarketView(db, key, charKey) end
    state.db = db
    state.key = key or "default"
    state.market = D.EnsureMarket(db, state.key)
    if charKey then
        state.charKey = charKey
        local pname = D.ActiveProfileName(db, charKey)
        db.profileKeys = db.profileKeys or {}
        db.profileKeys[charKey] = pname
        state.profileName = pname
        state.profile = D.EnsureProfile(db, pname)
    end
    return view
end

function D.SwitchProfile(view, db, charKey, name)
    name = type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if name == "" then return nil, "empty" end
    local profile = D.EnsureProfile(db, name)
    db.profileKeys = db.profileKeys or {}
    if charKey then db.profileKeys[charKey] = name end
    local state = D._views and D._views[view]
    if state then
        state.charKey = charKey or state.charKey
        state.profileName = name
        state.profile = profile
    end
    return name
end

-- Saves a snapshot of the currently active profile under a new name and switches to it (for testing & iterating).
function D.SaveAsProfile(view, db, charKey, name)
    name = type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if name == "" then return nil, "empty" end
    local active = D.ActiveProfileName(db, charKey)
    local src = D.EnsureProfile(db, active)
    local copy = D.CopySettings(src)
    db.profiles = db.profiles or {}
    db.profiles[name] = copy
    db.profileKeys = db.profileKeys or {}
    if charKey then db.profileKeys[charKey] = name end
    local state = D._views and D._views[view]
    if state then
        state.charKey = charKey or state.charKey
        state.profileName = name
        state.profile = copy
    end
    return name
end

-- KeepThat-style character profile scope toggle: true when this character uses its own charKey profile.
function D.CharacterProfileOn(db, charKey)
    if not charKey or charKey == "" then return false end
    return D.ActiveProfileName(db, charKey) == charKey
end

function D.SetCharacterProfile(view, db, charKey, on)
    if not charKey or charKey == "" then return nil, "no char" end
    local target = on and charKey or D.DEFAULT_PROFILE
    return D.SwitchProfile(view, db, charKey, target)
end

function D.CopyProfile(view, db, charKey, srcName)
    if not (type(db.profiles) == "table" and type(db.profiles[srcName]) == "table") then return false, "missing" end
    local active = D.ActiveProfileName(db, charKey)
    if srcName == active then return false, "same" end
    local copied = D.CopySettings(db.profiles[srcName])
    db.profiles[active] = copied
    local state = D._views and D._views[view]
    if state then state.profile = copied end
    return true
end

function D.DeleteProfile(db, charKey, name)
    local active = D.ActiveProfileName(db, charKey)
    if name == D.DEFAULT_PROFILE or name == active then return false, "protected" end
    if not (type(db.profiles) == "table" and db.profiles[name]) then return false, "missing" end
    db.profiles[name] = nil
    for k, v in pairs(db.profileKeys or {}) do
        if v == name then db.profileKeys[k] = D.DEFAULT_PROFILE end
    end
    return true
end

function D.ResetProfile(view, db, charKey)
    local active = D.ActiveProfileName(db, charKey)
    local fresh = D.FillSettings({})
    db.profiles = db.profiles or {}
    db.profiles[active] = fresh
    local state = D._views and D._views[view]
    if state then state.profile = fresh end
    return true
end

-- Before 1.1.0 the default background was 80%. Every player from then keeps it.
local function keepOldLook(db)
    if db.oldLookKept then return end
    if next(db) ~= nil then
        db.profiles = type(db.profiles) == "table" and db.profiles or {}
        if type(db.profiles[D.DEFAULT_PROFILE]) ~= "table" then
            db.profiles[D.DEFAULT_PROFILE] = type(db.settings) == "table" and db.settings or {}
        end
        for _, s in pairs(db.profiles) do
            if type(s) == "table" then
                local background = s.bgAlpha or 80
                D.FillSettings(s).bgAlpha = background
            end
        end
    end
    db.oldLookKept = true
end

-- Fills in every missing key; keeps what the player set. Returns the database.
function D.Apply(db, marketKey, charKey)
    keepOldLook(db)
    db.v = db.v or D.DB_VERSION
    D.MigrateProfiles(db, charKey)
    if not db.reminderIntervalMigrated then
        for _, settings in pairs(db.profiles) do
            if type(settings) == "table" and settings.remindHours == 24 then settings.remindHours = 4 end
        end
        db.reminderIntervalMigrated = true
    end
    -- Before 1.0.2 every profile stored black as its window color. Black now means "follow the theme" once.
    if not db.themeColorMigrated then
        for _, settings in pairs(db.profiles) do
            local c = type(settings) == "table" and settings.surface
            if type(c) == "table" and c.r == 0 and c.g == 0 and c.b == 0 then settings.surface = nil end
        end
        db.themeColorMigrated = true
    end
    for _, key in ipairs({ "names", "ledger", "money", "flipPlan", "trades", "log", "buys", "ignored", "watchlist", "vendorSell", "gone", "inventory" }) do db[key] = db[key] or {} end
    D.MigrateGold(db)
    D.MigrateMarkets(db, marketKey or "default")
    db.lots = db.lots or {}
    db.serial = db.serial or 0
    return db
end

-- Parses text for a setting. Returns true, value or false, reason.
function D.Parse(key, text, settings)
    local m = D.meta[key]
    if not m then return false, "unknown setting" end
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if m.type == "bool" then
        if text == "on" or text == "true" or text == "1" then return true, true end
        if text == "off" or text == "false" or text == "0" then return true, false end
        return false, "use on or off"
    elseif m.type == "enum" then
        if m.values[text] then return true, text end
        return false, "unknown value"
    elseif m.type == "money" then
        if text == "off" and m.clearable then return true, nil end
        local v = F.ParseMoney(text)
        if v == nil or (key == "greyAdvantage" and not ns.Rules.Price(v)) then return false, "not an amount" end
        return true, v
    end
    local n = tonumber((text:gsub("%%$", "")))
    if not n or n ~= math.floor(n) or n < 0 then return false, "not a whole number" end
    if m.type == "percent" then
        n = n * 100
        if n > (m.max or 10000) then return false, "too large" end
        return true, n
    end
    if n < (m.min or 0) or n > (m.max or 1000000) then return false, "out of range" end
    if settings then
        if key == "minPoints" and n > settings.windowDays then
            return false, L["Price days needed cannot exceed the lookback window."]
        end
        if key == "windowDays" and n < settings.minPoints then
            return false, L["Lookback days must be at least the price days needed."]
        end
        local needed = key == "minPoints" and n or settings.minPoints
        local history = key == "merchantDays" and n or settings.merchantDays
        if (key == "minPoints" or key == "merchantDays") and history and needed and needed > history then
            return false, L["Price days needed (%d) cannot exceed Vendor history (%d days)."]:format(needed, history)
        end
    end
    return true, n
end

-- The values that fit a setting, as the player types them.
function D.Fits(key)
    local m = D.meta[key]
    if m.type == "bool" then return "on, off" end
    if m.type == "money" then return m.clearable and "5g, 50s, off" or "5g, 50s" end
    if m.type == "enum" then
        local list = {}
        for value in pairs(m.values) do list[#list + 1] = value end
        table.sort(list)
        return table.concat(list, ", ")
    end
    if m.type == "percent" then return ("0%% - %d%%"):format((m.max or 10000) / 100) end
    return ("%d - %d"):format(m.min or 0, m.max or 1000000)
end

-- Sets a setting from text. Returns true, or false and the reason.
function D.Set(db, key, text)
    local ok, v = D.Parse(key, text, db.settings)
    if not ok then return false, v end
    db.settings[key] = v
    return true
end

-- The setting as text for /st get and the debug report.
function D.Text(key, value)
    local m = D.meta[key]
    if value == nil then return "off" end
    if m and m.type == "money" then return ns.Format.Money(value) end
    if m and m.type == "percent" then return ns.Format.Percent(value) end
    return tostring(value)
end

