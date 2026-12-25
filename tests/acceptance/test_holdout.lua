-- Holdout checks the prototype builders never saw. Same loading as test_contract.lua. Each check is
-- independent and reported as "pass"/"FAIL" so one failure does not hide the rest.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local ns = {}
H.load("Model/Rules.lua", ns); H.load("Model/Engine.lua", ns); H.load("Model/Ledger.lua", ns)
local E, Ledger = ns.Engine, ns.Ledger
local T = 20429
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
local function series(prices, lastDay)
    local out = {}
    for i, p in ipairs(prices) do out[#out + 1] = { day = (lastDay or T) - (#prices - i), copper = p } end
    return out
end
local function find(rows, id, kind) for _, r in ipairs(rows or {}) do if r.itemID == id and r.kind == kind then return r end end end
local function opp(snap, st) local ok, r = pcall(E.Opportunities, snap, st or S); return ok and r or nil end
local fails, n = {}, 0
local function check(name, fn)
    n = n + 1
    local ok, res = pcall(fn)
    if not ok or res ~= true then fails[#fails + 1] = name .. (ok and "" or (": " .. tostring(res))) end
end
local function none(r) return r == nil or (r.qualifies ~= true and r.profit == nil) end

check("H1 neutral house takes 15%", function()
    local r = find(opp({ today = T, house = "neutral", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = series({ 20000, 20000, 20000 }) } }), 1, "sell")
    return r ~= nil and r.profit == 17000 and r.worstCaseHouse ~= true
end)
check("H2 prices outside the window are ignored", function()
    local obs = series({ 90000, 90000, 90000 }, T - 20)
    for _, o in ipairs(series({ 10000, 10000, 10000 })) do obs[#obs + 1] = o end
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = obs } }), 1, "sell")
    return r ~= nil and r.profit == 9500
end)
check("H3 same-day later observation wins", function()
    local obs = { { day = T, copper = 50000 }, { day = T, copper = 20000 } }
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = obs } }), 1, "sell")
    return r ~= nil and r.profit == 19000 and r.provisional == true
end)
check("H4 no flip without a real trend", function()
    local r = find(opp({ today = T, house = "faction", bags = {}, prices = { [8] = series({ 1000 }) }, scan = { [8] = { available = 50 } }, vendor = { [8] = 1 } }), 8, "flip")
    return none(r)
end)
check("H5 no price, no number", function()
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 5 } }, prices = {} }), 1, "sell")
    return none(r)
end)
check("H6 a loss never qualifies even at 0 thresholds", function()
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 990 } }, prices = { [1] = series({ 1000, 1000, 1000 }) } },
        { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }), 1, "sell")
    return r == nil or r.qualifies == false
end)
check("H7 1 copper qualifies at 0 thresholds", function()
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = series({ 2, 2, 2 }) } },
        { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }), 1, "sell")
    return r ~= nil and r.profit == 1 and r.qualifies == true
end)
check("H8 a raised minimum profit filters", function()
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 5, vendorUnit = 100 } }, prices = { [1] = series({ 10000, 10000, 10000 }) } },
        { minProfit = 47001, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }), 1, "sell")
    return r == nil or r.qualifies == false
end)
check("H9 settings from the player are honoured (maxAgeDays 3)", function()
    local r = find(opp({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = series({ 20000, 20000, 20000 }, T - 3) } },
        { minProfit = 0, minMarginBp = 3000, maxAgeDays = 3, windowDays = 14, minPoints = 3 }), 1, "sell")
    return r ~= nil and r.profit == 19000
end)
check("H10 the snapshot is not modified", function()
    local snap = { today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 0 } }, prices = { [1] = series({ 3, 1, 2 }) } }
    opp(snap)
    return snap.prices[1][1].copper == 3 and snap.prices[1][3].copper == 2 and #snap.bags == 1
end)

local function post(L, name, buyout, extra)
    local a = { itemID = 1, itemName = name, qty = 1, buyout = buyout, basisUnit = 100, deposit = 50, house = "faction", time = 1 }
    for k, v in pairs(extra or {}) do a[k] = v end
    if extra and extra.noHouse then a.house = nil; a.noHouse = nil end
    return L:Post(a)
end
check("L6 different buyout does not match", function()
    local L = Ledger.New({}); post(L, "A", 1000)
    local m = L:Sale({ mailKey = "x", itemName = "A", bid = 900, buyout = 900, consignment = 45, time = 2 })
    return m == nil and L:Summary().matched == 0 and L:Summary().unmatched.count == 1
end)
check("L7 quantity mismatch does not match", function()
    local L = Ledger.New({}); post(L, "A", 1000, { qty = 5 })
    local m = L:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 50, qty = 4, time = 2 })
    return m == nil and L:Summary().open == 1
end)
check("L8 expiring twice loses the deposit once", function()
    local L = Ledger.New({}); local id = post(L, "A", 1000)
    L:Expire(id); L:Expire(id)
    return L:Summary().realized == -50 and L:Summary().matched == 1
end)
check("L9 a sold posting cannot then expire", function()
    local L = Ledger.New({}); local id = post(L, "A", 1000)
    L:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 50, time = 2 })
    L:Expire(id)
    return L:Summary().realized == 850 and L:Summary().matched == 1
end)
check("L10 an expired posting does not absorb a later sale", function()
    local L = Ledger.New({}); local id = post(L, "A", 1000)
    L:Expire(id)
    local m = L:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 50, time = 2 })
    return m == nil and L:Summary().realized == -50 and L:Summary().unmatched.count == 1
end)
check("L11 the store survives a reload", function()
    local store = {}
    local L = Ledger.New(store); post(L, "A", 1000)
    L:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 50, time = 2 })
    local L2 = Ledger.New(store)
    L2:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 50, time = 3 })
    local s = L2:Summary()
    return s.matched == 1 and s.realized == 850 and s.projected == 850
end)
check("L12 neutral posting projects the 15% cut", function()
    local L = Ledger.New({}); post(L, "A", 1000, { house = "neutral" })
    L:Sale({ mailKey = "x", itemName = "A", bid = 1000, buyout = 1000, consignment = 150, time = 2 })
    local s = L:Summary()
    return s.projected == 750 and s.realized == 750
end)
check("L13 unknown house projects the worst case", function()
    local L = Ledger.New({}); post(L, "A", 1000, { noHouse = true })
    L:Expire(1)
    return L:Summary().projected == 750
end)
check("L14 a store from a saved-variables file (string keys) loads", function()
    local store = {}
    local L = Ledger.New(store); post(L, "A", 1000)
    -- Saved variables round-trip through the game's serializer: tables come back as plain tables.
    local function copy(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = copy(v) end return o end
    local L2 = Ledger.New(copy(store))
    return L2:Summary().open == 1
end)

for _, f in ipairs(fails) do print("FAIL " .. f) end
print(("holdout %d/%d"):format(n - #fails, n))
os.exit(#fails == 0 and 0 or 1)
