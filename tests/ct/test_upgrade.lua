-- A saved profile from version 0.32.0 loads in this version and survives two reloads. The layout follows
-- SellThat/Core/Defaults.lua and the models in version 0.32.0. All data is synthetic.
local ct = ...

local NOW = 1764028800 -- the fake client's clock
local DAY = 20417
local MARKET = ct.client == "era" and "Realm-Alliance" or "Realm"
local ME, ALT = "Tester-Realm", "Alt-Realm"

-- Every setting 0.32.0 stored (it had no junkGreyGear), each away from its default.
local function preferences(extra)
    local s = {
        minProfit = 1234, minMarginBp = 4100, maxAgeDays = 5, windowDays = 20, minPoints = 4, remindHours = 24,
        budgetBp = 2200, budgetCopper = 98765, flipQty = 7, scanMin = 250, house = "neutral",
        autoList = false, staging = false, ahTab = false, scanRemind = false, keepThat = false, checkThat = false,
        outsideData = false, requireSupply = false, allowRising = true, autoIgnoreLosers = false,
        maxCancelsPerDay = 9, minUndercutBp = 300, minCancelDepth = 6, skipCancels = true, sellVendorBetter = true,
        vendorsEnabled = true, auctionsEnabled = false, merchantWindow = false, merchantProfit = false,
        merchantHeld = false, merchantLedger = false, merchantChat = false, autoSellGreys = true,
        junkWhites = false, junkGear = true, junkWindow = 21, junkDays = 7, junkUnits = 11, junkListings = 4,
        junkBand = 25, junkMargin = 35, junkShare = 75, confirmSellAll = false, merchantTotals = false,
        greySales = 5, greySaleDays = 3, greyWindow = 21, greyAdvantage = 900, merchantDays = 9,
        tooltip = false, mask = false, sellBar = false, minimap = false, minimapAngle = 45,
        surface = { r = 0.1, g = 0.2, b = 0.3 }, windowLocked = true, reportScale = 110,
        priceReference = "vendor", bgAlpha = 55, textAlpha = 90, iconAlpha = 70,
    }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

local function posting(id, status, extra)
    local p = { id = id, itemID = 4306, itemName = "Silk Cloth", qty = 5, buyout = 5000, bidOnly = false,
        basisUnit = 100, house = "faction", time = NOW - 3 * 86400, market = MARKET, owner = ME,
        projected = 4250, status = status }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

local function saved()
    return {
        v = 1, reminderIntervalMigrated = true, serial = 17,
        profiles = {
            Default = preferences(),
            Raiding = preferences({ junkWhites = true, autoSellGreys = false, junkGear = false, minProfit = 777 }),
        },
        profileKeys = { [ME] = "Default", [ALT] = "Raiding" },
        ignored = { [2589] = "Linen Cloth", [2592] = true },
        watchlist = { [4306] = true, [14047] = true },
        lots = { seq = 2,
            { id = 1, itemID = 4306, qty = 20, unit = 111, time = NOW - 86400, route = "vendor", owner = ME, source = "invoice" },
            { id = 2, itemID = 14047, qty = 3, unit = 999, time = NOW - 2 * 86400, flip = true, owner = ALT, source = "invoice" },
        },
        ledger = {
            postings = {
                posting(1, "sold", { salePrice = 5000, consignment = 250, realized = 4250, finishDay = DAY - 2 }),
                posting(2, "expired", { deposit = 60, realized = -60, finishDay = DAY - 1, owner = ALT }),
                posting(3, "open"),
            },
            seen = { ["invoice-1"] = true }, nextId = 4, unmatched = { count = 1, net = 300 },
            unmatchedDays = {}, receipts = { total = 2, matched = 1, unmatched = 1 }, closed = {},
        },
        money = { chars = { [ALT] = { name = "Alt", realm = "Realm", bal = 45000, ev = {},
            days = { [DAY - 1] = { o = 40000, c = 45000, u = 0, i = { vendorSale = 5000 }, p = {} } } } } },
        markets = { [MARKET] = {
            junkDepth = {}, prices = { [4306] = { DAY - 2, 210, DAY - 1, 220 } }, scanSet = {}, scanDays = {},
            scan = { day = DAY - 1, time = NOW - 86400 },
        } },
        names = { [4306] = "Silk Cloth" }, flipPlan = {}, trades = {}, log = {}, buys = {}, vendorSell = {},
        gone = {}, inventory = {},
    }
end

local function same(ctx, actual, want, path)
    if type(want) ~= "table" then ctx.eq(actual, want, path); return end
    ctx.eq(type(actual), "table", path)
    for k, v in pairs(want) do same(ctx, actual[k], v, path .. "." .. tostring(k)) end
