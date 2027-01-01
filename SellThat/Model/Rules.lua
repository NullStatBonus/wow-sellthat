-- SellThat money rules (spec profit-rules). The ONLY place fees, trends, profit and margins are computed.
-- Pure Lua: no game globals, so it runs under `luajit tests/run.lua`. tools/oracle.py implements the same
-- rules independently; tests/test_rules.lua checks both agree on tests/fixtures/rule_vectors.lua.
--
-- Conventions:
--   * Money is integer copper in [0, 2^53). Rates are integer basis points (bp, 1/10000).
--   * Every function returns nil plus a reason string when an input is unknown or invalid. Unknown is
--     never 0.
--   * Projections round against the player (fees up, prices down). Realized values are never rounded.
--
-- This file is copied verbatim into each addon build. tools/check-rules.sh fails if a copy differs.
local _, ns = ...
ns = ns or {}

local floor, ceil = math.floor, math.ceil
local MAX = 9007199254740992 -- 2^53
local HUGE = math.huge

local Rules = { VERSION = 1 }
ns.Rules = Rules

Rules.CUT_BP = { faction = 500, neutral = 1500 }
Rules.DURATION_BP = { [2] = 500, [8] = 2000, [24] = 6000 }
Rules.HOUSE_DEPOSIT_MULT = { faction = 1, neutral = 5 }
Rules.DEFAULTS = {
    maxAgeDays = 1,
    windowDays = 14,
    minPoints = 3,
    minProfit = 10000, -- 1g
    minMarginBp = 3000, -- 30%
    minDeposit = 100,
    remindHours = 4,
}

-- True for an integer number of copper in [0, 2^53).
local function isCopper(x)
    return type(x) == "number" and x == x and x >= 0 and x < MAX and floor(x) == x
end
Rules.IsCopper = isCopper

-- True for an integer that may be negative (profit), |x| < 2^53.
local function isSignedInt(x)
    return type(x) == "number" and x == x and x > -MAX and x < MAX and floor(x) == x
end
Rules.IsSignedInt = isSignedInt

-- Exact floor(n / d) for integers n (any sign) and d > 0 within 2^53: the float quotient is corrected.
local function idiv(n, d)
    local q = floor(n / d)
    while q * d > n do q = q - 1 end
    while (q + 1) * d <= n do q = q + 1 end
    return q
end
Rules.IDiv = idiv

-- Exact ceil(n / d) for integers n and d > 0.
local function icdiv(n, d)
    return -idiv(-n, d)
end

-- True for a finite integer of any size (a rate that is clamped before use).
local function isFiniteInt(x)
    return type(x) == "number" and x > -HUGE and x < HUGE and floor(x) == x
end

local function isBp(x, max)
    return isCopper(x) and x <= (max or 10000)
end

local function isCount(x)
    return isCopper(x) and x >= 1
end

-- unit × qty in copper. Returns copper or nil, reason (unknown input, or a product of 2^53 or more).
function Rules.Mul(unit, qty)
    if not isCopper(unit) then return nil, "unknown amount" end
    if not isCopper(qty) then return nil, "bad quantity" end
    local p = unit * qty
    if p >= MAX then return nil, "too large" end
    return p
end

-- ceil(total / qty): the unit cost of a purchase, never below what was paid. qty must be 1 or more.
function Rules.UnitCeil(total, qty)
    if not isCopper(total) then return nil, "unknown amount" end
    if not isCount(qty) then return nil, "bad quantity" end
    return icdiv(total, qty)
end

-- floor(copper × bp / 10000), bp clamped to 0..10000: a share (a budget) is never overstated.
function Rules.Share(copper, bp)
    if not isCopper(copper) then return nil, "unknown amount" end
    if not isFiniteInt(bp) then return nil, "bad rate" end
    if bp < 0 then bp = 0 end
    if bp > 10000 then bp = 10000 end
    -- Split as CutCeil does, to keep copper × bp exact below 2^53.
    local q, r = floor(copper / 10000), copper % 10000
    return q * bp + idiv(r * bp, 10000)
end

-- A price as Auctionator or the client reports it: a positive integer, else nil (unknown).
function Rules.Price(x)
    if isCopper(x) and x > 0 then return x end
    return nil, "unknown price"
end

-- Day number of a server time in seconds.
function Rules.Day(serverTime)
    if not isCopper(serverTime) then return nil, "unknown time" end
    return floor(serverTime / 86400)
end

-- The cut rate for a house type: "faction", "neutral", anything else is the worst case (neutral).
-- Returns bp, worstCase.
function Rules.CutRateBp(house)
    local bp = Rules.CUT_BP[house]
    if bp then return bp, false end
    return Rules.CUT_BP.neutral, true
end

-- ceil(sale × bp / 10000): the projected cut, rounded up.
function Rules.CutCeil(sale, bp)
    if not isCopper(sale) then return nil, "unknown sale" end
    if not isBp(bp) then return nil, "bad rate" end
    -- Split to keep sale × bp exact below 2^53 for any sale < 2^53.
    local q, r = floor(sale / 10000), sale % 10000
    return q * bp + icdiv(r * bp, 10000)
end

