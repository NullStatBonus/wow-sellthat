-- Auction house reads and hooks for both APIs (legacy StartAuction on Classic Era, C_AuctionHouse on Forever),
-- chosen by checking what exists. Nothing here posts, buys or bids: the hooks only watch the player's own post.
local _, ns = ...
local A = ns.Adapter

local HOURS = { [1] = 2, [2] = 8, [3] = 24 } -- the run times of the 2 h / 8 h / 24 h auction house

-- LibAHTab (Auctionator's library for extra tabs of the modern window), or nil.
function A.LibAHTab()
    local ls = A.Resolve("LibStub")
    if type(ls) ~= "table" and type(ls) ~= "function" then return nil end
    local ok, lib = pcall(ls, "LibAHTab-1-0", true)
    return ok and type(lib) == "table" and lib or nil
end

-- The auction house window frame of whichever API the client has.
function A.AHFrame()
    return A.Resolve("AuctionHouseFrame") or A.Resolve("AuctionFrame")
end

-- "faction" (Alliance or Horde auctioneer), "neutral", or nil when the client cannot tell.
function A.AHHouse()
    local f = A.Call("UnitFactionGroup", "npc")
    if f == "Alliance" or f == "Horde" then return "faction" end
    if f == "Neutral" then return "neutral" end
    return nil
end

-- Clicks the auction house tab whose text matches a pattern (a way to reach Auctionator's own tab). True when clicked.
-- Both hosts are searched: the legacy AuctionFrameTab<n> buttons and the modern AuctionHouseFrame.Tabs list (with its
-- numbered globals). The matching tab gets one Click call, never a second; false when none matches or it fails.
function A.ClickAHTab(pattern)
    local tabs, seen = {}, {}
    local function add(tab)
        if type(tab) == "table" and not seen[tab] then seen[tab] = true; tabs[#tabs + 1] = tab end
    end
    for i = 1, 16 do add(A.Resolve("AuctionFrameTab" .. i)) end
    local ah = A.Resolve("AuctionHouseFrame")
    local list = A.Resolve("AuctionHouseFrame.Tabs")
    if type(list) == "table" then for i = 1, math.max(#list, 16) do add(list[i]) end end
    for i = 1, 16 do add(A.Resolve("AuctionHouseFrameTab" .. i)) end
    -- LibAHTab (Auctionator on modern AH) parents its tab buttons to a child frame with its own Tabs list
    if type(ah) == "table" then
        for _, child in ipairs({ A.Method(ah, "GetChildren") }) do
            local sub = type(child) == "table" and rawget(child, "Tabs")
            if type(sub) == "table" and sub ~= list then
                for i = 1, #sub do add(sub[i]) end
            end
        end
    end
    for _, tab in ipairs(tabs) do
        local text = A.Method(tab, "GetText")
        if type(text) == "string" and text:find(pattern) then
            local click = A.Resolve("Click", tab)
            return type(click) == "function" and (pcall(click, tab)) or false
        end
    end
    return false
end

local lastSell, lastPost -- the item in the sell slot, and the previous post (to drop a doubled hook call)

local function seen(key, api)
    local now = A.Clock()
    if lastPost and lastPost.api ~= api and lastPost.key == key and now and lastPost.at and now - lastPost.at < 1 then
        lastPost = nil
        return true
    end
    lastPost = { key = key, api = api, at = now }
    return false
end

local function cleanDep(dep)
    return (type(dep) == "number" and dep > 0 and dep % 1 == 0) and dep or nil
end

-- Calls fn(info) whenever the player posts an auction (after the post call returns). info = { itemID,
-- itemName, qty (per stack), stacks, bid, buyout (per stack), unitPrice (commodities), hours, deposit
-- (the client's own figure, or nil) }. Returns the names of the hooks installed.
function A.HookPosts(fn)
    local installed = {}
    if A.Has("StartAuction") or A.Has("PostAuction") then
        A.OnEvent("NEW_AUCTION_UPDATE", function()
            -- the tenth return is the item ID on the clients measured so far; anything else is unknown (nil), and a
            -- post with an unknown item is not booked (Core.OnPostRequested)
            local name, _, count, _, _, _, _, _, _, id = A.Call("GetAuctionSellItemInfo")
            if name then lastSell = { itemID = (type(id) == "number" and id > 0) and id or nil, name = name, count = count }
            else lastSell = nil end
        end)
        local function legacy(api, bid, buyout, runTime, stackSize, numStacks)
            local sell = lastSell
            if not sell or type(stackSize) ~= "number" then return end
            if seen(("%s:%s:%s:%s:%s:%s"):format(tostring(sell.itemID), tostring(bid), tostring(buyout), tostring(runTime), stackSize, tostring(numStacks)), api) then return end
            local dep = cleanDep(A.Call("CalculateAuctionDeposit", runTime, stackSize, 1))
            fn({ api = "legacy", itemID = sell.itemID, itemName = sell.name, qty = stackSize, stacks = numStacks or 1, bid = bid,
                buyout = (type(buyout) == "number" and buyout > 0) and buyout or nil, hours = HOURS[runTime],
                deposit = dep })
        end
        for _, name in ipairs({ "StartAuction", "PostAuction" }) do
            if A.HookGlobal(name, function(...) legacy(name, ...) end) then installed[#installed + 1] = name end
        end
    end
    local house = A.Resolve("C_AuctionHouse")
    local function info(location, duration, quantity)
        local id = A.Call("C_Item.GetItemID", location)
        if type(id) ~= "number" or id <= 0 then
            local bag, slot = A.Method(location, "GetBagAndSlot")
            id = A.ContainerItemID(bag, slot)
        end
        return id, id and A.ItemInfo(id), HOURS[duration], quantity
    end
    if A.HookMethod(house, "PostItem", function(location, duration, quantity, bid, buyout)
        local id, name, hours = info(location, duration, quantity)
        if not id or type(quantity) ~= "number" or quantity < 1 then return end
        -- C_AuctionHouse.PostItem posts `quantity` separate 1-unit auctions at per-item bid/buyout via multisell.
        fn({ api = "PostItem", itemID = id, itemName = name, qty = 1, stacks = quantity, bid = bid,
            buyout = (type(buyout) == "number" and buyout > 0) and buyout or nil, hours = hours,
            deposit = cleanDep(A.Call("C_AuctionHouse.CalculateItemDeposit", location, duration, 1)) })
    end) then installed[#installed + 1] = "PostItem" end
    if A.HookMethod(house, "PostCommodity", function(location, duration, quantity, unitPrice)
        local id, name, hours = info(location, duration, quantity)
        if not id or type(quantity) ~= "number" or quantity < 1 then return end
        fn({ api = "PostCommodity", itemID = id, itemName = name, qty = quantity, stacks = 1, unitPrice = unitPrice, hours = hours,
            deposit = cleanDep(A.Call("C_AuctionHouse.CalculateCommodityDeposit", id, duration, quantity)) })
    end) then installed[#installed + 1] = "PostCommodity" end
    local function touchConfirm()
        if ns.Core and ns.Core.TouchPendingPost then ns.Core.TouchPendingPost() end
    end
    A.HookMethod(house, "ConfirmPostItem", touchConfirm)
    A.HookMethod(house, "ConfirmPostCommodity", touchConfirm)
    return installed
end

-- Calls ok(via, created) when the game confirms a post: "created" (AUCTION_HOUSE_AUCTION_CREATED, one stack),
-- "multisell" (AUCTION_MULTISELL_UPDATE: stacks made so far) or "system" (the "Auction created." message); and
-- failed() on AUCTION_MULTISELL_FAILURE or AUCTION_HOUSE_POST_ERROR. Events checked in tools/events on both clients.
function A.OnPostResult(ok, failed)
    A.OnEvent("AUCTION_HOUSE_AUCTION_CREATED", function() ok("created") end)
    A.OnEvent("AUCTION_MULTISELL_UPDATE", function(_, created) ok("multisell", created) end)
    A.OnEvent("CHAT_MSG_SYSTEM", function(_, text)
        local started = A.Resolve("ERR_AUCTION_STARTED")
        if type(text) == "string" and type(started) == "string" and text == started then ok("system") end
    end)
    A.OnEvent("AUCTION_MULTISELL_FAILURE", function() failed() end)
    A.OnEvent("AUCTION_HOUSE_POST_ERROR", function() failed() end)
end

-- Auto-fills Blizzard's active selling price input box with SellThat's suggested price (ST-005).
-- Guarded in pcall; never posts the auction (the player still clicks Post). Returns true when an input was filled.
-- Auctionator's private Selling frame is handled in Integrations/Auctionator.lua so it respects the integration gate.
function A.SetSellPrice(unitCopper, totalCopper)
    if type(unitCopper) ~= "number" or unitCopper <= 0 then return false end
    -- 1. Blizzard modern AH (WoW Forever 16001)
    local ah = A.Resolve("AuctionHouseFrame")
    if type(ah) == "table" and A.Method(ah, "IsShown") then
        for _, key in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
            local panel = rawget(ah, key)
            if type(panel) == "table" and A.Method(panel, "IsShown") then
                local input = rawget(panel, "PriceInput")
                if type(input) == "table" and type(input.SetAmount) == "function" then
                    local ok = pcall(input.SetAmount, input, unitCopper)
                    if ok then return true end
                end
            end
        end
    end
    -- 2. Blizzard legacy AH (Classic Era 11509)
    local buyout = A.Resolve("BuyoutPrice")
    local setCopper = A.Resolve("MoneyInputFrame_SetCopper")
    if type(buyout) == "table" and type(setCopper) == "function" and A.Method(buyout, "IsShown") then
        local amt = (type(totalCopper) == "number" and totalCopper > 0) and totalCopper or unitCopper
        local ok = pcall(setCopper, buyout, amt)
        if ok then return true end
    end
    return false
end

-- Active owned auctions without bids (ST-008), chosen by function presence (C_AuctionHouse on Forever, legacy on Era).
-- Excludes auctions with active bids or non-zero cancel fees so smart cancel never forfeits bids or pays extra fees.
function A.OwnedAuctions()
    local out = {}
    local house = A.Resolve("C_AuctionHouse")
    if type(house) == "table" and type(house.GetOwnedAuctions) == "function" then
        local list = A.Call("C_AuctionHouse.GetOwnedAuctions")
        if type(list) == "table" then
            for _, info in ipairs(list) do
                if type(info) == "table" and (info.status == nil or info.status == 0) then
                    local hasBid = type(info.bidAmount) == "number" and info.bidAmount > 0
                    local cancelCost = info.auctionID and A.Call("C_AuctionHouse.GetCancelCost", info.auctionID)
                    local hasCancelFee = type(cancelCost) == "number" and cancelCost > 0
                    local itemID = type(info.itemKey) == "table" and info.itemKey.itemID or nil
                    local qty = type(info.quantity) == "number" and info.quantity >= 1 and info.quantity or 1
                    local buyout = type(info.buyoutAmount) == "number" and info.buyoutAmount > 0 and info.buyoutAmount or nil
                    if itemID and buyout and not hasBid and not hasCancelFee then
                        local total = qty == 1 and buyout or (ns.Rules and ns.Rules.Mul(buyout, qty) or nil)
                        out[#out + 1] = {
                            auctionID = info.auctionID,
                            itemID = itemID,
                            qty = qty,
                            buyoutTotal = total,
                            unitPrice = buyout,
                        }
                    end
                end
            end
        end
        return out
    end
    if A.Has("GetNumAuctionItems") and A.Has("GetAuctionItemInfo") then
        local n = A.Call("GetNumAuctionItems", "owner")
        if type(n) == "number" and n > 0 then
            for i = 1, n do
                local name, _, count, _, _, _, _, _, _, buyout, bidAmount, _, _, _, _, saleStatus, itemID = A.Call("GetAuctionItemInfo", "owner", i)
                local hasBid = type(bidAmount) == "number" and bidAmount > 0
                if name and saleStatus ~= 1 and not hasBid and type(buyout) == "number" and buyout > 0 then
                    local qty = (type(count) == "number" and count >= 1) and count or 1
                    out[#out + 1] = {
                        index = i,
                        itemID = type(itemID) == "number" and itemID or nil,
                        itemName = name,
                        qty = qty,
                        buyoutTotal = buyout,
                    }
                end
            end
        end
    end
    return out
end

-- Requests cancellation of one owned auction. MUST only be called directly from a player hardware-event click (ToS rule).
function A.CancelOwnedAuction(entry)
    if type(entry) ~= "table" then return false end
    if entry.auctionID ~= nil then
        local fn = A.Resolve("C_AuctionHouse.CancelAuction")
        if type(fn) == "function" then return (pcall(fn, entry.auctionID)) end
    end
    if type(entry.index) == "number" then
        local fn = A.Resolve("CancelAuction")
        if type(fn) == "function" then return (pcall(fn, entry.index)) end
    end
    return false
end

local lastLegacyQuery -- { itemID, name } of the most recent legacy QueryAuctionItems live check

-- Passively captures live totalQuantity and minPrice from WoW Forever's C_AuctionHouse browse & item/commodity search
-- results, or Classic Era's AUCTION_ITEM_LIST_UPDATE (zero extra queries).
-- Collect the cheapest buyouts and the next distinct price, even for unsorted results.
local function addTier(book, price, qty, divisible)
    if not ns.Rules.Price(price) then return end
    book.depth = book.depth or {}
    local depth = book.depth
    depth[#depth+1], depth[#depth+2] = price, qty
    if not book.price or price < book.price then
        book.nextPrice, book.price, book.qty = book.price, price, qty
        if not divisible then book.lots = {qty} end
    elseif price == book.price then
        book.qty = book.qty + qty
        if book.lots then book.lots[#book.lots+1] = qty end
    elseif not book.nextPrice or price < book.nextPrice then
        book.nextPrice = price
    end
end

local function owned(info)
    return info.containsOwnerItem or info.containsAccountItem or (type(info.numOwnerItems) == "number" and info.numOwnerItems > 0)
end

-- A partial page or a page with our own auctions cannot establish a resale price.
function A.HookBrowseQty(fn)
    if type(fn) ~= "function" then return false end
    if A.Has("C_AuctionHouse.GetBrowseResults") then
        local totals, mins = {}, {}
        local function accumulate(list, reset)
            if type(list) ~= "table" then return end
            if reset then totals, mins = {}, {} end
            local touched = {}
            for _, r in ipairs(list) do
                local id = type(r) == "table" and type(r.itemKey) == "table" and r.itemKey.itemID or nil
                local qty = type(r) == "table" and r.totalQuantity or nil
                local mp = type(r) == "table" and r.minPrice or nil
                if type(id) == "number" and id > 0 and type(qty) == "number" and qty >= 0 then
                    totals[id] = (totals[id] or 0) + qty
                    if type(mp) == "number" and mp > 0 and (not mins[id] or mp < mins[id]) then mins[id] = mp end
                    touched[id] = true
                end
            end
            if reset then
                fn(nil, 0, nil, touched)
            end
            for id in pairs(touched) do
                local sum = totals[id]
                fn(id, (sum and sum > 0) and sum or nil, mins[id])
            end
        end
        A.OnEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
            accumulate(A.Call("C_AuctionHouse.GetBrowseResults"), true)
        end)
        A.OnEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(_, added)
            accumulate(added, false)
        end)
        local function direct(id, key, commodity)
            if not ns.Rules.Price(id) then return end
            local count = commodity and "C_AuctionHouse.GetNumCommoditySearchResults" or "C_AuctionHouse.GetNumItemSearchResults"
            local full = commodity and "C_AuctionHouse.HasFullCommoditySearchResults" or "C_AuctionHouse.HasFullItemSearchResults"
            local row = commodity and "C_AuctionHouse.GetCommoditySearchResultInfo" or "C_AuctionHouse.GetItemSearchResultInfo"
            local n = A.Call(count, key)
            if not ns.Rules.IsCopper(n) then return end
            local complete = n <= 200 and A.Call(full, key) == true
            local total, book = 0, {}
            for i = 1, math.min(n, 200) do
                local info = A.Call(row, key, i)
                if type(info) ~= "table" or not ns.Rules.Price(info.quantity) then
                    complete = false
                else
                    if owned(info) then book.own = true end
                    local price = info.unitPrice
                    if not commodity then price = ns.Rules.UnitCeil(info.buyoutAmount, info.quantity) end
                    if commodity and not ns.Rules.Price(price) then complete = false end
                    total = total + info.quantity
                    addTier(book, price, info.quantity, commodity)
                end
            end
            local issue = book.own and "own" or not complete and "partial" or nil
            fn(id, total, book.price, nil, book.qty, true, book.nextPrice, issue, book.lots, book.depth)
        end
        A.OnEvent("ITEM_SEARCH_RESULTS_UPDATED", function(_, key)
            if type(key) == "table" then direct(key.itemID, key, false) end
        end)
        A.OnEvent("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id) direct(id, id, true) end)
        return true
    end
    if A.Has("GetNumAuctionItems") and A.Has("GetAuctionItemInfo") then
        A.OnEvent("AUCTION_ITEM_LIST_UPDATE", function()
            local q = lastLegacyQuery
            lastLegacyQuery = nil
            local n, available = A.Call("GetNumAuctionItems", "list")
            if type(n) ~= "number" or n < 0 then return end
            local partial = n > 200 or available ~= n
            local player, full = A.PlayerName(), A.CharKey()
            local totals, books, touched = {}, {}, {}
            local limit = math.min(n, 200)
            for i = 1, limit do
                local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID = A.Call("GetAuctionItemInfo", "list", i)
                if type(itemID) == "number" and itemID > 0 then
                    local qty = (type(count) == "number" and count >= 1) and count or 1
                    if not ns.Rules.Price(count) then partial = true end
                    totals[itemID] = (totals[itemID] or 0) + qty
                    touched[itemID] = true
                    if type(buyout) == "number" and buyout > 0 and ns.Rules and ns.Rules.UnitCeil then
                        local unit = ns.Rules.UnitCeil(buyout, qty)
                        books[itemID] = books[itemID] or {}
                        if not (owner and player or ownerFull and full) then partial = true end
                        if (player and owner == player) or (full and ownerFull == full) then books[itemID].own = true end
                        addTier(books[itemID], unit, qty)
                    end
                else partial = true end
            end
            if q and q.itemID and not touched[q.itemID] then
                fn(q.itemID, 0, nil, nil, nil, true, nil, partial and "partial" or nil)
            end
            for id in pairs(touched) do
                local book = books[id] or {}
                fn(id, totals[id], book.price, nil, book.qty, q ~= nil and q.itemID == id,
                    book.nextPrice, book.own and "own" or partial and "partial" or nil, book.lots, book.depth)
            end
        end)
        return true
    end
    return false
end

-- True when the client has either modern or legacy single-item live AH search APIs.
function A.HasLiveCheck()
    return A.Has("C_AuctionHouse.SendSearchQuery") or A.Has("QueryAuctionItems")
end

-- True when the AH API can send a single-item live query right now (throttled cleanly on both clients).
function A.CanLiveCheck()
    if A.Has("C_AuctionHouse.SendSearchQuery") then
        local ready = A.Call("C_AuctionHouse.IsThrottledMessageSystemReady")
        return ready ~= false
    end
    if A.Has("QueryAuctionItems") then
        if A.Has("CanSendAuctionQuery") then
            local canQuery = A.Call("CanSendAuctionQuery")
            return canQuery == true
        end
        return true
    end
    return false
end

-- Queries live AH availability and price for one item via C_AuctionHouse.SendSearchQuery or QueryAuctionItems (zero auto-buying).
-- Results arrive asynchronously via ITEM_SEARCH_RESULTS_UPDATED / COMMODITY_SEARCH_RESULTS_UPDATED / AUCTION_ITEM_LIST_UPDATE.
function A.CheckItemLive(itemID, itemName)
    if type(itemID) ~= "number" or itemID <= 0 or not A.CanLiveCheck() then return false end
    if A.Has("C_AuctionHouse.SendSearchQuery") then
        local key = A.Call("C_AuctionHouse.MakeItemKey", itemID)
        if type(key) ~= "table" then
            key = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
        end
        local fn = A.Resolve("C_AuctionHouse.SendSearchQuery")
        if type(fn) ~= "function" then return false end
        return (pcall(fn, key, {}, false)) and true or false
    end
    if A.Has("QueryAuctionItems") then
        if type(itemName) ~= "string" or itemName == "" then return false end
        local fn = A.Resolve("QueryAuctionItems")
        if type(fn) ~= "function" then return false end
        lastLegacyQuery = { itemID = itemID, name = itemName }
        local ok = pcall(fn, itemName, nil, nil, 0, false, nil, false, true)
        if not ok then lastLegacyQuery = nil end
        return ok and true or false
    end
    return false
end

-- Reads currently loaded AH browse/list rows for live ending-soon bid-snipe & buyout evaluation (zero auto-buying).
function A.LiveListings()
    local out = {}
    if A.Has("C_AuctionHouse.GetBrowseResults") then
        local rows = A.Call("C_AuctionHouse.GetBrowseResults")
        if type(rows) == "table" then
            for idx, r in ipairs(rows) do
                if type(r) == "table" and type(r.itemKey) == "table" and type(r.itemKey.itemID) == "number" then
                    -- Browse rows on WoW Forever are item-level aggregates: bid, timeLeft, and single-lot qty are
                    -- unknown until an item-level search result supplies them. Never fabricate SHORT bid snipes.
                    out[#out + 1] = {
                        index = idx,
                        itemID = r.itemKey.itemID,
                        qty = nil,
                        totalQuantity = type(r.totalQuantity) == "number" and r.totalQuantity >= 0 and r.totalQuantity or nil,
                        unitPrice = type(r.minPrice) == "number" and r.minPrice > 0 and r.minPrice or nil,
                        minNextBid = nil,
                        timeLeft = nil,
                    }
                end
            end
        end
        return out
    end
    local n = A.Call("GetNumAuctionItems", "list")
    if type(n) == "number" and n > 0 then
        local tlMap = { [1] = "SHORT", [2] = "MEDIUM", [3] = "LONG", [4] = "VERY_LONG" }
        for i = 1, n do
            local name, _, count, _, _, _, _, minBid, minInc, buyout, bidAmt, _, _, _, _, _, itemID = A.Call("GetAuctionItemInfo", "list", i)
            local tl = A.Call("GetAuctionItemTimeLeft", "list", i)
            if type(itemID) == "number" and itemID > 0 then
                local nextBid = (type(bidAmt) == "number" and bidAmt > 0) and (bidAmt + (minInc or 0)) or minBid
                out[#out + 1] = {
                    index = i,
                    itemID = itemID,
                    itemName = name,
                    qty = type(count) == "number" and count >= 1 and count or nil,
                    buyoutTotal = type(buyout) == "number" and buyout > 0 and buyout or nil,
                    minNextBid = type(nextBid) == "number" and nextBid > 0 and nextBid or nil,
                    timeLeft = tlMap[tl] or "LONG",
                }
            end
        end
    end
    return out
end
