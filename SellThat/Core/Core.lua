-- The controller: saved data, the daily price sweep, the snapshot for the engine, the flip plan and the loop
-- buy -> post -> sell (purchases from mail invoices, posts from the AH hooks, sales from mail invoices).
-- No money arithmetic here: every figure comes from ns.Rules through Engine, Flips and Ledger.
local _, ns = ...
local A, R, F, E, L = ns.Adapter, ns.Rules, ns.Flips, ns.Engine, ns.L

local Core = { listeners = {}, announced = {}, inflight = {}, watch = {}, staged = {}, seenVendor = {} }
ns.Core = Core

local CHUNK = 400

---- Data ----------------------------------------------------------------------------------------------

function Core.Now() return A.ServerTime() end
function Core.Today() local t = Core.Now(); return t and R.Day(t) end
local function foundation()
    return ns.CheckThat and ns.CheckThat.FoundationActive()
end

function Core.Activity()
    if foundation() then Core.lastAction = nil; return end
    if not (ns.db and ns.db.trades and ns.Trades) then return end
    if A.AFK() then Core.lastAction = nil; return end
    Core.lastAction = ns.Trades.Activity(ns.db.trades, Core.lastAction, A.CharKey(), Core.Now())
end

function Core.Signal(p, action, now, owner)
    if foundation() then return end
    if not (ns.Trades and ns.db and ns.db.trades and p) then return end
    return ns.Trades.Record(ns.db.trades, p, owner or A.CharKey(), Core.marketKey, now or Core.Now(), action)
end

local function bagCountMap()
    local stacks, complete = A.BagStacks()
    if not complete then return end
    local bags = {}
    for _, stack in ipairs(stacks) do bags[stack.itemID] = stack.qty end
    return bags
end

function Core.TradeResults(owners, from, to)
    return ns.Trades.Results(ns.db.trades, ns.db.ledger.postings, ns.db.lots, owners, from, to,
        Core.Now(), A.CharKey(), bagCountMap())
end

function Core.Settings() return ns.db and ns.db.settings or ns.Defaults.settings end

-- Whether the Auction House features run now: the player's switch, paused for a Self-Found character.
function Core.AuctionsOn() return Core.Settings().auctionsEnabled ~= false and not A.SelfFound() end

-- Days of price history kept per item (G1.7): up to ns.Prices.MAX_DAYS; the byte budget trims older days first.
function Core.KeepDays() return ns.Prices.MAX_DAYS - 1 end

-- Days the trim never touches: the trend window plus the price age limit.
function Core.ProtectedDays()
    local s = Core.Settings()
    return s.windowDays + s.maxAgeDays
end

-- Market bucket key: separate Auction Houses get separate price histories (realm + faction on legacy AH, realm on
-- modern cross-faction AH, "default" when the client has no realm name). Chosen by API presence, never client name.
function Core.MarketKey()
    local realm = A.RealmName()
    local modern = A.Has("C_AuctionHouse.PostItem")
    if not modern then
        local faction = A.PlayerFaction()
        if realm and faction then return realm .. "-" .. faction end
        if realm then return realm end
        if faction then return "default-" .. faction end
        return "default"
    end
    return realm or "default"
end

-- Running byte total of the active market's stored price strings, kept O(1) per write.
local function priceBytes()
    if not Core.priceBytes then Core.priceBytes = ns.Prices.Bytes(ns.db.prices) end
    return Core.priceBytes
end

-- Bytes used by other market buckets so the account-wide 2 MB SavedVariables limit is respected across realms.
local function otherMarketBytes()
    local markets = ns.db and ns.db.markets
    if type(markets) ~= "table" then return 0 end
    local n = 0
    for k, m in pairs(markets) do
        if k ~= Core.marketKey and type(m) == "table" and type(m.prices) == "table" then
            n = n + ns.Prices.Bytes(m.prices)
        end
    end
    return n
end

-- Trims the price history to the byte budget. Called at the end of a sweep, never per refresh. Once a day the trim
-- also ages every history against today and rewrites old table values (Prices.TrimJob opts). While it runs no
-- sweep writes prices: a sweep asked for meanwhile starts when the trim ends.
function Core.TrimPrices()
    local today = Core.Today()
    if not (today and ns.db) then return end
    if Core.trimming then return end
    local upkeep = ns.db.agedDay ~= today
    local budget = math.max(0, ns.Prices.BUDGET - otherMarketBytes())
    local job = ns.Prices.TrimJob(ns.db.prices, priceBytes(), budget, today - Core.ProtectedDays(),
        upkeep and { today = today, keepDays = Core.KeepDays() } or nil)
    Core.trimming = true
    local function finish()
        Core.trimming = false
        if Core.sweepAfterTrim then local t = Core.sweepAfterTrim; Core.sweepAfterTrim = false; Core.Sweep(t ~= true and t or nil)
        else Core.UpdateItems({}) end
    end
    local function step()
        local ok, done = pcall(job.Step, job, CHUNK)
        if not ok then Core.priceBytes = nil; ns.Log.Failure("prices", done); return finish() end
        if not done then
            if A.After(0, step) then return end
            return step()
        end
        Core.priceBytes = job.total
        if upkeep then ns.db.agedDay = today end
        if job.cut > 0 or job.dropped > 0 or job.converted > 0 then
            ns.Log.Record("prices", ("trimmed days=%d items=%d bytes=%d"):format(job.cut, job.dropped, job.total))
        end
        finish()
    end
    step()
end

-- Daily observations of an item, oldest first ({ day, copper }). Merges optional outside history when active,
-- with live Auctionator / local observations always winning on any overlapping day.
function Core.PriceObs(itemID)
    local localObs = ns.Prices.Decode(ns.db.prices[itemID])
    if ns.OutsideData and ns.Integrations and ns.Integrations.Active("outside") then
        return ns.OutsideData.Merge(localObs, itemID)
    end
    return localObs
end
local expand = Core.PriceObs

-- The last read of each item this session ({ price, age }). Auctionator counts an age from local midnight and
-- SellThat counts days in UTC, so one scan read again later could land on two price days. A read with the same
-- price and an age that did not fall is the same scan seen later: it adds no price day. Returns true for a new read.
local seenPrice, seenAge = {}, {}
local function isNewRead(id, price, age)
    local p, a = seenPrice[id], seenAge[id]
    if p == price and a ~= nil and age >= a then return false end
    seenPrice[id], seenAge[id] = price, age
    return true
end

-- The day of a live result. It wins over Auctionator's stored price until a later scan or search stores a price of the
-- same item. That one is newer, even when it repeats the older price.
local liveRead = {}
local function storedAfterLive(id)
    if liveRead[id] then liveRead[id], seenPrice[id], seenAge[id] = nil, nil, nil end
    -- The listings seen at another price are gone: they must not limit the quantity at the new one.
    local book, stored = Core.books[id], ns.Auctionator.Quote(id)
    if book and stored and stored ~= book.price then
        Core.books[id], Core.liveMinQty[id], Core.liveMinPrice[id], Core.liveQty[id] = nil, nil, nil, nil
    end
end
local function confirmScan()
    local ids = {}
    for id in pairs(liveRead) do ids[id] = true end
    for id in pairs(Core.books) do ids[id] = true end
    for id in pairs(ids) do storedAfterLive(id) end
end

