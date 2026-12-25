-- Pure-Lua limited-stock NPC vendor arbitrage evaluator (ST-018).
-- Evaluates curated limited-stock NPC vendor recipes against live/outside AH prices using Rules.SellProjection.
-- Never multiplies or divides money outside Rules.lua; never invents prices when market data is missing.
local _, ns = ...
local R = ns.Rules
local VA = {}
ns.VendorArb = VA

-- Evaluates a catalog of limited-stock NPC vendor items:
--   catalog: list of { itemID, name, npcBuy, npc, zone, faction }
--   priceFn(itemID): returns current, trend, speed (optional SaleSpeed result), deposit (optional)
--   settings: { minProfit, minMarginBp } (falls back to Rules.DEFAULTS)
--   house: "faction" | "neutral" | nil (unknown defaults to neutral 15% cut via Rules.CutRateBp)
--   faction: optional "alliance" | "horde" filter (items with faction == "both" always match)
-- Requires a real trend (no single-listing provisional picks) and passes SaleSpeed when provided.
-- Returns a list of qualifying arbitrage picks sorted by profit desc, then marginBp desc, then itemID asc.
function VA.Scan(catalog, priceFn, settings, house, faction)
    if type(catalog) ~= "table" or type(priceFn) ~= "function" then return {} end
    local s = settings or R.DEFAULTS
    local th = {
        minProfit = s.minProfit ~= nil and s.minProfit or R.DEFAULTS.minProfit,
        minMarginBp = s.minMarginBp ~= nil and s.minMarginBp or R.DEFAULTS.minMarginBp,
    }
    local cutBp, worst = R.CutRateBp(house)
    local fFilter = type(faction) == "string" and faction:lower() or nil
    local out = {}
    for _, item in ipairs(catalog) do
        local fOk = (not fFilter) or item.faction == "both" or item.faction == fFilter
        if fOk and R.Price(item.npcBuy) then
            local cur, trend, speed, deposit = priceFn(item.itemID)
            local speedOk = (speed == nil) or (speed.passes == true)
            -- Require a real trend (never trust a lone absurd listing on a dead recipe).
            if trend ~= nil and speedOk then
                local expected, provisional = R.ExpectedUnit(cur, trend)
                if expected and not provisional and expected > item.npcBuy then
                    local proj = R.SellProjection({
                        expectedUnit = expected,
                        basisUnit = item.npcBuy,
                        basisSource = "purchase",
                        qty = 1,
                        cutBp = cutBp,
                    })
                    local burn = nil
                    if proj and deposit and speed and speed.soldPerDayMilli then
                        local rateBp = R.PriorSaleRateBp(speed.soldPerDayMilli, 1)
                        if rateBp then burn = R.ExpectedDepositBurn(deposit, rateBp) end
                    end
                    local netProfit = proj and (proj.profit - (burn or 0)) or nil
                    local qProj = proj and { profit = netProfit, basisTotal = proj.basisTotal } or nil
                    if proj and not proj.vendorIsBetter and R.Qualifies(qProj, th) then
                        out[#out + 1] = {
                            itemID = item.itemID,
                            name = item.name,
                            npcBuy = item.npcBuy,
                            marketUnit = expected,
                            provisional = false,
                            worstCaseHouse = worst,
                            netUnit = proj.netUnit,
                            cutUnit = proj.cutUnit,
                            profit = netProfit,
                            depositBurn = burn,
                            marginBp = proj.marginBp,
                            unverifiedDemand = (speed and speed.source == "days") or false,
                            npc = item.npc,
                            zone = item.zone,
                            faction = item.faction,
                        }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        local am, bm = a.marginBp or -1, b.marginBp or -1
        if am ~= bm then return am > bm end
        return a.itemID < b.itemID
    end)
    return out
end

-- Filters NPC arbitrage picks to items not currently held in bags, bank, or active auctions ("only restock when sold").
-- Returns restockPicks, skippedHeldCount.
function VA.Restock(picks, ownedByItem)
    if type(picks) ~= "table" then return {}, 0 end
    if type(ownedByItem) ~= "table" then return picks, 0 end
    local out, skipped = {}, 0
    for _, p in ipairs(picks) do
        if (ownedByItem[p.itemID] or 0) > 0 then
            skipped = skipped + 1
        else
            out[#out + 1] = p
        end
    end
    return out, skipped
end

-- Groups NPC arbitrage picks by zone, ordered by highest zone profit first (tie-break by zone name).
function VA.GroupByZone(picks)
    if type(picks) ~= "table" then return {} end
    local byZone, groups = {}, {}
    for _, p in ipairs(picks) do
        local z = p.zone or "Unknown"
        local g = byZone[z]
        if not g then
            g = { zone = z, totalProfit = 0, items = {} }
            byZone[z] = g
            groups[#groups + 1] = g
        end
        g.items[#g.items + 1] = p
        g.totalProfit = g.totalProfit + (p.profit or 0)
    end
    table.sort(groups, function(a, b)
        if a.totalProfit ~= b.totalProfit then return a.totalProfit > b.totalProfit end
        return a.zone < b.zone
    end)
    return groups
end
