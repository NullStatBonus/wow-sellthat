-- Compact daily price history (docs/guardrails.md G1.7). Pure Lua.
-- One string per item: "<first day, hex>:<copper, hex>,<copper, hex>,,..." with one cell per day from the first
-- day; an empty cell is a day without a price. A copper value that does not fit 31 bits is written "+<decimal>".
-- Decode also reads the older flat table { day, copper, day, copper, ... } and a list of { day =, copper = }, so
-- saved data from earlier builds and test fixtures keep working; the next Observe rewrites them compactly.
-- Nothing here computes money: the copper values go in and out unchanged.
local _, ns = ...
local P = {}
ns.Prices = P

local BIG = 2147483647
P.MAX_DAYS = 90 -- history kept per item
P.BUDGET = 1572864 -- byte budget for all stored price strings (1.5 MB), trimmed at the end of a sweep

local function cell(copper)
    if copper > BIG then return "+" .. string.format("%.0f", copper) end
    return string.format("%x", copper)
end

local function validPair(d, c)
    if ns.Rules then return ns.Rules.IsCopper(d) and ns.Rules.Price(c) ~= nil end
    return type(d) == "number" and d >= 0 and d < 9007199254740992 and d % 1 == 0
        and type(c) == "number" and c > 0 and c < 9007199254740992 and c % 1 == 0
end

