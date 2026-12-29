-- The tooltip line: one SellThat line on an item SellThat would sell or buy, with its rating, cautions and price
-- age. Shift adds the basis, the unit prices and the trend evidence. Reads the rows the controller already computed,
-- so a tooltip never starts a calculation, never asks for a scan and never shows a stale projection.
local _, ns = ...
local A, L, Fmt = ns.Adapter, ns.L, ns.Format
local Tip = { COLOR = { r = 0.40, g = 0.78, b = 0.96 } }
ns.Tooltip = Tip

-- A prepared price cannot override a KeepThat decision made since the last sweep.
-- KeepThat is optional. Losing an active provider is different from never having one.
function Tip.Advice(itemID)
    if not ns.db or ns.db.settings.auctionsEnabled == false then return end
    local r = ns.byItem and ns.byItem[itemID]
    local hold = (r or ns.Core.watch[itemID]) and ns.OtherAddons.Hold(itemID)
    if hold then return nil, hold.text end
    if not ns.Integrations.Enabled("keepthat") then
        return r, r and L["KeepThat is off. Review Settings."]
    end
    local lock = ns.KeepThat.AuctionLock(itemID)
    if lock == "keep" then return nil, L["SellThat excludes this item from sale."] end
    if lock then
        return nil, (r or ns.Core.watch[itemID]) and L["Protection unknown. Check the item before selling."]
    end
    return r
end

-- The lines for an item: the main line, then (with shift) the detail; nil when there is nothing to say.
function Tip.Lines(itemID, shift)
    if not (ns.db and ns.db.settings.tooltip) then return nil end
    local r, reason = Tip.Advice(itemID)
    if reason then return { reason } end
    if not (r and r.profit) then return nil end
    local qty, profit = r.qty, r.profit
    local pick = r.pick or r.vendorPick
    if pick then qty, profit = pick.qty, pick.profit end
    local cautions = { ns.Rows.Level(r.conf and r.conf.level) }
    for _, b in ipairs(ns.Rows.Badges(r)) do cautions[#cautions + 1] = b end
    local held = r.kind == "sell" and r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend"
    local main
    if pick and pick.unitProfit then
        main = L["Profit per item: %s. Profit for %d: %s."]:format(Fmt.Coins(pick.unitProfit),qty,Fmt.Coins(profit))
    elseif r.kind == "flip" then
        main = L["SellThat projects %s profit if you buy %d and resell them. Auctionator price %s."]:format(Fmt.Coins(profit, "projected"), qty, Fmt.Age(r.age))
    elseif held then
        main = L["SellThat recommends holding %d items until prices rebound. Auctionator price %s."]:format(qty, Fmt.Age(r.age))
    else
        main = L["SellThat projects %s profit for %d items. Auctionator price %s."]:format(Fmt.Coins(profit, "projected"), qty, Fmt.Age(r.age))
    end
    local out = { main, table.concat(cautions, "  ·  ") }
    if shift then
        if r.kind == "flip" then
            local tpl = (pick and pick.route or r.route) == "vendor" and L["Buy at %s each, sell at %s each (vendor)."]
                or r.route == "rising" and L["Buy at %s each, sell at %s each (target)."]
                or L["Buy at %s each, sell at %s each (trend)."]
            out[#out + 1] = tpl:format(Fmt.Coins(r.buyUnit), Fmt.Coins(pick and pick.sellUnit or r.sellUnit))
        else
            out[#out + 1] = L["Cost %s each (%s), sell at %s each."]:format(Fmt.Coins(r.basisUnit),
                r.basisSource == "vendor" and L["Vendor value"] or L["Purchase cost"], Fmt.Coins(r.expectedUnit))
        end
        if r.conf then out[#out + 1] = L["%d price days in the trend window."]:format(r.conf.points) end
    end
    return out
end

-- The main line only (tests and CheckThat).
function Tip.Text(itemID)
    local lines = Tip.Lines(itemID, false)
    return lines and lines[1] or nil
end

local function section(itemID, shift)
    local lines = Tip.Lines(itemID, shift)
    if not lines then return end
    local rows = {}
    for i, text in ipairs(lines) do rows[i] = { label = text } end
    return { rows = rows }
end

function Tip.Start()
    if Tip.path then return Tip.path end
    local lib, minor = ns.Libraries.Get("LibThatThat-1.0")
    local tips = lib and minor >= 17 and lib.ItemTooltips
    if type(tips) == "table" and type(tips.Register) == "function" then
        local ok, unregister = pcall(tips.Register, "SellThat", "market", 20, section)
        if ok and type(unregister) == "function" then
            if A.AttachItemTooltips(tips, minor) then
                Tip.path = "shared"
                return Tip.path
            end
            pcall(unregister)
        end
    end
    ns.Log.Record("tooltip","shared tooltip unavailable")
end

A.OnEvent("PLAYER_LOGIN", function() Tip.Start() end)
