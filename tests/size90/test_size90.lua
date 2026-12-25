-- Saved-variables size gate for 90-day history (docs/guardrails.md G1.7): 90 days of prices for 8,000 items, then a
-- sweep, stay under 2 MB as written to disk, and the newest windowDays + maxAgeDays days remain for every item.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local fixture = assert(loadfile(here .. "/../fixtures/auctionator.lua"))()
local FIRST, COUNT, LIMIT, DAYS = 20001, 8000, 2 * 1024 * 1024, 90

-- Size of a Lua value written as saved variables (keys, values and punctuation), in bytes.
local function size(v, seen)
    seen = seen or {}
    if type(v) == "string" then return #v + 2 end
    if type(v) ~= "table" then return #tostring(v) end
    if seen[v] then return 0 end
    seen[v] = true
    local n = 2
    for k, x in pairs(v) do n = n + size(k, seen) + size(x, seen) + 4 end
    return n
end

ct.test("saved variables stay under 2 MB with 90 days of prices for 8000 items", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    local prices, ages, universe = {}, {}, {}
    for id = FIRST, FIRST + COUNT - 1 do prices[id], ages[id], universe[#universe + 1] = 9000, 0, id end
    fixture({ prices = prices, ages = ages, universe = universe })
    ns.Integrations.Start()
    local today = ns.Core.Today()
    for d = DAYS - 1, 1, -1 do
        for id = FIRST, FIRST + COUNT - 1 do ns.Core.Observe(id, today - d, 9000 + d) end
    end
    ns.Core.Sweep()
    for _ = 1, 400 do ctx.advance(0.1); if not ns.Core.sweeping then break end end
    for _ = 1, 400 do ctx.advance(0.1); if not ns.Core.trimming then break end end -- the trim runs in chunks after the sweep
    local bytes = size(SellThatDB)
    ctx.ok(bytes < LIMIT, "saved variables under 2 MB, got " .. bytes)
    local s = ns.Core.Settings()
    local need, short = s.windowDays + s.maxAgeDays, 0
    for id = FIRST, FIRST + COUNT - 1 do
        local obs = ns.Core.PriceObs(id)
        local n = 0
        for _, o in ipairs(obs) do if o.day >= today - need + 1 then n = n + 1 end end
        if n < need then short = short + 1 end
    end
    ctx.ok(short == 0, "newest " .. need .. " days kept for every item, short: " .. short)
    ctx.ok(ns.Prices.Bytes(ns.db.prices) <= ns.Prices.BUDGET, "string bytes within the budget")end)