-- Estimated deposit when the client gives none. Returns copper, true (estimated).
-- args: vendorUnit, qty, hours (2, 8 or 24), house, minDeposit
function Rules.DepositEstimate(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not isCopper(a.vendorUnit) then return nil, "unknown vendor price" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local dbp = Rules.DURATION_BP[a.hours]
    if not dbp then return nil, "bad duration" end
    local mult = Rules.HOUSE_DEPOSIT_MULT[a.house] or Rules.HOUSE_DEPOSIT_MULT.neutral
    local minDeposit = a.minDeposit
    if minDeposit == nil then minDeposit = Rules.DEFAULTS.minDeposit end
    if not isCopper(minDeposit) then return nil, "bad minimum deposit" end
    local base = a.vendorUnit * a.qty
    if base >= MAX / 30000 then return nil, "too large" end
    local d = icdiv(base * dbp * mult, 10000)
    if d < minDeposit then d = minDeposit end
    return d, true
end

local function sortedMedian(v)
    local n = #v
    if n % 2 == 1 then return v[(n + 1) / 2] end
    local a, b = v[n / 2], v[n / 2 + 1]
    return floor(a / 2) + floor(b / 2) + floor(((a % 2) + (b % 2)) / 2)
end

-- Median of a list of copper values; even count: floor of the mean of the middle two.
function Rules.Median(values)
    if type(values) ~= "table" or #values == 0 then return nil, "no values" end
    local v = {}
    for i = 1, #values do
        if not isCopper(values[i]) then return nil, "bad value" end
        v[i] = values[i]
    end
    table.sort(v)
    return sortedMedian(v)
end

-- Fast path when obs is already strictly ascending valid {day=, copper=} with one entry per day.
local function ascendingCopy(obs)
    if type(obs) ~= "table" then return {} end
    local out, prev = {}, -1
    for i, o in ipairs(obs) do
        if type(o) ~= "table" or not isCopper(o.day) or not Rules.Price(o.copper) or o.day <= prev then
            return nil
        end
        prev = o.day
        out[i] = { day = o.day, copper = o.copper }
    end
    return out
end

-- Keep one observation per day: the later one replaces the earlier. obs is a list of {day=, copper=}.
-- Returns a new list sorted by day; observations with an unknown price or day are dropped.
function Rules.Normalize(obs)
    local fast = ascendingCopy(obs)
    if fast then return fast end
    local byDay = {}
    for _, o in ipairs(type(obs) == "table" and obs or {}) do
        if type(o) == "table" and isCopper(o.day) and Rules.Price(o.copper) then
            byDay[o.day] = o.copper -- list order: later entries win
        end
    end
    local out = {}
    for day, copper in pairs(byDay) do out[#out + 1] = { day = day, copper = copper } end
    table.sort(out, function(x, y) return x.day < y.day end)
    return out
end

-- Newest observation no older than maxAgeDays. Returns copper, age or nil, reason.
function Rules.Current(obs, today, maxAgeDays)
    if not isCopper(today) then return nil, "unknown day" end
    maxAgeDays = maxAgeDays == nil and Rules.DEFAULTS.maxAgeDays or maxAgeDays
    if not isCopper(maxAgeDays) then return nil, "bad max age" end
    local list = Rules.Normalize(obs)
    local newest
    for i = #list, 1, -1 do
        if list[i].day <= today then newest = list[i]; break end
    end
    if not newest then return nil, "no data" end
    local age = today - newest.day
    if age > maxAgeDays then return nil, "stale" end
    return newest.copper, age
end

-- Median of the window [today − windowDays + 1, today]; needs minPoints. Returns copper, points.
function Rules.Trend(obs, today, windowDays, minPoints)
    if not isCopper(today) then return nil, "unknown day" end
    windowDays = windowDays == nil and Rules.DEFAULTS.windowDays or windowDays
    minPoints = minPoints == nil and Rules.DEFAULTS.minPoints or minPoints
    if not isCount(windowDays) or not isCount(minPoints) then return nil, "bad window" end
    local values = {}
    for _, o in ipairs(Rules.Normalize(obs)) do
        if o.day <= today and o.day > today - windowDays then values[#values + 1] = o.copper end
    end
    if #values < minPoints then return nil, "few points" end
    return Rules.Median(values), #values
end

-- One value per day: the median of that day's observations (the later-wins rule of Normalize does not apply).
-- Returns a list of {day=, copper=} sorted by day; observations with an unknown price or day are dropped.
function Rules.DailyValues(obs)
    local fast = ascendingCopy(obs)
    if fast then return fast end
    local by = {}
    for _, o in ipairs(type(obs) == "table" and obs or {}) do
        if type(o) == "table" and isCopper(o.day) and Rules.Price(o.copper) then
            local l = by[o.day]
            if not l then l = {}; by[o.day] = l end
            l[#l + 1] = o.copper
        end
    end
    local out = {}
    for day, l in pairs(by) do out[#out + 1] = { day = day, copper = Rules.Median(l) } end
    table.sort(out, function(x, y) return x.day < y.day end)
    return out
end

Rules.TREND_MIN_DAYS = 5 -- kept price days the robust trend needs by default
local TREND_TOO_BIG = 90000000000 -- 9 × 10^10 copper: 14826 × MAD must stay below 2^53

-- Robust trend (spec "Robust trend price"): m = median of the daily values in the lookback, MAD = median of
-- |value − m|, s = max(1.4826 × MAD, 0.05 × m) held as s × 10000; days outside m ± 3s are dropped (the border
-- stays); the trend is the median of the kept days; spread = s / m as bp, rounded up.
-- Returns trend, info or nil, reason[, info]. info = { days, kept, dropped, spreadBp, lo, hi } (lo, hi: the
-- kept days' lowest and highest value), present whenever any day was in the window.
function Rules.RobustTrend(obs, today, windowDays, minDays)
    if not isCopper(today) then return nil, "unknown day" end
    windowDays = windowDays == nil and Rules.DEFAULTS.windowDays or windowDays
    minDays = minDays == nil and Rules.TREND_MIN_DAYS or minDays
    if not isCount(windowDays) or not isCount(minDays) then return nil, "bad window" end
    local vals = {}
    for _, o in ipairs(Rules.DailyValues(obs)) do
        if o.day <= today and o.day > today - windowDays then
            if o.copper >= TREND_TOO_BIG then return nil, "too large" end
            vals[#vals + 1] = o.copper
        end
    end
    if #vals == 0 then return nil, "few points", { days = 0, kept = 0, dropped = 0 } end
    local m = Rules.Median(vals)
    local dev = {}
    for i, v in ipairs(vals) do dev[i] = v > m and v - m or m - v end
    local mad = Rules.Median(dev)
    local s = math.max(14826 * mad, 500 * m) -- s × 10000
    local kept, lo, hi = {}, nil, nil
    for i, v in ipairs(vals) do
        if dev[i] * 10000 <= 3 * s then
            kept[#kept + 1] = v
            if not lo or v < lo then lo = v end
            if not hi or v > hi then hi = v end
        end
    end
    table.sort(kept)
    local p25 = #kept > 0 and kept[math.max(1, floor((#kept + 3) / 4))] or nil
    local info = { days = #vals, kept = #kept, dropped = #vals - #kept, spreadBp = icdiv(s, m), lo = lo, hi = hi, p25 = p25 }
    if #kept < minDays then return nil, "few points", info end
    return sortedMedian(kept), info
end

Rules.BUY_RATIO_BP = 7000 -- buy at 70% of the trend or less (slow / unknown-speed items)
Rules.SUGGEST_HOLD_BP = 8500 -- hold below 85% of the trend
Rules.BUY_SLIPPAGE_BP = 500 -- 5% conservative undercut/slippage buffer on margin-driven buy cap
Rules.BUY_LIQUID_MILLI = 1000 -- >= 1 sale/day qualifies for margin-driven buy cap & batch sizing
Rules.MAX_SPREAD_BP = 3500 -- a spread above 35% is volatile
Rules.VOLATILE_LIQUID_BP = 5000 -- 35-50% spread allowed only for >= 5/day, >= 7d items priced at p25
Rules.VOLATILE_LIQUID_MILLI = 5000
Rules.VOLATILE_MIN_DAYS = 7

-- True when a spread (bp) is above Rules.MAX_SPREAD_BP; nil when the spread is unknown.
function Rules.IsVolatile(spreadBp)
    if not isCopper(spreadBp) then return nil end
    return spreadBp > Rules.MAX_SPREAD_BP
end

-- Which way an item can be bought (spec "Buy rule"). args: buyUnit, buyAge, trend, spreadBp, vendorUnit, cutBp,
-- optional: minMarginBp, soldPerDayMilli, keptDays, p25.
-- Returns route ("market"|"vendor"), sellUnit, cutBp; or nil, reason.
function Rules.BuyRoute(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.buyUnit) then return nil, "unknown buy price" end
    if a.buyAge ~= 0 then return nil, "buy price not from today" end
    local marketNet, sellTarget, why, maxBuy
    if a.trend == nil then why = "no trend"
    elseif not Rules.Price(a.trend) then why = "bad trend"
    elseif not isCopper(a.spreadBp) then why = "unknown spread"
    elseif a.spreadBp <= Rules.MAX_SPREAD_BP then
        sellTarget = a.trend
    elseif a.spreadBp <= Rules.VOLATILE_LIQUID_BP and isCopper(a.soldPerDayMilli) and a.soldPerDayMilli >= Rules.VOLATILE_LIQUID_MILLI
        and isCopper(a.keptDays) and a.keptDays >= Rules.VOLATILE_MIN_DAYS and Rules.Price(a.p25) then
        sellTarget = a.p25 < a.trend and a.p25 or a.trend
    else
        why = "volatile"
    end
    if sellTarget ~= nil then
        if not isBp(a.cutBp) then
            why = "bad rate"
        else
            local netSell = sellTarget - Rules.CutCeil(sellTarget, a.cutBp)
            if isBp(a.minMarginBp, 100000) and isCopper(a.soldPerDayMilli) and a.soldPerDayMilli >= Rules.BUY_LIQUID_MILLI then
                local denom = 10000 + a.minMarginBp + Rules.BUY_SLIPPAGE_BP
                local q = idiv(netSell, denom)
                local r = netSell - q * denom
                maxBuy = q * 10000 + idiv(r * 10000, denom)
                if a.buyUnit > maxBuy then why = "above buy limit" else marketNet = netSell end
            else
                maxBuy = Rules.Share(sellTarget, Rules.BUY_RATIO_BP)
                if a.buyUnit > maxBuy then why = "above 70% of trend" else marketNet = netSell end
            end
        end
    end
    if isCopper(a.vendorUnit) and a.vendorUnit > a.buyUnit and (marketNet == nil or a.vendorUnit >= marketNet) then
        return "vendor", a.vendorUnit, 0
    end
    if marketNet ~= nil then return "market", sellTarget, a.cutBp, maxBuy end
    return nil, why
end

-- One vendor purchase. Only commodity tiers (no lot list) can be split.
function Rules.VendorQty(tier, lots, affordable)
    if not isCopper(affordable) or (tier ~= nil and not isCopper(tier)) then return nil, "bad quantity" end
    local limit = math.min(20, tier or 1, affordable)
    if lots == nil then return limit end
    if type(lots) ~= "table" then return nil, "bad lots" end
    local best = 0
    for _, qty in ipairs(lots) do
        if not isCount(qty) then return nil, "bad lot" end
        if qty <= limit and qty > best then best = qty end
    end
    return best
end

-- Conservative executable batch size (spec "Executable batch quantity").
function Rules.BatchQty(a)
    if type(a) ~= "table" then return 1 end
    if a.bait == true then
        local cap = (isCopper(a.minTierQty) and a.minTierQty > 0) and a.minTierQty or 1
        return math.min(2, cap)
    end
    if not (isCopper(a.soldPerDayMilli) and a.soldPerDayMilli >= Rules.BUY_LIQUID_MILLI) then return 1 end
    local md = a.maxDays == nil and Rules.DEFAULT_MAX_DAYS_SUPPLY or a.maxDays
    local mb = a.maxBatch == nil and 20 or a.maxBatch
    if not (isCopper(md) and md >= 1 and md <= 30) then return 1 end
    if not (isCopper(mb) and mb >= 1 and mb <= 1000) then return 1 end
    local avail = (isCopper(a.minTierQty) and a.minTierQty > 0) and a.minTierQty
        or (isCopper(a.depth20) and a.depth20 > 0) and a.depth20
        or (isCopper(a.listedQty) and a.listedQty > 0) and a.listedQty or 1
    local q = idiv(a.soldPerDayMilli, 1000)
    local r = a.soldPerDayMilli - q * 1000
    local liq = math.max(1, q * md + idiv(r * md, 1000))
    return math.max(1, math.min(avail, liq, mb))
end

-- min(current, trend); only current → provisional. With a purchaseDay (an owned item with a recorded purchase),
-- a current price whose day (currentDay) is not newer than the purchase is ignored: the trend alone, or nil.
-- Returns copper, provisional, currentIgnored; or nil, reason, currentIgnored.
function Rules.ExpectedUnit(current, trend, currentDay, purchaseDay)
    if not Rules.Price(current) then return nil, "no current price", false end
    if trend ~= nil and not Rules.Price(trend) then return nil, "bad trend", false end
    if purchaseDay ~= nil then
        if not isCopper(purchaseDay) then return nil, "bad purchase day", false end
        if not isCopper(currentDay) then return nil, "unknown price day", false end
        if currentDay <= purchaseDay then
            if trend == nil then return nil, "no price since purchase", true end
            return trend, false, true
        end
    end
    if trend == nil then return current, true, false end
    return math.min(current, trend), false, false
end

-- Cost basis: recorded purchase price, else vendor price (0 allowed). Returns copper, source.
function Rules.Basis(purchaseUnit, vendorUnit)
    if purchaseUnit ~= nil then
        if Rules.Price(purchaseUnit) then return purchaseUnit, "purchase" end
        return nil, "bad purchase price"
    end
    if isCopper(vendorUnit) then return vendorUnit, "vendor" end
    return nil, "unknown vendor price"
end

-- 10000 in binary, most significant bit first.
local BP_BITS = { 1, 0, 0, 1, 1, 1, 0, 0, 0, 1, 0, 0, 0, 0 }

-- a × 10000 / d exactly, for integers 0 ≤ a < 2^53 and 0 < d < 2^53. Returns whole, part, rest with
-- a × 10000 = (whole × 10000 + part) × d + rest, 0 ≤ part ≤ 10000 and 0 ≤ rest < d. The remainder is
-- multiplied by 10000 bit by bit and kept below d (subtract d − x instead of adding past d), so no
-- intermediate value reaches 2^53.
local function ratioBp(a, d)
    local whole = idiv(a, d)
    local r = a - whole * d
    local part, rest = 0, 0
    for i = 1, #BP_BITS do
        part = part * 2
        if rest >= d - rest then part, rest = part + 1, rest - (d - rest) else rest = rest + rest end
        if BP_BITS[i] == 1 then
            if rest >= d - r then part, rest = part + 1, rest - (d - r) else rest = rest + r end
        end
    end
    return whole, part, rest
end

-- 2^53 = BP_WHOLE × 10000 + BP_PART: a margin of whole × 10000 + part is in range below that.
local BP_WHOLE, BP_PART = floor(MAX / 10000), MAX % 10000

-- floor(profit × 10000 / basisTotal) bp, exact; nil when basisTotal is 0 or |margin| ≥ 2^53.
local function margin(profit, basisTotal)
    if basisTotal == 0 then return nil end
    local whole, part, rest = ratioBp(profit < 0 and -profit or profit, basisTotal)
    if profit < 0 and rest > 0 then part = part + 1 end -- floor of a negative ratio: away from zero
    if whole > BP_WHOLE or (whole == BP_WHOLE and part >= BP_PART) then return nil end
    local m = whole * 10000 + part
    if profit < 0 then return -m end
    return m
end

-- args: expectedUnit, basisUnit, basisSource ("purchase"|"vendor"), qty, cutBp
-- Returns { netUnit, cutUnit, profit, basisTotal, marginBp, vendorIsBetter } or nil, reason.
function Rules.SellProjection(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.expectedUnit) then return nil, "unknown sale price" end
    if not isCopper(a.basisUnit) then return nil, "unknown basis" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local cut, why = Rules.CutCeil(a.expectedUnit, a.cutBp)
    if not cut then return nil, why end
    local netUnit = a.expectedUnit - cut
    local profit = (netUnit - a.basisUnit) * a.qty
    local basisTotal = a.basisUnit * a.qty
    if not isSignedInt(profit) or not isCopper(basisTotal) then return nil, "too large" end
    return {
        netUnit = netUnit,
        cutUnit = cut,
        profit = profit,
        basisTotal = basisTotal,
        marginBp = margin(profit, basisTotal),
        vendorIsBetter = (isCopper(a.vendorUnit) and netUnit <= a.vendorUnit)
            or (a.vendorUnit == nil and a.basisSource == "vendor" and netUnit <= a.basisUnit) or false,
    }
end

-- args: buyUnit, buyAge, sellUnit (trend), trendProvisional, qty, cutBp
function Rules.FlipProjection(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.buyUnit) then return nil, "unknown buy price" end
    if a.buyAge ~= 0 then return nil, "buy price not from today" end
    if not Rules.Price(a.sellUnit) or a.trendProvisional then return nil, "no trend" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local cut, why = Rules.CutCeil(a.sellUnit, a.cutBp)
    if not cut then return nil, why end
    local netUnit = a.sellUnit - cut
    if a.depositBurn ~= nil and not isCopper(a.depositBurn) then return nil, "bad burn" end
    local profit = (netUnit - a.buyUnit) * a.qty - (a.depositBurn or 0)
    local basisTotal = a.buyUnit * a.qty
    if not isSignedInt(profit) or not isCopper(basisTotal) then return nil, "too large" end
    return {
        netUnit = netUnit,
        cutUnit = cut,
        profit = profit,
        basisTotal = basisTotal,
        marginBp = margin(profit, basisTotal),
    }
end

-- Projection of a posted auction, on the stack total (the buyout is known exactly).
-- args: buyoutTotal, basisUnit, qty, cutBp. Returns { cut, net, profit } or nil, reason.
function Rules.PostingProjection(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.buyoutTotal) then return nil, "unknown buyout" end
    if not isCopper(a.basisUnit) then return nil, "unknown basis" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local cut, why = Rules.CutCeil(a.buyoutTotal, a.cutBp)
    if not cut then return nil, why end
    local net = a.buyoutTotal - cut
    local basisTotal = Rules.Mul(a.basisUnit, a.qty)
    if not basisTotal then return nil, "too large" end
    local profit = net - basisTotal
    if not isSignedInt(profit) then return nil, "too large" end
    return { cut = cut, net = net, profit = profit }
end

-- Whether a projection is a high-profit opportunity. th: { minProfit, minMarginBp }.
-- Returns true, or false plus the reason.
function Rules.Qualifies(p, th)
    if type(p) ~= "table" or not isSignedInt(p.profit) or not isCopper(p.basisTotal) then
        return false, "no projection"
    end
    th = th or {}
    local minProfit = th.minProfit == nil and Rules.DEFAULTS.minProfit or th.minProfit
    local minMarginBp = th.minMarginBp == nil and Rules.DEFAULTS.minMarginBp or th.minMarginBp
    if not isCopper(minProfit) or not isBp(minMarginBp, 100000) then return false, "bad thresholds" end
    if p.profit < minProfit then return false, "below minimum profit" end
    if p.basisTotal == 0 then return true end
    -- profit × 10000 ≥ minMarginBp × basisTotal, compared exactly: here profit ≥ minProfit ≥ 0, and for an
    -- integer threshold this is floor(profit × 10000 / basisTotal) ≥ minMarginBp. whole ≥ 10 is 100000 bp
    -- or more, at least any threshold, so whole × 10000 stays small.
    local whole, part = ratioBp(p.profit, p.basisTotal)
    if whole >= 10 or whole * 10000 + part >= minMarginBp then return true end
    return false, "below minimum margin"
end

Rules.VENDOR_MIN_PROFIT = 1 -- 1 copper default floor: any positive profit qualifies for zero-risk Buy to Vendor (spec "Vendor flip qualification")

-- Whether a vendor-route flip qualifies (spec "Vendor flip qualification"). Instant, risk-free exit: no margin-rate
-- gate, only profit > 0 and profit >= vendorMinProfit (default Rules.VENDOR_MIN_PROFIT).
function Rules.QualifiesVendor(p, minProfit)
    if type(p) ~= "table" or not isSignedInt(p.profit) then
        return false, "no projection"
    end
    local mp = minProfit == nil and Rules.VENDOR_MIN_PROFIT or minProfit
    if not isCopper(mp) then return false, "bad thresholds" end
    if p.profit <= 0 then return false, "no profit" end
    if p.profit < mp then return false, "below minimum profit" end
    return true
end

Rules.VALUE_DAYS = 7 -- the oldest quote that can prove or disprove an auction value

-- A day's search: unit asks alternating with listing quantities. Returns the asks and units, or nil.
local function junkDay(rows)
    if type(rows) ~= "table" or #rows % 2 ~= 0 then return nil end
    local prices, units = {}, 0
    for i = 1, #rows, 2 do
        if not Rules.Price(rows[i]) or not isCount(rows[i+1]) then return nil end
        prices[#prices+1], units = rows[i], units + rows[i+1]
    end
    return prices, units
end

-- One exact search per UTC day. A malformed day is skipped and not observed (spec "Sustained Junk market").
function Rules.JunkSignal(history, id, today, vendor, bp, s)
    if type(history) ~= "table" or not isCopper(today) or not Rules.Price(vendor) or not isBp(bp,10000)
        or not isCount(s.junkWindow) or s.junkWindow > 30 or not isCount(s.junkDays) or s.junkDays > s.junkWindow
        or not isCount(s.junkUnits) or not isCount(s.junkListings) or not isCount(s.greyAdvantage)
        or not isBp(s.junkMargin,1000) or not isBp(s.junkBand,100)
        or not isCount(s.junkShare) or s.junkShare > 100 then return nil end
    local observed, medians, days = 0, {}, {}
    for age = 0, s.junkWindow - 1 do
        local byItem = history[today-age]
        local rows = type(byItem) == "table" and byItem[id]
        local prices, units = junkDay(rows)
        if prices then
            observed = observed + 1
            if #prices >= s.junkListings and units >= s.junkUnits then
                local ask = Rules.Median(prices)
                medians[#medians+1] = ask
                days[#days+1] = {ask=ask, rows=rows, age=age}
            end
        end
    end
    if #days < s.junkDays then return "thin" end
    local function project(ask)
        return Rules.SellProjection({expectedUnit=ask, basisUnit=vendor, qty=1, cutBp=bp})
    end
    local center = Rules.Median(medians)
    local band = Rules.Share(center, s.junkBand * 100)
    local high, low, current, recent, consistent, quote = 0, 0, false, false, 0, nil
    for _, day in ipairs(days) do
        local listings, units = 0, 0
        for i = 1, #day.rows, 2 do
            if math.abs(day.rows[i] - center) <= band then
                listings, units = listings + 1, units + day.rows[i+1]
            end
        end
        if listings >= s.junkListings and units >= s.junkUnits and math.abs(day.ask - center) <= band then
            consistent = consistent + 1
            if day.age == 0 then quote = day.ask end
            local p = project(day.ask)
            if Rules.Qualifies(p, {minProfit=s.greyAdvantage, minMarginBp=s.junkMargin * 100}) then
                high = high + 1
                if day.age <= Rules.VALUE_DAYS then recent = true end
            elseif p.netUnit < vendor then
                low = low + 1
                if day.age == 0 then current = true end
            end
        end
    end
    local required = math.max(s.junkDays, icdiv(observed * s.junkShare, 100))
    if consistent < required then quote = nil end
    -- A hold ends with its evidence: a recent qualifying day, and the newest full day not under vendor.
    if high >= required and recent and project(days[1].ask).netUnit >= vendor then return "market", quote end
    if current and low >= math.max(5, required) then return "vendor", quote end
    return "thin", quote
end

-- The 0 to VALUE_DAYS window both value tests read. sources: one list of { day, copper } per price source, or
-- false for a failed source. Returns the daily values (highest quote of a day) and each source's newest quote,
-- or nil and a reason.
local function quoteWindow(sources, today)
    for i = 1, #sources do
        if sources[i] == false then return nil, "source failed" end
    end
    local daily, latest = {}, {}
    for i = 1, #sources do
        if type(sources[i]) ~= "table" then return nil, "unknown input" end
        local newest, price
        for _, o in ipairs(sources[i]) do
            if type(o) ~= "table" or not isCopper(o.day) or not Rules.Price(o.copper) then return nil, "unknown input" end
            local age = today - o.day
            if age >= 0 and age <= Rules.VALUE_DAYS then
                if not daily[age] or o.copper > daily[age] then daily[age] = o.copper end
                if not newest or o.day > newest or (o.day == newest and o.copper > price) then
                    newest, price = o.day, o.copper
                end
            end
        end
        if price then latest[#latest+1] = price end
    end
    local values = {}
    for age = 0, Rules.VALUE_DAYS do values[#values+1] = daily[age] end
    if #values == 0 then return nil, "no quote" end
    return values, latest
end

-- Proof that auctions pay no more for one unit than a merchant (spec "No auction value proof"). It needs two price
-- days. A nil bp (unknown house) uses the faction cut: a higher cut would overstate the case for vendoring.
function Rules.NoAuctionValue(sources, today, vendor, bp)
    if bp == nil then bp = Rules.CUT_BP.faction end
    if type(sources) ~= "table" or not isCopper(today) or not Rules.Price(vendor) or not isBp(bp) then
        return nil, "unknown input"
    end
    local values, latest = quoteWindow(sources, today)
    if not values then return nil, latest end
    if #values < 2 then return nil, "one price day" end
    local function under(price) return price - Rules.CutCeil(price, bp) <= vendor end
    for i = 1, #latest do
        if not under(latest[i]) then return false end
    end
    return under(Rules.Median(values))
end

-- Whether auctions clearly pay more for one unit than a merchant (spec "Clear auction value"). settings:
-- greyAdvantage (copper) and junkMargin (percent). A nil bp uses the neutral cut: never overstate the auction.
function Rules.ClearAuctionValue(sources, today, vendor, bp, settings)
    if bp == nil then bp = Rules.CUT_BP.neutral end
    if type(sources) ~= "table" or not isCopper(today) or not Rules.Price(vendor) or not isBp(bp)
        or type(settings) ~= "table" or not isCount(settings.greyAdvantage) or not isBp(settings.junkMargin, 1000) then
        return nil, "unknown input"
    end
    local values, latest = quoteWindow(sources, today)
    if not values then return nil, latest end
    local low = latest[1]
    for i = 2, #latest do
        if latest[i] < low then low = latest[i] end
    end
    local function clears(price)
        local p = Rules.SellProjection({ expectedUnit = price, basisUnit = vendor, qty = 1, cutBp = bp })
        return p ~= nil and Rules.Qualifies(p, { minProfit = settings.greyAdvantage,
            minMarginBp = settings.junkMargin * 100 }) == true
    end
    return clears(low) and clears(Rules.Median(values))
end

-- Compare the confirmed stack payout with an estimated auction at the recorded unit price.
function Rules.VendorDelta(received, count, ask, bp)
    if not isCopper(received) or not isCount(count) or not Rules.Price(ask) or not isBp(bp,10000) then return nil end
    local net = Rules.Mul(ask - Rules.CutCeil(ask,bp), count)
    if net then return received - net end
end


Rules.SUGGEST_HOLD_BP = 8500 -- a current price under 85% of the trend is held, not matched

-- The cheapest listing is a bait (spec "Bait listing"): at most BAIT_UNITS units, and the next price is at least 25%
-- higher. rows: one complete direct search of today, flat { unit price, units, ... } in any order. current: the lowest
-- unit price in use. Returns the next price and the units at the bait price, or nil.
Rules.BAIT_UNITS = 2
function Rules.SkipBait(rows, current)
    if type(rows) ~= "table" or #rows % 2 ~= 0 then return nil end
    local low, units, nextUnit
    for i = 1, #rows, 2 do
        local price, n = rows[i], rows[i + 1]
        if not (Rules.Price(price) and isCount(n)) then return nil end
        if not low or price < low then
            low, units, nextUnit = price, n, low
        elseif price == low then
            units = units + n
        elseif not nextUnit or price < nextUnit then
            nextUnit = price
        end
    end
    if not low or low ~= current or units > Rules.BAIT_UNITS or not nextUnit then return nil end
    if nextUnit - low < icdiv(low, 4) then return nil end
    return nextUnit, units
end

-- Suggested posting price for an owned stack (spec "Suggested price"); SellThat never posts. args: current (lowest
-- unit price now), trend, basisUnit, qty, goal (per-stack profit goal, copper), vendorUnit (may be nil), cutBp.
-- Returns { action = "post", unit, floorUnit, total } or { action = "hold", reason[, floorUnit] }; or nil, reason.
function Rules.SuggestPrice(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.current) then return nil, "no current price" end
    if not Rules.Price(a.trend) then return nil, "no trend" end
    if not isCopper(a.basisUnit) then return nil, "unknown basis" end
    if not isCopper(a.goal) then return nil, "unknown goal" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    if not (isCopper(a.cutBp) and a.cutBp < 10000) then return nil, "bad rate" end
    if a.current * 20 >= MAX or a.trend * 17 >= MAX then return nil, "too large" end
    if a.current * 20 < a.trend * 17 then return { action = "hold", reason = "below 85% of trend" } end
    local need = a.basisUnit + icdiv(a.goal, a.qty)
    if need * 10000 >= MAX then return nil, "too large" end
    local floorUnit = math.max(icdiv(need * 10000, 10000 - a.cutBp), isCopper(a.vendorUnit) and a.vendorUnit or 0, 1)
    local cap = (Rules.Price(a.resetCap) and a.resetCap > a.trend) and a.resetCap or a.trend
    if floorUnit > cap then return { action = "hold", reason = "floor above trend", floorUnit = floorUnit } end
    local unit = math.max(math.min(a.current - 1, cap), floorUnit)
    local total = Rules.Mul(unit, a.qty)
    if not total then return nil, "too large" end
    return { action = "post", unit = unit, floorUnit = floorUnit, total = total }
end
-- Distinct days with a known price in [today − 13, today]: how steadily an item shows on the auction house.
function Rules.PriceDays(obs, today)
    if not isCopper(today) then return nil, "unknown day" end
    local n = 0
    for _, o in ipairs(Rules.Normalize(obs)) do
        if o.day <= today and o.day > today - Rules.SPEED_WINDOW_DAYS then n = n + 1 end
    end
    return n
end

Rules.SPEED_WINDOW_DAYS = 14 -- days of price history and of own auctions the sale-speed gate reads
Rules.MIN_PRICE_DAYS = 10 -- no own data: a price on at least this many of the 14 days
Rules.MIN_OWN_ENDED = 3 -- own auctions that sold or expired before the item has own data
Rules.MIN_SOLD_MILLI = 100 -- own data: at least 0.1 sold per day (in thousandths)

-- Sale-speed gate (spec "Sale speed gate"). args: priceDays (0..14), sold (units sold in the last 14 days),
-- ended (own auctions that sold or expired in them; both nil = no own data), outsideSoldPerDayMilli (optional
-- external velocity in thousandths/day). Own data takes precedence over outside data, which takes precedence over
-- price days. Returns { passes, source ("own"|"outside"|"days"), soldPerDayMilli (nil = speed unknown), reason },
-- or nil, reason.
function Rules.SaleSpeed(a)
    if type(a) ~= "table" then return nil, "no args" end
    local pd = a.priceDays
    if not (isCopper(pd) and pd <= Rules.SPEED_WINDOW_DAYS) then return nil, "bad price days" end
    local need = a.minPriceDays
    if need == nil then
        need = Rules.MIN_PRICE_DAYS
    elseif not (isCopper(need) and need >= 1 and need <= Rules.SPEED_WINDOW_DAYS) then
        return nil, "bad min price days"
    end
    local own = false
    if a.sold ~= nil or a.ended ~= nil then
        if not (isCopper(a.sold) and isCopper(a.ended) and a.sold * 1000 < MAX) then return nil, "bad own data" end
        own = a.ended >= Rules.MIN_OWN_ENDED
    end
    local ext = a.outsideSoldPerDayMilli
    if ext ~= nil and not isCopper(ext) then return nil, "bad outside data" end
    if own then
        local milli = idiv(a.sold * 1000, Rules.SPEED_WINDOW_DAYS)
        local ok = milli >= Rules.MIN_SOLD_MILLI
        return { passes = ok, source = "own", soldPerDayMilli = milli, reason = (not ok) and "slow seller" or nil }
    end
    if ext ~= nil then
        local ok = ext >= Rules.MIN_SOLD_MILLI
        return { passes = ok, source = "outside", soldPerDayMilli = ext, reason = (not ok) and "slow seller" or nil }
    end
    local ok = pd >= need
    return { passes = ok, source = "days", soldPerDayMilli = nil, reason = (not ok) and "few price days" or nil }
end

-- Profit per gold at risk in bp: floor(profit × 10000 / (cost + deposit)); deposit 0 for a vendor sale. nil, reason
-- when the deposit (or anything else) is unknown: an unknown risk is never 0.
function Rules.ProfitPerRisk(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not isSignedInt(a.profit) then return nil, "unknown profit" end
    if not isCopper(a.cost) then return nil, "unknown cost" end
    if not isCopper(a.deposit) then return nil, "unknown deposit" end
    local risk = a.cost + a.deposit
    if risk >= MAX then return nil, "too large" end
    if risk == 0 then return nil, "no risk" end
    local m = margin(a.profit, risk)
    if m == nil then return nil, "too large" end
    return m
end

-- Expected deposit burn in copper before a sale (spec "Expected deposit burn"): ceil(deposit * (10000 - saleRateBp) / saleRateBp).
-- Rounded UP so deposit drag is never understated. saleRateBp must be 1..10000.
function Rules.ExpectedDepositBurn(deposit, saleRateBp)
    if not isCopper(deposit) then return nil, "unknown deposit" end
    if not (isCopper(saleRateBp) and saleRateBp >= 1 and saleRateBp <= 10000) then return nil, "bad sale rate" end
    local failBp = 10000 - saleRateBp
    local q = idiv(deposit, saleRateBp)
    local r = deposit - q * saleRateBp
    local head = Rules.Mul(q, failBp)
    if not head then return nil, "too large" end
    local tail = icdiv(r * failBp, saleRateBp)
    local total = head + tail
    if total >= MAX then return nil, "too large" end
    return total
end

Rules.PRIOR_MIN_RATE_BP = 500  -- 5% conservative lower bound on prior sell-through
Rules.PRIOR_MAX_RATE_BP = 5000 -- 50% conservative upper bound without personal history

-- Conservative prior posting sell-through rate in bp when personal ended postings < MIN_OWN_ENDED.
function Rules.PriorSaleRateBp(soldPerDayMilli, listedQty)
    if not (isCopper(soldPerDayMilli) and soldPerDayMilli >= Rules.MIN_SOLD_MILLI) then return nil end
    if not isCopper(listedQty) then return nil end -- no count, no estimate
    local effSupply = listedQty >= 1 and listedQty or 1
    local num = Rules.Mul(soldPerDayMilli, 10)
    if not num then return Rules.PRIOR_MAX_RATE_BP end
    local raw = idiv(num, effSupply)
    if raw < Rules.PRIOR_MIN_RATE_BP then return Rules.PRIOR_MIN_RATE_BP end
    if raw > Rules.PRIOR_MAX_RATE_BP then return Rules.PRIOR_MAX_RATE_BP end
    return raw
end

-- Minimum per-post sale probability in bp required for ExpectedDepositBurn(deposit, rateBp) < profit.
function Rules.BreakEvenSaleRateBp(deposit, profit)
    if not (isCopper(deposit) and isSignedInt(profit) and profit > 0) then return nil end
    if deposit == 0 then return 0 end
    local denom = deposit + profit
    if denom >= MAX then return nil end
    local whole, part, rest = ratioBp(deposit, denom)
    local bp = whole * 10000 + part + (rest > 0 and 1 or 0)
    return math.min(10000, bp)
end

-- Observed proportions are descriptive, even for a single completed trade.
function Rules.ObservedRateBp(count, total)
    if not (isCount(total) and isCopper(count) and count <= total) then return nil, "bad counts" end
    return margin(count, total)
end

function Rules.TradingHourly(net, seconds)
    if not isSignedInt(net) then return nil, "unknown profit" end
    if not isCount(seconds) then return nil, "no active time" end
    local scaled = net * 3600
    if not isSignedInt(scaled) then return nil, "too large" end
    return idiv(scaled, seconds)
end

-- Empirical posting sell-through rate in bp (spec "Empirical posting sale rate"): floor(soldPosts * 10000 / ended).
-- Uses posting counts (not units) so selling one stack of 20 cannot mask nine expired postings.
function Rules.PostingSaleRateBp(soldPosts, ended)
    if not (isCopper(soldPosts) and isCopper(ended) and soldPosts <= ended) then return nil, "bad own data" end
    if ended < Rules.MIN_OWN_ENDED then return nil, "few outcomes" end
    local whole, part = ratioBp(soldPosts, ended)
    return whole * 10000 + part
end

-- Realized ledger ROI and conservative daily RoC (spec "Realized ledger return on capital").
-- args: { realized, soldBasis, depositBurn, holdSec (optional) }. Returns { roiBp, rocPerDayBp } or nil, reason.
function Rules.LedgerRoC(a)
    if type(a) ~= "table" then return nil, "no args" end
    local roiBp, why = Rules.ProfitPerRisk({ profit = a.realized, cost = a.soldBasis, deposit = a.depositBurn })
    if roiBp == nil then return nil, why end
    if a.holdSec == nil then return { roiBp = roiBp, rocPerDayBp = nil } end
    if not isCopper(a.holdSec) then return nil, "bad hold time" end
    local holdDays = math.max(1, icdiv(math.max(1, a.holdSec), 86400))
    local roc = roiBp >= 0 and idiv(roiBp, holdDays) or -icdiv(-roiBp, holdDays)
    return { roiBp = roiBp, rocPerDayBp = roc }
end

Rules.COMPETITION_SHARE_BP = 2500 -- 25% assumed market share when scoring external market-wide velocity

-- Velocity-adjusted Return on Capital per day in bp (spec "Velocity-adjusted return on capital per day").
-- args: profit, cost, deposit, soldPerDayMilli, qty, shareBp (optional, default 10000). Turnover is capped at 1000 milli (1x/day).
function Rules.RoCPerDayBp(a)
    if type(a) ~= "table" then return nil, "no args" end
    local riskBp, why = Rules.ProfitPerRisk(a)
    if riskBp == nil then return nil, why end
    if not isCopper(a.soldPerDayMilli) then return nil, "unknown speed" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local effSpeed = a.soldPerDayMilli
    if a.shareBp ~= nil then
        if not (isCopper(a.shareBp) and a.shareBp <= 10000) then return nil, "bad rate" end
        effSpeed = Rules.Share(a.soldPerDayMilli, a.shareBp)
    end
    local turn = math.min(1000, idiv(effSpeed, a.qty))
    local magnitude = math.abs(riskBp)
    local q = idiv(magnitude, 1000)
    local r = magnitude - q * 1000
    local forecast = riskBp >= 0 and q * turn + idiv(r * turn, 1000) or -(q * turn + icdiv(r * turn, 1000))
    if isSignedInt(a.historical) then return math.min(forecast, a.historical) end
    return forecast
end

Rules.FALLING_RATIO_BP = 8000 -- 3 consecutive daily values below 80% of trend signals a falling market
Rules.FALLING_MIN_DAYS = 3
Rules.FALLING_STEP_BP = 9500 -- at least a 5% drop from day n-2 to n-1 for monotonic slide detection

-- Falling-market regime guard (spec "Falling-market regime guard"): returns "falling", "falling market" when at least
-- 3 daily values exist in [today - 13, today] and EITHER all 3 newest are strictly below 80% of trend, OR the newest 3
-- form a real 2-step slide (v[n-1] <= 95% of v[n-2], v[n] < v[n-1], and v[n] < 80% of trend); else "normal".
function Rules.RegimeState(obs, today, trend)
    if not isCopper(today) then return nil, "unknown day" end
    if not Rules.Price(trend) then return nil, "no trend" end
    local vals = {}
    for _, o in ipairs(Rules.DailyValues(obs)) do
        if o.day <= today and o.day > today - Rules.SPEED_WINDOW_DAYS then
            vals[#vals + 1] = o.copper
        end
    end
    local n = #vals
    if n < Rules.FALLING_MIN_DAYS then return "normal" end
    local cut = Rules.Share(trend, Rules.FALLING_RATIO_BP)
    local a, b, c = vals[n - 2], vals[n - 1], vals[n]
    local stepCut = Rules.Share(a, Rules.FALLING_STEP_BP)
    if (a < cut and b < cut and c < cut) or (b <= stepCut and c < b and c < cut) then
        return "falling", "falling market"
    end
    return "normal"
end

-- Profit-aware smart cancel decision (spec "Smart cancel decision").
-- args: { myUnit, marketUnit, trend, basisUnit, qty, goal, vendorUnit, cutBp, lostDeposit, repostDeposit,
--         priorBurn, cancelsUsed, maxCancels, minUndercutBp, competitorDepth, minDepth }.
function Rules.ShouldCancel(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.myUnit) then return nil, "unknown my price" end
    if not Rules.Price(a.marketUnit) then return nil, "no current price" end
    if not (isCopper(a.lostDeposit) and isCopper(a.repostDeposit)) then return nil, "unknown deposit" end
    if a.priorBurn ~= nil and not isCopper(a.priorBurn) then return nil, "unknown deposit" end
    if a.marketUnit >= a.myUnit then return { action = "keep", reason = "not undercut" } end
    if isCopper(a.maxCancels) and isCopper(a.cancelsUsed) and a.cancelsUsed >= a.maxCancels then
        return { action = "keep", reason = "cancel limit reached" }
    end
    if isCopper(a.minDepth) and isCopper(a.competitorDepth) and a.competitorDepth < a.minDepth then
        return { action = "keep", reason = "thin undercut" }
    end
    if isCopper(a.minUndercutBp) and a.minUndercutBp > 0 then
        local whole, part = ratioBp(a.myUnit - a.marketUnit, a.myUnit)
        if whole * 10000 + part < a.minUndercutBp then
            return { action = "keep", reason = "undercut too small" }
        end
    end
    local sug, why = Rules.SuggestPrice({ current = a.marketUnit, trend = a.trend, basisUnit = a.basisUnit,
        qty = a.qty, goal = a.goal, vendorUnit = a.vendorUnit, cutBp = a.cutBp })
    if not sug then return nil, why end
    if sug.action == "hold" then return { action = "keep", reason = sug.reason } end
    if sug.unit >= a.myUnit then return { action = "keep", reason = "already at floor" } end
    local depCost = a.lostDeposit + a.repostDeposit + (a.priorBurn or 0)
    if depCost >= MAX then return nil, "too large" end
    local proj, pwhy = Rules.PostingProjection({ buyoutTotal = sug.total, basisUnit = a.basisUnit, qty = a.qty, cutBp = a.cutBp })
    if not proj then return nil, pwhy end
    local net = proj.profit - depCost
    if not isSignedInt(net) then return nil, "too large" end
    if net < a.goal then
        return { action = "keep", reason = "deposit cost too high", suggestedUnit = sug.unit, netAfterDeposits = net, depositCost = depCost }
    end
    return { action = "cancel", suggestedUnit = sug.unit, suggestedTotal = sug.total, netAfterDeposits = net, depositCost = depCost }
end

Rules.DEFAULT_MAX_SHARE_BP = 2000 -- 20% single-item concentration cap
Rules.DEFAULT_MAX_DAYS_SUPPLY = 2 -- never buy more than 2 days of estimated market volume

-- Concentration- and liquidity-capped position size (spec "Position sizing and concentration cap").
-- args: { budget, buyUnit, maxShareBp (1..10000, default 2000), soldPerDayMilli (optional),
--         maxDaysSupply (1..30, default 2), maxQty (optional) }.
function Rules.PositionSize(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not isCopper(a.budget) then return nil, "unknown budget" end
    if not Rules.Price(a.buyUnit) then return nil, "unknown buy price" end
    local share = a.maxShareBp == nil and Rules.DEFAULT_MAX_SHARE_BP or a.maxShareBp
    if not (isCopper(share) and share >= 1 and share <= 10000) then return nil, "bad rate" end
    local days = a.maxDaysSupply == nil and Rules.DEFAULT_MAX_DAYS_SUPPLY or a.maxDaysSupply
    if not (isCopper(days) and days >= 1 and days <= 30) then return nil, "bad days" end
    if a.soldPerDayMilli ~= nil and not isCopper(a.soldPerDayMilli) then return nil, "unknown speed" end
    if a.maxQty ~= nil and not isCount(a.maxQty) then return nil, "bad quantity" end
    local cap = Rules.Share(a.budget, share)
    local qty = idiv(cap, a.buyUnit)
    local by = "budget"
    if a.soldPerDayMilli ~= nil then
        local speed = a.soldPerDayMilli
        if a.outside then speed = Rules.Share(speed, Rules.COMPETITION_SHARE_BP) end
        local q = idiv(speed, 1000)
        local r = speed - q * 1000
        local liq = q * days + idiv(r * days, 1000)
        if speed >= Rules.MIN_SOLD_MILLI and liq < 1 then liq = 1 end
        if liq < qty then qty, by = liq, "liquidity" end
    end
    if a.maxQty ~= nil and a.maxQty < qty then qty, by = a.maxQty, "limit" end
    return { qty = qty, capCopper = cap, cappedBy = by }
end

-- Cross-faction Neutral AH arbitrage (spec "Cross-faction neutral AH arbitrage").
-- args: { srcBuyUnit, destSellUnit, qty, transferUnit (optional, default srcBuyUnit) }.
function Rules.NeutralArb(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.srcBuyUnit) then return nil, "unknown buy price" end
    if not Rules.Price(a.destSellUnit) then return nil, "unknown sale price" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local xfer = a.transferUnit == nil and a.srcBuyUnit or a.transferUnit
    if not Rules.Price(xfer) then return nil, "unknown buy price" end
    local ncut = Rules.CutCeil(xfer, Rules.CUT_BP.neutral)
    local dcut = Rules.CutCeil(a.destSellUnit, Rules.CUT_BP.faction)
    local netUnit = a.destSellUnit - dcut - ncut
    local unitDiff = netUnit - a.srcBuyUnit
    local profit = unitDiff * a.qty
    local basisTotal = Rules.Mul(a.srcBuyUnit + ncut, a.qty)
    if not (basisTotal and isSignedInt(profit)) then return nil, "too large" end
    return {
        neutralCutUnit = ncut,
        destCutUnit = dcut,
        profit = profit,
        basisTotal = basisTotal,
        marginBp = margin(profit, basisTotal),
    }
end

Rules.SUPPLY_WALL_QTY = 10 -- without velocity, >= 10 listed units at a discount signals a supply wall
Rules.SUPPLY_MAX_DAYS = 5 -- with velocity, > 5 days of daily sales listed signals a supply flood

-- Supply-wall guard (spec "Supply-wall guard"): blocks heavy supply walls (e.g. 16 units dumped at a low price)
-- while allowing thin single-item mispricings or high-velocity commodities.
function Rules.SupplyWall(a)
    if type(a) ~= "table" then return nil, "no args" end
    if a.listedQty == nil then
        if a.requireSupply then return { passes = false, reason = "unknown supply" } end
        return { passes = true }
    end
    if not isCount(a.listedQty) then return nil, "bad listed qty" end
    if a.soldPerDayMilli ~= nil and not isCopper(a.soldPerDayMilli) then return nil, "unknown speed" end
    local mq = a.maxQty == nil and Rules.SUPPLY_WALL_QTY or a.maxQty
    if not (isCopper(mq) and mq >= 1 and mq <= 10000) then return nil, "bad quantity" end
    local md = a.maxDays == nil and Rules.SUPPLY_MAX_DAYS or a.maxDays
    if not (isCopper(md) and md >= 1 and md <= 30) then return nil, "bad days" end
    if a.soldPerDayMilli ~= nil then
        local q = idiv(a.soldPerDayMilli, 1000)
        local r = a.soldPerDayMilli - q * 1000
        local maxUnits = math.max(1, q * md + idiv(r * md, 1000))
        if a.listedQty > maxUnits then return { passes = false, reason = "supply wall", maxUnits = maxUnits } end
        return { passes = true, maxUnits = maxUnits }
    end
    if a.listedQty >= mq then return { passes = false, reason = "supply wall", maxUnits = mq - 1 } end
    return { passes = true, maxUnits = mq - 1 }
end

Rules.RECENT_FLOOR_DAYS = 7

-- Lowest daily value strictly before `today` in [today - lookback + 1, today - 1] (spec "Recent prior floor").
-- Used to detect when the market already cleared at or below today's buy price within the last week.
function Rules.RecentPriorLow(obs, today, lookback)
    if not isCopper(today) then return nil, "unknown day" end
    local lb = lookback == nil and Rules.RECENT_FLOOR_DAYS or lookback
    if not (isCopper(lb) and lb >= 2 and lb <= 30) then return nil, "bad days" end
    local lo = nil
    for _, o in ipairs(Rules.DailyValues(obs)) do
        if o.day < today and o.day > today - lb then
            if lo == nil or o.copper < lo then lo = o.copper end
        end
    end
    return lo
end

-- Order-book buy guard (spec "Order-book buy guard"): caps expected resale at min(trend, vwap15) and checks depth20.
-- args: { buyUnit, trend, vwap15, depth20 (optional), bait (optional), soldPerDayMilli (optional), maxDepth, maxDays }.
function Rules.OrderBookBuy(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not Rules.Price(a.buyUnit) then return nil, "unknown buy price" end
    if not Rules.Price(a.trend) then return nil, "no trend" end
    if not Rules.Price(a.vwap15) then return nil, "no order book" end
    if a.depth20 ~= nil and not isCopper(a.depth20) then return nil, "bad quantity" end
    local sellCap = a.vwap15 < a.trend and a.vwap15 or a.trend
    local isBait = a.bait == true
    if a.depth20 ~= nil and a.depth20 > 0 then
        local sw, why = Rules.SupplyWall({ listedQty = a.depth20, soldPerDayMilli = a.soldPerDayMilli,
            maxQty = a.maxDepth, maxDays = a.maxDays })
        if not sw then return nil, why end
        if not sw.passes then
            return { passes = false, sellCap = sellCap, bait = isBait, reason = "order book wall", maxUnits = sw.maxUnits }
        end
    end
    return { passes = true, sellCap = sellCap, bait = isBait }
end

Rules.RISING_MIN_DAYS = 7
Rules.RISING_MIN_GAIN_BP = 1500 -- +15% minimum climb from earlier median to newest 3-day median
Rules.RISING_MAX_DAYS_SUPPLY = 3 -- tight supply: at most 3 days of sales on the AH

-- Rising-trend momentum buy (spec "Rising-trend momentum buy").
-- args: { soldPerDayMilli, listedQty, minGainBp (default 1500), maxDaysSupply (default 3), minMarginBp (default 1000), cutBp (default 500) }.
function Rules.RisingTrend(obs, today, a)
    if not isCopper(today) then return nil, "unknown day" end
    if type(a) ~= "table" then return nil, "no args" end
    if not isCopper(a.soldPerDayMilli) then return nil, "unknown speed" end
    if not isCount(a.listedQty) then return nil, "unknown supply" end
    local mg = a.minGainBp == nil and Rules.RISING_MIN_GAIN_BP or a.minGainBp
    local mds = a.maxDaysSupply == nil and Rules.RISING_MAX_DAYS_SUPPLY or a.maxDaysSupply
    local mm = a.minMarginBp == nil and 1000 or a.minMarginBp
    local cb = a.cutBp == nil and Rules.CUT_BP.faction or a.cutBp
    if not (isCopper(cb) and cb < 10000) or not (isCopper(mm) and mm <= 100000) or not (isCopper(mg) and mg >= 1) then
        return nil, "bad rate"
    end
    if not (isCopper(mds) and mds >= 1 and mds <= 30) then return nil, "bad days" end
    local vals = {}
    for _, o in ipairs(Rules.DailyValues(obs)) do
        if o.day <= today and o.day > today - Rules.SPEED_WINDOW_DAYS then
            if o.copper >= TREND_TOO_BIG then return nil, "too large" end
            vals[#vals + 1] = o
        end
    end
    local n = #vals
    if n < Rules.RISING_MIN_DAYS then return { passes = false, reason = "few points" } end
    if vals[n].day ~= today then return { passes = false, reason = "buy price not from today" } end
    local early, recent = {}, {}
    for i = 1, n - 3 do early[i] = vals[i].copper end
    for i = n - 2, n do recent[#recent + 1] = vals[i].copper end
    local earlyMed = Rules.Median(early)
    local recentMed = Rules.Median(recent)
    local cur = vals[n].copper
    if recentMed <= earlyMed then return { passes = false, reason = "not rising" } end
    local gainBp = margin(recentMed - earlyMed, earlyMed)
    if not gainBp or gainBp < mg then return { passes = false, reason = "not rising" } end
    if not (recent[1] > earlyMed and recent[2] > earlyMed and recent[3] > earlyMed) then
        return { passes = false, reason = "not rising" }
    end
    if cur < Rules.Share(recentMed, 9500) then return { passes = false, reason = "reversing" } end
    for i = math.max(2, n - 5), n do
        if vals[i].copper > vals[i - 1].copper * 2 then
            return { passes = false, reason = "price spike" }
        end
    end
    if cur * 10 > earlyMed * 25 then return { passes = false, reason = "price spike" } end
    if a.soldPerDayMilli < Rules.BUY_LIQUID_MILLI then return { passes = false, reason = "slow seller" } end
    local q = idiv(a.soldPerDayMilli, 1000)
    local r = a.soldPerDayMilli - q * 1000
    local maxSup = math.max(1, q * mds + idiv(r * mds, 1000))
    if a.listedQty > maxSup then return { passes = false, reason = "supply wall" } end
    local need = cur + icdiv(cur * mm, 10000)
    if need >= icdiv(MAX, 10000) then return nil, "too large" end
    local target = icdiv(need * 10000, 10000 - cb)
    local maxObs = 0
    for i = 1, n do if vals[i].copper > maxObs then maxObs = vals[i].copper end end
    if Rules.Price(a.maxTargetUnit) and a.maxTargetUnit < maxObs then maxObs = a.maxTargetUnit end
    if maxObs < target then return { passes = false, reason = "no observed upside" } end
    return { passes = true, buyUnit = cur, targetUnit = target, earlyMed = earlyMed, recentMed = recentMed,
        gainBp = gainBp, maxSupply = maxSup }
end

-- Market reset projection (spec "Market reset projection").
function Rules.ResetProjection(listings, opts)
    if type(listings) ~= "table" or type(opts) ~= "table" then return nil, "no args" end
    if not Rules.Price(opts.targetUnit) then return nil, "unknown target price" end
    local eff = opts.targetUnit
    if Rules.Price(opts.trendUnit) and opts.trendUnit < eff then eff = opts.trendUnit end
    if Rules.Price(opts.wallPrice) and opts.wallPrice < eff then eff = opts.wallPrice end
    local cutBp, worst = Rules.CutRateBp(opts.house)
    local cut = Rules.CutCeil(eff, cutBp)
    local netUnit = eff - cut
    if netUnit <= 0 then return nil, "no net price" end
    local unitsToBuy, resetCost, wallUnits, wallTiers, seenTier = 0, 0, 0, 0, {}
    for _, row in ipairs(listings) do
        if type(row) == "table" then
            local p, q = row.price or row[1], row.qty or row[2]
            if Rules.Price(p) and isCount(q) then
                if p < eff then
                    local line = Rules.Mul(p, q)
                    if not line or unitsToBuy + q >= MAX or resetCost + line >= MAX then return nil, "too large" end
                    unitsToBuy = unitsToBuy + q
                    resetCost = resetCost + line
                else
                    if wallUnits + q >= MAX then return nil, "too large" end
                    wallUnits = wallUnits + q
                    if not seenTier[p] then seenTier[p] = true; wallTiers = wallTiers + 1 end
                end
            end
        end
    end
    if unitsToBuy == 0 then return nil, "nothing below target" end
    local breakEven = Rules.UnitCeil(resetCost, netUnit)
    local grossNet = Rules.Mul(netUnit, unitsToBuy)
    if not grossNet then return nil, "too large" end
    local projectedProfit = grossNet - resetCost
    local risk
    if breakEven > Rules.Share(unitsToBuy, 8000) or wallTiers >= 5 or wallUnits - unitsToBuy >= unitsToBuy then
        risk = "high"
    elseif breakEven > Rules.Share(unitsToBuy, 6000) or wallTiers >= 2 then
        risk = "medium"
    else
        risk = "low"
    end
    return {
        effectiveTarget = eff, unitsToBuy = unitsToBuy, resetCost = resetCost, netUnit = netUnit,
        cutBp = cutBp, worstCaseHouse = worst, breakEvenUnits = breakEven, projectedProfit = projectedProfit,
        competitorWallTiers = wallTiers, competitorWallUnits = wallUnits, risk = risk,
    }
end

-- Realized sale from a mail invoice. args: bid, consignment, basisUnit, qty.
function Rules.RealizedSale(a)
    if type(a) ~= "table" then return nil, "no args" end
    if not isCopper(a.bid) or not isCopper(a.consignment) then return nil, "bad invoice" end
    if a.consignment > a.bid then return nil, "bad invoice" end
    if not isCopper(a.basisUnit) then return nil, "unknown basis" end
    if not isCount(a.qty) then return nil, "bad quantity" end
    local net = a.bid - a.consignment
    local cost = Rules.Mul(a.basisUnit, a.qty)
    if not cost then return nil, "too large" end
    local profit = net - cost
    if not isSignedInt(profit) then return nil, "too large" end
    return { net = net, profit = profit }
end

-- Realized result of an expired or cancelled auction: the deposit is lost.
function Rules.RealizedExpiry(deposit)
    if not isCopper(deposit) then return nil, "unknown deposit" end
    return { net = 0, profit = -deposit }
end

-- Split copper into gold, silver, copper. mode "projected" rounds a positive value down to the silver
-- (a negative value rounds away from zero, so a loss never reads smaller).
function Rules.Split(copper, mode)
    if not isSignedInt(copper) then return nil, "unknown" end
    local neg = copper < 0
    local c = neg and -copper or copper
    if mode == "projected" then
        if neg then c = ceil(c / 100) * 100 else c = floor(c / 100) * 100 end
    end
    return floor(c / 10000), floor(c / 100) % 100, c % 100, neg
end

return Rules
