-- Plot geometry for the sparkline and the gold graph (G1.6): values to positions in a box, nothing drawn here.
-- Pure Lua. Points keep their day; a missing day breaks the line (a segment joins only consecutive days).
local _, ns = ...
local Plot = { SPARK_MAX = 30 }
ns.Plot = Plot

-- Two neighbouring points join only when no day is missing between them. Downsampled points carry joined = true/false
-- (set from the full series by Finance.Downsample). A carried "last known" value is never a point.
function Plot.Joined(prev, p)
    if p.joined ~= nil then return p.joined end
    return p.day - prev.day == 1
end

-- The series cut into runs of joined points: { { first, last }, ... } (indexes). A missing day starts a new run.
function Plot.Runs(points)
    local runs = {}
    for i, p in ipairs(points) do
        if i > 1 and Plot.Joined(points[i - 1], p) then runs[#runs].last = i
        else runs[#runs + 1] = { first = i, last = i } end
    end
    return runs
end

-- points = { { day, value } } sorted by day. Returns { dots = { {x, y, day, value} }, segments = { {i, j} },
-- gaps = { { i, j, from, to, x0, x1 } } (the missing days from..to between dots i and j), lo, hi } in a w x h box (y up). A flat series is drawn at mid height. zero = true puts 0 inside the scale.
-- opts (optional): { trend = copper, zoneBp = 7000 or 8500, zoneCopper = copper, zoneKind = "buy" or "hold" } adds reference Y coordinates
-- for the visual price-zone chart without changing point geometry.
function Plot.Layout(points, w, h, zero, opts)
    local out = { dots = {}, segments = {}, gaps = {} }
    if #points == 0 then return out end
    local lo, hi = points[1].value, points[1].value
    for _, p in ipairs(points) do
        if p.value < lo then lo = p.value end
        if p.value > hi then hi = p.value end
    end
    out.observedLow, out.observedHigh = lo, hi
    local trend = opts and opts.trend
    local zoneVal = opts and (opts.zoneCopper
        or (trend and opts.zoneBp and ns.Rules and ns.Rules.Share(trend, opts.zoneBp))) or nil
    out.guides = { reference=trend, zone=zoneVal, color=opts and opts.zoneKind=="buy" and {.29,.87,.50} or {.91,.71,.36} }
    if trend then
        if trend < lo then lo = trend end
        if trend > hi then hi = trend end
    end
    if zoneVal then
        if zoneVal < lo then lo = zoneVal end
        if zoneVal > hi then hi = zoneVal end
    end
    if zero then
        if lo > 0 then lo = 0 end
        if hi < 0 then hi = 0 end
    end
    out.lo, out.hi = lo, hi
    local d0, d1 = points[1].day, points[#points].day
    for i, p in ipairs(points) do
        local x = d1 > d0 and (p.day - d0) * w / (d1 - d0) or w / 2
        local y = hi > lo and (p.value - lo) * h / (hi - lo) or h / 2
        out.dots[i] = { x = x, y = y, day = p.day, value = p.value, point = p }
        if i > 1 then
            local prev = points[i - 1]
            if Plot.Joined(prev, p) then
                out.segments[#out.segments + 1] = { i - 1, i }
            else
                out.gaps[#out.gaps + 1] = { i = i - 1, j = i, from = p.gapFrom or prev.day + 1, to = p.gapTo or p.day - 1,
                    x0 = out.dots[i - 1].x, x1 = x }
            end
        end
    end
    if zero and hi > lo then out.zeroY = (0 - lo) * h / (hi - lo) end
    if trend then out.trendY = hi > lo and (trend - lo) * h / (hi - lo) or h / 2 end
    if zoneVal then
        out.zoneY = hi > lo and (zoneVal - lo) * h / (hi - lo) or 0
        out.zoneKind = opts.zoneKind
    end
    return out
end

-- The sparkline input: the last windowDays daily observations (downsampled to at most SPARK_MAX, G1.6) of obs { {day, copper} }.
function Plot.Spark(obs, today, windowDays)
    local out = {}
    if type(today) ~= "number" then return out end
    local list = (ns.Rules and ns.Rules.DailyValues) and ns.Rules.DailyValues(obs) or (obs or {})
    local span = windowDays or 14
    local from = today - span + 1
    for _, o in ipairs(list) do
        if o.day >= from and o.day <= today then out[#out + 1] = { day = o.day, value = o.copper } end
    end
    if #out > Plot.SPARK_MAX then
        if ns.Finance and ns.Finance.Downsample then
            return ns.Finance.Downsample(out, Plot.SPARK_MAX)
        end
        local trimmed = {}
        for i = #out - Plot.SPARK_MAX + 1, #out do trimmed[#trimmed + 1] = out[i] end
        return trimmed
    end
    return out
end
