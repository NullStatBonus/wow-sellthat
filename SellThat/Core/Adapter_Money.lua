-- The money contexts the game shows (G3.2): which windows are open now, from their show and close events, and the
-- player's own money actions (repair, bid or buyout), hooked after the call. Events and functions checked on both
-- clients (tools/clients, ct probe); a missing one gives no context, so its money goes to Other.
local _, ns = ...
local A = ns.Adapter

local open = {}
local PAIRS = {
    merchant = { "MERCHANT_SHOW", "MERCHANT_CLOSED" },
    mail = { "MAIL_SHOW", "MAIL_CLOSED" },
    trade = { "TRADE_SHOW", "TRADE_CLOSED" },
    loot = { "LOOT_OPENED", "LOOT_CLOSED" },
    ah = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" },
    taxi = { "TAXIMAP_OPENED", "TAXIMAP_CLOSED" },
    trainer = { "TRAINER_SHOW", "TRAINER_CLOSED" },
}
for key, ev in pairs(PAIRS) do
    A.OnEvent(ev[1], function() open[key] = true end)
    A.OnEvent(ev[2], function() open[key] = nil end)
end

-- A copy of the open contexts: { merchant = true, ... }.
function A.MoneyContexts()
    local out = {}
    for k, v in pairs(open) do out[k] = v end
    return out
end

-- Whether the merchant's repair cursor is on (a single-item repair): true, false, or nil when the client cannot tell.
function A.InRepairMode()
    -- A.Call collapses a successful idle nil and a failed read.
    local fn = A.Resolve("InRepairMode")
    if type(fn) ~= "function" then return nil end
    local ok, active = pcall(fn)
    if not ok then return nil end
    if active == nil or active == false then return false end
    if active == 1 or active == true then return true end
    return nil
end

-- Calls fn(kind, data) after the player's own money actions: "repair" (RepairAllItems; RepairItem where it exists)
-- and "buy" (PlaceAuctionBid on Classic Era; C_AuctionHouse.PlaceBid and ConfirmCommoditiesPurchase on Forever).
-- For a buy, data = { itemID, name, qty } as far as the client tells (nil parts unknown). Posts are reported by
-- the post hooks (Adapter_AH.lua). Returns the names hooked.
function A.HookMoneyActions(fn)
    local names = {}
    for _, name in ipairs({ "RepairAllItems", "RepairItem" }) do
        if A.HookGlobal(name, function() fn("repair") end) then names[#names + 1] = name end
    end
    if A.HookGlobal("PlaceAuctionBid", function(listType, index)
        local name, _, count, _, _, _, _, _, _, _, _, _, _, _, _, _, itemID = A.Call("GetAuctionItemInfo", listType, index)
        fn("buy", { itemID = type(itemID) == "number" and itemID or nil, name = type(name) == "string" and name or nil,
            qty = type(count) == "number" and count or nil })
    end) then names[#names + 1] = "PlaceAuctionBid" end
    local house = A.Resolve("C_AuctionHouse")
    if A.HookMethod(house, "PlaceBid", function(auctionID)
        local info = A.Call("C_AuctionHouse.GetAuctionInfoByID", auctionID)
        local key = type(info) == "table" and info.itemKey
        local id = type(key) == "table" and key.itemID or nil
        fn("buy", { itemID = type(id) == "number" and id or nil, qty = type(info) == "table" and type(info.quantity) == "number" and info.quantity or nil })
    end) then names[#names + 1] = "PlaceBid" end
    if A.HookMethod(house, "ConfirmCommoditiesPurchase", function(itemID, quantity)
        fn("buy", { itemID = type(itemID) == "number" and itemID or nil, qty = type(quantity) == "number" and quantity or nil })
    end) then names[#names + 1] = "ConfirmCommoditiesPurchase" end
    return names
end
