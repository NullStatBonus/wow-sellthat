-- What the report shows, as plain data (no frames): the Opportunities entries, a row's detail text, and the
-- Finance entries. UI/Report.lua binds them to frames; tests read them. Every sentence is an L[] key; money text
-- comes from Format; no number is computed here.
local _, ns = ...
local L, Fmt = ns.L, ns.Format
local Rows = {}
ns.Rows = Rows

---- Opportunities -------------------------------------------------------------------------------------

local REASONS = {
    ["stale"] = L["The price is too old. Run a full scan in Auctionator."],
    ["no data"] = L["There is no price for this item yet."],
    ["unknown vendor price"] = L["The purchase cost and vendor value are unknown."],
    ["unknown basis"] = L["The purchase cost and vendor value are unknown."],
    ["needs more days of prices"] = L["There are too few price days for a trend."],
    ["no trend"] = L["There are too few price days for a trend."],
    ["above 70% of trend"] = L["The buy price is above 70% of the usual price."],
    ["above buy limit"] = L["The buy price is too close to the usual price for your return goal."],
    ["volatile"] = L["The price swings too much to buy safely."],
    ["buy price not from today"] = L["The buy price is from another day."],
    ["no price since purchase"] = L["There is no usable sale price since you bought this item."],
    ["slow seller"] = L["Your own auctions of this item sell less than 0.1 a day."],
    ["few price days"] = L["This item has a price on fewer than 10 of the last 14 days."],
    ["falling market"] = L["Price dropped for three straight days. Wait for the market to stabilize."],
    ["deposit burn exceeds profit"] = L["Expected relist deposits exceed projected profit."],
    ["supply wall"] = L["Heavy market supply at this price. Likely a new low, not a single mispricing."],
    ["unknown supply"] = ns.OutsideData and ns.OutsideData.SupplyAdvice and ns.OutsideData.SupplyAdvice()
        or L["Market supply count is unknown. Run SellThat Companion or browse the AH first."],
    ["above recent low"] = L["The market already listed at or below this price within the last week."],
    ["order book wall"] = L["Heavy supply near the bottom of the order book. Buying a few units will not clear this wall."],
    ["negative realized return"] = L["Your past auctions of this item lost gold overall."],
    ["no observed upside"] = L["No recent price reached the target needed for your margin."],
}

-- Price days seen against the days the player requires (the one trust rule: seen < need is Low trust).
function Rows.DaysText(points, need)
    points, need = points or 0, need or 1
    if points == 0 then
        if need == 1 then return L["No price seen yet. Your setting requires 1 day."] end
        return L["No price seen yet. Your setting requires %d days."]:format(need)
    end
    if points == 1 then return L["Price seen on 1 day. Your setting requires %d days."]:format(need) end
    return L["Price seen on %d days. Your setting requires %d days."]:format(points, need)
end

-- The first reason a row has no action or no place in the plan, as a sentence. ctx is optional: with lastDay(itemID) a
-- stale price says how old it is.
function Rows.Reason(r, s, ctx)
    if r.hoard then return L["KeepThat keeps this item."] end
    if r.hold then return r.hold.text end
    if r.protectionUnknown then return L["Protection unknown. Check the item before selling."] end
    if r.recovery and (not ctx or ctx.page ~= "vendor") then return Rows.Badges(r)[1] end
    if r.conf and r.conf.hide then return Rows.DaysText(r.conf.points, s.minPoints) end
    local pk = (r.route == "vendor" and r.vendorPick) or r.pick or r.specPick
    if r.kind == "flip" and r.qualifies and not pk then return L["This purchase does not fit the remaining budget."] end
    if r.reason == "vendor pays more" then
        if r.profit and r.profit < 0 then return L["Vendor pays %s more than AH after fees."]:format(Fmt.Coins(-r.profit)) end
        return L["A vendor pays at least as much after auction fees."]
    end
    if r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend" then
        if r.expectedUnit and r.trendUnit and r.trendUnit > r.expectedUnit then
            return L["Hold: now %s vs usual %s (protects %s per item)."]:format(Fmt.Coins(r.expectedUnit), Fmt.Coins(r.trendUnit), Fmt.Coins(r.trendUnit - r.expectedUnit))
        end
        return L["Hold: the price fell below 85% of the usual price."]
    end
    if r.reason == "below minimum profit" and r.profit then
        local text = Fmt.Coins(r.profit, "projected")
        if r.profit < 0 then return L["Projected loss is %s."]:format((text:gsub("^%-", ""))) end
        return L["Projected profit is %s. Your goal is %s."]:format(text, Fmt.Coins(s.minProfit, "projected"))
    end
    if r.reason == "below minimum margin" and r.profit then
        if r.marginBp == nil then return L["Margin unknown (zero cost)."] end
        return L["Projected profit is %s. Return is %s gain. Your goal is %s gain."]:format(
            Fmt.Coins(r.profit, "projected"), Fmt.Percent(r.marginBp), Fmt.Percent(s.minMarginBp))
    end
    if r.reason == "stale" and ctx and ctx.lastDay then
        local day, today = ctx.lastDay(r.itemID), ctx.today
        if day and today and today >= day then
            return L["The latest price is %d days old. Your limit is %d days."]:format(today - day, s.maxAgeDays)
        end
    end
    return REASONS[r.reason] or L["No number is available."]
end

local CAPS = {
    ["provisional"] = L["the sale price has no trend yet"],
    ["few points"] = L["there are few price days"],
    ["wide spread"] = L["the price moves a lot"],
    ["unknown scans"] = L["the scan record is too short"],
    ["unknown house"] = L["the auction house type is unknown"],
    ["unknown supply"] = L["the market supply count is unknown"],
    ["unknown speed"] = L["the market sale speed is unknown"],
}

function Rows.Level(level)
    if level == "high" then return L["High"] end
    if level == "medium" then return L["Medium"] end
    return L["Low"]
end

-- Selling stages one stack: when it holds fewer units than the row counts, say so.
function Rows.StackBadge(count, qty)
    if type(count) == "number" and type(qty) == "number" and count ~= qty then return L["Stages one stack of %d"]:format(count) end
end

function Rows.ChartZone(r)
    if r.recovery then return end
    if r.kind == "flip" and r.sellUnit then
        if r.route == "rising" then return { trend = r.sellUnit } end
        if r.route == "market" and r.maxBuy then
            return { trend = r.sellUnit, zoneCopper = r.maxBuy, zoneKind = "buy" }
        end
    elseif r.trendUnit then
        return { trend = r.trendUnit, zoneBp = ns.Rules.SUGGEST_HOLD_BP, zoneKind = "hold" }
    end
end

