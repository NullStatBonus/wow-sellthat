-- The finance view's numbers, from the money store (Model/Money.lua) and the ledger. Pure Lua; reads daily totals
-- only (no replay of raw events), so it is cheap enough to run when the view is shown or its data changes.
-- Only addition and subtraction of recorded copper.
local _, ns = ...
local M = ns.Money
local Fin = { MAX_POINTS = 120 }
ns.Finance = Fin

Fin.RANGES = { "today", "d7", "d30", "d90", "all" }
local SPAN = { today = 0, d7 = 6, d30 = 29, d90 = 89 }

-- Characters recorded on a realm, sorted by name: { key, ... }.
function Fin.Keys(store, realm)
    local out = {}
    for key, c in pairs(store.chars or {}) do
        if realm == nil or c.realm == realm then out[#out + 1] = key end
    end
    table.sort(out, function(a, b) return tostring(store.chars[a].name) < tostring(store.chars[b].name) end)
    return out
end

-- First recorded day over some characters, or nil.
function Fin.FirstDay(store, keys)
    local first
    for _, key in ipairs(keys) do
        for day in pairs(store.chars[key].days) do if not first or day < first then first = day end end
    end
    return first
end

-- The inclusive day range of a range key ending today. "all" starts at the first record (or today).
function Fin.Window(range, today, firstDay)
    if SPAN[range] then return today - SPAN[range], today end
    return firstDay or today, today
end

local function sortedDays(c)
    local list = {}
    for day in pairs(c.days) do list[#list + 1] = day end
    table.sort(list)
    return list
end

-- A day record with a change the game never showed (u, a gap seen at a balance read) breaks the chart there, even
-- between adjacent days. Days moved from an earlier build (m) carry observed closes and do not break.
local function unrecorded(d) return d and not d.m and d.u ~= 0 end

-- Daily balances: a point on each day in [from, to] with a record from at least one character; its value adds
-- each character's latest close on or before that day (carried, "last known"). A character before its first
-- record is left out. points = { { day, value, joined, gapFrom, gapTo, chars = { { key, value, day, carried } } } }.
-- joined = false when any included character recorded an unobserved change that day: the line breaks there, and the
-- break covers that character's days without a record before it (gapFrom..gapTo).
function Fin.Balances(store, keys, from, to)
    local lists, pos = {}, {}
    for i, key in ipairs(keys) do lists[i], pos[i] = sortedDays(store.chars[key]), 0 end
    local points = {}
    local dayset = {}
    for i in ipairs(keys) do for _, d in ipairs(lists[i]) do if d >= from and d <= to then dayset[d] = true end end end
    local days = {}
    for d in pairs(dayset) do days[#days + 1] = d end
    table.sort(days)
    for _, day in ipairs(days) do
        local p = { day = day, value = 0, chars = {} }
        for i, key in ipairs(keys) do
            local list = lists[i]
            while list[pos[i] + 1] and list[pos[i] + 1] <= day do pos[i] = pos[i] + 1 end
            local last = list[pos[i]]
            if last then
                local rec = store.chars[key].days[last]
                local v = rec.c
                p.value = p.value + v
                p.chars[#p.chars + 1] = { key = key, value = v, day = last, carried = last ~= day }
                if last == day and unrecorded(rec) then
                    local before = list[pos[i] - 1]
                    local gf = before and before + 1 or day
                    if p.joined == nil or gf < p.gapFrom then p.gapFrom = gf end
                    p.joined, p.gapTo = false, day
                end
            end
        end
        points[#points + 1] = p
    end
    return points
end

-- Money by source over [from, to]: rows in display order { source, received, paid, net, days } (days: how many
-- covered days had movement), the totals, the unobserved change (gaps) and the first covered day.
function Fin.Sources(store, keys, from, to)
    local by, total = {}, { received = 0, paid = 0, net = 0 }
    for _, src in ipairs(M.SOURCES) do by[src] = { source = src, received = 0, paid = 0, net = 0, days = 0 } end
    local gap, first, counted = 0, nil, {}
    for _, key in ipairs(keys) do
        for day, d in pairs(store.chars[key].days) do
            if day >= from and day <= to then
                if not first or day < first then first = day end
                gap = gap + d.u
                -- one day with movement per source and day, whatever the direction or the character
                local function once(r) counted[r] = counted[r] or {}; if not counted[r][day] then counted[r][day] = true; r.days = r.days + 1 end end
                for src, v in pairs(d.i) do if v > 0 then local r = by[src] or by.other; r.received = r.received + v; once(r) end end
                for src, v in pairs(d.p) do if v > 0 then local r = by[src] or by.other; r.paid = r.paid + v; once(r) end end
            end
        end
    end
    local rows = {}
    for _, src in ipairs(M.SOURCES) do
        local r = by[src]
        r.net = r.received - r.paid
        total.received, total.paid, total.net = total.received + r.received, total.paid + r.paid, total.net + r.net
        rows[#rows + 1] = r
    end
    return { rows = rows, total = total, gap = gap, first = first }
end

-- Recorded flows only. No purchase matching or inference from purse differences.
local channel = { vendorSale = "vendor", vendorBuy = "vendor", repair = "vendor",
    ahSale = "ah", ahBuy = "ah", ahFee = "ah" }

function Fin.CashFlow(store, keys, from, to)
    local function totals() return { received = 0, paid = 0, net = 0 } end
    local function record(sum, incoming, outgoing)
        sum.received = sum.received + incoming
        sum.paid = sum.paid + outgoing
        sum.net = sum.received - sum.paid
    end
    local flow = { vendor = totals(), ah = totals(), both = totals(), days = {} }
    local byDay = {}
    for _, key in ipairs(keys) do
        for day, d in pairs(store.chars[key].days) do
            if day >= from and day <= to then
                local row = byDay[day]
                if not row then
                    row = { day = day, vendor = totals(), ah = totals(), both = totals() }
                    byDay[day] = row
                    flow.days[#flow.days + 1] = row
                end
                if unrecorded(d) then row.gap = true end
                for src, group in pairs(channel) do
                    local i, p = d.i[src] or 0, d.p[src] or 0
                    record(row[group], i, p)
                    record(flow[group], i, p)
                end
            end
        end
    end
    table.sort(flow.days, function(a, b) return a.day < b.day end)
    for _, row in ipairs(flow.days) do
        record(row.both, row.vendor.received + row.ah.received, row.vendor.paid + row.ah.paid)
        record(flow.both, row.both.received, row.both.paid)
    end
    return flow
end

function Fin.Channel(source) return channel[source] end

-- A source's daily signed net over [from, to], on days with a record: { { day, value } }.
function Fin.SourceSeries(store, keys, source, from, to)
    local by, broken = {}, {}
    for _, key in ipairs(keys) do
        for day, d in pairs(store.chars[key].days) do
            if day >= from and day <= to then
                by[day] = (by[day] or 0) + (d.i[source] or 0) - (d.p[source] or 0)
                if unrecorded(d) then broken[day] = true end
            end
        end
    end
    local out = {}
    for day, v in pairs(by) do
        out[#out + 1] = { day = day, value = v }
    end
    table.sort(out, function(a, b) return a.day < b.day end)
    for i, p in ipairs(out) do
        if broken[p.day] then
            local gf = out[i - 1] and (out[i - 1].day + 1) or p.day
            p.joined, p.gapFrom, p.gapTo = false, gf, p.day
        end
    end
    return out
end

-- At most max points (G1.6): the series is cut into time buckets; each bucket keeps its lowest and highest point
-- in time order, and the first and last points always stay. Values are never changed.
function Fin.Downsample(points, max)
    max = max or Fin.MAX_POINTS
    if #points <= max then return points end
    local buckets = math.floor((max - 2) / 2)
    local first, last = points[1], points[#points]
    local out = { first }
    local index = {}
    for i, p in ipairs(points) do index[p] = i end
    local inner = #points - 2
    for b = 0, buckets - 1 do
        local lo = 2 + math.floor(b * inner / buckets)
        local hi = 1 + math.floor((b + 1) * inner / buckets)
        local minP, maxP
        for i = lo, hi do
            local p = points[i]
            if not minP or p.value < minP.value then minP = p end
            if not maxP or p.value > maxP.value then maxP = p end
        end
        if minP then
            if minP == maxP then out[#out + 1] = minP
            elseif minP.day < maxP.day then out[#out + 1] = minP; out[#out + 1] = maxP
            else out[#out + 1] = maxP; out[#out + 1] = minP end
        end
    end
    out[#out + 1] = last
    -- a dropped point must not hide a gap: each kept point says whether its original neighbours up to the previous
    -- kept point were all consecutive days, and the first missing range if not
    local orig = {}
    for k, p in ipairs(out) do orig[k] = p end
    for k = 2, #out do
        local p, joined, from, to = orig[k], true, nil, nil
        for i = index[orig[k - 1]] + 1, index[p] do
            local q = points[i]
            local d = q.day - points[i - 1].day
            if (d ~= 1 or q.joined == false) and joined then
                joined, from, to = false, q.gapFrom or points[i - 1].day + 1, q.gapTo or q.day - 1
            end
        end
        local copy = {}
        for key, v in pairs(p) do copy[key] = v end
        copy.joined, copy.gapFrom, copy.gapTo = joined, from, to
        out[k] = copy
    end
    return out
end

-- Flip results for some characters and finish days (Ledger:Summary with a filter).
function Fin.Flips(ledger, keys, from, to)
    local owners = {}
    for _, k in ipairs(keys) do owners[k] = true end
    return ledger:Summary({ owners = owners, from = from, to = to })
end

-- The finished flip postings behind that summary, for the selectable ledger rows.
function Fin.Postings(ledger, keys, from, to)
    local owners = {}
    for _, k in ipairs(keys) do owners[k] = true end
    return ledger:Finished({ owners = owners, from = from, to = to })
end

-- Match the detail period and owner filter. Legacy and mixed lots remain unattributed.
function Fin.Trading(postings, lots, owners, today)
    local strategies, ages = {}, {}
    for _, p in ipairs(postings.done) do
        local key = p.route == "vendor" and "vendor" or p.strategy or "unknown"
        local t = strategies[key] or { count = 0, projected = 0, realized = 0 }
        t.count = t.count + 1
        t.projected, t.realized = t.projected + p.projected, t.realized + p.realized
        strategies[key] = t
    end
    for _, lot in ipairs(lots) do
        if owners[lot.owner] and lot.qty > 0 then
            local day = lot.time and ns.Rules.Day(lot.time)
            local age = day and day <= today and today - day
            local key = not age and "unknown" or age >= 30 and 30 or age >= 14 and 14 or age >= 7 and 7 or 0
            local t = ages[key] or { qty = 0, cost = 0 }
            local cost = ns.Rules.Mul(lot.unit, lot.qty)
            t.qty = t.qty + lot.qty
            t.cost = cost and t.cost and ns.Rules.IsCopper(t.cost + cost) and (t.cost + cost) or nil
            ages[key] = t
        end
    end
    return { strategies = strategies, ages = ages }
end

-- Per-item realized performance (top performers and capital traps) for some characters and finish days.
function Fin.Performance(ledger, keys, from, to)
    if not (ledger and ledger.ItemPerformance) then return { items = {}, winners = {}, traps = {} } end
    local owners = {}
    for _, k in ipairs(keys) do owners[k] = true end
    return ledger:ItemPerformance({ owners = owners, from = from, to = to })
end
