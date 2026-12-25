-- Saved-variables size gate (docs/guardrails.md G1.7): 30 days of prices for a full scan universe of 8,000 items,
-- after one more sweep, stay under 2 MB as written to disk. Today's SellThat/ fails it (about 5 MB, 2026-12-07).
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local fixture = assert(loadfile(here .. "/../fixtures/auctionator.lua"))()
local FIRST, COUNT, LIMIT = 20001, 8000, 2 * 1024 * 1024

-- Size of a Lua value written as saved variables (keys, values and punctuation), in bytes.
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

ct.test("saved variables stay under 2 MB with 30 days of prices for 8000 items", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns = ctx.ns
    local prices, ages, universe = {}, {}, {}
    for id = FIRST, FIRST + COUNT - 1 do prices[id], ages[id], universe[#universe + 1] = 9000, 0, id end
    fixture({ prices = prices, ages = ages, universe = universe })
    ns.Integrations.Start()
    -- 29 days of history recorded by earlier sweeps, through the addon's own entry point.
    local today = ns.Core.Today()
    for d = 29, 1, -1 do
        for id = FIRST, FIRST + COUNT - 1 do ns.Core.Observe(id, today - d, 9000 + d) end
    end
    ns.Core.Sweep()
    for _ = 1, 400 do ctx.advance(0.1); if not ns.Core.sweeping then break end end
    local bytes = size(SellThatDB)
    ctx.ok(bytes < LIMIT, "saved variables under 2 MB, got " .. bytes)
end)