-- The only writer of ns.db.prices: one compact string per item (Model/Prices.lua).
function Core.Observe(itemID, day, copper)
    if not (R.Price(copper) and R.IsCopper(day)) then return end
    local old = ns.db.prices[itemID]
    -- The same price as the newest stored day, on that day or an earlier one, tells nothing new: skip the rewrite
    -- of the string (a sweep reads every item) and never add a second price day for one read.
    local lastDay, lastCopper = ns.Prices.Last(old)
    if lastDay and lastCopper == copper and day <= lastDay then return end
    local total = priceBytes() -- counted before the write
    local new = ns.Prices.Add(old, day, copper, Core.KeepDays())
    ns.db.prices[itemID] = new
    Core.priceBytes = total - (type(old) == "string" and #old or 0) + #new
end

-- Cached item name without triggering server item loads (safe for off-screen search filtering, G1.1).
function Core.CachedItemName(itemID)
    if ns.db and ns.db.names and ns.db.names[itemID] then return ns.db.names[itemID] end
    local name = A.CachedItemName and A.CachedItemName(itemID) or nil
    if name and ns.db and ns.db.names then ns.db.names[itemID] = name end
    return name
end

function Core.ItemName(itemID)
    local cached = Core.CachedItemName(itemID)
    if cached then return cached end
    local name = A.ItemInfo(itemID)
    if name then
        if ns.db and ns.db.names then ns.db.names[itemID] = name end
        return name
    end
    return ns.db and ns.db.names and ns.db.names[itemID] or nil
end

local function rememberVendor(itemID, sell)
    if type(itemID) ~= "number" or type(sell) ~= "number" or sell <= 0 then return end
    Core.seenVendor[itemID] = sell
    if ns.db and ns.db.vendorSell then ns.db.vendorSell[itemID] = sell end
end

function Core.VendorSellPrice(itemID)
    local live = A.CachedSellPrice(itemID)
    if live ~= nil then
        rememberVendor(itemID, live)
        return live
    end
    local seen = Core.seenVendor[itemID] or (ns.db and ns.db.vendorSell and ns.db.vendorSell[itemID])
    if seen ~= nil then return seen end
    return ns.VendorData and ns.VendorData.SellPrice(itemID) or nil
end

local function vendorUnit(itemID)
    local _, sell = A.ItemInfo(itemID)
    if sell ~= nil then
        rememberVendor(itemID, sell)
        return sell
    end
    local seen = Core.seenVendor[itemID] or (ns.db and ns.db.vendorSell and ns.db.vendorSell[itemID])
    if seen ~= nil then return seen end
    return ns.VendorData and ns.VendorData.SellPrice(itemID) or nil
end

-- The price a Sell row compares with now: the lowest one, or the next one after a bait in today's search. Then its age.
function Core.SellPrice(itemID, obs)
    local cur, age = R.Current(obs or Core.PriceObs(itemID), Core.Today(), Core.Settings().maxAgeDays)
    return age == 0 and Core.SkipBait(itemID, cur) or cur, age
end

-- A price of today, or the next one when today's search shows that it is a bait.
function Core.SkipBait(itemID, price)
    local day = ns.db.junkDepth and ns.db.junkDepth[Core.Today()]
    return type(day) == "table" and R.SkipBait(day[itemID], price) or price
end

-- Settings that change which scan items qualify as flips (a change re-sweeps; the budget only re-plans).
Core.FLIP_SETTINGS = { minProfit = true, minMarginBp = true, maxAgeDays = true, windowDays = true, minPoints = true,
    flipQty = true, house = true, requireSupply = true }

function Core.House(settings)
    local s = (settings or Core.Settings()).house
    if s == "faction" or s == "neutral" then return s end
    if s == "auto" then return ns.state.house end
    return nil
end

---- Snapshot, rows and the flip plan ------------------------------------------------------------------

-- The bags only: flip rows come from the sweep (Core.flips). Every bag item is watched for item data.
function Core.Snapshot(flips)
    local settings = Core.Settings()
    local od = ns.OutsideData
    local snap = { today = Core.Today(), house = Core.House(), bags = {}, prices = {}, orderBook = {}, rows = flips or Core.flips,
        rowsSorted = true } -- the cached flips are sorted when they are built; Engine merges the bag rows into them
    local depth = ns.db and ns.db.junkDepth
    snap.depth = type(depth) == "table" and snap.today and type(depth[snap.today]) == "table" and depth[snap.today] or nil
    local bagCounts = {}
    for _, s in ipairs(A.BagStacks()) do
        local unit, _, _, time = F.Basis(ns.db.lots, s.itemID, A.CharKey())
        Core.watch[s.itemID] = true
        bagCounts[s.itemID] = (bagCounts[s.itemID] or 0) + (s.qty or 0)
        snap.bags[#snap.bags + 1] = { itemID = s.itemID, qty = s.qty, vendorUnit = vendorUnit(s.itemID), purchaseUnit = unit,
            purchaseDay = time and R.Day(time) or nil, spot = s.spots and s.spots[1] }
        snap.prices[s.itemID] = expand(s.itemID)
        if od and od.OrderBook then
            local ob = od.OrderBook(s.itemID, snap.today, settings.maxAgeDays)
            if ob ~= nil then snap.orderBook[s.itemID] = ob end
        end
        if od and od.Speed then
            local spd = od.Speed(s.itemID, snap.today, settings.windowDays)
            if spd ~= nil then
                snap.outsideSpeed = snap.outsideSpeed or {}
                snap.outsideSpeed[s.itemID] = spd
            end
        end
        local lq = (Core.liveQty and Core.liveQty[s.itemID]) or (od and od.ListedQty and od.ListedQty(s.itemID, snap.today, settings.maxAgeDays))
        if lq ~= nil then
            snap.listedQty = snap.listedQty or {}
            snap.listedQty[s.itemID] = lq
        end
    end
    snap.sales = ns.ledger and ns.ledger:SpeedIndex(snap.today) or {}
    if ns.Inventory and ns.db and ns.db.inventory and A.CharKey() then
        ns.Inventory.SetBucket(ns.db.inventory, A.CharKey(), A.RealmName(), A.PlayerName(), "bags", bagCounts, A.ServerTime())
    end
    return snap
end

-- A historical price is a recovery target. Only a direct search can tell us
-- what a buyer would still see after we buy the cheapest units.
Core.books = {}
Core.BOOK_SECONDS = 120
function Core.LiveExit(id, unit)
    local book, now = Core.books[id], A.Clock()
    if not (book and now and book.at and book.price == unit and now >= book.at and now - book.at < Core.BOOK_SECONDS) then return end
    return book.qty, book.nextPrice
end

local function checkExit(r, settings)
    local qty, nextPrice = Core.LiveExit(r.itemID, r.buyUnit)
    r.lowQty, r.nextPrice = qty, nextPrice
    if not qty or not nextPrice or qty > r.planQty then
        r.speculative, r.recovery = true, true
        return
    end
    local target = math.min(nextPrice, r.sellUnit)
    local route, _, _, limit = R.BuyRoute({ buyUnit = r.buyUnit, buyAge = 0, trend = target,
        spreadBp = r.spreadBp, keptDays = r.keptDays, p25 = target, cutBp = r.cutBp,
        minMarginBp = settings.minMarginBp, soldPerDayMilli = r.speed and r.speed.soldPerDayMilli })
    local original = r.sellUnit
    r.sellUnit = target
    local scored = route and E.PlannedFlip(r, qty, settings)
    if not scored then
        r.sellUnit, r.speculative, r.recovery = original, true, true
        return
    end
    r.planQty, r.maxBuy, r.clearQty = qty, limit, qty
    return scored
end

-- Aggregate volume cannot tell us which units can be bought together.
local function vendorQuantity(id, unit)
    local book = Core.books[id]
    if not book then return 1 end
    if book.price ~= unit then return 0 end
    local tier = Core.LiveExit(id, unit)
    local lots = tier and book.lots
    return R.VendorQty(tier, lots, 20), lots, tier
end

function Core.FlipRows(ids, day, settings, sales, rates, radar)
    settings = settings or Core.Settings()
    local snap = { today = day or Core.Today(), house = Core.House(settings), scan = {}, prices = {}, vendor = {},
        outsideSpeed = {}, listedQty = {}, orderBook = {} }
    local od = ns.OutsideData
    for _, id in ipairs(ids) do
        snap.prices[id] = expand(id)
        local vs = Core.seenVendor[id]
            or (ns.db and ns.db.vendorSell and ns.db.vendorSell[id])
            or (ns.VendorData and ns.VendorData.SellPrice(id))
            or nil
        if vs ~= nil then snap.vendor[id] = vs end
        if radar and vs and vs > 0 and not Core.IsIgnored(id) then
            local obs = snap.prices[id]
            local last = obs[#obs]
            if last and last.day == snap.today and last.copper >= vs and R.Share(last.copper, 9000) <= vs then
                radar[#radar + 1] = id
            end
        end
        local spd = od and od.Speed and od.Speed(id, snap.today, settings.windowDays) or nil
        if spd ~= nil then snap.outsideSpeed[id] = spd end
        local q = (Core.liveQty and Core.liveQty[id]) or (od and od.ListedQty and od.ListedQty(id, snap.today, settings.maxAgeDays))
        if q ~= nil then snap.listedQty[id] = q end
        local ob = od and od.OrderBook and od.OrderBook(id, snap.today, settings.maxAgeDays) or nil
        if ob ~= nil then snap.orderBook[id] = ob end
        local minTierQty = Core.liveMinQty and Core.liveMinQty[id] or nil
        local bq = R.BatchQty({ listedQty = q, soldPerDayMilli = spd, depth20 = ob and ob.depth20,
            minTierQty = minTierQty, bait = ob and ob.bait })
        local last = snap.prices[id][#snap.prices[id]]
        snap.scan[id] = { available = bq, vendorQty = vs and last and vs > last.copper and vendorQuantity(id,last.copper) or nil }
    end
    snap.sales = sales or (ns.ledger and ns.ledger:SpeedIndex(snap.today) or {}) -- own sold and expired auctions per item (sale-speed gate)
    snap.loserItems = (settings.autoIgnoreLosers ~= false and ns.ledger and ns.ledger.LoserIndex) and ns.ledger:LoserIndex() or nil
    -- Only enforce requireSupply while an outside market-wide supply source (Companion / SellThat_Data) is current.
    -- Never let a single live-browsed item in Core.liveQty re-enable requireSupply for the other 7,500 items.
    local effSettings = settings
    if settings.requireSupply and not (od and od.Current and od.Current(snap.today, settings.maxAgeDays)) then
        effSettings = {}
        for k, v in pairs(settings) do effSettings[k] = v end
        effSettings.requireSupply = false
    end
    local out, waiting, noSupply = {}, 0, 0
    for _, r in ipairs(E.Opportunities(snap, effSettings)) do
        if r.reason == "unknown supply" then noSupply = noSupply + 1 end
        if r.reason == "needs more days of prices" or r.reason == "few price days" then waiting = waiting + 1 end -- priced today, fewer price days than required
        if r.qualifies then
            -- Resale sizing uses flipQty. Vendor picks use one live purchase.
            local capQty = (settings.flipQty and settings.flipQty >= 1) and settings.flipQty or 1
            if r.route == "vendor" then
                r.planQty = snap.scan[r.itemID].vendorQty or 1
            elseif r.unverifiedDemand then
                r.planQty = 1
            elseif r.orderBook and r.orderBook.bait then
                r.planQty = math.min(2, r.qty or 1, capQty)
            else
                r.planQty = math.min(r.qty or 1, capQty)
            end
            -- Live client GetItemInfo sell price always overrides static VendorData (never overstate vendor flips).
            -- Price-only rows are off the shopping list. Keep their existing vendor evidence
            -- unless the price also needs verification for a vendor purchase.
            local checkVendor = not r.unverifiedDemand or r.route == "vendor" or r.vendorFlip
            local liveVendor = checkVendor and A.CachedSellPrice(r.itemID) or nil
            if liveVendor ~= nil then
                rememberVendor(r.itemID, liveVendor)
                if r.vendorUnit ~= liveVendor then
                    r.vendorUnit = liveVendor
                    if r.route == "vendor" then
                        if liveVendor > r.buyUnit then
                            local vp = R.FlipProjection({ buyUnit = r.buyUnit, buyAge = 0, sellUnit = liveVendor,
                                trendProvisional = false, qty = r.qty, cutBp = 0 })
                            if vp and R.QualifiesVendor(vp, settings.vendorMinProfit) then
                                r.sellUnit, r.profit, r.marginBp, r.basisTotal = liveVendor, vp.profit, vp.marginBp, vp.basisTotal
                            else
                                r.qualifies, r.reason = false, "below minimum profit"
                            end
                        else
                            r.qualifies, r.reason = false, "above vendor price"
                        end
                    elseif r.vendorFlip then
                        if liveVendor > r.buyUnit then
                            local vp = R.FlipProjection({ buyUnit = r.buyUnit, buyAge = 0, sellUnit = liveVendor,
                                trendProvisional = false, qty = r.qty, cutBp = 0 })
                            if vp and R.QualifiesVendor(vp, settings.vendorMinProfit) then
                                r.vendorFlip = { sellUnit = liveVendor, profit = vp.profit, marginBp = vp.marginBp, basisTotal = vp.basisTotal, qualifies = true }
                            else
                                r.vendorFlip = nil
                            end
                        else
                            r.vendorFlip = nil
                        end
                    end
                end
            end
        end
        if r.qualifies then
            r.strategy = r.route == "vendor" and "vendor" or r.route == "rising" and "rising"
                or (r.speed and r.speed.source) or "days"
            r.historical = r.route ~= "vendor" and rates and rates[r.itemID] or nil
            r.depositBurn = nil -- discard the scan batch estimate before scoring the plan
            r.sales, r.outsideSpeed = snap.sales[r.itemID], snap.outsideSpeed[r.itemID]
            local scored
            if r.route == "market" and not r.unverifiedDemand then
                scored = checkExit(r, settings)
            end
            scored = scored or E.PlannedFlip(r, r.planQty, settings)
            if scored then
                r.scoredQty, r.grossProfit = r.planQty, nil
                for k, v in pairs(scored) do r[k] = v end
                r.riskBp, r.rocDayBp = scored.riskBp, scored.rocDayBp
                Core.Rate(r, settings, snap.prices[r.itemID])
                out[#out + 1] = r
            end
        end
    end
    return out, waiting, noSupply
end

-- Evaluates currently loaded live AH browse/list rows via Model/Sniper.lua (ending-soon bid snipes + buyouts).
function Core.SnipeLive()
    if not Core.AuctionsOn() or not (ns.Sniper and A.LiveListings) then return { deals = {}, bidSnipes = {} } end
    local listings = A.LiveListings()
    if #listings == 0 then return { deals = {}, bidSnipes = {} } end
    local s = Core.Settings()
    local today = Core.Today()
    local od = ns.OutsideData
    local prices, vendor, outsideSpeed, listedQty, orderBook, books = {}, {}, {}, {}, {}, {}
    for _, l in ipairs(listings) do
        local id = l.itemID
        if id and not prices[id] then
            prices[id] = expand(id)
            local book = Core.books[id]
            if book and Core.LiveExit(id, book.price) then books[id] = book end
            vendor[id] = Core.VendorSellPrice(id)
            local spd = od and od.Speed and od.Speed(id, today, s.windowDays) or nil
            if spd ~= nil then outsideSpeed[id] = spd end
            local q = (Core.liveQty and Core.liveQty[id]) or l.totalQuantity
                or (od and od.ListedQty and od.ListedQty(id, today, s.maxAgeDays)) or nil
            if q ~= nil then listedQty[id] = q end
            local ob = od and od.OrderBook and od.OrderBook(id, today, s.maxAgeDays) or nil
            if ob ~= nil then orderBook[id] = ob end
        end
    end
    local budget = F.ScanBudget(s, A.Money())
    return ns.Sniper.Evaluate(listings, {
        today = today,
        house = Core.House(s),
        prices = prices,
        vendor = vendor,
        sales = ns.ledger and ns.ledger:SpeedIndex(today) or {},
        outsideSpeed = outsideSpeed,
        listedQty = listedQty,
        orderBook = orderBook,
        books = books,
        heldByItem = F.HeldByItem(ns.db and ns.db.lots, A.CharKey()),
        budget = budget,
        settings = s,
    })
end

-- Limited-stock NPC vendor recipes with live/fresh AH profit after fees (ST-018).
function Core.VendorArb(settings)
    if not (ns.VendorData and ns.VendorArb) then return {} end
    settings = settings or Core.Settings()
    local today = Core.Today()
    if not today then return {} end
    local maxAge = settings.maxAgeDays or R.DEFAULTS.maxAgeDays
    local house = Core.House(settings)
    local od = ns.OutsideData
    local salesIdx = ns.ledger and ns.ledger:SpeedIndex(today) or {}
    local needDays = math.max(1, math.min(settings.minPoints or R.MIN_PRICE_DAYS, R.SPEED_WINDOW_DAYS))
    local function priceFn(id)
        local obs = expand(id)
        local cur = R.Current(obs, today, maxAge)
        if not cur then return nil end
        local trend = R.RobustTrend(obs, today, settings.windowDays, settings.minPoints)
        local pd = R.PriceDays(obs, today) or 0
        local sales = salesIdx[id]
        local extSpd = od and od.Speed and od.Speed(id, today, settings.windowDays) or nil
        local speed = R.SaleSpeed({
            priceDays = pd,
            minPriceDays = needDays,
            sold = sales and sales.sold,
            ended = sales and sales.ended,
            outsideSoldPerDayMilli = extSpd,
        })
        local vUnit = Core.VendorSellPrice(id)
        local dep = vUnit and R.DepositEstimate({ vendorUnit = vUnit, qty = 1, hours = E.POST_HOURS, house = house }) or nil
        return cur, trend, speed, dep
    end
    return ns.VendorArb.Scan(ns.VendorData.LimitedList(), priceFn, settings, house, A.PlayerFaction())
end

-- Total held quantity per item across live bags and recorded cross-character inventory (alt bags, bank, mail, AH).
function Core.OwnedByItem()
    local owned = {}
    for _, s in ipairs(A.BagStacks()) do
        if s.itemID then owned[s.itemID] = (owned[s.itemID] or 0) + (s.qty or 0) end
    end
    if ns.Inventory and ns.db and ns.db.inventory then
        local realm, selfKey = A.RealmName(), A.CharKey()
        for charKey, c in pairs(ns.db.inventory) do
            if type(c) == "table" and (not realm or not c.realm or c.realm == realm) then
                local buckets = (charKey ~= selfKey) and { "bags", "bank", "mail", "ah" } or { "bank", "mail", "ah" }
                for _, bucket in ipairs(buckets) do
                    for id, qty in pairs(c[bucket] or {}) do
                        if type(qty) == "number" and qty > 0 then owned[id] = (owned[id] or 0) + qty end
                    end
                end
            end
        end
    end
    return owned
end

-- Restock-filtered NPC vendor arbitrage grouped by zone (skips items already in bags, bank, or AH unless includeHeld).
function Core.VendorArbRestock(includeHeld, settings)
    local picks = Core.VendorArb(settings)
    local skipped = 0
    if not includeHeld and ns.VendorArb and ns.VendorArb.Restock then
        picks, skipped = ns.VendorArb.Restock(picks, Core.OwnedByItem())
    end
    local groups = ns.VendorArb and ns.VendorArb.GroupByZone and ns.VendorArb.GroupByZone(picks) or {}
    return picks, skipped, groups
end

-- Units of itemID held on other characters on the same realm (bags + bank + mail + AH).
function Core.HeldAcrossAlts(itemID)
    if not (ns.Inventory and ns.db and ns.db.inventory) then return 0, {} end
    return ns.Inventory.TotalHeld(ns.db.inventory, A.RealmName(), itemID, A.CharKey())
end

-- Conservative realm net worth across recorded characters on the current realm (ST-023).
function Core.RealmNetWorth(liquidCopper)
    if not (ns.Inventory and ns.db and ns.db.inventory) then return nil end
    local today = Core.Today()
    local settings = Core.Settings()
    local realm = A.RealmName()
    local liquid = liquidCopper
    if liquid == nil then
        if ns.Finance and ns.db.money and today then
            local keys = ns.Finance.Keys(ns.db.money, realm)
            local first = ns.Finance.FirstDay(ns.db.money, keys)
            if first then
                local bals = ns.Finance.Balances(ns.db.money, keys, first, today)
                local last = bals[#bals]
                if last then liquid = last.value end
            end
        end
        if liquid == nil then liquid = A.Money() end
    end
    local function conservativeUnit(id)
        if today then
            local obs = expand(id)
            local trend = obs and #obs > 0 and R.Trend(obs, today, settings.windowDays, 1) or nil
            if trend then return trend end
        end
        return Core.VendorSellPrice(id)
    end
    return ns.Inventory.RealmNetWorth(ns.db.inventory, realm, liquid, conservativeUnit)
end

-- Stop trading work without disabling price readers or changing child preferences.
local function syncAuctions(s)
    local enabled = Core.AuctionsOn()
    if not enabled then
        ns.state.reminder = nil
        Core.sweepToken, Core.sweeping, Core.sweepAgain, Core.sweepCallbacks, Core.sweepAfterTrim = nil, false, nil, nil, nil
        Core.dealsReady, Core.sweptFor, Core.browseScan = nil, nil, nil
        Core.flips, Core.riskOrder, Core.rebuilding, Core.listRetry = nil, nil, nil, nil
        Core.radar, Core.reviewPost, Core.fullScan, Core.scanError = nil, nil, nil, nil
        if Core.verifying then Core.verifying.running = false end
        if Core.vendorLearn then Core.vendorLearn.running = false end
        Core.StopQuickScan()
        if ns.Window and ns.Window.IsShown() then ns.Window.Show(false) end
    end
    if ns.AHTab and ns.AHTab.SetEnabled then ns.AHTab.SetEnabled(enabled and s.ahTab ~= false) end
    if ns.SellBar then
        ns.SellBar.Close()
        if Core.AtAH() then ns.SellBar.Open() end
    end
end

function Core.SettingChanged(key)
    local s = Core.Settings()
    if key == "keepThat" then ns.Integrations.SetEnabled("keepthat", s.keepThat ~= false) end
    if key == "checkThat" then ns.Integrations.SetEnabled("checkthat", s.checkThat ~= false) end
    if key == "outsideData" then
        ns.Integrations.SetEnabled("outside", s.outsideData ~= false)
        Core.flips, Core.riskOrder, Core.rebuilding = nil, nil, nil
        Core.Sweep()
    end
    if key == "auctionsEnabled" then
        syncAuctions(s)
        if Core.AuctionsOn() then Core.Sweep() end
    end
    if ns.Merchant and ns.Theme and (key == "theme" or ns.Theme.LOOK[key]) then ns.Merchant.Repaint() -- colors never stop a sale
    elseif ns.Merchant and key ~= "auctionsEnabled" and (key == "vendorsEnabled" or key == "merchantWindow" or ns.Merchant.visit) then
        ns.Merchant.SettingsChanged()
    end
    if key == "ahTab" and ns.AHTab and ns.AHTab.SetEnabled then ns.AHTab.SetEnabled(Core.AuctionsOn() and s.ahTab ~= false) end
    if key == "sellBar" then
        if ns.SellBar and Core.AtAH() then ns.SellBar.Close(); ns.SellBar.Open() end
        return
    end
    if key == "scanRemind" or key == "remindHours" then
        local due, why = E.ScanDue(ns.db.scan, Core.Now(), s.remindHours)
        ns.state.reminder = Core.AtAH() and s.scanRemind ~= false and due and why or nil
        if Core.AtAH() and ns.SellBar then ns.SellBar.Open() end
    end
    if Core.FLIP_SETTINGS[key] then
        Core.flips, Core.riskOrder, Core.rebuilding = nil, nil, nil -- the old rows and any rebuild in flight are for the old setting
        Core.Sweep()
    end
    Core.Refresh() -- the bags now; the flips follow when the sweep (or a rebuild) publishes them
end

function Core.Thresholds()
    local s = Core.Settings()
    return { minProfit = s.minProfit, minMarginBp = s.minMarginBp, vendorMinProfit = s.vendorMinProfit }
end

-- Confidence of one row (Model/Confidence.lua): filters and labels, never changes a number (G2.6).
-- A flip row keeps its rating until the day, the scan days or a setting change (confKey); the sweep rates each new
-- flip row once, so a bag refresh never re-reads the history of every cached flip (G1.5).
function Core.ConfKey(s)
    local list = ns.db.scanDays
    s = s or Core.Settings()
    return ("%s:%d:%s:%d:%s"):format(tostring(Core.Today()), #list, tostring(list[#list]), s.windowDays, tostring(s.minPoints))
end

function Core.Rate(r, settings, obs)
    local s = settings or Core.Settings()
    local today = Core.Today()
    local unknownSupply = r.kind == "flip" and r.route == "market" and r.listedQty == nil
    local unknownSpeed = r.kind == "flip" and r.route == "market" and (not r.speed or r.speed.soldPerDayMilli == nil)
    local key = Core.ConfKey(s) .. ":" .. (unknownSupply and "1" or "0") .. ":" .. (unknownSpeed and "1" or "0")
    if r.conf and r.confKey == key then return r.conf end
    local points, lo, hi
    if r.confWindow == s.windowDays and r.keptDays ~= nil then
        points, lo, hi = r.keptDays, r.loUnit, r.hiUnit
    else
        points, lo, hi = ns.Confidence.Stats(obs or expand(r.itemID), today, s.windowDays)
    end
    local scanDays = 0
    for _, d in ipairs(ns.db.scanDays) do if d > today - s.windowDays and d <= today then scanDays = scanDays + 1 end end
    r.conf = ns.Confidence.Rate({ points = points, lo = lo, hi = hi, scanDays = scanDays, provisional = r.provisional,
        minPoints = s.minPoints, worstCaseHouse = r.worstCaseHouse, unknownSupply = unknownSupply, unknownSpeed = unknownSpeed })
    r.confKey = key
    return r.conf
end

-- Recomputes every row, the per-item lookup (tooltip, mask, sell bar) and the flip plan, then tells the listeners.
-- Bag rows are recomputed; flip rows are the sweep's (recomputed from the saved scanSet after a login, a new
-- day or a flip setting change). Item data that arrives refreshes only for the bags and the plan (Core.watch).
-- A row is shown (r.shown) when it has at least the player's required price days (conf.hide is nil) and KeepThat
-- does not keep it; Low confidence is a label, not a filter (G2.6, 2026-12-08). Only shown
-- flips enter the plan; only shown rows reach the bar, the tooltip and the bag mark.
function Core.Refresh()
    if not ns.db or not Core.Today() then return end
    local s = Core.Settings()
    local flips, auctions = Core.flips, Core.AuctionsOn()
    if not auctions then
        flips = {} -- preserve bag history and rebound locks without publishing trade suggestions
    elseif not flips or Core.flipsDay ~= Core.Today() or Core.flipsHouse ~= (Core.House() or "?") then
        -- No cache for today and this house: show the bags now and rebuild the flips in chunks (a sweep publishes
        -- its own).
        flips = nil
        if not (Core.sweeping or Core.rebuilding) then
            Core.inRefresh = true
            Core.Rebuild()
            Core.inRefresh = false
            if Core.flips and Core.flipsDay == Core.Today() and Core.flipsHouse == (Core.House() or "?") then flips = Core.flips end
        end
    end
    Core.watch = {}
    local snap = Core.Snapshot(flips or {})
    local rows = E.Opportunities(snap, s)
    local shown = {}
    for _, r in ipairs(rows) do
        -- KeepThat's mark is a reason group on Sell for every owned row, not only for the qualifying ones
        if r.kind == "sell" then
            local lock = ns.KeepThat.AuctionLock(r.itemID)
            r.hoard, r.protectionUnknown = lock == "keep", lock == "offline"
            r.hold = not lock and ns.OtherAddons.Hold(r.itemID) or nil
        end
        local ignored = Core.IsIgnored(r.itemID)
        if r.qualifies then
            Core.Rate(r, s, snap.prices[r.itemID])
            r.shown = auctions and not r.conf.hide and not r.hoard and not r.protectionUnknown and not r.hold and not ignored
        elseif r.profit or r.kind == "sell" then
            Core.Rate(r, s, snap.prices[r.itemID])
        end
        if r.shown then shown[#shown + 1] = r end
    end
    Core.shown = shown
    ns.rows = rows
    Core.Plan()
    if auctions then Core.AnnounceBought(rows) end
    for _, fn in ipairs(Core.listeners) do
        local ok, err = pcall(fn)
        if not ok then ns.Log.Failure("listener", err) end
    end
    if ns.CheckThat then ns.CheckThat.Report("rows.qualifying", Core.Count(rows)) end
end

-- The flip plans from the shown rows and the gold carried now; the per-item lookup follows them. Cheap (no rows rebuilt).
-- Keeps Buy to Resell (ns.plan, market flips) separate from Buy to Vendor (ns.vendorPlan, zero-risk vendor flips).
function Core.Plan()
    local s = Core.Settings()
    Core.planDirty = false
    local mode = ns.state and ns.state.buyMode or "all"
    local wl = ns.db and ns.db.watchlist
    local gone = Core.GoneMap and Core.GoneMap() or nil
    local ordered, vendorOrdered, speculative, specCount = {}, {}, {}, 0
    for _, r in ipairs(Core.riskOrder or {}) do
        if r.shown and not (gone and gone[r.itemID]) then
            if r.route == "vendor" or (r.vendorFlip and r.vendorFlip.qualifies) then
                local qty, lots, tier = vendorQuantity(r.itemID, r.buyUnit)
                local sale = r.route == "vendor" and r.sellUnit or r.vendorFlip.sellUnit
                local p = R.FlipProjection({buyUnit=r.buyUnit, buyAge=0, sellUnit=sale, qty=qty, cutBp=0})
                if p and R.QualifiesVendor(p, s.vendorMinProfit) then
                    vendorOrdered[#vendorOrdered + 1] = {
                        kind="flip", route="vendor", qualifies=true, itemID=r.itemID,
                        qty=qty, lots=lots, estimated=not tier, buyUnit=r.buyUnit, sellUnit=sale, cutBp=0,
                        basisTotal=p.basisTotal, profit=p.profit, marginBp=p.marginBp,
                        riskBp=E.Risk({route="vendor"},qty,p.basisTotal,p.profit), strategy="vendor",
                    }
                end
            end
            if r.route ~= "vendor" then
                if r.clearQty then
                    local qty, price = Core.LiveExit(r.itemID, r.buyUnit)
                    if qty ~= r.clearQty or price ~= r.nextPrice then
                        r.clearQty, r.nextPrice, r.lowQty = nil, nil, nil
                        r.speculative, r.recovery = true, true
                    end
                end
                if r.unverifiedDemand or r.speculative then
                    specCount = specCount + 1
                    if not (r.recovery and r.lowQty) then speculative[#speculative + 1] = r end
                elseif mode ~= "watchlist" or (wl and wl[r.itemID]) then
                    ordered[#ordered + 1] = r
                end
            end
        end
    end
    local money = A.Money()
    local budget, note = F.ScanBudget(s, money)
    -- Zero-risk Buy to Vendor is capped by full carried gold (not the market-risk buying limit %), falling back to budget.
    local vendorBudget = money ~= nil and money or budget
    local th = Core.Thresholds()
    local heldByItem = F.HeldByItem and F.HeldByItem(ns.db and ns.db.lots, A.CharKey()) or nil
    ns.plan = F.Plan(ordered, budget, th, true, { heldByItem = heldByItem })
    ns.plan.budgetNote = note
    ns.plan.specCount = specCount
    ns.specPlan = nil
    if mode == "speculative" then
        local limit = budget and math.min(F.Budget(budget, 1000), budget - ns.plan.spent)
        ns.specPlan = F.Plan(speculative, limit, th, true, { heldByItem = heldByItem })
    end
    ns.vendorPlan = F.Plan(vendorOrdered, vendorBudget, th, false, { noPositionCap = true })
    ns.vendorPlan.budgetNote = money ~= nil and nil or note
    local picked, vendorPicked = {}, {}
    for _, p in ipairs(ns.plan.picks) do picked[p.itemID] = p end
    for _, p in ipairs(ns.vendorPlan.picks) do vendorPicked[p.itemID] = p end
    local specPicked = {}
    for _, p in ipairs(ns.specPlan and ns.specPlan.picks or {}) do specPicked[p.itemID] = p end
    Core.picked = picked
    Core.vendorPicked = vendorPicked
    ns.byItem = {}
    for _, r in ipairs(ns.rows or {}) do
        if r.kind == "flip" then
            r.pick, r.specPick = picked[r.itemID], specPicked[r.itemID]
            r.vendorPick = vendorPicked[r.itemID]
        end
        local show = r.shown and (r.kind == "sell" or r.pick or r.vendorPick)
        local k = ns.byItem[r.itemID]
        if show and (not k or (r.kind == "sell" and k.kind ~= "sell")) then ns.byItem[r.itemID] = r end
    end
end

function Core.SetBuyMode(mode)
    if mode ~= "speculative" and mode ~= "watchlist" and mode ~= "all" then mode = "all" end
    if ns.state then ns.state.buyMode = mode end
    Core.Plan()
    for _, fn in ipairs(Core.listeners) do
        local ok, err = pcall(fn)
        if not ok then ns.Log.Failure("listener", err) end
    end
end

-- The purse changed (PLAYER_MONEY): the budget-dependent plan is re-made from the cached rows, once, a second later
-- (never a model refresh, G1.5). Buy and the list export re-plan at once when it is still pending.
function Core.BudgetChanged()
    if not ns.plan or Core.planDirty then return end
    Core.planDirty = true
    local function replan()
        if not Core.planDirty then return end
        Core.Plan()
        for _, fn in ipairs(Core.listeners) do pcall(fn) end
    end
    if not A.After(1, replan) then replan() end
end

function Core.EnsurePlan()
    for _, p in ipairs(ns.vendorPlan and ns.vendorPlan.picks or {}) do
        if p.unitProfit and not p.estimated and not Core.LiveExit(p.itemID, p.buyUnit) then Core.planDirty = true; break end
    end
    for _, p in ipairs(ns.plan and ns.plan.picks or {}) do
        local qty, price = Core.LiveExit(p.itemID, p.buyUnit)
        if p.nextPrice and (qty ~= p.qty or price ~= p.nextPrice) then Core.planDirty = true; break end
    end
    if Core.planDirty then Core.Plan() end
    return ns.plan
end

local function isHeld(r)
    return r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend"
end

-- Per-item ignore / blacklist helpers (account-wide in db.ignored[itemID] = name or true).
function Core.IsIgnored(itemID)
    return ns.db and type(ns.db.ignored) == "table" and itemID ~= nil and ns.db.ignored[itemID] ~= nil or false
end

function Core.Ignore(itemID, name)
    if type(itemID) ~= "number" or not ns.db then return false end
    ns.db.ignored = ns.db.ignored or {}
    local label = name or Core.ItemName(itemID) or (ns.db.names and ns.db.names[itemID]) or true
    ns.db.ignored[itemID] = label
    Core.Refresh()
    return true
end

function Core.Unignore(itemID)
    if type(itemID) ~= "number" or not (ns.db and type(ns.db.ignored) == "table") then return false end
    if ns.db.ignored[itemID] == nil then return false end
    ns.db.ignored[itemID] = nil
    Core.Refresh()
    return true
end

function Core.ClearIgnored()
    if not (ns.db and type(ns.db.ignored) == "table") then return 0 end
    local n = 0
    for id in pairs(ns.db.ignored) do ns.db.ignored[id] = nil; n = n + 1 end
    if n > 0 then Core.Refresh() end
    return n
end

function Core.IgnoredList()
    local out = {}
    if not (ns.db and type(ns.db.ignored) == "table") then return out end
    for id, val in pairs(ns.db.ignored) do
        if type(id) == "number" then
            local name = (type(val) == "string" and val ~= "" and val) or Core.ItemName(id) or (ns.db.names and ns.db.names[id]) or L["Item %d"]:format(id)
            out[#out + 1] = { itemID = id, name = name }
        end
    end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name:lower() < b.name:lower() end
        return a.itemID < b.itemID
    end)
    return out
end

-- The first shown sell row that is not held back by a crash or ignored: what Sell next / Stage next offers.
function Core.NextSell()
    for _, r in ipairs(ns.rows or {}) do
        if r.kind == "sell" and r.shown and r.profit and not isHeld(r) and not Core.IsIgnored(r.itemID) then return r end
    end
end

-- The first unstaged ready sell row for the guided autopilot stepper.
function Core.NextUnstagedSell()
    for _, r in ipairs(ns.rows or {}) do
        if r.kind == "sell" and r.shown and r.profit and not isHeld(r) and not Core.IsIgnored(r.itemID) and not Core.IsStaged(r.itemID) then return r end
    end
end

-- A stack the player staged in the last STAGE_SECONDS is not staged again (a cancelled form frees it after that).
Core.STAGE_SECONDS = 30
function Core.IsStaged(itemID)
    local stage = Core.staged[itemID]
    return stage ~= nil and (A.Clock() or 0) - stage.at < Core.STAGE_SECONDS
end

function Core.Count(rows)
    local n = 0
    for _, r in ipairs(rows) do if r.qualifies then n = n + 1 end end
    return n
end

function Core.OnRefresh(fn) Core.listeners[#Core.listeners + 1] = fn end

-- A bought item has reached the bags: tell the player once per session (it is now a sell opportunity).
function Core.AnnounceBought(rows)
    for _, r in ipairs(rows) do
        if r.kind == "sell" and r.bought and r.profit and not Core.announced[r.itemID] then
            Core.announced[r.itemID] = true
            local name = Core.ItemName(r.itemID) or L["An item"]
            ns.Notices.Show("flip_arrived", "flip-" .. r.itemID, name, L["From your flips. Open the auction house to sell it."],
                L["%s from your flips is in your bags. Open the auction house to sell it."]:format(name), A.ItemIcon and A.ItemIcon(r.itemID))
        end
    end
end

-- Runs work() once per frame until it returns true, then finish(). Stops without a word when alive() is false.
-- A failing chunk calls fail(err) and stops. Without a timer the chunks run back to back.
local runChunks
function Core.RunChunks(...) return runChunks(...) end
function runChunks(work, finish, fail, alive)
    local function step()
        if not alive() then return end
        local ok, done = pcall(work)
        if not ok then return fail(done) end
        if done then return finish() end
        if A.After(0, step) then return end
        return step()
    end
    step()
end

-- Rebuilds the flip cache from the saved scanSet, CHUNK items a frame (login, a new day, a new house, a flip
-- setting, an old save). The bags refresh meanwhile with no flip rows. A sweep or a setting change cancels it.
function Core.Rebuild()
    local day = Core.Today()
    if not (ns.db and day) or Core.sweeping then return end
    local token, ids, i, out, house = {}, ns.db.scanSet, 1, {}, Core.House() or "?"
    local noSupply = 0
    local sales = ns.ledger and ns.ledger:SpeedIndex(day) or {}
    local rates = ns.ledger and ns.ledger:ResaleRates()
    Core.rebuilding = token
    local function alive() return Core.rebuilding == token end
    runChunks(function()
        local last, slice = math.min(#ids, i + CHUNK - 1), {}
        for k = i, last do slice[#slice + 1] = ids[k] end
        local rows, _, hidden = Core.FlipRows(slice, day, nil, sales, rates)
        noSupply = noSupply + hidden
        for _, r in ipairs(rows) do out[#out + 1] = r end
        i = last + 1
        return i > #ids
    end, function()
        table.sort(out, E.Better)
        Core.flips, Core.flipsDay, Core.flipsHouse, Core.rebuilding = out, day, house, nil
        Core.riskOrder = F.RiskOrder(out)
        Core.flipsWaiting = nil -- the saved scan set keeps only qualifying items: the waiting count is unknown until a sweep
        Core.flipsNoSupply = noSupply
        if not Core.inRefresh then Core.Refresh() end
        Core.UpdateItems({}) -- prices that arrived during the rebuild
    end, function(err)
        Core.rebuilding, Core.flips, Core.riskOrder, Core.flipsDay, Core.flipsHouse = nil, {}, {}, day, house -- the next sweep fills it
        ns.Log.Failure("rebuild", err)
    end, alive)
end

---- Sweep: record Auctionator's prices, find today's scan candidates -------------------------------------

-- Reads Auctionator's price and age for every item it knows (plus the bags), records them and keeps the
-- items priced today that qualify as flips. Runs in chunks when the client has a timer, so a large scan never
-- freezes the game. One sweep at a time: a call during a sweep runs one more sweep when it ends; a call during a
-- price trim runs when the trim ends (one writer of the price store). A sweep that crosses midnight is run again.
-- Returns false when there is no data.
Core.QUIET_CHUNK = 100 -- items rated in a frame once the player can buy
Core.LOOK_CHUNK = 1600 -- items compared with their vendor price in a frame; this reads one price and rates nothing
Core.SWEEP_TRIGGERS = { callback = "scan-done callback", ahopen = "AH open", command = "command", outside = "outside price data" }

-- A pass hides the buying lists only until its first part has checked the vendor deals and the listed flips.
function Core.BuyWaits()
    return Core.sweeping and not Core.dealsReady or Core.sweepAfterTrim == "callback" -- a finished scan waits for its pass
end

function Core.ScanSummary(stats)
    local scanned = stats and stats.scanned or 0
    local fresh = stats and stats.fresh or 0
    local flips = stats and stats.flips or 0
    local waiting = stats and stats.waiting or 0
    if scanned == 0 then
        return L["Scanned 0 records. Run a full scan in Auctionator."]
    elseif fresh == 0 then
        return L["Scanned %d records (0 today). Run a full scan in Auctionator."]:format(scanned)
    elseif waiting > 0 then
        return L["Scanned %d records (%d today, %d found, %d waiting on price days)."]:format(scanned, fresh, flips, waiting)
    end
    return L["Scanned %d records (%d today, %d found)."]:format(scanned, fresh, flips)
end

-- Reads Auctionator's price of one item into the history. Returns whether the item has a price of today and whether
-- that read is new this session.
local function readPrice(id, today, hasAu, hasOut)
    if liveRead[id] == today then return true, false end
    local price, age
    if hasAu then price, age = ns.Auctionator.Price(id) end
    local isFresh, isNew = false, false
    if price and age <= Core.KeepDays() then
        local new = isNewRead(id, price, age)
        if new then Core.Observe(id, today - age, price) end
        if age == 0 then isFresh, isNew = true, new end
    end
    if not isFresh and hasOut and ns.OutsideData and ns.OutsideData.FreshPrice(id, today) then isFresh, isNew = true, true end
    return isFresh, isNew
end

-- The flip cache without these items' old rows and with their new ones.
local function replaceRows(seen, fresh)
    local rows = {}
    for i, r in ipairs(fresh) do rows[i] = r end
    if Core.flipsDay == Core.Today() and Core.flipsHouse == (Core.House() or "?") then
        for _, r in ipairs(Core.flips or {}) do
            if not seen[r.itemID] then rows[#rows + 1] = r end
        end
    end
    table.sort(rows, E.Better)
    local set = {}
    for i, r in ipairs(rows) do set[i] = r.itemID end
    ns.db.scanSet, Core.flips, Core.riskOrder = set, rows, F.RiskOrder(rows)
    Core.flipsDay, Core.flipsHouse = Core.Today(), Core.House() or "?"
end

-- New evidence for some items (a live reply, a learned vendor price, a shopping search): only their rows change.
-- Never a full pass. While a pass or a rebuild still hides the list, the items wait in Core.waiting for its end.
Core.waiting = {}
local function busy() return Core.rebuilding or Core.trimming or (Core.sweeping and not Core.dealsReady) end

-- Returns the rows of the waiting items and the set of those items, at most CHUNK a frame, then calls done.
local function rateWaiting(done)
    Core.rating = true -- one job at a time: an older result never replaces a newer one
    local ids, seen, i, out, radar = {}, Core.waiting, 1, {}, {}
    for id in pairs(seen) do ids[#ids + 1] = id end
    Core.waiting = {}
    local today, market, house, pass = Core.Today(), Core.marketKey, Core.House(), Core.sweepToken
    local hasAu, hasOut = ns.Integrations.Active("auctionator"), ns.Integrations.Active("outside")
    local sales, rates = ns.ledger:SpeedIndex(today), ns.ledger:ResaleRates()
    runChunks(function()
        local last, priced = math.min(#ids, i + CHUNK - 1), {}
        for k = i, last do
            local id = ids[k]
            local isFresh = readPrice(id, today, hasAu, hasOut)
            if isFresh or ns.Prices.Last(ns.db.prices[id]) == today then priced[#priced + 1] = id end
        end
        for _, r in ipairs((Core.FlipRows(priced, today, nil, sales, rates, radar))) do out[#out + 1] = r end
        i = last + 1
        return i > #ids
    end, function() Core.rating = nil; done(seen, out, radar, pass == Core.sweepToken) end,
    function(err) Core.rating = nil; ns.Log.Failure("update", err) end,
    function()
        if Core.marketKey == market and Core.Today() == today and Core.House() == house and Core.AuctionsOn() then return true end
        Core.rating = nil
        for id in pairs(seen) do Core.waiting[id] = true end -- rate them again for the new day or house
        A.After(Core.UPDATE_DELAY, function() Core.UpdateItems({}) end)
        return false
    end)
end

function Core.UpdateItems(ids)
    for _, id in ipairs(ids) do Core.waiting[id] = true end
    if not next(Core.waiting) or not (ns.db and Core.Today() and Core.AuctionsOn()) or Core.rating or busy() then return end
    if not Core.flips or Core.flipsDay ~= Core.Today() or Core.flipsHouse ~= (Core.House() or "?") then
        Core.Refresh() -- rebuilds the list for this day and house, then these items follow
        return
    end
    rateWaiting(function(seen, rows, radar, current)
        if busy() or not current then -- a pass started meanwhile and has newer prices: rate these items again
            for id in pairs(seen) do Core.waiting[id] = true end
            return Core.UpdateItems({})
        end
        replaceRows(seen, rows)
        if Core.sweeping then for id in pairs(seen) do Core.late[id] = true end end -- its later rows may be older
        -- Live Changes keeps watching an item that became a deal or sold out: only a pass removes items.
        local watched = {}
        for _, id in ipairs(Core.vendorRadar or {}) do watched[id] = true end
        for _, id in ipairs(radar) do watched[id] = true end
        radar = {}
        for id in pairs(watched) do radar[#radar + 1] = id end
        table.sort(radar)
        Core.vendorRadar = radar
        Core.Refresh()
        Core.UpdateItems({}) -- changes that arrived during this job
    end)
end

-- One item changed: replies that arrive together change the list together.
Core.UPDATE_DELAY = 0.2
function Core.Touch(itemID)
    Core.waiting[itemID] = true
    if Core.touching then return end
    local function flush() Core.touching = nil; Core.UpdateItems({}) end
    Core.touching = true
    if not A.After(Core.UPDATE_DELAY, flush) then flush() end
end

function Core.Sweep(trigger, done)
    if not Core.AuctionsOn() then return false end
    local today = Core.Today()
    if ns.db and ns.db.gone and today then
        for id, day in pairs(ns.db.gone) do
            if type(day) ~= "number" or day < today then ns.db.gone[id] = nil end
        end
    end
    local hasAu = ns.Integrations.Active("auctionator")
    local hasOut = ns.Integrations.Active("outside")
    if not (ns.db and today and (hasAu or hasOut)) then return false end
    if done then
        Core.sweepCallbacks = Core.sweepCallbacks or {}
        Core.sweepCallbacks[#Core.sweepCallbacks + 1] = done
    end
    -- A finished scan makes the prices of the running pass old: start again now, with its deals first.
    if Core.sweeping and trigger ~= "callback" then Core.sweepAgain = true; return true end
    if Core.trimming then Core.sweepAfterTrim = trigger or true; return true end -- one writer of the price store at a time
    local token = {}
    Core.sweepToken = token
    local house = Core.House()
    Core.sweeping, Core.sweepAgain, Core.sweepChunks, Core.rebuilding = true, false, 0, nil
    Core.dealsReady, Core.waiting, Core.late = nil, {}, {} -- this pass reads every item
    -- Which trigger started this sweep (callback, ahopen, command or outside); a coalesced request logs nothing.
    if trigger then
        ns.Log.Record("sweep", "started by " .. (Core.SWEEP_TRIGGERS[trigger] or trigger))
        if ns.CheckThat then ns.CheckThat.Report("sweep.trigger", trigger) end
    end
    -- The ids come in slices of at most CHUNK keys a frame: Auctionator's universe, then OutsideData's universe,
    -- then the saved prices, then the bags. Discovery and merging count against the same budget as the pricing.
    local seen = {}
    local nextUniverse = hasAu and ns.Auctionator.UniverseIter() or function() return {}, true, 0, false end
    local nextOutside = (hasOut and ns.OutsideData and ns.OutsideData.UniverseIter) and ns.OutsideData.UniverseIter()
        or function() return {}, true, 0, false end
    local priceIds, priceIdx, stage = nil, 1, 1
    local bags = A.BagStacks()
    Core.universe, Core.truncated = false, false
    local function take(budget)
        local out = {}
        local function add(id) if not seen[id] then seen[id] = true; out[#out + 1] = id end end
        if stage == 1 then
            local ids, finished, visited, cut = nextUniverse(budget)
            if #ids > 0 then Core.universe = true end
            if cut then Core.truncated = true end
            for _, id in ipairs(ids) do add(id) end
            budget = budget - visited
            if finished then stage = 2 end
        end
        if stage == 2 and budget > 0 then
            local ids, finished, visited = nextOutside(budget)
            if #ids > 0 then Core.universe = true end
            for _, id in ipairs(ids) do add(id) end
            budget = budget - visited
            if finished then stage = 3 end
        end
        if stage == 3 and budget > 0 then
            if not priceIds then
                priceIds = {}
                for id in pairs(ns.db.prices) do
                    if not seen[id] then priceIds[#priceIds + 1] = id end
                end
            end
            while budget > 0 and priceIdx <= #priceIds do
                local id = priceIds[priceIdx]
                priceIdx, budget = priceIdx + 1, budget - 1
                add(id)
            end
            if priceIdx > #priceIds then stage = 4 end
        end
        if stage == 4 then
            for _, s in ipairs(bags) do add(s.itemID) end
            stage = 5
        end
        return out
    end
    local scanned, fresh, newFresh, flips, changed, waiting = 0, 0, 0, {}, false, 0
    local noSupply = 0
    local sales = ns.ledger and ns.ledger:SpeedIndex(today) or {}
    local rates = ns.ledger and ns.ledger:ResaleRates()
    local radar = {}
    Core.scanned = 0
    local function rate(ids)
        local priced = {}
        scanned = scanned + #ids
        Core.scanned = scanned
        for _, id in ipairs(ids) do
            local isFresh, isNew = readPrice(id, today, hasAu, hasOut)
            if isFresh then fresh = fresh + 1; priced[#priced + 1] = id end
            if isNew then newFresh = newFresh + 1 end
        end
        local rows, wait, hidden = Core.FlipRows(priced, today, nil, sales, rates, radar)
        waiting, noSupply = waiting + wait, noSupply + hidden
        for _, r in ipairs(rows) do flips[#flips + 1] = r end
        Core.sweepChunks = Core.sweepChunks + 1
    end
    -- Deals first: items below their vendor price and the flips listed now need no wait for the other items. One price
    -- comparison finds them, so the list is current, and Buy works, after the first part of the pass.
    local firstIds, firstAt = {}, 1
    local findFirst = hasAu and ns.Auctionator.UniverseIter()
    local listed = {}
    for _, id in ipairs(ns.db.scanSet or {}) do listed[id] = true end
    local frames = 0
    -- Returns how many more items this frame can rate, or nil while the first part goes on.
    local function first()
        frames = frames + 1
        if findFirst then
            local ids, finished = findFirst(Core.LOOK_CHUNK)
            for _, id in ipairs(ids) do
                local vendor = Core.seenVendor[id] or (ns.db.vendorSell and ns.db.vendorSell[id])
                    or (ns.VendorData and ns.VendorData.SellPrice(id))
                local price = (vendor or listed[id]) and ns.Auctionator.Quote(id)
                if price and (listed[id] or price < vendor) then firstIds[#firstIds + 1] = id; listed[id] = nil end
            end
            if not finished then return end
            for id in pairs(listed) do firstIds[#firstIds + 1] = id end
            findFirst = nil
        end
        local ids = {}
        while firstAt <= #firstIds and #ids < CHUNK do
            local id = firstIds[firstAt]
            firstAt = firstAt + 1
            seen[id] = true
            ids[#ids + 1] = id
        end
        rate(ids)
        if firstAt <= #firstIds then return end
        first = nil
        return frames == 1 and CHUNK - #ids or 0 -- a small list ends in one frame
    end
    local function publish()
        local rows = {}
        for i, r in ipairs(flips) do rows[i] = r end
        table.sort(rows, E.Better)
        Core.flips, Core.flipsDay, Core.flipsHouse = rows, today, Core.House() or "?"
        Core.riskOrder, Core.dealsReady = F.RiskOrder(rows), true
        Core.Refresh()
        Core.UpdateItems({}) -- live prices that arrived during the first part
        local view = ns.View and ns.View.report
        if view and view:IsShown() and view.VerifyPage and Core.AtAH() then view:VerifyPage() end -- learn how many units are for sale
    end
    if not findFirst then first = nil end
    local function work()
        if Core.Today() ~= today or Core.House() ~= house then changed = true; return true end
        if first then
            local left = first()
            if not left then return false end
            if left > 0 then rate(take(left)) end
            if stage > 4 then return true end
            publish()
            return false
        end
        -- The player can already buy: small parts keep the game smooth. The work is the same.
        rate(take(Core.dealsReady and Core.QUIET_CHUNK or CHUNK))
        return stage > 4
    end
    runChunks(work, function()
        if changed or Core.Today() ~= today then
            -- The server day or the house changed during the sweep: its rows are for the wrong day or fee. Run it again.
            Core.sweeping = false
            ns.Log.Record("sweep", "day changed: discarded, running again")
            Core.Sweep(nil)
            return
        end
        local has = {}
        for _, id in ipairs(radar) do has[id] = true end
        for _, id in ipairs(Core.vendorRadar or {}) do if Core.late[id] and not has[id] then radar[#radar + 1] = id end end
        table.sort(radar)
        Core.vendorRadar = radar
        local stats = Core.EndSweep(fresh, flips, today, waiting, newFresh, scanned, noSupply)
        if Core.sweepAgain then
            Core.Sweep()
        else
            local cbs = Core.sweepCallbacks
            Core.sweepCallbacks = nil
            if cbs then
                for _, fn in ipairs(cbs) do pcall(fn, fresh, stats) end
            end
        end
    end, function(err)
        Core.sweeping = false
        Core.sweepCallbacks = nil
        ns.Log.Failure("sweep", err)
    end, function() return Core.sweepToken == token end)
    return true
end

function Core.EndSweep(fresh, flips, day, waiting, newFresh, scanned, noSupply)
    day = day or Core.Today()
    local s = Core.Settings()
    -- Rows that changed after this pass read them (a live reply) win.
    if next(Core.late or {}) then
        local kept = {}
        for _, r in ipairs(flips) do if not Core.late[r.itemID] then kept[#kept + 1] = r end end
        for _, r in ipairs(Core.flips or {}) do if Core.late[r.itemID] then kept[#kept + 1] = r end end
        flips, Core.late = kept, {}
    end
    local set = {}
    for _, r in ipairs(flips) do set[#set + 1] = r.itemID end
    table.sort(flips, E.Better) -- the cache stays sorted: a bag refresh merges instead of sorting
    Core.sweeping, Core.rebuilding, Core.dealsReady = false, nil, nil
    Core.sweptFor = { day = day, house = Core.House() or "?", market = Core.marketKey }
    ns.db.scanSet, Core.flips, Core.flipsDay, Core.flipsHouse = set, flips, day, Core.House() or "?"
    Core.riskOrder = F.RiskOrder(flips) -- the buying order is sorted once per sweep, never on a refresh
    Core.flipsWaiting = waiting -- scan items priced today with fewer price days than required (not kept as rows); nil = unknown
    Core.flipsNoSupply = noSupply -- scan items hidden only because their listed count is unknown
    Core.coverage = Core.universe and (Core.truncated and "partial" or "full") or "tracked"
    local stats = { scanned = scanned or fresh or 0, fresh = fresh or 0, flips = #set, waiting = waiting or 0 }
    Core.lastSweep = stats
    local callback = Core.scanCallback
    Core.scanCallback = nil
    -- A scan is stamped when the fresh count rose by scanMin since the last stamp of today (a database update from one
    -- posted item changes nothing). With no callback (an AH open or a command) the reads must also be new this session.
    local scan = ns.db.scan
    local base = scan.day == day and (scan.fresh or fresh) or 0
    if scan.day == day and not scan.fresh and scan.time and fresh >= s.scanMin then
        scan.fresh = fresh
        Core.AddScanDay(day)
    end
    local rose = fresh - base >= s.scanMin
    if rose and (callback or (newFresh or fresh) >= s.scanMin) then
        Core.AddScanDay(day)
        if callback then
            ns.db.scan = { day = R.Day(callback), time = callback, fresh = fresh }
            ns.state.reminder = nil
        elseif scan.day ~= day then
            ns.db.scan = { day = day, fresh = fresh } -- a scan from today; its exact time is unknown
            ns.state.reminder = nil
        else
            scan.fresh = fresh
        end
    end
    ns.Log.Record("sweep", ("items=%d fresh=%d"):format(#set, fresh))
    Core.TrimPrices()
    if ns.CheckThat then ns.CheckThat.Report("sweep.fresh", fresh) end
    Core.Refresh()
    Core.UpdateItems({})
    -- One list per scan: write it when a scan this session has not been listed yet.
    local scanKey = ("%s:%s"):format(ns.db.scan.day or 0, ns.db.scan.time or 0)
    if fresh >= s.scanMin and s.autoList and ns.db.listedFor ~= scanKey then Core.AutoList(scanKey) end
    return stats
end

-- Writes the list for this scan. Picks whose names are not loaded are left out: their IDs wait in listRetry, and
-- RetryList runs once (coalesced) when item data arrives for one of them, whatever the bags watch.
function Core.AutoList(scanKey)
    if not Core.AuctionsOn() then return false end
    if foundation() then return end
    local n, missing = Core.ExportList(nil, nil, true)
    if n and missing == 0 then
        ns.db.listedFor, Core.listRetry = scanKey, nil
    elseif n then
        local ids = {}
        for _, p in ipairs(ns.plan.picks) do if not ns.db.names[p.itemID] then ids[p.itemID] = true end end
        Core.listRetry = { key = scanKey, ids = ids }
    end
end

function Core.RetryList()
    local r = Core.listRetry
    if not r or ns.db.listedFor == r.key or not Core.Settings().autoList then Core.listRetry = nil; return end
    Core.AutoList(r.key)
end

function Core.RetryLater()
    if Core.retrying then return end
    Core.retrying = true
    if not A.After(1, function() Core.retrying = false; Core.RetryList() end) then Core.retrying = false; Core.RetryList() end
end

-- Days with a recorded full scan (the confidence "seen" factor), the last 30.
function Core.AddScanDay(day)
    local list = ns.db.scanDays
    if list[#list] ~= day then list[#list + 1] = day end
    while #list > 30 do table.remove(list, 1) end
end

-- Direct full scan evidence also covers repeat scans of the same items.
-- The sweep still qualifies price days and individual prices independently.
function Core.StampScan()
    local now = Core.Now()
    if now and ns.db then
        ns.db.scan = { day = R.Day(now), time = now }
        ns.state.reminder = nil
    end
    confirmScan()
end

function Core.FullScanComplete()
    Core.StampScan()
    Core.scanError = nil
    local done = { percent = 100 }
    Core.fullScan = done
    if not A.After(5, function()
        if Core.fullScan == done then Core.fullScan = nil end
    end) then Core.fullScan = nil end
end

-- A generic database update alone still needs fresh-count evidence.
function Core.OnScanDone(exact)
    if not Core.AuctionsOn() then
        -- Auctionator still updates vendor evidence without a full trading sweep.
        local day = Core.Today()
        if not (ns.db and day) then return end
        for id in pairs(Core.watch or {}) do
            local price, age = ns.Auctionator.Price(id)
            if price and age and age <= Core.KeepDays() and isNewRead(id, price, age) then
                Core.Observe(id, day - age, price)
            end
        end
        Core.Refresh()
        local v = ns.Merchant and ns.Merchant.visit
        if v and not v.job then ns.Merchant.Refresh() end
        return
    end
    if exact then
        confirmScan()
        Core.scanCallback = Core.Now()
        if ns.CheckThat then ns.CheckThat.Probe("scan", "callback") end
    end
    Core.Sweep("callback")
end

-- Why the plan picked nothing (the evidence line after an empty list): unknown gold, no flip shown, or the budget.
function Core.PlanEmptyReason(plan)
    if plan.reason then return plan.reason end
    local shown = 0
    for _, r in ipairs(Core.shown or {}) do if r.kind == "flip" then shown = shown + 1 end end
    if shown == 0 then return "no flip row shown" end
    return ("budget=%d fits none of %d shown flips (skipped=%d)"):format(plan.budget or 0, shown, plan.skipped or 0)
end

function Core.PlanSignature()
    local parts = {}
    for _, p in ipairs(ns.plan and ns.plan.picks or {}) do parts[#parts + 1] = p.itemID .. "x" .. p.qty end
    return table.concat(parts, ",")
end

-- Pinned niche watchlist (5-10 familiar items) for targeted micro-scans and Buy filtering.
function Core.IsWatched(itemID)
    return ns.Watchlist and ns.db and ns.Watchlist.Has(ns.db.watchlist, itemID) or false
end

function Core.ToggleWatch(itemID)
    if not (ns.Watchlist and ns.db) then return false, "not ready" end
    ns.db.watchlist = ns.db.watchlist or {}
    local pinned, why = ns.Watchlist.Toggle(ns.db.watchlist, itemID)
    if why then return false, why end
    Core.Plan()
    for _, fn in ipairs(Core.listeners) do pcall(fn) end
    return pinned
end

function Core.Unwatch(itemID)
    if not (ns.Watchlist and ns.db and ns.db.watchlist) then return false end
    local ok = ns.Watchlist.Remove(ns.db.watchlist, itemID)
    if ok then
        Core.Plan()
        for _, fn in ipairs(Core.listeners) do pcall(fn) end
    end
    return ok
end

function Core.Watchlist()
    return (ns.Watchlist and ns.db) and ns.Watchlist.List(ns.db.watchlist) or {}
end

-- Persisted today-only dismissal for sold-out / no-longer-available AH listings (survives /reload; expires next day).
function Core.GoneMap()
    local g = ns.db and ns.db.gone
    if type(g) ~= "table" then return nil end
    local today = Core.Today()
    local out = {}
    for id, day in pairs(g) do
        if today == nil or day == today then out[id] = true end
    end
    return out
end

function Core.MarkGone(itemID, automatic)
    if type(itemID) ~= "number" then return false end
    local today = Core.Today() or 1
    if ns.db then
        ns.db.gone = ns.db.gone or {}
        if ns.db.gone[itemID] == today then return false end
        ns.db.gone[itemID] = today
        Core.autoGone[itemID] = automatic and true or nil
    end
    Core.Plan()
    for _, fn in ipairs(Core.listeners) do pcall(fn) end
    return true
end

function Core.NoteSearch(itemID, buyUnit, pick)
    if type(itemID) ~= "number" then return end
    Core.lastSearched = { itemID = itemID, buyUnit = buyUnit, at = A.Clock() or 0,
        qty = pick and pick.qty, vendor = pick and pick.route == "vendor", nextPrice = pick and pick.nextPrice }
    return Core.lastSearched
end

-- Live availability verifier: quietly checks up to 20 qualifying flip items via C_AuctionHouse.SendSearchQuery
-- (throttled 1 item / 0.5s while at the AH) so sold-out or repriced items like Witherheart's Stabber auto-hide.
Core.VERIFY_MAX = 20
Core.VERIFY_DELAY = 0.25
-- The player just clicked Buy: that search goes first, background checks wait.
local function playerSearches()
    local ls = Core.lastSearched
    return ls ~= nil and (A.Clock() or 0) - ls.at <= 2
end

function Core.VerifyAvailability(page)
    if not (Core.AtAH() and A.Has("C_AuctionHouse.SendSearchQuery")) then return false end
    if Core.quickScan and Core.quickScan.running then return false end
    if Core.verifying then Core.verifying.running = false end
    if page ~= "buy" and page ~= "vendor" then return false end
    Core.EnsurePlan()
    local plan = ns.plan
    if page == "vendor" then plan = ns.vendorPlan
    elseif ns.state.buyMode == "speculative" then plan = ns.specPlan end
    Core.verifiedVisit = Core.verifiedVisit or {}
    local gone = Core.GoneMap() or {}
    local queue = {}
    for _, pick in ipairs(plan and plan.picks or {}) do
        if #queue >= Core.VERIFY_MAX then break end
        local last = Core.verifiedVisit[pick.itemID]
        if pick.buyUnit and not gone[pick.itemID] and (not last or last.buyUnit ~= pick.buyUnit) then
            queue[#queue + 1] = pick
        end
    end
    -- Use spare slots on the normal Buy tab check for due market observations.
    local queued = {}
    if page == "buy" and ns.Trades then
        for _, q in ipairs(queue) do queued[q.itemID] = true end
        for _, id in ipairs(ns.Trades.Due(ns.db.trades, A.CharKey(), Core.marketKey, Core.Now())) do
            if #queue >= Core.VERIFY_MAX then break end
            if not queued[id] and not Core.IsIgnored(id) then
                queue[#queue + 1] = { itemID = id }
                queued[id] = true
            end
        end
    end
    -- Unverified resale candidates need a search before they can become Picks.
    if page == "buy" and ns.state.buyMode ~= "speculative" then
        for _, r in ipairs(Core.riskOrder or {}) do
            if #queue >= Core.VERIFY_MAX then break end
            if r.recovery and r.shown and not queued[r.itemID] and not gone[r.itemID] and not Core.LiveExit(r.itemID, r.buyUnit)
                and (ns.state.buyMode ~= "watchlist" or Core.IsWatched(r.itemID)) then
                queue[#queue + 1] = r
            end
        end
    end
    if #queue == 0 then return false end
    local job = { running = true, queue = queue, pos = 1 }
    Core.verifying = job
    local function step()
        if not (job.running and Core.AtAH()) then job.running = false; return end
        if job.pos > #job.queue then job.running = false; return end
        if not A.CanLiveCheck() or playerSearches() then
            if not A.After(Core.VERIFY_DELAY, step) then job.running = false end
            return
        end
        local item = job.queue[job.pos]
        job.pos = job.pos + 1
        if A.CheckItemLive(item.itemID) and item.buyUnit then
            Core.verifiedVisit[item.itemID] = { buyUnit = item.buyUnit, at = A.Clock() or 0 }
        end
        if job.pos <= #job.queue then
            if not A.After(Core.VERIFY_DELAY, step) then job.running = false end
        else
            job.running = false
        end
    end
    if not A.After(0.1, step) then step() end
    return true
end

-- Dynamic Top-30 Hot Watchlist (ST-009): pinned favorites + owned flip inventory + highest RoC/day flips.
function Core.HotWatchlist(limit)
    if not ns.Watchlist or not ns.Watchlist.HotList then return {}, {} end
    local owned = {}
    for id in pairs(F.HeldByItem(ns.db and ns.db.lots, A.CharKey())) do owned[id] = true end
    if Core.AtAH() and A.OwnedAuctions then
        for _, a in ipairs(A.OwnedAuctions()) do
            if type(a) == "table" and type(a.itemID) == "number" and a.itemID > 0 then
                owned[a.itemID] = true
            end
        end
    end
    return ns.Watchlist.HotList({
        pinned = ns.db and ns.db.watchlist,
        due = ns.Trades and ns.Trades.Due(ns.db.trades, A.CharKey(), Core.marketKey, Core.Now()),
        owned = owned,
        flips = Core.riskOrder or Core.flips,
        ignored = ns.db and ns.db.ignored,
        limit = limit or ns.Watchlist.HOT_MAX or 30,
    })
end

-- Manual Quick Scan starts with the purchases of the open Buy page, then the unbound bag items and the priority list. Live Changes supplies its own queue.
-- Uses C_AuctionHouse.SendSearchQuery on modern AH and QueryAuctionItems on legacy AH, gated by query-ready checks.
Core.QUICK_SCAN_DELAY = 0.25
Core.QUICK_SCAN_MAX_RETRIES = 40

function Core.QuickScanStatus()
    local j = Core.quickScan
    if not (j and j.running) then return nil end
    return { sent = j.sent, total = j.total, updated = j.updated, gone = j.gone }
end

function Core.StopQuickScan()
    local j = Core.quickScan
    if not j then return false end
    if j.radar then Core.radar = nil end
    j.running = false
    Core.quickScan = nil
    for _, fn in ipairs(Core.listeners) do pcall(fn) end
    return true
end

-- A visit keeps at most one change per item. Compare against the quote just
-- before this batch, never against a missing reply or an old daily average.
Core.changes, Core.autoGone = {}, {}
local function updateChanges(job)
    local replacements, ids = {}, {}
    for id in pairs(job.seen) do
        if job.seen[id] == "price" then ids[#ids + 1] = id end
    end
    local rows = Core.FlipRows(ids, nil, nil, nil, ns.ledger:ResaleRates())
    for _, r in ipairs(rows) do replacements[r.itemID] = r end
    replaceRows(job.seen, rows)
    if Core.sweeping then for id in pairs(job.seen) do Core.late[id] = true end end
    Core.Refresh()

    local deals = 0
    for _, id in ipairs(job.idList) do
        local before = job.before[id]
        if job.seen[id] and before then
            local r = replacements[id]
            local now = job.seen[id] == "price" and Core.liveMinPrice[id] or nil
            local pick = r and (r.vendorPick or r.pick)
            if pick then deals = deals + 1 end
            local kind
            if not now then
                if before.price then kind = "gone" end
            elseif pick and not before.pick then kind = "new"
            elseif before.pick and not pick then kind = "lost"
            elseif before.price and now < before.price then kind = "drop"
            elseif before.price and now > before.price then kind = "rise" end
            if kind then
                for i, entry in ipairs(Core.changes) do
                    if entry.id == id then table.remove(Core.changes, i); break end
                end
                table.insert(Core.changes, 1, { id = id, kind = kind, old = before.price, price = now })
                if #Core.changes > 30 then table.remove(Core.changes) end
            end
        end
    end
    return deals
end

local function radarVisible()
    local v = ns.View and ns.View.report
    return Core.AtAH() and v and v:IsShown()
end

-- Opt in for this auction-house visit. One batch at a time, with a quiet
-- interval between batches. Manual checks and the player's searches go first.
function Core.SetRadar(enabled)
    Core.radar = nil
    if Core.quickScan and Core.quickScan.radar then Core.StopQuickScan() end
    if not enabled then return true end
    if not Core.AtAH() or not A.HasLiveCheck() then return false end
    local radar = { cursor = {} }
    Core.radar = radar
    local function tick()
        if Core.radar ~= radar or not Core.AtAH() then return end
        local delay = 2
        local manual = Core.lastSearched and (A.Clock() or 0) - Core.lastSearched.at <= 6
        if radarVisible() and not manual and not Core.quickScan and not Core.sweeping and not Core.rebuilding
            and not (Core.verifying and Core.verifying.running) then
            local ids = ns.Watchlist.Rotate(Core.vendorRadar or {}, Core.HotWatchlist(), radar.cursor, 12)
            if #ids > 0 then Core.QuickScan(nil, nil, ids) end
            delay = 15
        end
        if not A.After(delay, tick) then Core.radar = nil end
    end
    tick()
    return true
end

function Core.QuickScan(onDone, onProgress, radarIDs, singleID)
    if not Core.AtAH() then return false, "not at ah" end
    if not (A.HasLiveCheck and A.HasLiveCheck()) then return false, "no live api" end
    if Core.quickScan and Core.quickScan.running then return false, "already running" end
    if Core.verifying then Core.verifying.running = false end

    if not radarIDs then Core.Activity() end
    local ids = radarIDs or (singleID and { singleID })
    if not ids then
        ids = {}
        local seen = {}
        local function add(id) if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
        -- On a Buy page its purchases come first: the player waits for them.
        local view, plan = ns.View and ns.View.report, nil
        if view and view:IsShown() then
            if view.page == "vendor" and view.vendorMode ~= "npc" then plan = ns.vendorPlan
            elseif view.page == "buy" then plan = ns.state.buyMode == "speculative" and ns.specPlan or ns.plan end
        end
        for _, p in ipairs(plan and plan.picks or {}) do add(p.itemID) end
        for _, stack in ipairs(A.BagStacks()) do add(stack.itemID) end
        for _, id in ipairs(Core.HotWatchlist()) do add(id) end
    end
    local needsName = not A.Has("C_AuctionHouse.SendSearchQuery")
    local queue, idList = {}, {}
    for _, id in ipairs(ids) do
        local name = needsName and (Core.CachedItemName(id) or Core.ItemName(id)) or nil
        if not needsName or (type(name) == "string" and name ~= "") then
            queue[#queue + 1] = { itemID = id, name = name }
            idList[#idList + 1] = id
        end
    end
    if #queue == 0 then return false, "empty" end

    local job = {
        running = true,
        queue = queue,
        total = #queue,
        pos = 1,
        sent = 0,
        updated = 0,
        excluded = {}, rejected = 0,
        gone = 0,
        retries = 0,
        radar = radarIDs ~= nil,
        before = {},
        day = Core.Today(),
        market = Core.marketKey,
        idList = idList,
        seen = {},
        startedAt = A.Clock() or 0,
        onDone = onDone,
        onProgress = onProgress,
    }
    Core.quickScan = job
    for _, fn in ipairs(Core.listeners) do pcall(fn) end

    local function finish()
        if not job.running then return end
        if Core.BuyWaits() or Core.rebuilding then
            if A.After(0.25, finish) then return end
        end
        if job.updated + job.gone + (job.testReply or 0) + job.rejected < job.sent and (job.waits or 0) < 6 then
            job.waits = (job.waits or 0) + 1
            if A.After(0.25, finish) then return end
        end
        job.running = false
        if Core.quickScan == job then Core.quickScan = nil end
        local deals = 0
        if job.updated + job.gone > 0 and Core.marketKey == job.market and Core.Today() == job.day then
            deals = updateChanges(job)
        end
        local elapsed = math.max(0, (A.Clock() or 0) - job.startedAt)
        local stats = {
            total = job.total,
            scanned = job.updated + job.gone + (job.testReply or 0),
            updated = job.updated,
            gone = job.gone,
            deals = deals,
            elapsed = elapsed,
        }
        ns.Log.Record("quickscan", ("done scanned=%d/%d updated=%d gone=%d deals=%d elapsed=%.1fs"):format(
            stats.scanned, stats.total, stats.updated, stats.gone, stats.deals, stats.elapsed))
        if type(job.onDone) == "function" then pcall(job.onDone, stats) end
        for _, fn in ipairs(Core.listeners) do pcall(fn) end
    end

    local function step()
        if job.running and job.radar and not radarVisible() then finish(); return end
        if not (job.running and Core.AtAH()) then
            if job.running then Core.StopQuickScan() end
            return
        end
        if job.pos > #job.queue then
            if not A.After(0.5, finish) then finish() end
            return
        end
        if playerSearches() and A.After(Core.QUICK_SCAN_DELAY, step) then return end -- a pause, not a failed try
        if (needsName and job.sent > job.updated + job.gone + job.rejected) or not A.CanLiveCheck() then
            job.retries = job.retries + 1
            if job.retries > Core.QUICK_SCAN_MAX_RETRIES then
                finish()
                return
            end
            if not A.After(Core.QUICK_SCAN_DELAY, step) then finish() end
            return
        end
        job.retries = 0
        local item = job.queue[job.pos]
        job.pos = job.pos + 1
        local id = item.itemID
        local price = R.Current(expand(id), job.day, 0)
        job.before[id] = { price = not (ns.db.gone and ns.db.gone[id] == job.day) and price or nil,
            pick = (Core.vendorPicked and Core.vendorPicked[id]) or (Core.picked and Core.picked[id]) }
        if A.CheckItemLive(item.itemID, item.name) then
            job.sent = job.sent + 1
        end
        if type(job.onProgress) == "function" then pcall(job.onProgress, job.sent, job.total) end
        if job.pos <= #job.queue then
            if not A.After(Core.QUICK_SCAN_DELAY, step) then step() end
        else
            if not A.After(0.5, finish) then finish() end
        end
    end

    step()
    return true, job.total
end

-- Writes the Auctionator shopping list from the plan ("SellThat: Vendor" in vendor mode, "SellThat: Watchlist" in
-- watchlist mode, else "SellThat: Flips") and remembers the items as planned flips.
-- Returns searches written, left out, listName; or nil, reason.
function Core.RememberPick(p, now, owner, action)
    if foundation() then return end
    local id = Core.Signal(p, action or "find", now, owner)
    ns.db.flipPlan[p.itemID] = { t = now or Core.Now(), qty = p.qty, owner = owner or A.CharKey(),
        route = p.route, strategy = p.strategy, signal = id, action = action or "find" }
end

function Core.ExportList(listName, speculative, automatic)
    if not Core.AuctionsOn() then return false end
    if not automatic then Core.Activity() end
    if not Core.EnsurePlan() then return nil, "no plan" end
    local mode = ns.state and ns.state.buyMode or "all"
    if speculative and not ns.specPlan then return nil, "no plan" end
    local target = listName
        or (speculative and L["SellThat: Speculative"])
        or (mode == "vendor" and L["SellThat: Vendor"])
        or (mode == "watchlist" and L["SellThat: Watchlist"])
        or L["SellThat: Flips"]
    local exportPlan = speculative and ns.specPlan or ns.plan
    if mode == "watchlist" and ns.Watchlist and ns.db and ns.db.watchlist then
        local byID = {}
        for _, p in ipairs(ns.plan.picks or {}) do byID[p.itemID] = p end
        local defaultQty = Core.Settings().flipQty or 1
        local picks = {}
        for _, id in ipairs(ns.Watchlist.List(ns.db.watchlist)) do
            picks[#picks + 1] = byID[id] or { itemID = id, qty = defaultQty }
        end
        exportPlan = { picks = picks, budget = ns.plan.budget, spent = ns.plan.spent }
    end
    local n, missing, written = ns.Auctionator.Export(exportPlan, target)
    if not n then ns.Log.Record("flips", "list not written: " .. tostring(missing)); return nil, missing end
    ns.state.listSig, ns.state.listCount = Core.PlanSignature(), n
    -- only the searches actually written are planned flips: for this character, this quantity, a week
    local now, owner = Core.Now(), A.CharKey()
    for _, p in ipairs(written or {}) do if p.route then Core.RememberPick(p, now, owner, automatic and "auto" or "list") end end
    local plan = exportPlan
    ns.Log.Record("flips", ("list written searches=%d missing=%d picks=%d budget=%s"):format(n, missing, #plan.picks, tostring(plan.budget)))
    if #plan.picks == 0 then ns.Log.Record("flips", "plan empty: " .. Core.PlanEmptyReason(plan)) end
    if ns.CheckThat then ns.CheckThat.Report("list.searches", n) end
    return n, missing, target
end

-- Writes the dedicated "SellThat: Vendor" Auctionator list from ns.vendorPlan and tags each pick with route = "vendor".
function Core.ExportVendorList()
    if not Core.AuctionsOn() then return false end
    Core.Activity()
    if not Core.EnsurePlan() then return nil, "no plan" end
    local vplan = ns.vendorPlan or { picks = {}, budget = ns.plan and ns.plan.budget, spent = 0 }
    local target = L["SellThat: Vendor"]
    local n, missing, written = ns.Auctionator.Export(vplan, target)
    if not n then ns.Log.Record("flips", "vendor list not written: " .. tostring(missing)); return nil, missing end
    local now, owner = Core.Now(), A.CharKey()
    for _, p in ipairs(written or {}) do Core.RememberPick(p, now, owner, "list") end
    ns.Log.Record("flips", ("vendor list written searches=%d missing=%d picks=%d budget=%s"):format(n, missing, #vplan.picks, tostring(vplan.budget)))
    return n, missing, target
end

---- The loop: purchases, posts, sales ----------------------------------------------------------------

-- A planned flip counts for FLIP_PLAN_SECONDS after the list was written, for the character who wrote it, and for the
-- planned quantity only (a purchase uses it up).
Core.FLIP_PLAN_SECONDS = 7 * 86400

local function planned(itemID, qty, time, owner, click)
    local current = ns.db.flipPlan[itemID]
    local e = click and click.plan or current
    if click and not click.plan then return false end
    if type(e) ~= "table" then ns.db.flipPlan[itemID] = nil; return false end -- an old mark (a bare time) never counts
    if not (time and e.t and time >= e.t and time - e.t <= Core.FLIP_PLAN_SECONDS) or (e.owner and owner and e.owner ~= owner) then
        return false
    end
    local s = e.signal and ns.Trades.Find(ns.db.trades, e.signal)
    local covered = 0
    for _, b in ipairs(s and s.buys or {}) do covered = covered + b.qty end
    if s and (s.market ~= Core.marketKey or s.owner ~= owner or covered + qty > s.qty) then return false end
    local route = e.route
    if type(current) == "table" and current.t == e.t and current.signal == e.signal and current.owner == e.owner then
        current.qty = (current.qty or 0) - qty
        if current.qty <= 0 then ns.db.flipPlan[itemID] = nil end
    end
    return true, route, e.strategy, s
end

-- Buys the player made (hooked at the click, G3: AH purchases), waiting for their buyer invoice. Each one gives the
-- lot its real purchase time. At most BUY_MAX, none older than BUY_SECONDS.
Core.BUY_MAX, Core.BUY_SECONDS = 200, 30 * 86400
function Core.OnBuy(buy)
    if type(buy) ~= "table" or not (buy.itemID or buy.name) then return end
    local list, now = ns.db.buys, Core.Now()
    Core.Activity()
    local mark = buy.itemID and ns.db.flipPlan[buy.itemID]
    if type(mark) ~= "table" then mark = nil end
    list[#list + 1] = { itemID = buy.itemID, name = buy.name, qty = buy.qty, t = now, owner = A.CharKey(),
        plan = mark and { action = mark.action, t = mark.t, signal = mark.signal, route = mark.route, strategy = mark.strategy, owner = mark.owner } }
    while #list > Core.BUY_MAX or (list[1] and now and list[1].t and now - list[1].t > Core.BUY_SECONDS) do table.remove(list, 1) end
end

local function buyTime(itemID, name, qty, owner)
    for i, b in ipairs(ns.db.buys) do
        if (b.itemID == itemID or (b.itemID == nil and b.name ~= nil and b.name == name)) and (b.owner == nil or b.owner == owner)
            and (b.qty == nil or qty == nil or b.qty == qty) then
            table.remove(ns.db.buys, i)
            return b.t, b.itemID and b or nil
        end
    end
end

-- Records a purchase as a lot: the unit cost (rounded up) becomes the basis when the item is sold. source: "invoice"
-- (a buyer invoice) or "manual" (/st bought). time: when the buy was made (nil when it was never seen).
function Core.RecordPurchase(itemID, qty, total, source, time, click)
    local unit = F.UnitCeil(total, qty)
    local owner = A.CharKey()
    source = source or "invoice"
    if source == "manual" then time = Core.Now() end
    if not R.Price(unit) then
        ns.Log.Record("loop", "purchase not recorded: unknown price or quantity")
        return false
    end
    local isFlip, planRoute, strategy, s = planned(itemID, qty, time or Core.Now(), owner, click)
    local vUnit = isFlip and Core.VendorSellPrice(itemID) or nil
    local lotRoute = planRoute == "vendor" and "vendor" or (isFlip and vUnit and unit and unit < vUnit and "vendor" or nil)
    F.AddLot(ns.db.lots, { itemID = itemID, qty = qty, unit = unit, time = time, flip = isFlip,
        route = lotRoute, strategy = strategy, owner = owner, source = source })
    if s and s.itemID == itemID then
        s.buys = s.buys or {}
        s.buys[#s.buys + 1] = { lot = ns.db.lots.seq, qty = qty, total = total, time = time,
            received = Core.Now(), source = source,
            via = source == "manual" and "manual" or (click and click.plan and click.plan.action
                and click.qty == qty and time - click.plan.t <= Core.BOOK_SECONDS and unit == s.buyUnit and click.plan.action) or "uncertain" }
    end
    ns.Log.Record("loop", ("purchase recorded flip=%s qty=%d"):format(tostring(isFlip), qty))
    if ns.CheckThat then ns.CheckThat.Report("lots.recorded", #ns.db.lots) end
    Core.Refresh()
    return true
end

-- Mail takes (G2.8). A take is only a request: it becomes one receipt when the inbox shows that the mail (or its
-- money or item) is gone. Two identical mails are two takes; the same take hooked twice before the inbox changed is
-- one; a take the server refuses (MAIL_FAILED, or no change within TAKE_SECONDS) books nothing, so a retry after a
-- failure or a reload books the mail once. Nothing persists per mail, so nothing grows per invoice.
Core.takes, Core.TAKE_SECONDS = {}, 30

local function sameInvoice(a, b)
    return a.kind == b.kind and a.itemName == b.itemName and a.bid == b.bid and a.buyout == b.buyout
        and a.deposit == b.deposit and a.consignment == b.consignment
end

local function sameMail(a, b)
    return sameInvoice(a,b) and a.count == b.count and a.itemID == b.itemID
end

-- Inbox indexes shift. Count outstanding copies so each disappearance can prove one take.
local function outstanding(mail, count)
    if not count then return end
    local n, cleared = 0, 0
    for i = 1, count do
        local m, err = A.InboxMail(i)
        if err then return end
        if m and m.trusted ~= false and sameInvoice(m, mail) then
            local value = m.items
            if m.kind == "sale" then value = m.money end
            if type(value) ~= "number" then return end
            if value == 0 then
                cleared = cleared + 1
            elseif sameMail(m, mail) then
                n = n + 1
            elseif not m.itemID and mail.itemID then
                return -- attachment still loading
            end
        end
    end
    return n, cleared
end

function Core.OnMailTaken(kind, index)
    local m = A.InboxMail(index)
    if not (m and m.trusted ~= false) then return end
    local takesMoney, takesItem = kind == "money" or kind == "all", kind == "item" or kind == "all"
    local wanted = (m.kind == "sale" and takesMoney and m.money ~= 0)
        or (m.kind == "purchase" and takesItem and m.itemID and m.count and m.items ~= 0)
        or ((m.kind == "expired" or m.kind == "cancelled") and takesItem and m.items ~= 0)
    if not wanted then return end
    for _, t in ipairs(Core.takes) do
        if t.index == index and sameMail(t.mail, m) then return end -- the same take twice before the inbox changed
    end
    local count = A.InboxCount()
    local copies, cleared = outstanding(m, count)
    if copies and copies > 0 then
        Core.takes[#Core.takes + 1] = { index = index, mail = m, count = count, copies = copies, cleared = cleared, at = A.Clock() or 0 }
    end
    if m.kind == "sale" and ns.MoneyWatch then
        ns.MoneyWatch.Evidence("invoice", { bid = m.bid, consignment = m.consignment, deposit = m.deposit })
    end
end

-- One confirmed collection: one receipt.
function Core.CommitTake(t)
    Core.Activity()
    local m, now, owner = t.mail, Core.Now(), A.CharKey()
    if m.kind == "sale" then
        local id = ns.ledger:Sale({ itemName = m.itemName, bid = m.bid, buyout = m.buyout, consignment = m.consignment,
            qty = m.count, time = now, owner = owner })
        if ns.CheckThat then ns.CheckThat.ProbeSale(id, m) end
        local p = id and ns.ledger:Find(id)
        if p and p.lots then F.Retire(ns.db.lots, p.lots) end
        ns.Log.Record("loop", "sale " .. (id and "matched" or "unmatched"))
        if ns.CheckThat then ns.CheckThat.Report("ledger.flipMatched", ns.ledger:Summary().flip.matched) end
    elseif m.kind == "purchase" then
        Core.RecordPurchase(m.itemID, m.count, m.bid, "invoice", buyTime(m.itemID, m.itemName, m.count, owner))
    else
        for _, p in ipairs(ns.db.ledger.postings) do
            if p.status == "open" and ((m.itemID and p.itemID == m.itemID) or (not m.itemID and p.itemName == m.itemName))
                and (m.count == nil or p.qty == m.count)
                and (p.owner == nil or owner == nil or p.owner == owner) then
                ns.ledger:Expire(p.id, now, m.kind)
                if p.lots then F.Release(ns.db.lots, p.lots) end
                ns.Log.Record("loop", "posting " .. m.kind)
                Core.Refresh()
                break
            end
        end
    end
end

-- The inbox changed (MAIL_INBOX_UPDATE): confirm the oldest takes the inbox now shows as done.
function Core.OnInboxChanged()
    local count, now = A.InboxCount(), A.Clock() or 0
    local i = 1
    while i <= #Core.takes do
        local t = Core.takes[i]
        local copies, cleared = outstanding(t.mail, count)
        if now - t.at > Core.TAKE_SECONDS then
            table.remove(Core.takes, i)
            ns.Log.Record("loop", "mail take not confirmed: not booked")
        elseif copies and copies < t.copies and (count < t.count or cleared > t.cleared) then
            table.remove(Core.takes, i)
            for _, other in ipairs(Core.takes) do
                if sameMail(other.mail, t.mail) and other.copies > copies then
                    other.copies = other.copies - 1
                end
            end
            local ok, err = pcall(Core.CommitTake, t)
            if not ok then ns.Log.Failure("mail", err) end
        else
            if copies and copies == t.copies then t.count, t.cleared = count, cleared end
            i = i + 1
        end
    end
end

-- The server refused the oldest take (MAIL_FAILED), or the mailbox closed: nothing is booked for it.
function Core.DropTake(why)
    if Core.takes[1] then
        table.remove(Core.takes, 1)
        ns.Log.Record("loop", "mail take not booked: " .. why)
    end
end

-- Posting (G2.7). The post hook is a request: nothing is booked until the game confirms each stack
-- (AUCTION_HOUSE_AUCTION_CREATED per stack, AUCTION_MULTISELL_UPDATE with the stacks made so far, or the
-- "Auction created." system message), using the first of these that answers for the request so a stack is
-- never booked twice. An error or no answer within POST_SECONDS books nothing.
Core.POST_SECONDS = 30
Core.postings = {}

local function syncPostingHead()
    local now = A.Clock() or 0
    while Core.postings[1] and (now - Core.postings[1].at > Core.POST_SECONDS) do
        table.remove(Core.postings, 1)
    end
    Core.posting = Core.postings[1]
    return Core.posting
end

function Core.TouchPendingPost()
    local req = syncPostingHead()
    if req then req.at = A.Clock() or 0 end
end

function Core.OnPostRequested(info)
    if type(info) ~= "table" or type(info.itemID) ~= "number" or type(info.qty) ~= "number" then
        ns.Log.Record("loop", "post not recorded: unknown item")
        return
    end
    syncPostingHead()
    local req = { info = info, left = info.stacks or 1, made = 0, at = A.Clock() or 0 }
    req.via = Core.posting and Core.posting.via
    Core.postings[#Core.postings + 1] = req
    Core.posting = Core.postings[1]
    local stage = Core.staged[info.itemID]
    if Core.IsStaged(info.itemID) and info.qty * req.left == stage.qty then req.review = stage end
    Core.staged[info.itemID] = nil
    if ns.MoneyWatch then ns.MoneyWatch.Evidence("post") end
end

function Core.OnPostConfirmed(via, created)
    local req = Core.posting
    if req and Core.postings[1] ~= req then Core.postings = { req } end
    req = syncPostingHead()
    if not req then return end
    -- Overlapping requests share the first success channel. A second event for
    -- the previous stack must not confirm the new head after the queue advances.
    if req.via and req.via ~= via then return end
    local n = 1
    if via == "multisell" then
        if type(created) ~= "number" or created <= req.made or created > req.made + req.left then return end
        n = created - req.made
    end
    if not req.via then
        for _, pending in ipairs(Core.postings) do pending.via = via end
    end
    for _ = 1, math.min(n, req.left) do
        req.left, req.made = req.left - 1, req.made + 1
        local one = {}
        for k, v in pairs(req.info) do one[k] = v end
        one.stacks, one.confirmed = 1, true
        if req.deposit and (req.info.stacks or 1) == 1 then one.deposit, one.depositSource = req.deposit, "money" end
        -- Review only the last confirmed stack of this handoff. Bag updates can arrive later.
        if req.left == 0 and req.review and Core.AtAH() then
            Core.reviewPost = req.review
            Core.reviewPost.at = A.Clock() or 0
        end
        Core.OnPosted(one)
        req.ids = req.ids or {}
        req.ids[#req.ids + 1] = Core.lastPostId
    end
    if req.left <= 0 then
        if ns.CheckThat then ns.CheckThat.ProbePost(req) end
        table.remove(Core.postings, 1)
        Core.posted = req
        Core.posting = Core.postings[1]
    end
end

function Core.OnPostFailed()
    local req = Core.posting
    if req and Core.postings[1] ~= req then Core.postings = { req } end
    req = syncPostingHead()
    if req then
        ns.Log.Record("loop", ("post failed: %d stacks not booked"):format(req.left))
        table.remove(Core.postings, 1)
        Core.posting = Core.postings[1]
    end
end

-- The deposit the purse paid for the latest single-stack post (MoneyWatch): it replaces an estimate.
function Core.OnDepositPaid(amount)
    syncPostingHead()
    local req = Core.posting or Core.posted
    if not (req and (req.info.stacks or 1) == 1 and R.IsCopper(amount)) then return end
    if (A.Clock() or 0) - req.at > Core.POST_SECONDS then return end
    req.deposit = amount
    for _, id in ipairs(req.ids or {}) do ns.ledger:SetDeposit(id, amount, "money") end
end

-- A confirmed stack (or a test): one ledger posting per stack, the lot units reserved, the stack's total basis stored.
function Core.OnPosted(info)
    Core.Activity()
    if type(info.itemID) ~= "number" then ns.Log.Record("loop", "post not recorded: unknown item"); return end
    local qty, house, owner = info.qty, Core.House(), A.CharKey()
    local name = info.itemName or Core.ItemName(info.itemID)
    local total = info.buyout or (info.unitPrice and F.Mul(info.unitPrice, qty))
    if not name or not (total or info.bid) then return end
    local vendor = vendorUnit(info.itemID)
    for _ = 1, info.stacks or 1 do
        local took = F.Reserve(ns.db.lots, info.itemID, qty, owner)
        local basisTotal = F.StackBasis(took, qty, vendor)
        local deposit, depositSource = info.deposit, info.deposit and (info.depositSource or "client") or nil
        if not deposit then
            deposit = R.DepositEstimate({ vendorUnit = vendor, qty = qty, hours = info.hours, house = house })
            depositSource = deposit and "estimate" or nil
        end
        Core.lastPostId = ns.ledger:Post({ market = Core.marketKey, itemID = info.itemID, itemName = name, qty = qty, buyout = total, bid = info.bid,
            basisTotal = basisTotal, basisUnit = basisTotal and F.UnitCeil(basisTotal, qty) or nil, lots = took.parts,
            acquiredTime = took.acquiredTime, strategy = took.strategy,
            deposit = deposit, depositSource = depositSource, house = house, time = Core.Now(), flip = took.flip, owner = owner })
        ns.Log.Record("loop", ("posted flip=%s api=%s qty=%d buyout=%s unit=%s"):format(
            tostring(took.flip and true or false), tostring(info.api or "?"), qty,
            tostring(info.buyout or 0), tostring(info.unitPrice or 0)))
    end
    F.Prune(ns.db.lots, Core.Now())
    Core.staged[info.itemID] = nil
    if ns.MoneyWatch and not info.confirmed then ns.MoneyWatch.Evidence("post") end
    if ns.CheckThat then ns.CheckThat.Report("ledger.open", ns.ledger:Summary().open) end
    Core.Refresh()
end

---- Reminder, visit, events -----------------------------------------------------------------------------

-- At the auction house: learn the house type, remind when the scan is old (once per visit), then sweep.
function Core.OnAHOpen()
    Core.Activity()
    ns.state.atAH = true
    ns.state.house = A.AHHouse() -- this visit's house, nil when the NPC read fails (worst case), never the last visit's
    local s = Core.Settings()
    if not Core.AuctionsOn() then return end
    if s.scanRemind ~= false then
        local sourced = ns.Integrations.Active("auctionator") or ns.Integrations.Active("outside")
        if not sourced and not ns.state.sourceReminded then
            ns.state.sourceReminded = true
            A.Print(L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."])
            ns.Log.Record("reminder", "no price source")
        end
        local due, why = E.ScanDue(ns.db.scan, Core.Now(), s.remindHours)
        if sourced and due and not ns.state.reminded then
            ns.state.reminded, ns.state.reminder = true, why
            A.Print(why == "never" and L["SellThat has no full scan on record. Run a full scan in Auctionator."]
                or L["The last full scan is old. Run a full scan in Auctionator."])
            ns.Log.Record("reminder", "shown: " .. why)
        end
        if ns.OutsideData and ns.OutsideData.IsStale and not ns.state.outsideReminded then
            local stale, age = ns.OutsideData.IsStale(Core.Now(), s.remindHours)
            if stale and age then
                ns.state.outsideReminded = true
                A.Print(ns.OutsideData.StaleAdvice(ns.Format.Since(age)))
                ns.Log.Record("reminder", "outside data stale")
            end
        end
        if ns.db.outsideSeen ~= nil and s.outsideData ~= false and not ns.state.outsideMissingReminded
            and not (ns.OutsideData and ns.OutsideData.Detect()) then
            ns.state.outsideMissingReminded = true
            A.Print(ns.OutsideData.MissingAdvice())
            ns.Log.Record("reminder", "outside data missing")
        end
    end
    if ns.Inventory and ns.db and ns.db.inventory and A.CharKey() then
        local ahCounts = {}
        for _, o in ipairs(A.OwnedAuctions()) do
            if o.itemID then ahCounts[o.itemID] = (ahCounts[o.itemID] or 0) + (o.qty or 1) end
        end
        ns.Inventory.SetBucket(ns.db.inventory, A.CharKey(), A.RealmName(), A.PlayerName(), "ah", ahCounts, Core.Now())
    end
    local function swept(_, stats)
        if ns.CheckThat then
            ns.CheckThat.Report("ah.swept", stats.scanned)
            if not ns.Auctionator.HasCallback() then ns.CheckThat.Probe("scan", "fallback") end
        end
    end
    -- Auctionator reports every new price, so a pass over the same prices finds nothing new.
    local last = Core.sweptFor
    if last and ns.Auctionator.HasCallback() and Core.lastSweep and not Core.sweeping and last.day == Core.Today()
        and last.house == (Core.House() or "?") and last.market == Core.marketKey then
        swept(nil, Core.lastSweep)
        -- Auctionator stores a price from its Selling tab without a report: read the bags and the listed flips again.
        local ids = {}
        for _, b in ipairs(A.BagStacks()) do ids[#ids + 1] = b.itemID end
        for _, id in ipairs(ns.db.scanSet or {}) do ids[#ids + 1] = id end
        if #ids > 0 then Core.UpdateItems(ids) else Core.Refresh() end
    elseif not Core.Sweep("ahopen", swept) then Core.Refresh() end
    -- Automatically learn live vendor sell prices for unlearned AH items (cheapest first) in the background.
    A.After(2, function()
        if Core.AtAH() and not (Core.vendorLearn and Core.vendorLearn.running) then
            Core.LearnVendorPrices()
        end
    end)
end

-- Closing the auction house drops the visit reminder and the staging state.
function Core.OnAHClosed()
    Core.Activity()
    Core.fullScan, Core.scanError, Core.browseScan = nil, nil, nil
    ns.state.reminder = nil
    ns.state.reminded, ns.state.atAH, ns.state.dismissed, ns.state.house = nil, nil, nil, nil
    Core.staged, Core.reviewPost = {}, nil
    for _, req in ipairs(Core.postings) do req.review = nil end
    Core.radar, Core.changes = nil, {}
    Core.verifiedVisit, Core.books = {}, {}
    if Core.ForgetBrowse and Core.ForgetBrowse(true) then Core.sweptFor = nil end
    Core.EnsurePlan()
    if Core.verifying then Core.verifying.running = false end
    if Core.quickScan then Core.StopQuickScan() end
    for _, fn in ipairs(Core.listeners) do pcall(fn) end
end

function Core.AtAH() return ns.state.atAH == true and Core.AuctionsOn() end

-- /st audit: the chunked audit (Model/Audit.lua), AUDIT_CHUNK units per frame. done(job) runs at the end. Returns
-- false when an audit is already running.
Core.AUDIT_CHUNK = 200
function Core.Audit(done)
    if Core.auditing then return false end
    local job = ns.Audit.Start({ money = ns.db.money, ledger = ns.db.ledger, lots = ns.db.lots, today = Core.Today() })
    Core.auditing = job
    local function step()
        local ok, finished = pcall(ns.Audit.Step, job, Core.AUDIT_CHUNK)
        if not ok then Core.auditing = nil; ns.Log.Failure("audit", finished); return end
        if not finished then
            if A.After(0, step) then return end
            return step()
        end
        Core.auditing = nil
        ns.Log.Record("audit", ("checks=%d problems=%d"):format(job.checks, #job.problems))
        if ns.CheckThat then ns.CheckThat.Report("audit.problems", #job.problems) end
        if done then done(job) end
    end
    step()
    return true
end

-- A local quote for today wins. Avoid merging weeks of Companion history for
-- every such item in the auction-open timer. Keep the full read for older formats and gaps.
local function priceToday(id, today)
    local day, copper = ns.Prices.Last(ns.db.prices[id])
    if day == today and R.IsCopper(day) and R.Price(copper) then return copper end
    return (R.Current(expand(id), today, 0))
end

-- Coverage of live client-verified vendor sell prices across items priced today.
function Core.VendorCoverage()
    local today = Core.Today()
    local known, total = 0, 0
    local vs = ns.db and ns.db.vendorSell
    for id in pairs(ns.db and ns.db.prices or {}) do
        if priceToday(id, today) then
            total = total + 1
            if (vs and vs[id]) or Core.seenVendor[id] then known = known + 1 end
        end
    end
    return known, total
end

-- Learn vendor prices in batches, cheapest first. Runs on command and two seconds after the auction house opens.
Core.VENDOR_LEARN_BATCH = 25
Core.VENDOR_LEARN_DELAY = 0.15

-- A learned vendor price matters for an item that is listed now, or that costs about that price or less today.
local listedFor, listedIds
local function learnedVendor(id, live)
    if listedFor ~= Core.flips then
        listedFor, listedIds = Core.flips, {}
        for _, r in ipairs(Core.flips or {}) do listedIds[r.itemID] = true end
    end
    local cur = priceToday(id, Core.Today())
    if (listedIds and listedIds[id]) or (cur and R.Share(cur, 9000) <= live) then Core.Touch(id) end
end

function Core.LearnVendorPrices(done)
    if not Core.AuctionsOn() then return false end
    if Core.vendorLearn and Core.vendorLearn.running then return false, "already running" end
    local today = Core.Today()
    local vs = ns.db and ns.db.vendorSell
    local queue = {}
    for id in pairs(ns.db and ns.db.prices or {}) do
        if not ((vs and vs[id]) or Core.seenVendor[id]) then
            local cur = priceToday(id, today)
            if cur then
                queue[#queue + 1] = { id = id, cur = cur }
            end
        end
    end
    if #queue == 0 then
        if done then done(0, 0) end
        return true, 0
    end
    -- Cheapest AH items first: 95% of real AH-to-Vendor deals are <= 2g.
    table.sort(queue, function(a, b)
        if a.cur ~= b.cur then return a.cur < b.cur end
        return a.id < b.id
    end)
    local job = { running = true, queue = queue, pos = 1, total = #queue, learned = 0, wanted = {} }
    Core.vendorLearn = job
    local function finish()
        job.running = false
        Core.UpdateItems({})
        if done then done(job.learned, job.total) end
    end
    local function step()
        if not job.running then return end
        local stop = math.min(job.total, job.pos + Core.VENDOR_LEARN_BATCH - 1)
        for i = job.pos, stop do
            local id = job.queue[i].id
            local live = A.CachedSellPrice(id)
            if live ~= nil then
                if live > 0 then rememberVendor(id, live); job.learned = job.learned + 1 end
                learnedVendor(id, live)
            else
                job.wanted[id] = true
                A.RequestItemData(id)
            end
        end
        job.pos = stop + 1
        if job.pos > job.total then
            if not A.After(0.5, finish) then finish() end
            return
        end
        if not A.After(Core.VENDOR_LEARN_DELAY, step) then step() end
    end
    step()
    return true, job.total
end

-- The client knows the vendor price now. When the listed profit used another one, rate the item again.
local function vendorArrived(itemID)
    local live = A.CachedSellPrice(itemID)
    if not live then return end
    local known = Core.seenVendor[itemID] or (ns.db and ns.db.vendorSell and ns.db.vendorSell[itemID])
        or (ns.VendorData and ns.VendorData.SellPrice(itemID))
    if live > 0 then rememberVendor(itemID, live) end
    if live ~= known then learnedVendor(itemID, live) end
end

-- Item data arrived (G1.2): a bag item refreshes the model once (its vendor price is a sell basis); a plan pick or
-- an item on screen redraws only the visible report (its name and icon); any other item does nothing.
function Core.OnItemData(itemID, later)
    if Core.vendorLearn and Core.vendorLearn.wanted[itemID] then
        Core.vendorLearn.wanted[itemID] = nil
        local live = A.CachedSellPrice(itemID)
        if live and live > 0 then
            rememberVendor(itemID, live)
            Core.vendorLearn.learned = Core.vendorLearn.learned + 1
        end
        if live then learnedVendor(itemID, live) end
    end
    if Core.listRetry and Core.listRetry.ids[itemID] then Core.RetryLater() end
    if Core.watch[itemID] then
        vendorArrived(itemID)
        later(); return "model"
    end
    if ns.View and ((Core.picked and Core.picked[itemID]) or (Core.vendorPicked and Core.vendorPicked[itemID]) or ns.View.Shows(itemID)) then
        vendorArrived(itemID)
        ns.View.Redraw(); return "view"
    end
    return nil
end

function Core.BindMarket()
    local key = Core.MarketKey()
    local charKey = A.CharKey()
    if key == Core.marketKey and charKey == Core.profileChar then return key end
    -- If ADDON_LOADED ran before realm/faction were known and migrated into "default", move it to the real key once.
    if Core.marketKey == "default" and SellThatDB and SellThatDB.markets and SellThatDB.markets["default"] and not SellThatDB.markets[key] then
        SellThatDB.markets[key] = SellThatDB.markets["default"]
        SellThatDB.markets["default"] = nil
    end
    ns.Defaults.SwitchMarket(ns.db, SellThatDB, key, charKey)
    Core.marketKey, Core.profileChar, Core.priceBytes = key, charKey, nil
    if ns.OutsideData and ns.OutsideData.SetMarket then ns.OutsideData.SetMarket(key, A.PlayerFaction()) end
    seenPrice, seenAge = {}, {}
    Core.liveQty, Core.liveMinPrice, Core.liveMinQty, Core.verifiedVisit = {}, {}, {}, {}
    Core.radar, Core.vendorRadar, Core.changes, Core.autoGone, Core.books = nil, nil, {}, {}, {}
    if Core.quickScan then Core.StopQuickScan() end
    Core.flips, Core.flipsDay, Core.flipsHouse = nil, nil, nil
    return key
end

function Core.ActiveProfile()
    return ns.Defaults.ActiveProfileName(SellThatDB, A.CharKey() or Core.profileChar)
end

function Core.ListProfiles()
    return ns.Defaults.ListProfiles(SellThatDB)
end

-- A pending edit must still address the same bound character and account.
function Core.ProfileCharacter()
    local character = A.CharKey()
    if character and character == Core.profileChar and ns.db and type(SellThatDB) == "table"
        and ns.db.profiles == SellThatDB.profiles and ns.db.profileKeys == SellThatDB.profileKeys then
        return character
    end
end

local function applyProfileChange(from)
    ns.Notices.ProfileChanged(from)
    if ns.LogWindow then ns.LogWindow.ProfileChanged() end
    local s = Core.Settings()
    ns.Integrations.SetEnabled("keepthat", s.keepThat ~= false)
    ns.Integrations.SetEnabled("checkthat", s.checkThat ~= false)
    ns.Integrations.SetEnabled("outside", s.outsideData ~= false)
    syncAuctions(s)
    if s.scanRemind == false then ns.state.reminder = nil end
    Core.flips, Core.riskOrder, Core.rebuilding = nil, nil, nil
    Core.Sweep()
    Core.Refresh()
end

function Core.SwitchProfile(name)
    local switched, why = ns.Defaults.SwitchProfile(ns.db, SellThatDB, A.CharKey() or Core.profileChar, name)
    if not switched then return nil, why end
    applyProfileChange()
    ns.Log.Record("profile", "switched")
    return switched
end

function Core.SaveAsProfile(name)
    local from = Core.ActiveProfile()
    local saved, why = ns.Defaults.SaveAsProfile(ns.db, SellThatDB, A.CharKey() or Core.profileChar, name)
    if not saved then return nil, why end
    applyProfileChange(from)
    ns.Log.Record("profile", "saved")
    return saved
end

function Core.CharacterProfileOn()
    return ns.Defaults.CharacterProfileOn(SellThatDB, A.CharKey() or Core.profileChar)
end

function Core.SetCharacterProfile(on)
    local target, why = ns.Defaults.SetCharacterProfile(ns.db, SellThatDB, A.CharKey() or Core.profileChar, on)
    if not target then return nil, why end
    applyProfileChange()
    ns.Log.Record("profile", on and "scope=character" or "scope=default")
    return target
end

function Core.CopyProfile(srcName)
    local ok, why = ns.Defaults.CopyProfile(ns.db, SellThatDB, A.CharKey() or Core.profileChar, srcName)
    if not ok then return false, why end
    applyProfileChange(srcName)
    ns.Log.Record("profile", "copied")
    return true
end

function Core.DeleteProfile(name)
    local ok, why = ns.Defaults.DeleteProfile(SellThatDB, A.CharKey() or Core.profileChar, name)
    if ok then ns.Notices.ProfileCleared(name); ns.Log.Record("profile", "deleted") end
    return ok, why
end

function Core.ResetProfile()
    ns.Defaults.ResetProfile(ns.db, SellThatDB, A.CharKey() or Core.profileChar)
    ns.Notices.ProfileCleared()
    applyProfileChange()
    ns.Log.Record("profile", "reset")
    return true
end

function Core.OnLogin()
    ns.state.house = nil
    Core.BindMarket()
    ns.Integrations.Start()
    local now = Core.Now()
    F.Prune(ns.db.lots, now)
    if now and type(ns.db.flipPlan) == "table" then
        for id, e in pairs(ns.db.flipPlan) do
            if type(e) ~= "table" or not e.t or now - e.t > Core.FLIP_PLAN_SECONDS then
                ns.db.flipPlan[id] = nil
            end
        end
    end
    ns.ledger:Prune(Core.Today() or 0)
    if ns.Trades then ns.Trades.Prune(ns.db.trades, (Core.Today() or 0) - ns.Ledger.DETAIL_DAYS) end
    if ns.MoneyWatch then ns.MoneyWatch.Login() end
    Core.Refresh()
    -- If SellThat Companion wrote a newer OutsidePrices.lua, schedule a chunked sweep on the next frame so
    -- flips populate automatically after /reload without adding work to login (G1.8).
    if ns.OutsideData and ns.Integrations.Active("outside") then
        local genAt = ns.OutsideData.GeneratedAt and ns.OutsideData.GeneratedAt()
        if genAt and ns.db.outsideSeen ~= genAt then
            ns.db.outsideSeen = genAt
            if not A.After(0, function() Core.Sweep("outside") end) then Core.Sweep("outside") end
        end
        local s = Core.Settings()
        if Core.AuctionsOn() and s.scanRemind ~= false and ns.OutsideData.IsStale and not ns.state.outsideReminded then
            local stale, age = ns.OutsideData.IsStale(Core.Now(), s.remindHours)
            if stale and age then
                ns.state.outsideReminded = true
                A.Print(ns.OutsideData.StaleAdvice(ns.Format.Since(age)))
                ns.Log.Record("reminder", "outside data stale")
            end
        end
    elseif Core.AuctionsOn() and ns.db.outsideSeen ~= nil and Core.Settings().outsideData ~= false and not ns.state.outsideMissingReminded
        and not (ns.OutsideData and ns.OutsideData.Detect()) then
        ns.state.outsideMissingReminded = true
        A.Print(ns.OutsideData.MissingAdvice())
        ns.Log.Record("reminder", "outside data missing")
    end
    ns.Notices.Join() -- Before the player opens the notice settings of another addon.
    ns.Theme.Style() -- Joins LTT's shared theme now, so a change in another addon arrives before a window opens.
    ns.Log.Record("core", "login")
end

function Core.Init()
    SellThatDB = SellThatDB or {}
    local key, charKey = Core.MarketKey(), A.CharKey()
    ns.Defaults.Apply(SellThatDB, key, charKey)
    ns.db = ns.Defaults.MarketView(SellThatDB, key, charKey)
    ns.Log.Attach()
    Core.marketKey, Core.profileChar = key, charKey
    if ns.OutsideData and ns.OutsideData.SetMarket then ns.OutsideData.SetMarket(key, A.PlayerFaction()) end
    ns.ledger = ns.Ledger.New(ns.db.ledger)
    ns.Money.New(ns.db.money)
    ns.rows, ns.byItem = {}, {}
    local dirty
    local function later()
        if dirty then return end
        dirty = true
        if not A.After(1, function() dirty = false; Core.Refresh() end) then dirty = false; Core.Refresh() end
    end
    Core.later = later
    Core.liveQty = {}
    Core.liveMinPrice = {}
    Core.liveMinQty = {}
    local browsePending
    local changed = {} -- items with a new live price since the last update
    local function expireBooks()
        Core.expiring = nil
        local now, delay = A.Clock(), nil
        if not now then return end
        for id, book in pairs(Core.books) do
            local left = book.at + Core.BOOK_SECONDS - now
            if left <= 0 then Core.books[id] = nil
            else delay = math.min(delay or left, left) end
        end
        local plan = ns.plan
        Core.EnsurePlan()
        if plan ~= ns.plan then for _, fn in ipairs(Core.listeners) do pcall(fn) end end
        if delay then Core.expiring = A.After(delay, expireBooks) end
    end
    local function refreshBrowse()
        browsePending = false
        local ids = {}
        for id in pairs(changed) do ids[#ids + 1] = id end
        changed = {}
        if not Core.browseScan then Core.UpdateItems(ids) end -- a full browse scan ends in one full pass
    end
    -- Auctionator stored the prices of a shopping search: no full scan, so only the items of that search changed.
    local browsed = {}
    function Core.ForgetBrowse(stored) -- returns whether a search had prices that SellThat did not read yet
        local unread = next(browsed) ~= nil
        if stored then for id in pairs(browsed) do storedAfterLive(id) end end
        browsed, changed = {}, {}
        return unread
    end
    function Core.PricesProcessed()
        local ids = {}
        for id in pairs(browsed) do storedAfterLive(id); ids[#ids + 1] = id end
        browsed = {}
        if not Core.browseScan then Core.UpdateItems(ids) end
    end
    if A.HookBrowseQty then
        A.HookBrowseQty(function(id, qty, minPrice, touched, minTierQty, isDirect, nextPrice, issue, lots, depth)
            if not Core.AuctionsOn() then return end
            local now = A.Clock() or 0
            local ls = Core.lastSearched
            local qs = Core.quickScan
            -- A browse page can omit a listing. Only an exact search can prove it is gone.
            if id == nil then return end
            browsed[id] = not isDirect or nil -- a direct result is newer than the list before it
            if foundation() then
                if isDirect and qs and qs.before[id] and (qty == 0 or R.Price(minPrice)) then qs.testReply = 1 end
                return
            end
            if isDirect or (ls and ls.itemID == id and (minTierQty or issue)) then
                if qty ~= 0 and not R.Price(minPrice) then issue = issue or "partial" end
                if isDirect then ns.Trades.Observe(ns.db.trades, A.CharKey(), Core.marketKey, Core.Now(), id, minPrice, issue) end
                if ls and ls.itemID == id and ls.qty and now - ls.at <= Core.BOOK_SECONDS then
                    Core.lastSearched = nil
                    if issue or minPrice ~= ls.buyUnit or not minTierQty or minTierQty < ls.qty
                        or (ls.vendor and R.VendorQty(minTierQty, lots, ls.qty) ~= ls.qty)
                        or (ls.nextPrice and (minTierQty ~= ls.qty or nextPrice ~= ls.nextPrice)) then
                        ls.changed = true
                        if ls.mark and ns.db.flipPlan[id] == ls.mark then ns.db.flipPlan[id] = nil end
                        ns.Notices.Show("listings_changed", "listings", L["Listings changed"], L["Run Quick Scan before buying."],
                            L["Listings changed. Run Quick Scan before buying."])
                    end
                end
            end
            if Core.vendorPicked and Core.vendorPicked[id] and (isDirect or issue or Core.books[id]) then
                Core.planDirty = true
            end
            if issue then
                if isDirect and qs and qs.before[id] and not qs.seen[id] and not qs.excluded[id] then
                    qs.rejected = qs.rejected + 1
                    qs.excluded[id] = true
                end
                Core.books[id], Core.liveMinQty[id], Core.liveMinPrice[id], Core.liveQty[id] = nil, nil, nil, nil
                Core.EnsurePlan()
                return
            end
            -- Only complete direct results carry independent listing sizes. A repeat replaces today's sample.
            if isDirect and (depth or qty == 0) then
                local day, history = Core.Today(), ns.db.junkDepth
                if day and type(history) == "table" then
                    if not history[day] then
                        for d in pairs(history) do
                            if type(d) ~= "number" or d <= day - 30 then history[d] = nil end
                        end
                        history[day] = {}
                    end
                    if type(history[day]) == "table" then history[day][id] = depth or {} end
                end
            end
            if isDirect and qs and qs.excluded[id] then
                qs.excluded[id], qs.rejected = nil, qs.rejected - 1
            end
            -- Direct item/commodity search returned 0 listings: hide it for today!
            if qty == 0 then
                Core.liveQty[id], Core.liveMinPrice[id], Core.liveMinQty[id], Core.books[id] = nil, nil, nil, nil
                if ls and ls.itemID == id then Core.lastSearched = nil end
                if isDirect and qs and qs.before[id] then
                    if qs.seen[id] == "price" then qs.updated = qs.updated - 1 end
                    if qs.seen[id] ~= "gone" then qs.gone = qs.gone + 1 end
                    qs.seen[id] = "gone"
                end
                Core.MarkGone(id, true)
                return
            end
            local oldPrice, oldTier = Core.liveMinPrice[id], Core.liveMinQty[id]
            local oldBook = Core.books[id]
            if isDirect or (oldBook and (qty ~= oldBook.total or minPrice ~= oldBook.price or (minTierQty and (minTierQty ~= oldBook.qty or nextPrice ~= oldBook.nextPrice)))) then
                Core.liveMinQty[id] = nil
                Core.books[id] = nil
                if isDirect and R.Price(minPrice) and minTierQty then
                    Core.books[id] = { price = minPrice, total = qty, qty = minTierQty, lots = lots, nextPrice = nextPrice, at = now }
                    if not Core.expiring then Core.expiring = A.After(Core.BOOK_SECONDS, expireBooks) end
                end
            end
            if type(minPrice) == "number" and minPrice > 0 then
                if minPrice ~= oldPrice then Core.liveMinQty[id] = nil end
                Core.liveMinPrice[id] = minPrice
                if isDirect and ns.db then
                    liveRead[id] = Core.Today()
                    Core.Observe(id, Core.Today(), minPrice)
                    if Core.autoGone[id] then
                        Core.autoGone[id] = nil
                        if ns.db.gone then ns.db.gone[id] = nil end
                    end
                end
            end
            if type(minTierQty) == "number" and minTierQty > 0 then Core.liveMinQty[id] = minTierQty end
            if isDirect and R.Price(minPrice) and qs and qs.before[id] then
                if qs.seen[id] == "gone" then qs.gone = qs.gone - 1 end
                if qs.seen[id] ~= "price" then qs.updated = qs.updated + 1 end
                qs.seen[id] = "price"
            end
            -- Direct replies can arrive out of order. Background checks never replace a manual search.
            local check = isDirect and Core.verifiedVisit and Core.verifiedVisit[id]
            if check and check.at and (now - check.at) <= 6 then
                check.at = nil
                if type(minPrice) == "number" and minPrice > check.buyUnit then Core.MarkGone(id, true) end
            end
            -- If live search shows the item is now priced higher than our scanned buy price (cheap listing bought out),
            -- hide it for today.
            if ls and ls.itemID == id and (now - ls.at) <= 6 and type(minPrice) == "number" and ls.buyUnit and minPrice > ls.buyUnit then
                Core.lastSearched = nil
                Core.MarkGone(id, true)
            end
            if Core.liveQty[id] == qty and oldPrice == Core.liveMinPrice[id] and oldTier == Core.liveMinQty[id]
                and oldBook == Core.books[id] then return end
            Core.liveQty[id] = qty
            if oldBook and Core.picked and Core.picked[id] then Core.EnsurePlan() end
            if qs and qs.before[id] then
                if isDirect then Core.Touch(id) end -- show each result now: the player can buy while the scan goes on
                return
            end
            changed[id] = true
            if browsePending then return end
            browsePending = true
            if not A.After(Core.UPDATE_DELAY, refreshBrowse) then refreshBrowse() end
        end)
    end
    A.OnEvent("PLAYER_LOGIN", function() Core.OnLogin() end)
    A.OnEvent("AUCTION_HOUSE_SHOW", function() Core.OnAHOpen() end)
    A.OnEvent("AUCTION_HOUSE_CLOSED", function() Core.OnAHClosed() end)
    -- Preserve the visit baseline while only one side of a sale is visible.
    -- Never let a later visit or an unrelated payment confirm an old drop.
    local pending
    local function reconcileMerchant(expired)
        if not ns.state.atMerchant or not ns.db or not ns.db.lots then return end
        local held, balance = bagCountMap(), A.Money()
        local prev, before = ns.state.merchantBags, ns.state.merchantBalance
        if not held or not balance then
            if expired then pending, ns.state.merchantBags, ns.state.merchantBalance = nil, nil, nil end
            return
        end
        local drops, prices, proceeds = {}, {}, 0
        for id, oldQty in pairs(prev or {}) do
            local qty = oldQty - (held[id] or 0)
            if qty > 0 then
                drops[id], prices[id] = qty, Core.VendorSellPrice(id)
                local value = R.Mul(prices[id], qty)
                if not value then proceeds = nil; break end
                proceeds = proceeds + value
            end
        end
        local gain = before and balance - before
        if not expired and gain and proceeds and ((gain == 0 and proceeds > 0) or (gain > 0 and not next(drops))) then
            if pending then return end
            local token = {}
            pending = token
            if A.After(2, function() if pending == token then reconcileMerchant(true) end end) then return end
        end
        pending = nil
        ns.state.merchantBags, ns.state.merchantBalance = held, balance
        local now, owner = Core.Now(), A.CharKey()
        local removed, trimmed = F.Reconcile(ns.db.lots, held, owner, true)
        if removed == 0 then return end
        if proceeds and proceeds > 0 and gain == proceeds then
            for _, slice in ipairs(trimmed) do
                local id = slice.itemID
                local qty = math.min(slice.qty, drops[id] or 0)
                drops[id] = (drops[id] or 0) - qty
                if qty > 0 and prices[id] > 0 and (slice.route == "vendor" or slice.source == "invoice") then
                    Core.Activity()
                    ns.ledger:VendorSale({ lot = slice.lot,
                        itemID = id, itemName = Core.ItemName(id), qty = qty,
                        basisUnit = slice.unit, vendorUnit = prices[id],
                        time = now, acquiredTime = slice.time, owner = owner,
                    })
                end
            end
        end
        F.Prune(ns.db.lots, now)
    end
    A.OnEvent("MERCHANT_SHOW", function()
        Core.Activity()
        pending = nil
        ns.state.atMerchant = true
        ns.state.merchantBags = bagCountMap()
        ns.state.merchantBalance = A.Money()
    end)
    A.OnEvent("MERCHANT_CLOSED", function()
        if pending then reconcileMerchant(true) end
        pending = nil
        ns.state.atMerchant = false
        ns.state.merchantBags, ns.state.merchantBalance = nil, nil
    end)
    A.OnEvent("PLAYER_MONEY", function() reconcileMerchant(false) end)
    A.OnEvent("BAG_UPDATE_DELAYED", function()
        reconcileMerchant(false)
        later()
    end)
    A.OnEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID) Core.OnItemData(itemID, later) end)
    A.OnEvent("ITEM_DATA_LOAD_RESULT", function(_, itemID) Core.OnItemData(itemID, later) end)
    A.OnEvent("ADDON_LOADED", function() ns.Integrations.Start() end)
    A.OnEvent("PLAYER_FLAGS_CHANGED", function() if A.AFK() then Core.lastAction = nil end end)
    A.OnEvent("MAIL_SHOW", function() Core.Activity() end)
    A.OnEvent("MAIL_INBOX_UPDATE", function() Core.OnInboxChanged() end)
    A.OnEvent("MAIL_FAILED", function() Core.DropTake("refused") end)
    A.OnEvent("MAIL_CLOSED", function()
        Core.OnInboxChanged()
        while Core.takes[1] do Core.DropTake("mailbox closed") end
    end)
    A.OnPostResult(function(via, created) Core.OnPostConfirmed(via, created) end, function() Core.OnPostFailed() end)
    ns.state.hooks = {
        posts = A.HookPosts(function(info) Core.OnPostRequested(info) end),
        mail = A.HookMailTake(function(kind, index) Core.OnMailTaken(kind, index) end),
    }
end

A.OnEvent("ADDON_LOADED", function(_, name)
    if name == ns.name and not ns.db then Core.Init() end
end)