-- Observations { { day, copper }, ... } oldest first, one per day. Unknown input gives an empty list.
function P.Decode(v)
    local out = {}
    if type(v) == "table" then
        local byDay = {}
        if type(v[1]) == "table" then
            for _, o in ipairs(v) do
                if type(o) == "table" and validPair(o.day, o.copper) then byDay[o.day] = o.copper end
            end
        else
            for i = 1, #v - 1, 2 do
                local d, c = v[i], v[i + 1]
                if validPair(d, c) then byDay[d] = c end
            end
        end
        for d, c in pairs(byDay) do out[#out + 1] = { day = d, copper = c } end
        table.sort(out, function(a, b) return a.day < b.day end)
        return out
    end
    if type(v) ~= "string" then return out end
    local colon = v:find(":", 1, true)
    if not colon or colon == 1 then return out end
    local day = tonumber(v:sub(1, colon - 1), 16)
    if not day then return out end
    local pos, len = colon + 1, #v
    while pos <= len + 1 do
        local comma = v:find(",", pos, true)
        local stop = comma and (comma - 1) or len
        if stop >= pos then
            local copper = v:byte(pos) == 43 and tonumber(v:sub(pos + 1, stop)) or tonumber(v:sub(pos, stop), 16)
            if copper and copper > 0 then out[#out + 1] = { day = day, copper = copper } end
        end
        day = day + 1
        if not comma then break end
        pos = comma + 1
    end
    return out
end

-- The string for observations sorted by day (one per day); nil for none.
function P.Encode(obs)
    if #obs == 0 then return nil end
    local firstDay
    local parts, day = {}, nil
    for _, o in ipairs(obs) do
        if validPair(o.day, o.copper) then
            if not firstDay then
                firstDay, day = o.day, o.day
                parts[1] = cell(o.copper)
                day = o.day + 1
            elseif o.day >= day then
                while day < o.day do parts[#parts + 1] = ""; day = day + 1 end
                parts[#parts + 1] = cell(o.copper)
                day = o.day + 1
            elseif o.day == day - 1 then
                parts[#parts] = cell(o.copper)
            end
        end
    end
    if not firstDay then return nil end
    return string.format("%x", firstDay) .. ":" .. table.concat(parts, ",")
end

-- The newest stored cell of a compact string as day, copper, read from its tail without decoding the rest. nil for
-- anything else (an older table format, no cell): the next write then rewrites it compactly.
function P.Last(v)
    if type(v) ~= "string" then return nil end
    local colon = v:find(":", 1, true)
    if not colon or colon == 1 then return nil end
    local first = tonumber(v:sub(1, colon - 1), 16)
    if not first then return nil end
    local commas, lastComma = 0, colon
    for i = colon + 1, #v do
        if v:byte(i) == 44 then
            commas = commas + 1
            lastComma = i
        end
    end
    if lastComma >= #v then return nil end
    local copper = v:byte(lastComma + 1) == 43 and tonumber(v:sub(lastComma + 2)) or tonumber(v:sub(lastComma + 1), 16)
    if not copper or copper <= 0 then return nil end
    return first + commas, copper
end

-- Adds one observation (a later one for the same day replaces it) and drops days older than keepDays before the
-- newest day. Returns the new stored value.
function P.Add(v, day, copper, keepDays)
    local obs = P.Decode(v)
    local n = #obs
    if n == 0 or obs[n].day < day then
        obs[n + 1] = { day = day, copper = copper }
    else
        local done = false
        for _, o in ipairs(obs) do if o.day == day then o.copper, done = copper, true end end
        if not done then
            obs[#obs + 1] = { day = day, copper = copper }
            table.sort(obs, function(a, b) return a.day < b.day end)
        end
    end
    local newest, first = obs[#obs].day, 1
    while obs[first] and obs[first].day < newest - keepDays do first = first + 1 end
    if first > 1 then
        local kept = {}
        for i = first, #obs do kept[#kept + 1] = obs[i] end
        obs = kept
    end
    return P.Encode(obs)
end

-- Total bytes of the stored price strings (one pass; Core keeps a running total after this).
function P.Bytes(prices)
    local n = 0
    for _, v in pairs(prices) do if type(v) == "string" then n = n + #v end end
    return n
end

-- Brings the stored strings under budget bytes (total = their current byte count) as a job run in steps of about n
-- items, so the caller can spread it over frames. Drops whole oldest days across all items first, never a day >=
-- protectFrom and never an item's newest price; then, if still over, items whose newest price is older than
-- protectFrom, oldest first. opts = { today, keepDays } adds the daily upkeep: history is aged against today (an item
-- with no price in keepDays days goes; older days are cut) and old table values are rewritten as strings and counted.
-- Every write re-reads the stored value and changes job.total by what it actually wrote. job:Step(n) returns true
-- when done; then job.total, job.cut (cells), job.dropped (items) and job.converted are final.
function P.TrimJob(prices, total, budget, protectFrom, opts)
    opts = opts or {}
    local job = { total = total, cut = 0, dropped = 0, converted = 0 }
    if total <= budget and not opts.today then job.Step = function() return true end; return job end
    local ids, pos, phase = {}, 1, 1
    for id in pairs(prices) do ids[#ids + 1] = id end
    local hist, stale, cutoff = {}, {}, nil
    local oldest = opts.today and opts.keepDays and opts.today - opts.keepDays

    local function set(id, v, new)
        job.total = job.total - (type(v) == "string" and #v or 0) + (new and #new or 0)
        prices[id] = new
    end

    -- daily upkeep of one item: legacy tables become strings, history is aged against today
    local function upkeep(id, v)
        if type(v) == "table" then
            local new = P.Encode(P.Decode(v))
            set(id, v, new)
            job.converted, v = job.converted + 1, new
        end
        if type(v) ~= "string" or not oldest then return v end
        local obs = P.Decode(v)
        if #obs == 0 then set(id, v, nil); return nil end
        if obs[#obs].day < oldest then set(id, v, nil); job.dropped = job.dropped + 1; return nil end
        if obs[1].day < oldest then
            local kept = {}
            for _, o in ipairs(obs) do if o.day >= oldest then kept[#kept + 1] = o else job.cut = job.cut + 1 end end
            local new = P.Encode(kept)
            set(id, v, new)
            return new
        end
        return v
    end

    local function hexLen(d) return #string.format("%x", d) end
    local function measure(id, v)
        local colon = v:find(":", 1, true)
        if not colon or colon == 1 then return end
        local day = tonumber(v:sub(1, colon - 1), 16)
        if not day then return end
        local cells, last = {}, nil
        local pos, len = colon + 1, #v
        while pos <= len + 1 do
            local comma = v:find(",", pos, true)
            local stop = comma and (comma - 1) or len
            local cLen = stop - pos + 1
            if cLen > 0 then
                cells[#cells + 1] = { day, cLen }
                last = day
            end
            day = day + 1
            if not comma then break end
            pos = comma + 1
        end
        if not last then return end
        if last < protectFrom then stale[#stale + 1] = { id = id, newest = last } end
        for i = 1, #cells - 1 do
            local d1, len1 = cells[i][1], cells[i][2]
            if d1 < protectFrom then
                local d2 = cells[i + 1][1]
                local freed = len1 + (d2 - d1) + (hexLen(d1) - hexLen(d2))
                hist[d1] = (hist[d1] or 0) + freed
            end
        end
    end
    local function rewrite(id, v)
        local obs = P.Decode(v)
        if #obs > 0 and obs[1].day < cutoff then
            local kept = {}
            for i, o in ipairs(obs) do
                if o.day >= cutoff or i == #obs then kept[#kept + 1] = o else job.cut = job.cut + 1 end
            end
            set(id, v, P.Encode(kept))
        end
    end
    local function newest(v)
        local obs = P.Decode(v)
        return obs[#obs] and obs[#obs].day
    end

    function job.Step(_, n)
        if phase == 1 or phase == 2 then
            local last = math.min(pos + n - 1, #ids)
            for k = pos, last do
                local v = prices[ids[k]]
                if phase == 1 then
                    v = upkeep(ids[k], v)
                    if type(v) == "string" then measure(ids[k], v) end
                elseif cutoff and type(v) == "string" then
                    rewrite(ids[k], v)
                end
            end
            pos = last + 1
            if pos > #ids then
                if phase == 1 then
                    if job.total <= budget then phase = 4; return true end
                    local days, saved = {}, 0
                    for d in pairs(hist) do days[#days + 1] = d end
                    table.sort(days)
                    for _, d in ipairs(days) do
                        cutoff, saved = d + 1, saved + hist[d]
                        if job.total - saved <= budget then break end
                    end
                    table.sort(stale, function(a, b) return a.newest < b.newest end)
                end
                phase, pos = phase + 1, 1
            end
            return false
        end
        if phase == 3 then
            -- eviction, n candidates per step; each is checked again against what is stored now
            local last = math.min(pos + n - 1, #stale)
            for k = pos, last do
                if job.total <= budget then break end
                local st = stale[k]
                local v = prices[st.id]
                local day = type(v) == "string" and newest(v)
                if day and day < protectFrom then
                    set(st.id, v, nil)
                    job.dropped = job.dropped + 1
                end
            end
            pos = last + 1
            if pos <= #stale and job.total > budget then return false end
            phase = 4
        end
        return true
    end
    return job
end

-- The whole trim in one call (tests, small data): returns the new total, days cut and items dropped.
function P.Trim(prices, total, budget, protectFrom, opts)
    local job = P.TrimJob(prices, total, budget, protectFrom, opts)
    while not job:Step(1000000) do end
    return job.total, job.cut, job.dropped, job.converted
end