function Rows.Badges(r, vendor)
    local out = {}
    if not vendor and r.recovery then
        local price = r.lowQty and r.lowQty > r.planQty and r.buyUnit or r.nextPrice
        out[1] = price and L["Recovery only · competing price %s"]:format(Fmt.Coins(price)) or L["No verified resale price"]
    elseif not vendor and r.clearQty then
        out[1] = L["Next listing %s"]:format(Fmt.Coins(r.nextPrice))
    end
    if not vendor and r.unverifiedDemand then out[#out + 1] = L["UNVERIFIED DEMAND (MAX 1)"] end
    if not vendor and r.route == "market" then
        if r.speed and r.speed.source == "own" then out[#out + 1] = L["Your sales"]
        elseif r.speed and r.speed.source == "outside" then out[#out + 1] = L["Market sales"] end
        if r.maxBuy and not r.recovery then out[#out + 1] = L["Price limit %s"]:format(Fmt.Coins(r.maxBuy)) end
    end
    if r.baitUnit then out[#out + 1] = L["Bait skipped"] end
    if r.bought then out[#out + 1] = L["Bought to resell"] end
    if r.provisional then out[#out + 1] = L["Provisional"] end
    if r.worstCaseHouse then out[#out + 1] = L["15% cut assumed"] end
    if r.currentIgnored then out[#out + 1] = L["Price from before you bought"] end
    if r.kind == "flip" and r.route == "rising" and r.risingGainBp then
        out[#out + 1] = L["Rising +%d%%"]:format(ns.Rules.IDiv(r.risingGainBp, 100) or 0)
    end
    if r.historical then out[#out + 1] = L["Past return %s/day"]:format(Fmt.Percent(r.historical)) end
    if not vendor and r.speculative then out[#out + 1] = L["Speculative"] end
    if r.kind == "flip" and (not r.listedQty or (vendor and r.vendorPick and r.vendorPick.estimated)) then out[#out + 1] = L["Quantity assumed"] end
    if not vendor and r.speed and r.speed.source == "days" then out[#out + 1] = L["Sale speed unknown"] end
    local pk = (r.route == "vendor" and r.vendorPick) or r.pick or r.specPick
    if vendor then pk = r.vendorPick end
    if pk and pk.partial then out[#out + 1] = L["Limited by budget"] end
    return out
end

-- The suggested price of a Sell row (Rules.SuggestPrice) as text: short for the sell bar, long for the detail.
-- nil when the row has none (no trend yet, or a price from before a purchase).
function Rows.Suggest(r, long)
    local s = r.suggest
    if not s then return nil end
    if s.action == "post" then
        if long then return L["Suggested price: %s each, %s for the stack. SellThat does not post."]:format(Fmt.Coins(s.unit), Fmt.Coins(s.total)) end
        return L["Suggested price %s each"]:format(Fmt.Coins(s.unit))
    end
    if s.reason == "below 85% of trend" then
        if long then return L["Hold. The lowest price is under 85% of the usual price. A crash is more often a dump than a new normal."] end
        return L["Hold: the price fell below 85% of the usual price"]
    end
    if long then return L["Hold. No price at or below the usual price meets your profit goal."] end
    return L["Hold: the usual price is below your profit goal"]
end

-- Sale speed of a Buy row: unknown is a labeled state, never 0. nil for a row with no market route.
function Rows.Speed(r)
    local sp = r.speed
    if not sp then return nil end
    if sp.source == "own" then return L["Sale speed: %s sold per day, from your own auctions."]:format(Fmt.Rate(sp.soldPerDayMilli)) end
    if sp.source == "outside" then
        if r.listedQty then
            return L["Sale speed: %s sold per day (%d listed), from outside market data."]:format(Fmt.Rate(sp.soldPerDayMilli), r.listedQty)
        end
        return L["Sale speed: %s sold per day, from outside market data."]:format(Fmt.Rate(sp.soldPerDayMilli))
    end
    if r.unverifiedDemand then return L["Unverified demand: no sales velocity yet. Capped at 1 unit to protect your gold."] end
    return L["Sale speed unknown. A price was seen on %d of the last 14 days."]:format(r.priceDays or 0)
end

local function signed(copper)
    if copper == nil then return L["unknown"] end
    local text = Fmt.Coins(copper, "projected")
    if copper > 0 then return L["+%s"]:format(text) end
    return text
end
Rows.Signed = signed

-- A measured amount (a realized net, a gap, a total): exact copper with its sign, never rounded to the silver.
local function signedExact(copper)
    if copper == nil then return L["unknown"] end
    local text = Fmt.Coins(copper)
    if copper > 0 then return L["+%s"]:format(text) end
    return text
end
Rows.SignedExact = signedExact

-- Keep copper on small deals, but omit trailing zero denominations.
function Rows.VendorProfit(p)
    if not p.unitProfit then return signed(p.profit) end
    if p.qty == 1 then return Fmt.Coins(p.unitProfit,"compact") end
    return L["%s / %s"]:format(Fmt.Coins(p.unitProfit,"compact"), Fmt.Coins(p.profit,"compact"))
end

-- The header line: scan source and age, house and cut, coverage, and where trading works.
function Rows.Status(ctx)
    local scan, parts = ctx.scan or {}, {}
    if not ctx.scanBanner then
        if scan.time and ctx.now then
            parts[#parts + 1] = L["Auctionator full scan %s"]:format(Fmt.Since(ctx.now - scan.time))
        elseif scan.day and ctx.today then
            parts[#parts + 1] = scan.day == ctx.today and L["Full scan today. Time unknown."] or L["Full scan %s. Time unknown."]:format(Fmt.Age(ctx.today - scan.day))
        else
            parts[#parts + 1] = L["Scan time unknown."]
        end
    end
    if ctx.house == "faction" then parts[#parts + 1] = L["Faction house, 5% cut"]
    elseif ctx.house == "neutral" then parts[#parts + 1] = L["Neutral house, 15% cut"]
    else parts[#parts + 1] = L["Unknown house, 15% cut"] end
    if ctx.coverage == "tracked" then parts[#parts + 1] = L["Tracked items only"] end
    if ctx.coverage == "partial" then parts[#parts + 1] = L["Part of the scan only"] end
    return table.concat(parts, "  ·  ")
end

-- The one message for the report's state, or nil: dependencies, the scan record and (Buy) the sweep. Page notes (counts,
-- first-visit help, empty plans) come from Rows.Sell and Rows.Buy.
function Rows.Notice(ctx)
    if not ctx.hasAuctionator then return L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."] end
    if ctx.sweeping and (ctx.page == "buy" or ctx.page == "vendor") then return L["SellThat is reading prices. The buying plan will update when the scan is ready."] end
    if ctx.scanBanner then return nil end
    local scan = ctx.scan or {}
    if not (scan.day or scan.time) then return L["SellThat has no full scan on record. Run a full scan in Auctionator."] end
    if ctx.reminder then return L["The last full scan is old. Run a full scan in Auctionator."] end
    return nil
end

-- info: nil for a row that may offer an action (it meets the goals and passes the trust rule); { waiting = true } for a
-- Low trust row (price days fewer than required); { } for any other row, which is inspection only.
local function rowEntry(r, ctx, info)
    local s = ctx.settings
    local qty, profit, margin = r.scoredQty or r.qty, r.profit, r.marginBp
    local pk = r.pick or r.specPick
    if ctx.page == "vendor" then pk = r.vendorPick or (r.route == "vendor" and r.pick) end
    if pk then qty, profit, margin = pk.qty, pk.profit, pk.marginBp end
    if ctx and ctx.page == "vendor" and r.route ~= "vendor" and r.vendorFlip then
        if not pk then profit, margin = r.vendorFlip.profit, r.vendorFlip.marginBp end
    end
    local e = { kind = "row", row = r, itemID = r.itemID, key = r.kind .. ":" .. r.itemID, qty = qty,
        profit = r.profit and signed(profit) or L["Profit unknown."], margin = margin and Fmt.Percent(margin) or L["n/a"],
        level = r.conf and r.conf.level or "low", hidden = info ~= nil, waiting = info and info.waiting or nil,
        unverifiedDemand = r.unverifiedDemand or nil }
    if r.kind == "flip" then
        e.unit, e.sale = Fmt.Coins(r.buyUnit), Fmt.Coins(r.sellUnit)
        e.action = (not info or (r.qualifies and not info.waiting)) and "buy" or nil
        if ctx.page == "vendor" then
            e.sale = Fmt.Coins(r.vendorUnit or r.sellUnit)
            if pk then e.profit = Rows.VendorProfit(pk) else e.action = nil end
        end
        if ctx.page ~= "vendor" then
            e.recovery = r.recovery
            if (r.recovery or r.clearQty) and not pk then e.action = nil end
        end
        if ctx.page ~= "vendor" and r.listedQty then e.qtyText = L["%d/%d"]:format(qty, r.listedQty) end
    else
        e.unit = r.basisUnit and Fmt.Coins(r.basisUnit) or L["unknown"]
        e.unitLabel = r.basisSource == "vendor" and L["Vendor value"] or L["Purchase cost"]
        e.sale = r.expectedUnit and Fmt.Coins(r.expectedUnit) or L["unknown"]
        e.action = (not info and s.staging ~= false) and "sell" or nil
    end
    -- the second line in its three cells (confidence, age and source, badges and the blocking reason) and joined
    local badges = Rows.Badges(r, ctx.page == "vendor")
    if r.kind == "flip" and r.listedQty then
        badges[#badges + 1] = L["%d listed"]:format(r.listedQty)
    end
    local stack = r.kind == "sell" and ctx.stacks and ctx.stacks[r.itemID]
    local spot = stack and stack.spots and stack.spots[1]
    if spot and not info and s.staging ~= false then
        e.stage = { bag = spot.bag, slot = spot.slot, qty = spot.count }
        badges[#badges + 1] = Rows.StackBadge(spot.count, e.qty)
    end
    if info then
        e.reason = Rows.Reason(r, s, ctx)
        if badges[1] ~= e.reason then badges[#badges + 1] = e.reason end
        if info.waiting then
            if r.profit then badges[#badges + 1] = L["Projected profit: %s."]:format(Fmt.Coins(profit, "projected")) end
            if r.provisional then badges[#badges + 1] = L["This estimate uses the latest price."] end
        end
    end
    e.confText = info and info.waiting and L["Low trust"] or Rows.Level(e.level)
    e.ageText, e.badgeText = r.age and L["Auctionator %s"]:format(Fmt.Age(r.age)) or L["No current price"], table.concat(badges, "  ·  ")
    local line = { e.confText, e.ageText }
    if #badges > 0 then line[#line + 1] = e.badgeText end
    e.line2 = table.concat(line, "  ·  ")
    e.h = ns.Layout.ROW_H
    e.enabled = e.action ~= nil and ctx.atAH == true and not (ctx.sweeping and r.kind == "flip")
    return e
end

-- Highest known profit first, then unknown; the item ID breaks ties.
local function makeProfitSort(profitOf)
    return function(a, b)
        local pa, pb = profitOf[a], profitOf[b]
        if (pa ~= nil) ~= (pb ~= nil) then return pa ~= nil end
        if pa ~= pb then return pa > pb end
        return a.itemID < b.itemID
    end
end

local GROUPS = { "meets", "hold", "vendor", "kept", "needs", "profit", "return" }
local GROUP_TEXT = { meets = L["Meets your profit goals"], hold = L["Hold — Wait for Rebound"], vendor = L["Sell to vendor instead"],
    kept = L["Kept or unavailable to sell"], needs = L["Needs a price or cost"],
    profit = L["Below your profit goal"], ["return"] = L["Below your return goal"] }

-- The one Sell group of an owned row. Trust first: fewer price days than required sets the row aside (inspection only),
-- whatever its money says. Then kept, vendor-beats-AH, hold (price dipped <85% of trend), meets, and blocking reasons.
function Rows.SellGroup(r)
    if r.conf and r.conf.hide then return "waiting" end
    if r.hoard or r.protectionUnknown or r.hold then return "kept" end
    if r.reason == "vendor pays more" then return "vendor" end
    if r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend" then return "hold" end
    if r.qualifies then return "meets" end
    if r.profit == nil then return "needs" end
    if r.reason == "below minimum margin" then return "return" end
    return "profit"
end

local function sellNotes(ctx, groups, waiting, total)
    local s, notes = ctx.settings, {}
    local function note(text, link) notes[#notes + 1] = { kind = "note", text = text, link = link } end
    if total == 0 then note(L["Your bags are empty."]); return notes end
    local w, need, seen, est = #waiting, s.minPoints or 1, 0, 0
    for _, r in ipairs(waiting) do seen = math.max(seen, r.conf and r.conf.points or 0) end
    for _, g in ipairs(GROUPS) do for _, r in ipairs(groups[g]) do if r.profit ~= nil then est = est + 1 end end end
    local n = total - w
    if w == total then
        note(need == 1 and L["None of your %d bag items has a price on the 1 day you require."]:format(total)
            or L["None of your %d bag items has prices on the %d days you require."]:format(total, need), "days")
        if seen == 0 then
            note(L["Run a full scan in Auctionator to check prices for your bag items."])
            if need == 1 then note(L["SellThat learns prices from each full scan. Your setting needs a price from just 1 day."]) end
        elseif need > seen then
            note(L["Your setting requires prices from %d different days. Scan on another day or change Price days needed."]:format(need))
        end
        return notes
    end
    if w > 0 then note(L["%d of %d bag items have enough price history."]:format(n, total), "days") end
    if est == 0 then
        note(L["Your bags contain items, but none has enough price and cost data for an estimate."])
    else
        if est < n then note(L["%d of %d bag items have a profit estimate."]:format(est, n)) end
        if w == 0 and #groups.meets == 0 then
            note(L["None of your %d bag items meet your goals. Check the reason beside each item."]:format(total), "goals")
        end
    end
    return notes
end

-- Maps WoW's numeric item classID (GetItemInfoInstant) into a simple report filter category.
-- 0 = Consumable, 2 = Weapon, 4 = Armor, 7 = Trade Goods, 9 = Recipe.
function Rows.CategoryOf(classID)
    if classID == 7 then return "trade" end
    if classID == 0 then return "consumable" end
    if classID == 2 or classID == 4 then return "gear" end
    if classID == 9 then return "recipe" end
    return "other"
end

local function trimLower(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", "")):lower()
end

local function rowMatchesFilter(r, ctx, query, cat, qualities)
    if ctx.ignored and ctx.ignored[r.itemID] then return false, "ignored" end
    if r.kind == "flip" and ctx.gone and ctx.gone[r.itemID] then return false, "filter" end
    if query ~= "" then
        local name = ctx.itemName and ctx.itemName(r.itemID)
        local hay = type(name) == "string" and name:lower() or tostring(r.itemID)
        if not hay:find(query, 1, true) then return false, "filter" end
    end
    if cat and cat ~= "" and cat ~= "all" then
        local cid = ctx.itemClass and ctx.itemClass(r.itemID)
        if Rows.CategoryOf(cid) ~= cat then return false, "filter" end
    end
    if type(qualities) == "table" and next(qualities) ~= nil then
        local q = ctx.itemQuality and ctx.itemQuality(r.itemID)
        if q == nil or not qualities[q] then return false, "filter" end
    end
    if r.kind == "flip" then
        if ctx.page == "vendor" then
            if not (r.route == "vendor" or (r.vendorFlip and r.vendorFlip.qualifies)) then return false, "filter" end
        elseif ctx.page == "buy" then
            if ctx.buyMode == "speculative" then
                if r.route == "vendor" or not (r.unverifiedDemand or r.speculative) then return false, "filter" end
            elseif ctx.buyMode == "all" and (r.unverifiedDemand or r.speculative) then
                return false, "speculative"
            elseif ctx.buyMode == "vendor" then
                if not (r.route == "vendor" or (r.vendorFlip and r.vendorFlip.qualifies)) then return false, "filter" end
            elseif ctx.buyMode == "watchlist" then
                if not (ctx.watchlist and ctx.watchlist[r.itemID] == true) then return false, "filter" end
            elseif ctx.buyMode == "rising" then
                if r.route ~= "rising" then return false, "filter" end
            elseif ctx.buyMode == "dips" then
                if r.route == "rising" or r.route == "vendor" then return false, "filter" end
            else
                if r.route == "vendor" then return false, "filter" end
            end
        end
    end
    return true
end

local function tradePick(r, ctx)
    if ctx.page == "vendor" then return r.vendorPick or (r.route == "vendor" and r.pick) end
    if ctx.buyMode == "speculative" then return r.specPick end
    return r.pick
end

local function makeRowSort(sortBy, profitOf, ctx, isVendor)
    local byProfit = makeProfitSort(profitOf)
    if not sortBy or sortBy == "profit" then return byProfit end
    if sortBy == "margin" then
        return function(a, b)
            local pa = tradePick(a, ctx)
            local pb = tradePick(b, ctx)
            local ma = (pa and pa.marginBp) or (isVendor and a.vendorFlip and a.vendorFlip.marginBp) or a.marginBp
            local mb = (pb and pb.marginBp) or (isVendor and b.vendorFlip and b.vendorFlip.marginBp) or b.marginBp
            if (ma ~= nil) ~= (mb ~= nil) then return ma ~= nil end
            if ma ~= mb then return ma > mb end
            return byProfit(a, b)
        end
    elseif sortBy == "price" then
        return function(a, b)
            local ua = a.kind == "flip" and a.buyUnit or a.expectedUnit
            local ub = b.kind == "flip" and b.buyUnit or b.expectedUnit
            if (ua ~= nil) ~= (ub ~= nil) then return ua ~= nil end
            if ua ~= ub then return ua < ub end
            return byProfit(a, b)
        end
    elseif sortBy == "name" then
        local nameOf = {}
        local function nm(r)
            local v = nameOf[r.itemID]
            if v == nil then
                local raw = ctx and ctx.itemName and ctx.itemName(r.itemID)
                v = type(raw) == "string" and raw:lower() or ""
                nameOf[r.itemID] = v
            end
            return v
        end
        return function(a, b)
            local na, nb = nm(a), nm(b)
            if (na ~= "") ~= (nb ~= "") then return na ~= "" end
            if na ~= nb then return na < nb end
            return byProfit(a, b)
        end
    end
    return byProfit
end

-- ctx.page == "sell": every owned row once, in reason groups; rows below the trust rule in a final counted disclosure
-- (ctx.open.waiting expands it). Returns entries and info.
function Rows.Sell(ctx)
    local groups, waiting, profitOf, total, ignoredCount, filteredOut = {}, {}, {}, 0, 0, 0
    local query = trimLower(ctx.search)
    local cat = ctx.category or "all"
    local qualities = ctx.qualities
    for _, g in ipairs(GROUPS) do groups[g] = {} end
    for _, r in ipairs(ctx.rows or {}) do
        if r.kind == "sell" then
            local ok, why = rowMatchesFilter(r, ctx, query, cat, qualities)
            if not ok then
                if why == "ignored" then ignoredCount = ignoredCount + 1 else filteredOut = filteredOut + 1 end
            else
                total = total + 1
                profitOf[r] = r.profit
                local g = Rows.SellGroup(r)
                local list = g == "waiting" and waiting or groups[g]
                list[#list + 1] = r
            end
        end
    end
    local sorter = makeRowSort(ctx.sortBy, profitOf, ctx, false)
    table.sort(waiting, sorter)
    for _, g in ipairs(GROUPS) do table.sort(groups[g], sorter) end
    local readyProfit, vendorSaved = 0, 0
    for _, r in ipairs(groups.meets) do if r.profit then readyProfit = readyProfit + r.profit end end
    for _, r in ipairs(groups.vendor) do if r.profit and r.profit < 0 then vendorSaved = vendorSaved + (-r.profit) end end
    local out = {}
    local function add(e) out[#out + 1] = e end
    if total == 0 and filteredOut > 0 then
        add({ kind = "note", text = L["No items match your search or category filter."] })
    else
        for _, n in ipairs(sellNotes(ctx, groups, waiting, total)) do add(n) end
    end
    local block
    for _, g in ipairs(GROUPS) do
        if #groups[g] > 0 then
            local hdr = GROUP_TEXT[g]
            if g == "hold" then hdr = L["Hold — Wait for Rebound (%d)"]:format(#groups[g])
            elseif g == "vendor" and vendorSaved > 0 then hdr = L["Sell to vendor instead (saves %s vs AH)"]:format(Fmt.Coins(vendorSaved)) end
            add({ kind = "header", group = g, text = hdr, h = ns.Layout.SECTION_H })
            if g ~= "meets" and not block then block = #out end
            for _, r in ipairs(groups[g]) do add(rowEntry(r, ctx, g ~= "meets" and {} or nil)) end
        end
    end
    local open = ctx.open and ctx.open.waiting
    if #waiting > 0 then
        add({ kind = "disclosure", toggle = "waiting", open = open and true or false,
            text = L["Waiting for price days (%d)"]:format(#waiting), h = ns.Layout.SECTION_H })
        if open then for _, r in ipairs(waiting) do add(rowEntry(r, ctx, { waiting = true })) end end
    end
    return out, { total = total, waiting = #waiting, meets = #groups.meets, hold = #groups.hold, vendor = #groups.vendor,
        readyProfit = readyProfit, vendorSaved = vendorSaved, ignoredCount = ignoredCount, filteredOut = filteredOut,
        blockIndex = block, notice = Rows.Notice(ctx), status = Rows.Status(ctx) }
end

local function buyNotes(ctx, picks, others, waitingRows)
    local s, plan, notes = ctx.settings, ctx.plan or {}, {}
    local function note(text, link) notes[#notes + 1] = { kind = "note", text = text, link = link } end
    if #picks > 0 or ctx.sweeping then return notes end
    local scanWaiting = ctx.scanWaiting or 0
    local noSupply = ctx.page == "buy" and ctx.noSupply or 0
    if plan.reason then
        note(L["Your carried gold is unknown. Choose a fixed amount or wait for a gold reading."], "budget")
    elseif plan.budget == 0 then
        note(L["Your buying budget is zero."], "budget")
    elseif #others == 0 and scanWaiting == 0 and noSupply == 0 then
        note(L["No checked purchases meet your profit goals."], "goals")
    end
    if noSupply > 0 and not plan.reason and plan.budget ~= 0 and ns.OutsideData then
        note(ns.OutsideData.SupplyAdvice())
    end
    if scanWaiting > 0 then
        note(L["Scan items waiting for more price days: %d. Your setting requires %d days per item."]:format(scanWaiting, s.minPoints or 1), "days")
    end
    if #others > 0 and not plan.reason and plan.budget ~= 0 then
        local budgetOnly = waitingRows == 0
        if budgetOnly then
            local cheapest
            for _, r in ipairs(others) do
                local cost = r.buyUnit or r.basisTotal
                if r.qualifies and type(cost) == "number" and cost > 0 and (not cheapest or cost < cheapest) then
                    cheapest = cost
                end
            end
            local bText = (type(plan.budget) == "number" and plan.budget < 100) and Fmt.Coins(plan.budget) or Fmt.Coins(plan.budget, "projected")
            if cheapest then
                note(L["No qualifying purchase fits your %s budget. Cheapest qualifying flip is %s."]:format(bText, Fmt.Coins(cheapest)), "budget")
            else
                note(L["No qualifying purchase fits your %s budget."]:format(bText), "budget")
            end
        else
            note(L["No purchase is ready. Review the reasons below."])
        end
    end
    return notes
end

-- ctx.page == "buy": the budget line and the planned purchases, then the other scan results in a counted disclosure.
function Rows.Buy(ctx)
    local isVendor = ctx.page == "vendor"
    local plan = (isVendor and ctx.vendorPlan) or ctx.plan or {}
    local picks, others, profitOf, waitingRows, ignoredCount, filteredOut = {}, {}, {}, 0, 0, 0
    local query = trimLower(ctx.search)
    local cat = ctx.category or "all"
    local qualities = ctx.qualities
    for _, r in ipairs(ctx.rows or {}) do
        if r.kind == "flip" then
            local ok, why = rowMatchesFilter(r, ctx, query, cat, qualities)
            if not ok then
                if why == "ignored" then ignoredCount = ignoredCount + 1 else filteredOut = filteredOut + 1 end
            else
                local pk = tradePick(r, ctx)
                profitOf[r] = pk and pk.profit or r.profit
                if r.shown and pk then picks[#picks + 1] = r
                else
                    others[#others + 1] = r
                    if r.conf and r.conf.hide then waitingRows = waitingRows + 1 end
                end
            end
        end
    end
    local sortMode = ctx.sortBy or (isVendor and "profit" or "risk")
    local sorter = makeRowSort(sortMode, profitOf, ctx, isVendor)
    if sortMode == "risk" then
        -- Steady bulk sellers first: velocity-adjusted RoC/day & profit per gold at risk (Flips.RiskBetter), unscored by profit.
        local cmpA, cmpB = {}, {}
        table.sort(picks, function(a, b)
            local pa = tradePick(a, ctx)
            local pb = tradePick(b, ctx)
            local ra, rb = pa.riskBp, pb.riskBp
            local ca, cb = pa.rocDayBp, pb.rocDayBp
            if (a.route == "vendor" or b.route == "vendor" or ca ~= nil or cb ~= nil or ra ~= nil or rb ~= nil) and ns.Flips and ns.Flips.RiskBetter then
                cmpA.route, cmpA.profit, cmpA.riskBp, cmpA.rocDayBp, cmpA.itemID = a.route, profitOf[a], ra, ca, a.itemID
                cmpB.route, cmpB.profit, cmpB.riskBp, cmpB.rocDayBp, cmpB.itemID = b.route, profitOf[b], rb, cb, b.itemID
                return ns.Flips.RiskBetter(cmpA, cmpB)
            end
            return sorter(a, b)
        end)
    else
        table.sort(picks, sorter)
    end
    if ctx.open and ctx.open.other then
        table.sort(others, sorter)
    end
    local source = ctx.settings.budgetCopper ~= nil and L["Fixed budget in Settings"] or L["Gold on hand today"]
    local note = plan.budgetNote
    if note == "purse" then source = L["Gold on hand today, below your fixed budget"]
    elseif note == "unknown" then source = L["Fixed budget in Settings, gold on hand unknown"] end
    local out = {}
    local function add(e) out[#out + 1] = e end
    -- the heading (24) and the 28-high budget line with Write shopping list, in one entry
    add({ kind = "header", group = "plan", text = L["Within your budget"], budget = true, h = ns.Layout.SECTION_H + ns.Layout.BUDGET_H,
        right = L["Budget: %s. Planned cost: %s. Source: %s."]:format(
        plan.budget and Fmt.Coins(plan.budget, "projected") or L["unknown"], Fmt.Coins(plan.spent or 0, "projected"), source) })
    if ctx.page == "buy" and ctx.buyMode == "speculative" then
        add({ kind = "note", text = L["Higher risk. This plan uses up to 10% of your scan budget and only unspent funds."] })
    end
    if ctx.page == "buy" and ctx.buyMode == "all" and #picks == 0 and #others == 0 and (plan.specCount or 0) > 0 and query == "" and cat == "all" and not next(qualities or {}) then
        add({ kind = "note", text = L["No recommended purchases. Select Speculative to inspect %d higher-risk deals."]:format(plan.specCount) })
    elseif #picks == 0 and #others == 0 and filteredOut > 0 then
        add({ kind = "note", text = L["No items match your search or category filter."] })
    else
        for _, n in ipairs(buyNotes(ctx, picks, others, waitingRows)) do add(n) end
    end
    for _, r in ipairs(picks) do add(rowEntry(r, ctx)) end
    for _, r in ipairs(picks) do
        if not r.listedQty then add({ kind = "note", text = L["Planned quantity. Stock is unknown."] }); break end
    end
    if #others > 0 then
        local open = ctx.open and ctx.open.other
        add({ kind = "disclosure", toggle = "other", open = open and true or false,
            text = L["Other scan results (%d)"]:format(#others), h = ns.Layout.SECTION_H })
        if open then
            for _, r in ipairs(others) do add(rowEntry(r, ctx, r.conf and r.conf.hide and { waiting = true } or {})) end
        end
    end
    local buyProfit = 0
    for _, r in ipairs(picks) do
        local pk = tradePick(r, ctx)
        if pk and pk.profit then buyProfit = buyProfit + pk.profit end
    end
    return out, { picks = #picks, others = #others, buyProfit = buyProfit, budget = plan.budget, spent = plan.spent or 0,
        ignoredCount = ignoredCount, filteredOut = filteredOut, notice = Rows.Notice(ctx), status = Rows.Status(ctx) }
end

-- Gold Overview summary across Sell bags and Buy flips (pure addition/negation of already-computed profits).
function Rows.Overview(rows, plan, ignored, vendorPlan)
    local o = { sellProfit = 0, sellReady = 0, sellHold = 0, sellVendor = 0,
        buyProfit = 0, buyCount = 0, budget = plan and plan.budget or nil, spent = plan and plan.spent or 0,
        vendorProfit = 0, vendorCount = 0,
        vendorBudget = (vendorPlan and vendorPlan.budget) or (plan and plan.budget) or nil,
        vendorSpent = vendorPlan and vendorPlan.spent or 0 }
    for _, r in ipairs(rows or {}) do
        if not (ignored and ignored[r.itemID]) then
            if r.kind == "sell" then
                local g = Rows.SellGroup(r)
                if g == "meets" then
                    o.sellReady = o.sellReady + 1
                    if r.profit then o.sellProfit = o.sellProfit + r.profit end
                elseif g == "hold" then o.sellHold = o.sellHold + 1
                elseif g == "vendor" then o.sellVendor = o.sellVendor + 1 end
            elseif r.kind == "flip" and r.shown then
                local isVend = r.route == "vendor" or (r.vendorFlip and r.vendorFlip.qualifies)
                if isVend then
                    local vp = r.vendorPick or (r.route == "vendor" and r.pick or nil)
                    if vp then
                        o.vendorCount = o.vendorCount + 1
                        if vp.profit then o.vendorProfit = o.vendorProfit + vp.profit end
                    end
                end
                if r.route ~= "vendor" and r.pick then
                    o.buyCount = o.buyCount + 1
                    if r.pick.profit then o.buyProfit = o.buyProfit + r.pick.profit end
                end
            end
        end
    end
    return o
end

-- Limited-stock NPC Vendor -> AH arbitrage list (skips items already held in bags/bank/AH).
function Rows.NpcArb(ctx)
    local raw = ctx.npcPicks or {}
    local query = trimLower(ctx.search)
    local picks, profitOf = {}, {}
    for _, p in ipairs(raw) do
        local keep = true
        if query ~= "" then
            local hay = (tostring(p.name or "") .. " " .. tostring(p.npc or "") .. " " .. tostring(p.zone or "")):lower()
            if not hay:find(query, 1, true) then keep = false end
        end
        if keep and not (ctx.ignored and ctx.ignored[p.itemID]) then
            local row = {
                kind = "npc",
                itemID = p.itemID,
                qty = 1,
                buyUnit = p.npcBuy,
                expectedUnit = p.npcBuy,
                sellUnit = p.marketUnit,
                profit = p.profit,
                marginBp = p.marginBp,
                npc = p.npc,
                zone = p.zone,
                faction = p.faction,
                name = p.name,
            }
            profitOf[row] = p.profit
            picks[#picks + 1] = row
        end
    end
    local sortBy = ctx.sortBy or "profit"
    local nameCtx = { itemName = function(id)
        for _, r in ipairs(picks) do if r.itemID == id then return r.name end end
    end }
    table.sort(picks, makeRowSort(sortBy, profitOf, nameCtx, false))
    local out = {}
    local totalProfit = 0
    if #picks == 0 then
        local skipped = ctx.npcSkipped or 0
        out[#out + 1] = {
            kind = "note",
            text = skipped > 0
                and L["All %d profitable NPC recipes are already in stock. Type /st npc all to list them."]:format(skipped)
                or L["No profitable limited-stock NPC recipes found in current AH prices."],
        }
    else
        out[#out + 1] = { kind = "section", text = L["Limited-stock NPC restock (%d to buy, %d already held):"]:format(#picks, ctx.npcSkipped or 0), h = H_SEC }
        for _, r in ipairs(picks) do
            totalProfit = totalProfit + (r.profit or 0)
            out[#out + 1] = {
                kind = "row",
                row = r,
                itemID = r.itemID,
                key = "npc:" .. r.itemID,
                qty = 1,
                unit = Fmt.Coins(r.buyUnit),
                sale = Fmt.Coins(r.sellUnit),
                profit = signed(r.profit),
                margin = r.marginBp and Fmt.Percent(r.marginBp) or L["n/a"],
                level = "high",
                confText = r.zone or "",
                ageText = r.npc or "",
                badgesText = r.faction == "both" and L["Both factions"] or (r.faction or ""),
                line2 = ("%s  ·  %s"):format(r.npc or "", r.zone or ""),
                enabled = false,
            }
        end
    end
    return out, { total = #picks, npcProfit = totalProfit, notice = Rows.Notice(ctx), status = Rows.Status(ctx) }
end

-- ctx = { page = "sell" | "buy" | "vendor", rows, plan, vendorPlan, settings, scan, now, today, sweeping, hasAuctionator,
-- atAH, open = { waiting, other }, house, coverage, reminder, stacks, scanWaiting, lastDay(itemID) }. Returns entries and info.
function Rows.Opportunities(ctx)
    if ctx.page == "vendor" and ctx.vendorMode == "npc" then return Rows.NpcArb(ctx) end
    if ctx.page == "buy" or ctx.page == "vendor" then return Rows.Buy(ctx) end
    return Rows.Sell(ctx)
end

-- The selected row's detail: every number with its source and age, and the confidence factors.
-- d = { name, quality (text), lot = { unit, time } | nil, dateText(day), obs = { {day, copper} } }.
function Rows.Detail(e, ctx, d)
    local r, s, out = e.row, ctx.settings, {}
    local function line(text) out[#out + 1] = text end
    line(L["%s  ·  %s  ·  %d in the stack  ·  Confidence: %s"]:format(d.name or L["Item %d"]:format(r.itemID),
        d.quality or L["quality unknown"], e.qty, e.confText or Rows.Level(e.level)))
    local speed = r.kind == "flip" and Rows.Speed(r)
    local reason = e.reason
    if not reason then
        if not r.profit or e.recovery then reason = Rows.Reason(r, s, ctx)
        elseif r.kind == "sell" then reason = L["Meets your profit goals"]
        elseif ctx.page == "vendor" and ctx.vendorMode ~= "npc" then reason = L["The vendor pays more than the auction price."]
        elseif r.unverifiedDemand then reason = L["UNVERIFIED DEMAND (MAX 1)"]
        elseif r.speculative or ctx.buyMode == "speculative" then reason = L["Speculative"]
        else reason = speed or L["Check the live stack before buying."] end
    end
    table.insert(out, 1, reason)
    local vendor = ctx.page == "vendor" and r.vendorPick
    local priceFrom = #out + 1
    if r.kind == "flip" then
        line(L["Buy price per item: %s (Auctionator, %s)"]:format(Fmt.Coins(r.buyUnit), Fmt.Age(r.age)))
        line((vendor or r.route == "vendor") and L["Sale per item: %s (a vendor pays this)"]:format(Fmt.Coins(vendor and vendor.sellUnit or r.sellUnit))
            or r.route == "rising" and L["Sale per item: %s (rising trend target)"]:format(Fmt.Coins(r.sellUnit))
            or L["Sale per item: %s (trend over %d days)"]:format(Fmt.Coins(r.sellUnit), s.windowDays))
    else
        if r.basisSource == "vendor" then
            line(L["Vendor value per item: %s (game vendor price)"]:format(Fmt.Coins(r.basisUnit)))
        elseif r.basisUnit then
            local date = d.lot and d.lot.time and d.dateText(ns.Rules.Day(d.lot.time)) or L["date unknown"]
            local text = d.lot and d.lot.source == "manual" and L["Purchase cost per item: %s (entered with /st bought, %s)"]
                or L["Purchase cost per item: %s (from your purchase, %s)"]
            line(text:format(Fmt.Coins(r.basisUnit), date))
        end
        if r.expectedUnit then
            line(r.currentIgnored and L["Sale per item: %s (trend only: the current price is from before you bought)"]:format(Fmt.Coins(r.expectedUnit))
                or L["Sale per item: %s (Auctionator, %s)"]:format(Fmt.Coins(r.expectedUnit), Fmt.Age(r.age)))
        end
    end
    local priceTo, notesFrom, summary, evidence = #out, #out + 1, {}, {}
    if r.profit then
        local house = ctx.house == "faction" and L["Faction house, 5% cut per item"] or ctx.house == "neutral" and L["Neutral house, 15% cut per item"]
            or L["The auction house type is unknown. SellThat uses a 15% cut."]
        if vendor and vendor.unitProfit then
            line(L["Profit per item: %s. Profit for %d: %s."]:format(Fmt.Coins(vendor.unitProfit),vendor.qty,Fmt.Coins(vendor.profit)))
        else
            line(L["Projected stack profit: %s. %s"]:format(e.profit, house))
            notesFrom = #out + 1
            summary[1] = { L["Projected stack profit"], e.profit, r.profit }
            if r.marginBp then
                summary[#summary + 1] = { L["Margin"], e.margin }
                notesFrom = notesFrom + 1
            end
            summary[#summary + 1] = { L["Auction house fee"], ctx.house == "faction" and L["Faction house (5%)"]
                or ctx.house == "neutral" and L["Neutral house (15%)"] or L["Unknown (15%)"] }
        end
        if e.row.marginBp == nil then line(L["Margin unavailable. Item cost is zero."]) else line(L["Margin: %s"]:format(e.margin)) end
    end
    if r.provisional then line(L["The sale price uses the current price. There are too few days for a trend."]) end
    if r.kind == "flip" and (not r.listedQty or (vendor and vendor.estimated)) then line(L["Planned quantity. Stock is unknown."]) end
    if not vendor and speed and speed ~= reason then line(speed) end
    if r.kind == "flip" and r.route then
        local pk = vendor or e.row.pick or e.row.specPick
        local risk = pk and pk.riskBp or r.riskBp
        line(risk and L["Profit per %s at risk (cost plus deposit): %s"]:format(Fmt.Coins(10000,"compact"), Fmt.Coins(risk, "projected"))
            or L["Profit per %s at risk is unknown. The vendor price is unknown."]:format(Fmt.Coins(10000,"compact")))
    end
    if r.kind == "sell" and Rows.Suggest(r, true) then line(Rows.Suggest(r, true)) end
    if r.baitUnit then
        line((r.baitUnits == 1 and L["Skipped 1 item listed at %s. The next price is %s."] or L["Skipped 2 items listed at %s. The next price is %s."])
            :format(Fmt.Coins(r.baitUnit), Fmt.Coins(r.currentUnit)))
    end
    local decisionEnd, evidenceEnd = #out, #out
    if r.conf then
        local f = r.conf.factors
        line(L["Price days in %d days: %d. Highest price is %s of the lowest. Seen on %s of scan days."]:format(s.windowDays, f[1].value,
            f[2].value and L["%d%%"]:format(f[2].value) or L["unknown"], f[3].value and L["%d%%"]:format(f[3].value) or L["unknown"]))
        evidenceEnd = #out
        evidence = {
            { L["Price days"], L["%d/%d"]:format(f[1].value, s.windowDays) },
            { L["Highest vs. lowest"], f[2].value and L["%d%%"]:format(f[2].value) or L["unknown"] },
            { L["Seen on scan days"], f[3].value and L["%d%%"]:format(f[3].value) or L["unknown"] },
        }
        if r.conf.capped then line(L["Confidence is limited because %s."]:format(CAPS[r.conf.capped] or L["there are few price days"])) end
        line(L["Ratings describe price evidence, not a chance of sale."])
    end
    local credits = ns.OutsideData and ns.OutsideData.ItemCredits and ns.OutsideData.ItemCredits(r.itemID)
    if credits then line(L["History attribution: %s"]:format(credits)) end
    local sourceEnd = #out
    local hint = ns.OutsideData and ns.OutsideData.TimingHint and ns.OutsideData.TimingHint(r.itemID)
    if hint then
        local DAYS = { [0] = L["Sun"], [1] = L["Mon"], [2] = L["Tue"], [3] = L["Wed"], [4] = L["Thu"], [5] = L["Fri"], [6] = L["Sat"] }
        local wd = DAYS[hint.peakWeekday] or L["unknown"]
        if hint.discountBp > 0 then
            line(L["Timing hint: off-peak (-%s); typical peak %s %02d:00 UTC."]:format(Fmt.Percent(hint.discountBp), wd, hint.peakHourUtc))
        else
            line(L["Timing hint: typical peak %s %02d:00 UTC (+%s spread)."]:format(wd, hint.peakHourUtc, Fmt.Percent(hint.spreadBp)))
        end
    end
    if d.itemStats and d.itemStats.posts and d.itemStats.posts > 0 then
        local st = d.itemStats
        local realizedText = st.realized ~= nil and signedExact(st.realized) or L["unknown"]
        if st.avgSaleHours ~= nil then
            line(L["Your ledger: %d posted (%d sold, %d expired) · Realized %s · Avg sale %dh"]:format(
                st.posts, st.sold, st.expired, realizedText, st.avgSaleHours))
        else
            line(L["Your ledger: %d posted (%d sold, %d expired) · Realized %s"]:format(
                st.posts, st.sold, st.expired, realizedText))
        end
    end
    local factsEnd, days = #out, {}
    if #d.obs > 0 then
        for i = #d.obs, math.max(1, #d.obs - 13), -1 do
            days[#days + 1] = L["%s: %s"]:format(d.dateText(d.obs[i].day), Fmt.Coins(d.obs[i].copper))
        end
        line(L["Daily prices: %s"]:format(table.concat(days, ", ")))
    end
    line(L["Deposit at risk: unknown until you post."])
    local function section(first, last) return table.concat(out, "\n\n", first, last) end
    local parts = {
        reason = reason, head = out[2], prices = section(priceFrom, priceTo),
        body = section(priceTo + 1, decisionEnd),
        summary = summary, evidence = evidence, notes = section(notesFrom, decisionEnd),
        stack = L["%s · %d in the stack · Confidence: %s"]:format(d.quality or L["quality unknown"], e.qty, e.confText or Rows.Level(e.level)),
        source = section(evidenceEnd + 1, sourceEnd),
        facts = section(sourceEnd + 1, factsEnd),
        daily = table.concat(days, "\n"), deposit = out[#out],
    }
    return table.concat(out, "\n"), parts
end

---- Finance -------------------------------------------------------------------------------------------

local SOURCE_NAMES = {
    quest = L["Quest rewards"], ahSale = L["Auction house sales"], ahBuy = L["Auction house purchases"],
    ahFee = L["AH deposits and cuts"], vendorSale = L["Vendor sales"], vendorBuy = L["Vendor purchases"], loot = L["Loot"],
    mail = L["Mail and trade"], repair = L["Repairs"], flight = L["Flight paths"], training = L["Training"],
    other = L["Other (unknown)"],
}

function Rows.SourceName(src) return SOURCE_NAMES[src] or L["Other (unknown)"] end

local DEPOSIT_SOURCE = { client = L["quoted by the game"], money = L["from your gold change"], estimate = L["estimated"] }
Rows.MAX_POSTINGS = 60
Rows.MAX_PERF = 10

-- One per-item realized performance row (ST-010): top performer (ranked by personal RoC/day) or capital trap
-- (losing or deposit-burning item, with 1-click Ignore when not already ignored).
local function perfEntry(r, perfKind, ignored)
    local winText = r.winRateBp ~= nil and Fmt.Percent(r.winRateBp) or L["n/a"]
    local rocText = r.rocPerDayBp ~= nil and L["%s/d"]:format(Fmt.Percent(r.rocPerDayBp)) or L["n/a"]
    local burnText = r.depositBurn ~= nil and Fmt.Coins(r.depositBurn) or L["unknown"]
    local realText = r.realized ~= nil and signedExact(r.realized) or L["unknown"]
    local holdText = Fmt.Duration(r.medianHoldHours)
    local cols = perfKind == "winner"
        and { winText, rocText, realText }
        or { winText, burnText, realText }
    local line2
    if perfKind == "winner" then
        line2 = L["%d sold, %d expired  ·  Hold %s  ·  Deposits lost %s"]:format(r.sold or 0, r.expired or 0, holdText, burnText)
    elseif ignored then
        line2 = L["%d sold, %d expired  ·  Hold %s  ·  Ignored"]:format(r.sold or 0, r.expired or 0, holdText)
    else
        line2 = L["%d sold, %d expired  ·  Hold %s"]:format(r.sold or 0, r.expired or 0, holdText)
    end
    return {
        kind = "perf",
        perfKind = perfKind,
        key = "perf:" .. perfKind .. ":" .. tostring(r.itemID),
        itemID = r.itemID,
        text = r.itemName or L["Item %d"]:format(r.itemID or 0),
        cols = cols,
        line2 = line2,
        ignored = ignored and true or nil,
        canIgnore = perfKind == "trap" and not ignored,
        h = 40,
    }
end
Rows.PerfEntry = perfEntry

-- One finished flip posting as a selectable ledger row: item, quantity, posting and finish dates, cost per item,
-- deposit with its source, projected against realized. Money text comes from Format; unknown stays "unknown".
local function postingEntry(p, f, selected)
    local day = ns.Rules.Day
    local posted = p.time and f.dateText(day(p.time)) or L["date unknown"]
    local projected = p.projected ~= nil and signed(p.projected) or L["unknown"]
    local realized = p.realized ~= nil and Fmt.Coins(p.realized) or L["unknown"]
    local e = { kind = "flip", key = "p" .. p.id, id = p.id, posting = p, itemID = p.itemID, selected = selected,
        text = p.itemName or L["Item %d"]:format(p.itemID or 0), qtyText = L["x%d"]:format(p.qty or 0),
        cols = { f.dateText(p.day), projected, realized }, h = selected and 56 or 40 }
    local line = { L["Posted %s. Cost %s each. Deposit %s (%s)."]:format(posted,
        p.basisUnit ~= nil and Fmt.Coins(p.basisUnit) or L["unknown"],
        p.deposit ~= nil and Fmt.Coins(p.deposit) or L["unknown"], DEPOSIT_SOURCE[p.depositSource] or L["source unknown"]) }
    if p.route == "vendor" then
        line = { L["Sold %s. Cost %s each."]:format(posted, Fmt.Coins(p.basisUnit)) }
    end
    if p.bidOnly then line[#line + 1] = L["Minimum bid used."] end
    e.line2 = table.concat(line, "  ")
    e.line3 = selected and L["%s Exact projected %s. Exact realized %s."]:format(p.expired and L["Expired. The deposit is lost."] or L["Sold."],
        p.projected ~= nil and Fmt.Coins(p.projected) or L["unknown"], realized) or nil
    return e
end
Rows.PostingEntry = postingEntry

-- f = { from, to, sources = Fin.Sources(...), balances = points, flips = summary, postings = Ledger:Finished(...),
-- lots = { qty, cost }, names = { key = name }, dateText(day), mode = "chart" | "values", selected = source | nil,
-- selDay = day | nil, selPost = posting id | nil }. Entry heights: e.h when fixed; notes are measured by the report.
local strategies = {
    { "own", L["Your sales"] }, { "outside", L["Market sales"] }, { "days", L["Speculative"] },
    { "rising", L["Rising only"] }, { "vendor", L["AH to vendor flips"] }, { "unknown", L["Other (unknown)"] },
}

local function elapsed(seconds)
    if not seconds then return L["unknown"] end
    return L["%dh %02dm %02ds"]:format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function attribution(via)
    if via == "find" then return L["Find"] end
    if via == "auto" then return L["Auto export"] end
    if via == "list" then return L["List export"] end
    if via == "manual" then return L["Manual entry"] end
    return L["Uncertain match"]
end

local function scorecard(add, r, h)
    if not r then return end
    if r.unmatched > 0 then add({ kind = "note", text = L["%d units held without a matching pick."]:format(r.unmatched) }) end
    for id, gap in pairs(r.gaps) do
        add({ kind = "note", text = L["Item %d · %d units outside bags with no confirmed sale."]:format(id, gap) })
    end
    if #r.details == 0 then return end
    local function cells(kind, name, a, b, c)
        add({ kind = kind, text = name, cols = { a, b, c }, h = h })
    end
    cells("header", L["Matched flips"], L["Active time"], L["Realized"], L["Gold/hour"])
    cells("line", L["Finished"], elapsed(r.seconds), r.finished > 0 and signedExact(r.net) or L["unknown"], signedExact(r.hourly))
    local small = r.finished < 3 or r.seconds < 900
    if small then
        add({ kind = "note", text = L["Small sample. Rates can change quickly. Collection time includes mail delay."] })
    end
    if next(r.via) then
        local counts = {}
        for _, via in ipairs({ "find", "list", "auto", "manual", "uncertain" }) do
            counts[#counts + 1] = L["%s ×%d"]:format(attribution(via), r.via[via] or 0)
        end
        add({ kind = "note", text = table.concat(counts, " · ") })
    end
    if r.mixed > 0 then add({ kind = "note", text = L["Excluded %d results with mixed lots or missing costs."]:format(r.mixed) }) end
    add({ kind = "note", text = L["Strategies use picks from this period. Holding time ends at collection. Use /st history for details."] })
    for _, pair in ipairs(strategies) do
        local t = r.rows[pair[1]]
        if t then
            cells("header", pair[2], L["Win rate"], L["Units sold"], L["Avg. hold"])
            cells("line", L["%d bought from %d picks"]:format(t.bought, t.count),
                Fmt.Percent(t.winRate), Fmt.Percent(t.soldRate), elapsed(t.hold))
            if t.bought > 0 then
                cells("line", L["Finished"], L["%d/%d"]:format(t.wins, t.closed), L["%d/%d"]:format(t.sold, t.qty), tostring(t.timed))
                cells("line", L["Held today"], Fmt.Coins(t.held), L["Realized"], signedExact(t.net))
            end
            if t.incomplete then
                add({ kind = "note", text = L["Incomplete results"] })
                if t.missing > 0 then add({ kind = "note", text = L["%d units unaccounted for."]:format(t.missing) }) end
            end
            if not small and t.bought > 0 and t.closed < 3 then
                add({ kind = "note", text = L["Small sample. Rates can change quickly. Collection time includes mail delay."] })
            end
            local coverage = {}
            for _, h in ipairs(ns.Trades.HOURS) do
                local v = t.coverage[h]
                if v and v.due > 0 then coverage[#coverage + 1] = L["%dh %s"]:format(h, L["%d/%d"]:format(v.seen, v.due)) end
            end
            if #coverage > 0 then add({ kind = "note", text = L["Verified checks due · %s"]:format(table.concat(coverage, " · ")) }) end
            if t.compared > 0 then
                cells("header", pair[2], L["Picks"], L["Projected"], L["Realized"])
                cells("line", L["Plan vs. actual"], tostring(t.compared), signedExact(t.expected), signedExact(t.actual))
            end
            if t.checked > 0 then
                cells("line", L["Target reached"], L["%d/%d"]:format(t.hit, t.checked), L["Unbought hits"], tostring(t.missed))
            end
        end
    end
end

function Rows.History(results, itemID, name, now)
    local lines, count = {}, 0
    local function line(text) lines[#lines + 1] = text end
    for i = #results.details, 1, -1 do
        local d = results.details[i]
        local s = d.signal
        if not itemID or s.itemID == itemID then
            local label = L["Other (unknown)"]
            for _, pair in ipairs(strategies) do if pair[1] == s.strategy then label = pair[2] end end
            line(L["#%d %s ×%d · %s · %s"]:format(s.id, name(s.itemID) or s.itemID, s.qty, label, Fmt.Since(now - s.time)))
            line(L["Buy %s → target %s · cut each %s · lost deposits %s · plan %s"]:format(
                Fmt.Coins(s.buyUnit), Fmt.Coins(s.target), Fmt.Coins(s.cutUnit), Fmt.Coins(s.burn), signedExact(s.profit)))
            if s.route ~= "vendor" then
                line(L["Lowest quantity %s · next %s"]:format(s.lowQty or L["unknown"], Fmt.Coins(s.nextPrice)))
                local checks = {}
                for _, h in ipairs(ns.Trades.HOURS) do
                    local c = s.checks[h]
                    local issue = s.rejected and s.rejected[h]
                    local value = issue == "own" and L["Own listing"] or issue and L["Partial page"] or L["unknown"]
                    if c and c.verified then value = c.price and Fmt.Coins(c.price) or L["No listings"] end
                    checks[#checks + 1] = L["%dh %s"]:format(h, value)
                end
                line(table.concat(checks, " · "))
            end
            for _, b in ipairs(s.buys or {}) do
                line(table.concat({ L["Bought %d for %s"]:format(b.qty, Fmt.Coins(b.total)),
                    attribution(b.source == "manual" and "manual" or b.via) }, " · "))
            end
            if d.incomplete then line(L["Incomplete results"]) end
            if d.missing > 0 then line(L["%d units unaccounted for."]:format(d.missing)) end
            for _, p in ipairs(d.events) do
                local status = p.status == "sold" and L["Sold."] or p.status == "open" and L["Open now"]
                    or p.returnReason == "cancelled" and L["Cancelled"] or L["Expired. The deposit is lost."]
                line(L["#%d ×%d · %s · %s · net %s"]:format(p.id, p.qty, Fmt.Coins(p.buyout or p.bid or p.vendorUnit),
                    status, signedExact(p.realized)))
            end
            count = count + 1
            if count == 5 then break end
        end
    end
    if count == 0 then line(L["No recorded picks."]) end
    return lines
end

function Rows.Finance(f)
    local out = {}
    local function add(e) out[#out + 1] = e end
    local money = function(v) return Fmt.Coins(v) end
    local src = f.sources
    local H = ns.Layout.SECTION_H
    if f.flow then
        local group = f.channel
        local function movement(label, r, key)
            add({ kind = "line", text = label, source = key, selected = key and key == f.selected, h = H,
                cols = { money(r.received), money(r.paid), signedExact(r.net) } })
        end
        local cols = { L["Received"], L["Paid"], L["Net"] }
        if f.mode == "values" then
            add({ kind = "header", text = L["Daily net gold"], cols = cols, h = H })
            for i = #f.flow.days, 1, -1 do
                local row = f.flow.days[i]
                movement(f.dateText(row.day), row[group])
            end
        end
        if group ~= "both" then
            add({ kind = "header", text = L["Money by source"], cols = cols, h = H })
            for _, r in ipairs(src.rows) do
                if ns.Finance.Channel(r.source) == group then movement(Rows.SourceName(r.source), r, r.source) end
            end
            movement(L["Total"], f.flow[group])
            add({ kind = "header", text = L["Flip results"], cols = { "", L["Projected"], L["Realized"] }, h = H })
            local n = 0
            for _, p in ipairs(f.postings.done) do
                if (p.route == "vendor") == (group == "vendor") then
                    n = n + 1
                    if n > Rows.MAX_POSTINGS then break end
                    add(postingEntry(p, f, f.selPost == p.id))
                end
            end
            if n == 0 then add({ kind = "note", text = L["No flips finished in this period."] }) end
            return out
        end
        add({ kind = "header", text = L["All gold sources"], h = H })
    end
    scorecard(add, f.results, H)
    if f.trading then
        local rows = f.trading.strategies
        if next(rows) then
            add({ kind = "header", text = L["Closed by strategy"], cols = { L["Finished"], L["Projected"], L["Realized"] }, h = H })
            local function strategy(key, label)
                local t = rows[key]
                if t then add({ kind = "line", text = label, h = H,
                    cols = { tostring(t.count), signedExact(t.projected), signedExact(t.realized) } }) end
            end
            for _, pair in ipairs(strategies) do strategy(pair[1], pair[2]) end
        end
        local ages = f.trading.ages
        if next(ages) then
            add({ kind = "header", text = L["Held today"], cols = { "", L["Qty"], L["Purchase cost"] }, h = H })
            for _, key in ipairs({ 30, 14, 7, 0, "unknown" }) do
                local t = ages[key]
                if t then
                    local label = key == "unknown" and L["unknown age"] or key == 30 and L["30+ days"]
                        or L["%d–%d days"]:format(key, key == 14 and 29 or key == 7 and 13 or 6)
                    add({ kind = "line", text = label, h = H, cols = { "", tostring(t.qty), money(t.cost) } })
                end
            end
        end
    end
    -- the full dated table replaces the chart block in Daily values mode
    if f.mode == "values" then
        add({ kind = "header", text = L["Daily balances"], cols = { "", L["Characters"], L["On hand"] }, h = H })
        for i = #f.balances, 1, -1 do
            local p = f.balances[i]
            add({ kind = "day", text = f.dateText(p.day), day = p.day, key = "d" .. p.day, selected = f.selDay == p.day, h = H,
                cols = { "", L["%d characters"]:format(#p.chars), money(p.value) } })
        end
    end
    -- the selected point (the last one by default) and the characters included in it
    local last = f.balances[#f.balances]
    local pt = last
    if f.selDay then for _, p in ipairs(f.balances) do if p.day == f.selDay then pt = p end end end
    add({ kind = "header", text = L["Included characters (%d)"]:format(pt and #pt.chars or 0), h = H,
        cols = { pt and f.dateText(pt.day) or "", "", pt and money(pt.value) or "" } })
    if not pt then add({ kind = "note", text = L["SellThat has no gold record for this character."] }) end
    for _, c in ipairs(pt and pt.chars or {}) do
        add({ kind = "char", text = f.names[c.key] or L["unknown"], h = H, cols = { f.dateText(c.day), c.carried and L["Last known"] or "", money(c.value) } })
    end
    -- what SellThat has recorded for every character (moved from the Finance settings page)
    add({ kind = "header", text = L["Recorded characters"], cols = { "", "", "" }, h = H })
    add({ kind = "note", text = L["SellThat records each change of your gold and its source."] })
    for _, c in ipairs(f.coverage or {}) do
        add({ kind = "note", text = L["%s: last record %s"]:format(c.name, c.last and f.dateText(c.last) or L["never"]) })
    end
    if #(f.coverage or {}) == 0 then add({ kind = "note", text = L["Log in with a character to include its gold."] }) end
    add({ kind = "header", text = L["Money by source"], cols = { L["Received"], L["Paid"], L["Net"] }, h = H })
    if not src.first then
        add({ kind = "note", text = L["No source records for these dates."] })
    else
        if src.first > f.from then add({ kind = "note", text = L["Source records start on %s."]:format(f.dateText(src.first)) }) end
        add({ kind = "line", text = L["On hand"], source = "balance", selected = f.selected == nil, cols = { "", "", "" }, h = H })
        for _, r in ipairs(src.rows) do
            add({ kind = "line", text = Rows.SourceName(r.source), source = r.source, selected = f.selected == r.source, h = H,
                cols = { money(r.received), money(r.paid), signedExact(r.net) } })
        end
        -- change the game made while SellThat was not watching: its own line, so the table sums to the purse change
        local gap, tr, tp = src.gap, src.total.received, src.total.paid
        if gap ~= 0 then
            add({ kind = "line", text = L["Unrecorded change"], unrecorded = true, h = H,
                cols = { money(gap > 0 and gap or 0), money(gap < 0 and -gap or 0), signedExact(gap) } })
            if gap > 0 then tr = tr + gap else tp = tp - gap end
        end
        add({ kind = "line", text = L["Total"], total = true, h = H, cols = { money(tr), money(tp), signedExact(src.total.net + gap) } })
        if src.gap ~= 0 then add({ kind = "note", text = L["Change seen while SellThat was not watching: %s. It is not counted as income."]:format(signedExact(src.gap)) }) end
    end
    local fl = f.flips
    add({ kind = "header", text = L["Flip results"], cols = { L["Finished"], L["Projected"], L["Realized"] }, h = H })
    if fl.flip.matched == 0 then add({ kind = "note", text = L["No flips finished in this period."] }) end
    add({ kind = "line", text = L["Matched flips"], h = H, cols = { tostring(fl.flip.matched), signed(fl.flip.projected), money(fl.flip.realized) } })
    if fl.vendorFlip and fl.vendorFlip.count > 0 then
        add({ kind = "line", text = L["AH to vendor flips"], h = H, cols = { tostring(fl.vendorFlip.count), signed(fl.vendorFlip.realized), money(fl.vendorFlip.realized) } })
    end
    add({ kind = "line", text = L["All matched postings"], h = H, cols = { tostring(fl.matched), signed(fl.projected), money(fl.realized) } })
    local post = f.postings or { done = {}, incomplete = {} }
    for i, p in ipairs(post.done) do
        if i > Rows.MAX_POSTINGS then
            add({ kind = "note", text = L["The %d most recent finished flips are listed. The totals include all of them."]:format(Rows.MAX_POSTINGS) })
            break
        end
        add(postingEntry(p, f, f.selPost == p.id))
    end
    if #post.incomplete > 0 then
        add({ kind = "header", text = L["Incomplete results"], cols = { "", "", "" }, h = H })
        for i, p in ipairs(post.incomplete) do
            if i > Rows.MAX_POSTINGS then break end
            add(postingEntry(p, f, f.selPost == p.id))
        end
    end
    if fl.noNumber > 0 then add({ kind = "note", text = L["Incomplete results: %d finished postings miss a cost or a deposit."]:format(fl.noNumber) }) end
    if fl.limited > 0 then add({ kind = "note", text = L["Earlier records with limited details: %d."]:format(fl.limited) }) end
    add({ kind = "line", text = L["Sales without a matching posting"], h = H, cols = { tostring(fl.unmatched.count), "", money(fl.unmatched.net) } })
    -- Per-item realized attribution (ST-010): Top performers (ranked by RoC/day) and Capital traps (with 1-click Ignore).
    local perf = f.performance
    if perf then
        local winners, traps = perf.winners or {}, perf.traps or {}
        if #winners > 0 then
            add({ kind = "header", text = L["Top performers"], cols = { L["Win rate"], L["RoC/day"], L["Realized"] }, h = H })
            for i, r in ipairs(winners) do
                if i > Rows.MAX_PERF then
                    add({ kind = "note", text = L["Showing top %d of %d items."]:format(Rows.MAX_PERF, #winners) })
                    break
                end
                local ign = f.isIgnored and r.itemID and f.isIgnored(r.itemID) or false
                add(perfEntry(r, "winner", ign))
            end
        end
        if #traps > 0 then
            add({ kind = "header", text = L["Capital traps"], cols = { L["Win rate"], L["Deposits lost"], L["Realized"] }, h = H })
            for i, r in ipairs(traps) do
                if i > Rows.MAX_PERF then
                    add({ kind = "note", text = L["Showing top %d of %d items."]:format(Rows.MAX_PERF, #traps) })
                    break
                end
                local ign = f.isIgnored and r.itemID and f.isIgnored(r.itemID) or false
                add(perfEntry(r, "trap", ign))
            end
        end
    end
    add({ kind = "header", text = L["Open now"], cols = { "", "", "" }, h = H })
    add({ kind = "line", text = L["Open postings"], h = H, cols = { tostring(fl.open), "", "" } })
    add({ kind = "line", text = L["Bought and unsold"], h = H, cols = { tostring(f.lots.qty), "", money(f.lots.cost) } })
    if (f.lots.legacy or 0) > 0 then
        add({ kind = "note", text = L["Earlier purchases without a character: %d items. They are not counted above."]:format(f.lots.legacy) })
    end
    local nw = f.netWorth
    if nw and (nw.ahValue > 0 or nw.invValue > 0) then
        add({ kind = "header", text = L["Realm net worth"], cols = { "", "", "" }, h = H })
        add({ kind = "line", text = L["Liquid gold"], h = H, cols = { "", "", money(nw.liquid) } })
        add({ kind = "line", text = L["Active auctions"], h = H, cols = { tostring(nw.ahUnits or 0), "", money(nw.ahValue) } })
        add({ kind = "line", text = L["Alt inventory"], h = H, cols = { tostring(nw.invUnits or 0), "", money(nw.invValue) } })
        add({ kind = "line", text = L["Total net worth"], total = true, h = H, cols = { "", "", money(nw.total) } })
        if (nw.unpricedUnits or 0) > 0 then
            add({ kind = "note", text = L["%d held units have no price estimate and are excluded."]:format(nw.unpricedUnits) })
        end
    end
    return out
end