end

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function check(ctx, when)
    local ns, db, want = ctx.ns, SellThatDB, saved()
    ctx.eq(ns.Core.marketKey, MARKET, when .. " market")
    for name, profile in pairs(want.profiles) do
        same(ctx, db.profiles[name], profile, when .. " profile " .. name)
    end
    -- A profile in use gains the key at once. Another one gains it when it is selected (below).
    ctx.eq(db.profiles.Default.junkGreyGear, true, when .. " the profile in use gains junkGreyGear")
    ctx.eq(count(db.profiles), 2, when .. " no profile added or lost")
    same(ctx, db.profileKeys, want.profileKeys, when .. " profileKeys")
    ctx.eq(db.settings, nil, when .. " no second copy of the settings")
    ctx.eq(ns.db.settings, db.profiles.Default, when .. " the active profile is in use")
    ctx.eq(db.profiles.Default.junkWhites, false, when .. " junkWhites stays off")
    ctx.eq(db.profiles.Default.autoSellGreys, true, when .. " the auto-sell choice stays on")
    ctx.eq(db.profiles.Raiding.autoSellGreys, false, when .. " the auto-sell choice stays off")

    for _, key in ipairs({ "lots", "ignored", "watchlist" }) do
        same(ctx, db[key], want[key], when .. " " .. key)
        ctx.eq(count(db[key]), count(want[key]), when .. " " .. key .. " size")
    end
    ctx.eq(ns.Core.IsIgnored(2589), true, when .. " ignored item")
    ctx.eq(ns.Core.IsWatched(14047), true, when .. " watched item")

    same(ctx, db.ledger, want.ledger, when .. " ledger")
    ctx.eq(#db.ledger.postings, 3, when .. " postings")
    local realized = 0
    for _, p in ipairs(db.ledger.postings) do realized = realized + (p.realized or 0) end
    ctx.eq(realized, 4190, when .. " realized total")
    local sum = ns.ledger:Summary()
    ctx.eq(sum.open, 1, when .. " open postings")
    ctx.eq(sum.realized, 4190, when .. " summary total")

    same(ctx, db.money.chars[ALT], want.money.chars[ALT], when .. " the other character's gold")
    same(ctx, db.markets[MARKET].prices, want.markets[MARKET].prices, when .. " price history")
    same(ctx, db.names, want.names, when .. " names")
    ctx.eq(ns.Log.failures and next(ns.Log.failures), nil, when .. " no failure recorded")
end

ct.test("upgrade119 a 0.32.0 profile survives the upgrade and two reloads", { savedVariables = { SellThatDB = saved() } },
    function(ctx)
        ctx.fire("PLAYER_LOGIN")
        ctx.eq(ctx.ns.Adapter.CharKey(), ME, "the profile is keyed to this character")
        check(ctx, "first load")
        ctx.reload()
        ctx.fire("PLAYER_LOGIN")
        check(ctx, "first reload")
        ctx.reload()
        ctx.fire("PLAYER_LOGIN")
        check(ctx, "second reload")
        ctx.ok(ctx.ns.Core.SwitchProfile("Raiding"))
        local s = ctx.ns.db.settings
        ctx.eq(s.junkGreyGear, true, "selecting an old profile adds junkGreyGear")
        ctx.eq(s.junkWhites, true, "an opted-in choice stays on")
        ctx.eq(s.autoSellGreys, false, "its auto-sell choice stays off")
        ctx.eq(s.minProfit, 777)
    end)

-- The file holds what 1.0.0 saved in the fake client after a few settings changes.
ct.test("upgrade a saved variables file from 1.0.0 opens and is saved again", {
    savedVariablesFile = "saved-1.0.0.lua", state = { money = 12345 },
}, function(ctx)
    for _, when in ipairs({ "first load", "after a logout" }) do
        ctx.fire("PLAYER_LOGIN")
        local db = ctx.ns.db
        ctx.eq(db.settings.minMarginBp, 4500, when .. " margin")
        ctx.eq(db.settings.budgetBp, 2500, when .. " budget share")
        ctx.same(db.watchlist, { [14047] = true }, when .. " watchlist")
        ctx.same(db.ignored, { [2589] = "Linen Cloth" }, when .. " ignored items")
        ctx.eq(db.money.chars[ME].days[DAY].i.other, 12345, when .. " gold record")
        ctx.eq(ctx.entry("failures"), "none", when .. " no failure")
        ctx.quit()
    end
    ctx.ok(ctx.savedText():find('["minMarginBp"] = 4500,', 1, true), "the setting is in the saved text")
end)

ct.test("upgrade119 the other character's 0.32.0 profile is selected unchanged",
    { savedVariables = { SellThatDB = (function()
        local db = saved()
        db.profileKeys[ME] = "Raiding"
        return db
    end)() } }, function(ctx)
        ctx.fire("PLAYER_LOGIN")
        for _ = 1, 2 do
            ctx.reload()
            ctx.fire("PLAYER_LOGIN")
        end
        local s = ctx.ns.db.settings
        ctx.eq(s, SellThatDB.profiles.Raiding)
        ctx.eq(s.minProfit, 777)
        ctx.eq(s.junkWhites, true, "an opted-in choice stays on")
        ctx.eq(s.autoSellGreys, false)
        ctx.eq(s.junkGreyGear, true)
    end)
