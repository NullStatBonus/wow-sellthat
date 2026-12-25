-- Pure-Lua cross-character inventory & realm net worth model (ST-023).
-- Records bounded per-character snapshots of bags, bank, mailbox, and active auctions in SellThatDB.inventory.
-- All money arithmetic delegates to ns.Rules (never multiplies or divides money directly).
local _, ns = ...
local R = ns.Rules
local Inv = { MAX_ITEMS = 500 }
ns.Inventory = Inv

local BUCKETS = { bags = true, bank = true, mail = true, ah = true }

function Inv.Ensure(store)
    store = type(store) == "table" and store or {}
    store.chars = type(store.chars) == "table" and store.chars or {}
    return store
end

-- Records one bucket ("bags" | "bank" | "mail" | "ah") for a character: counts = { [itemID] = qty }.
-- Drops zero/invalid entries and bounds the bucket to Inv.MAX_ITEMS entries (keeping largest stacks).
function Inv.SetBucket(store, charKey, realm, name, bucket, counts, now)
    if type(charKey) ~= "string" or charKey == "" or not BUCKETS[bucket] then return end
    store = Inv.Ensure(store)
    local c = store.chars[charKey]
    if not c then
        c = { realm = realm, name = name or charKey, bags = {}, bank = {}, mail = {}, ah = {}, updatedAt = now }
        store.chars[charKey] = c
    else
        if realm then c.realm = realm end
        if name then c.name = name end
        if now then c.updatedAt = now end
    end
    local clean, list = {}, {}
    for id, qty in pairs(type(counts) == "table" and counts or {}) do
        if R.IsCopper(id) and id > 0 and R.IsCopper(qty) and qty > 0 then
            list[#list + 1] = { id = id, qty = qty }
        end
    end
    if #list > Inv.MAX_ITEMS then
        table.sort(list, function(a, b)
            if a.qty ~= b.qty then return a.qty > b.qty end
            return a.id < b.id
        end)
    end
    for i = 1, math.min(#list, Inv.MAX_ITEMS) do
        clean[list[i].id] = list[i].qty
    end
    c[bucket] = clean
end

-- Total units of itemID held across all characters on `realm` (nil = all realms).
-- If `excludeChar` is set, omits that character (e.g. to check how many units your alts hold).
-- Returns totalQty, breakdown ({ { charKey, name, bags, bank, mail, ah, total }, ... }).
function Inv.TotalHeld(store, realm, itemID, excludeChar)
    if type(store) ~= "table" or type(store.chars) ~= "table" or type(itemID) ~= "number" then return 0, {} end
    local total, byChar = 0, {}
    for key, c in pairs(store.chars) do
        if (realm == nil or c.realm == realm) and key ~= excludeChar then
            local b = (c.bags and c.bags[itemID]) or 0
            local k = (c.bank and c.bank[itemID]) or 0
            local m = (c.mail and c.mail[itemID]) or 0
            local a = (c.ah and c.ah[itemID]) or 0
            local sum = b + k + m + a
            if sum > 0 then
                total = total + sum
                byChar[#byChar + 1] = { charKey = key, name = c.name or key, bags = b, bank = k, mail = m, ah = a, total = sum }
            end
        end
    end
    table.sort(byChar, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        return tostring(x.charKey) < tostring(y.charKey)
    end)
    return total, byChar
end

-- Remaining units a Buy plan can purchase without exceeding `capQty` across the realm.
function Inv.RemainingCap(heldQty, capQty)
    if type(capQty) ~= "number" or capQty <= 0 then return 0 end
    local h = type(heldQty) == "number" and heldQty > 0 and heldQty or 0
    return math.max(0, capQty - h)
end

-- Conservative Realm Net Worth: Liquid Gold + Active AH Value + Inventory Value (bags + bank + mail).
-- `priceFn(itemID)` returns conservative unit price in copper (or nil when unknown; unknown items are never invented
-- and are counted in `unpricedUnits`).
function Inv.RealmNetWorth(store, realm, liquidCopper, priceFn)
    local liquid = R.IsCopper(liquidCopper) and liquidCopper or nil
    local ahValue, invValue, ahUnits, invUnits, unpricedUnits, chars = 0, 0, 0, 0, 0, 0
    local unitCache, seen = {}, {}
    local function unitOf(id)
        if not seen[id] then
            seen[id] = true
            unitCache[id] = type(priceFn) == "function" and priceFn(id) or nil
        end
        return unitCache[id]
    end
    local function addBucket(tbl, isAH)
        if type(tbl) ~= "table" then return end
        for id, qty in pairs(tbl) do
            if R.IsCopper(qty) and qty > 0 then
                if isAH then ahUnits = ahUnits + qty else invUnits = invUnits + qty end
                local unit = unitOf(id)
                local val = (R.IsCopper(unit) and unit > 0) and R.Mul(unit, qty) or nil
                if val then
                    if isAH then ahValue = ahValue + val else invValue = invValue + val end
                else
                    unpricedUnits = unpricedUnits + qty
                end
            end
        end
    end
    if type(store) == "table" and type(store.chars) == "table" then
        for _, c in pairs(store.chars) do
            if realm == nil or c.realm == realm then
                chars = chars + 1
                addBucket(c.ah, true)
                addBucket(c.bags, false)
                addBucket(c.bank, false)
                addBucket(c.mail, false)
            end
        end
    end
    local total = (liquid ~= nil and R.IsCopper(liquid + ahValue + invValue)) and (liquid + ahValue + invValue) or nil
    return {
        liquid = liquid,
        ahValue = ahValue,
        invValue = invValue,
        total = total,
        ahUnits = ahUnits,
        invUnits = invUnits,
        unpricedUnits = unpricedUnits,
        chars = chars,
    }
end
