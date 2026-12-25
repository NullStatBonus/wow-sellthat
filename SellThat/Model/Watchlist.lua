-- Pure-Lua pinned niche watchlist (5-10 familiar items, capped at 20).
-- No game globals; operates on plain saved-variables map { [itemID] = true }.
local _, ns = ...
local WL = {}
ns.Watchlist = WL

WL.MAX = 20
WL.HOT_MAX = 30

local function validID(id)
    return type(id) == "number" and id >= 1 and id == math.floor(id)
end

function WL.Has(list, itemID)
    return type(list) == "table" and validID(itemID) and list[itemID] == true or false
end

function WL.Count(list)
    if type(list) ~= "table" then return 0 end
    local n = 0
    for k, v in pairs(list) do
        if v == true and validID(k) then n = n + 1 end
    end
    return n
end

function WL.Add(list, itemID)
    if type(list) ~= "table" or not validID(itemID) then return false, "bad item" end
    if list[itemID] == true then return false, "already pinned" end
    if WL.Count(list) >= WL.MAX then return false, "watchlist full" end
    list[itemID] = true
    return true
end

function WL.Remove(list, itemID)
    if type(list) ~= "table" or not validID(itemID) or list[itemID] ~= true then return false end
    list[itemID] = nil
    return true
end

-- Toggles itemID in list. Returns pinned (bool), reason|nil.
function WL.Toggle(list, itemID)
    if WL.Has(list, itemID) then
        WL.Remove(list, itemID)
        return false
    end
    local ok, why = WL.Add(list, itemID)
    if not ok then return false, why end
    return true
end

-- Sorted list of pinned itemIDs.
function WL.List(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for k, v in pairs(list) do
        if v == true and validID(k) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end

local function collectIDs(src)
    local out = {}
    if type(src) ~= "table" then return out end
    if #src > 0 and type(src[1]) ~= "boolean" then
        for i = 1, #src do
            local v = src[i]
            local id = type(v) == "table" and v.itemID or v
            if validID(id) then out[#out + 1] = id end
        end
        return out
    end
    for k, v in pairs(src) do
        if v and validID(k) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end

-- Dynamic Top-N Hot Watchlist (ST-009): player-pinned favorites first, then due checks and owned flip inventory,
-- then highest RoC/day (falling back to profit) flip candidates, deduplicated and capped at limit (default 30).
-- Returns ids (ordered array of itemIDs), sources (map itemID -> "pinned"|"followup"|"owned"|"hot").
function WL.HotList(opts)
    opts = type(opts) == "table" and opts or {}
    local limit = (type(opts.limit) == "number" and opts.limit >= 1) and math.floor(opts.limit) or WL.HOT_MAX
    local ignored = type(opts.ignored) == "table" and opts.ignored or {}
    local ids, seen, sources = {}, {}, {}

    local function push(id, source, allowIgnored)
        if #ids >= limit then return false end
        if not validID(id) or seen[id] then return false end
        if not allowIgnored and ignored[id] then return false end
        seen[id] = true
        sources[id] = source
        ids[#ids + 1] = id
        return true
    end

    -- 1. Player-pinned favorites
    for _, id in ipairs(collectIDs(opts.pinned)) do
        push(id, "pinned", true)
    end

    for _, id in ipairs(opts.due or {}) do push(id, "followup", false) end

    -- 2. Owned flip inventory (active FIFO lots / owned AH postings)
    for _, id in ipairs(collectIDs(opts.owned)) do
        push(id, "owned", false)
    end

    -- 3. Highest RoC/day flip candidates (fallback to profit, then itemID)
    if #ids < limit and type(opts.flips) == "table" and #opts.flips > 0 then
        local ranked = {}
        for _, r in ipairs(opts.flips) do
            if type(r) == "table" and validID(r.itemID) and not seen[r.itemID] and not ignored[r.itemID] then
                if r.qualifies ~= false and r.shown ~= false then
                    ranked[#ranked + 1] = r
                end
            end
        end
        table.sort(ranked, function(a, b)
            local ra = a.rocDayBp or a.rocPerDayBp or -1
            local rb = b.rocDayBp or b.rocPerDayBp or -1
            if ra ~= rb then return ra > rb end
            local pa = type(a.profit) == "number" and a.profit or 0
            local pb = type(b.profit) == "number" and b.profit or 0
            if pa ~= pb then return pa > pb end
            return a.itemID < b.itemID
        end)
        for _, r in ipairs(ranked) do
            if #ids >= limit then break end
            push(r.itemID, "hot", false)
        end
    end

    return ids, sources
end

-- Walk both lists in order, keeping a separate cursor so a long vendor list
-- cannot crowd out pins or hold the next batch at the same starting point.
function WL.Rotate(vendors, hot, cursor, limit)
    local ids, seen = {}, {}
    local function take(pool, key, stop)
        local pos = cursor[key] or 0
        for _ = 1, #pool do
            if #ids >= stop then break end
            pos = pos % #pool + 1
            local id = pool[pos]
            if not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
        cursor[key] = pos
    end
    take(vendors, "vendor", math.ceil(limit / 2))
    take(hot, "hot", limit)
    take(vendors, "vendor", limit)
    return ids
end
