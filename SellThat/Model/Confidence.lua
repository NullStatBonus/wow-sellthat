-- Confidence (graft from p06): how far the price evidence behind a row can be trusted: High, Medium or Low, with
-- the factor that limited it. Pure Lua. It never computes or changes a profit (G2.6); it only filters and labels.
-- input = { points = kept price days in the window (outlier days dropped, Rules.RobustTrend), lo, hi = their lowest and highest daily price,
--           scanDays = days with a recorded full scan in the window (nil = unknown),
--           provisional =, worstCaseHouse = flags from the Engine row }
--           minPoints = the player's "required price days" (default DEFAULTS.pointsMed)
-- result = { level = "high"|"medium"|"low", factors = { {key, value, grade} }, capped = reason | nil, hide = reason | nil }
-- Rule (author decision 2026-12-08, docs/ux-settings-v2.md E): the level and cap are labels only. The one visibility
-- gate is hide = "few points": price days in the window < minPoints (equal passes). Provisional, wide spread and a
-- low score never hide a row. This never creates a price: no price still means no profit upstream.
local _, ns = ...
local R = ns.Rules

local C = {}
ns.Confidence = C

C.DEFAULTS = { pointsHigh = 7, pointsMed = 4, spreadHigh = 150, spreadMed = 300, seenHigh = 60, seenMed = 25,
    minScanDays = 3 }
C.LEVELS = { low = 1, medium = 2, high = 3 }

local function grade(value, high, med, lowerIsBetter)
    if value == nil then return nil end
    if lowerIsBetter then
        if value <= high then return 2 end
        if value <= med then return 1 end
        return 0
    end
    if value >= high then return 2 end
    if value >= med then return 1 end
    return 0
end

-- Highest price as a whole percent of the lowest (100 = flat); nil when either is unknown.
function C.SpreadPct(lo, hi)
    if not (R.Price(lo) and R.Price(hi)) or hi < lo then return nil end
    local m = R.Mul(hi, 100)
    return m and R.IDiv(m, lo) or nil
end

-- Percent of scan days on which the item had a price; nil while the scan record is too short to say.
function C.SeenPct(points, scanDays, minScanDays)
    if not (R.IsCopper(points) and R.IsCopper(scanDays)) or scanDays < (minScanDays or 3) then return nil end
    local m = R.Mul(points, 100)
    return m and math.min(100, R.IDiv(m, scanDays)) or nil
end

-- Window statistics of observations { {day, copper} } for the confidence input: the kept price days (days Rules.RobustTrend
-- did not drop as outliers) and their lowest and highest daily value. Rules computes them; this only reads them.
function C.Stats(obs, today, windowDays)
    local trend, a, b = R.RobustTrend(obs, today, windowDays, 1)
    local info = trend and a or b
    if type(info) ~= "table" then return 0 end
    return info.kept, info.lo, info.hi
end

function C.Rate(input)
    local T = C.DEFAULTS
    input = input or {}
    local points = input.points or 0
    local minPoints = input.minPoints or T.pointsMed
    local spread = C.SpreadPct(input.lo, input.hi)
    local seen = C.SeenPct(points, input.scanDays, T.minScanDays)
    local factors = {
        { key = "points", value = points, grade = grade(points, T.pointsHigh, T.pointsMed) },
        { key = "spread", value = spread, grade = grade(spread, T.spreadHigh, T.spreadMed, true) },
        { key = "seen", value = seen, grade = grade(seen, T.seenHigh, T.seenMed) },
    }
    local score, max = 0, 0
    for _, f in ipairs(factors) do
        if f.grade ~= nil then score, max = score + f.grade, max + 2 end
    end
    local level = "low"
    if max > 0 then
        local pct = R.IDiv(R.Mul(score, 100), max)
        level = pct >= 80 and "high" or pct >= 50 and "medium" or "low"
    end
    local capped
    local function cap(to, why)
        if C.LEVELS[to] < C.LEVELS[level] then level, capped = to, why
        elseif C.LEVELS[to] == C.LEVELS[level] then capped = capped or why end
    end
    local hide
    if input.provisional then cap("low", "provisional") end
    if points < minPoints then cap("low", "few points"); hide = "few points" end
    if points < T.pointsHigh and C.LEVELS[level] > C.LEVELS.medium then cap("medium", "few points") end
    if input.unknownSupply then cap("low", "unknown supply") end
    if input.unknownSpeed then cap("low", "unknown speed") end
    if factors[2].grade == 0 then cap("low", "wide spread") end
    if seen == nil then cap("medium", "unknown scans") end
    if input.worstCaseHouse then cap("medium", "unknown house") end
    return { level = level, factors = factors, capped = capped, hide = hide, points = points, spread = spread, seen = seen }
end
