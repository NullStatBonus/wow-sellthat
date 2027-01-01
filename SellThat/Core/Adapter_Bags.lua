-- Container reads, the bag hooks for the mask, and staging an item for sale. Guarded; nil when missing.
local _, ns = ...
local A = ns.Adapter

local function number(name)
    local v = A.Resolve(name)
    return type(v) == "number" and v or nil
end

function A.ContainerItemID(bag, slot)
    if type(bag) ~= "number" or type(slot) ~= "number" then return nil end
    local id = A.Call("C_Container.GetContainerItemID", bag, slot)
    if id == nil then id = A.Call("GetContainerItemID", bag, slot) end
    return type(id) == "number" and id or nil
end

local function slotInfo(bag, slot)
    local info = A.Call("C_Container.GetContainerItemInfo", bag, slot)
    if type(info) == "table" then return info.itemID, info.stackCount, info.isBound, info.isLocked, info.quality end
    local _, count, locked, _, _, _, link = A.Call("GetContainerItemInfo", bag, slot)
    return A.ItemIDFromLink(link), count, nil, locked
end

-- The tradable stacks in the player's bags, merged by item: { { itemID, qty, spots = { {bag, slot, count, locked} } } }.
-- The visit ledger alone observes bound items. They never enter the trading or selling queues.
function A.BagStacks(includeBound)
    local last = number("NUM_TOTAL_EQUIPPED_BAG_SLOTS") or number("NUM_BAG_SLOTS") or 4
    local byID, list, complete = {}, {}, true
    for bag = number("BACKPACK_CONTAINER") or 0, last do
        local slots = A.Call("C_Container.GetContainerNumSlots", bag) or A.Call("GetContainerNumSlots", bag)
        if not slots or (bag == 0 and slots == 0) then complete = false end
        for slot = 1, slots or 0 do
            local id, count, bound, locked, quality = slotInfo(bag, slot)
            if id and (includeBound or not bound) then
                local e = byID[id]
                if not e then e = { itemID = id, qty = 0, spots = {} }; byID[id] = e; list[#list + 1] = e end
                if includeBound then
                    e.quality, e.bound = quality, e.bound or bound ~= false
                    if not ns.Rules.Price(count) then complete = false end
                end
                e.qty = e.qty + (type(count) == "number" and count or 1)
                e.spots[#e.spots + 1] = { bag = bag, slot = slot, count = type(count) == "number" and count or 1,
                    locked = locked and true or nil }
            end
        end
    end
    return list, complete
end

-- Blizzard indexes the newest buyback entry last. Price is the actual stack total.
function A.BuybackCount() return A.Call("GetNumBuybackItems") end

function A.BuybackRow(index)
    local name, _, price, count = A.Call("GetBuybackItemInfo",index)
    local id = A.Call("C_MerchantFrame.GetBuybackItemID",index) or A.ItemIDFromLink(A.Call("GetBuybackItemLink",index))
    if ns.Rules.Price(id) and ns.Rules.Price(price) and ns.Rules.Price(count) then
        return {itemID=id, name=name, received=price, count=count}
    end
end

-- The first slot holding itemID: bag, slot, count; nil when none.
function A.FindInBags(itemID)
    for _, s in ipairs(A.BagStacks()) do
        if s.itemID == itemID then return s.spots[1].bag, s.spots[1].slot, s.spots[1].count end
    end
end

-- What the auction house sell slot holds: itemID, count. nil when it is empty or the client gives no way to read it
-- (the legacy sell slot, or the modern sell frame's item location).
function A.SellSlotItem()
    local name, _, count, _, _, _, _, _, _, id = A.Call("GetAuctionSellItemInfo")
    if name then return type(id) == "number" and id or nil, type(count) == "number" and count or nil end
    for _, key in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
        local location = A.Method(A.Resolve("AuctionHouseFrame." .. key), "GetItem")
        if type(location) == "table" then
            local lid, lcount = A.Call("C_Item.GetItemID", location), A.Call("C_Item.GetStackCount", location)
            if type(lid) == "number" and lid > 0 then return lid, type(lcount) == "number" and lcount or nil end
        end
    end
end

-- Never use a bag item to stage it. Only the native sell controls may receive it.
function A.StageForSale(itemID, bag, slot, count)
    if not bag then bag, slot, count = A.FindInBags(itemID) end
    if not bag or not slot or not count then return end
    local function matches()
        local id, qty, bound, locked = slotInfo(bag, slot)
        return id == itemID and qty == count and not bound and locked == false
    end
    if not matches() then return end
    local ah, loc = A.Resolve("AuctionHouseFrame"), A.Resolve("ItemLocation")
    if ah or A.Has("C_AuctionHouse.PostItem") then
        local place = A.Resolve("SetPostItem", ah)
        local location = A.Method(loc, "CreateFromBagAndSlot", bag, slot)
        if type(place) ~= "function" or not location or not pcall(place, ah, location) then return end
    else
        local pane, button = A.Resolve("AuctionFrameAuctions"), A.Resolve("AuctionsItemButton")
        if A.Method(pane, "IsVisible") ~= true then A.Method(A.Resolve("AuctionFrameTab3"), "Click") end
        local pickup = A.Resolve("C_Container.PickupContainerItem") or A.Resolve("PickupContainerItem")
        local cursor, clear = A.Resolve("GetCursorInfo"), A.Resolve("ClearCursor")
        local ok, kind = pcall(cursor)
        if not ok or kind or type(clear) ~= "function" or A.Method(pane, "IsVisible") ~= true
            or A.Method(button, "IsVisible") ~= true or not matches() or not pcall(pickup, bag, slot) then return end
        local held, id = A.Call("GetCursorInfo")
        if held == "item" and id == itemID then A.Method(button, "Click", "LeftButton") end
        pcall(clear)
        if held ~= "item" or id ~= itemID then return end
    end
    local id, got = A.SellSlotItem()
    if id == itemID and got == count then return got end
end

function A.InCombat()
    local v = A.Call("InCombatLockdown")
    if v == nil then return nil end
    return v and true or false
end

-- True when an NPC merchant window is open.
function A.MerchantOpen()
    local shown = A.Method(A.Resolve("MerchantFrame"), "IsShown")
    if shown ~= nil then return shown and true or false end
    return ns.state and ns.state.atMerchant == true or false
end

-- A questID with isActive=false marks a starter. An unavailable check is not clearance.
local function questClear(bag, slot)
    local q = A.Call("C_Container.GetContainerItemQuestInfo", bag, slot)
    if type(q) ~= "table" then return nil end
    if q.questID or q.isQuestItem == true or q.isActive == true then return false end
    if q.isQuestItem ~= false or q.isActive ~= false then return nil end
    local marker = A.Resolve("ITEM_STARTS_QUEST")
    if type(marker) == "string" and marker ~= "" and A.Has("C_TooltipInfo.GetBagItem") then
        local tip = A.Call("C_TooltipInfo.GetBagItem", bag, slot)
        if type(tip) ~= "table" or type(tip.lines) ~= "table" or not tip.lines[1] then return nil end
        for _, line in ipairs(tip.lines) do
            if type(line) ~= "table" then return nil end
            if type(line.leftText) == "string" and line.leftText:find(marker,1,true) then return false end
        end
    end
    return true
end

-- "none" (the item has no appearance to collect), true (collected), false (not collected), or nil when the
-- lookup failed. An empty answer counts as "none" only when the item data is cached.
function A.CollectedAppearance(item, itemID)
    local info = A.Resolve("C_TransmogCollection.GetItemInfo")
    if type(info) ~= "function" then return nil end
    local ok, _, source = pcall(info, item)
    if not ok then return nil end
    if not ns.Rules.Price(source) then
        if A.IsItemCached(itemID) and A.CachedItemName(itemID) then return "none" end
        return nil
    end
    local hasData, canCollect = A.Call("C_TransmogCollection.AccountCanCollectSource", source)
    if hasData == true and canCollect == false then return "none" end
    local collected = A.Call("C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance", source)
    if collected == true or collected == false then return collected end
end

-- Whether using the item casts a spell: true, false, or nil when the client cannot say yet.
function A.OnUseSpell(itemID)
    local spell = A.Resolve("C_Item.GetItemSpell")
    if type(spell) ~= "function" then spell = A.Resolve("GetItemSpell") end
    if type(spell) ~= "function" then return nil end
    local ok, name = pcall(spell, itemID)
    if not ok then return nil end
    if name ~= nil then return true end
    if A.IsItemCached(itemID) and A.CachedItemName(itemID) then return false end
    return nil
end

-- Whether a saved equipment set holds the item: false when the client has no sets, nil when the check fails.
function A.InEquipmentSet(itemID)
    if type(A.Resolve("C_EquipmentSet")) ~= "table" then return false end
    local sets = A.Call("C_EquipmentSet.GetEquipmentSetIDs")
    if type(sets) ~= "table" then return nil end
    for _, set in ipairs(sets) do
        local items = A.Call("C_EquipmentSet.GetItemIDs", set)
        if type(items) ~= "table" then return nil end
        for _, id in pairs(items) do
            if id == itemID then return true end
        end
    end
    return false
end

-- True when the player keeps the game's own Sell All Junk out of this bag.
function A.JunkSkipsBag(bag)
    if bag == 0 then return A.Call("C_Container.GetBackpackSellJunkDisabled") == true end
    local flag = A.Resolve("Enum.BagSlotFlags.ExcludeJunkSell")
    return flag ~= nil and A.Call("C_Container.GetBagSlotFlag", bag, flag) == true
end

-- Runs fn when the game asks to confirm its own Sell All Junk (WoW Forever only).
function A.OnSellAllJunk(fn)
    A.Method(A.Resolve("EventRegistry"), "RegisterCallback", "MerchantFrame.SellAllJunkButtonClicked", fn, A)
end

-- What the open confirmation asks, to tell one question from the next. nil when none is open.
function A.Question()
    local name, dialog = A.Call("StaticPopup_Visible", "GENERIC_CONFIRMATION")
    return name and (type(dialog) == "table" and dialog.data or name)
end

-- Only the side list uses these stricter slot checks. Never use a generic
-- "sell junk" operation: it cannot exclude protected grey stacks.
function A.MerchantSlot(bag, slot)
    local info = A.Call("C_Container.GetContainerItemInfo", bag, slot)
    local id, count, bound, locked, link, noValue, quality
    if type(info) == "table" then
        id, count, bound, locked = info.itemID, info.stackCount, info.isBound, info.isLocked
        link, noValue, quality = info.hyperlink, info.hasNoValue, info.quality
    elseif not A.Has("C_Container.GetContainerItemInfo") then
        local _, n, busy, q, _, _, l, _, worthless, itemID = A.Call("GetContainerItemInfo", bag, slot)
        id, count, locked, link, noValue, quality = itemID or A.ItemIDFromLink(l), n, busy, l, worthless, q
    end
    if not id or bound or noValue or type(count) ~= "number" or count < 1 then return nil end
    local clear = questClear(bag, slot)
    if clear == false then return nil end
    local class, subclass, loc = A.ItemClass(id)
    if class == 12 then return nil end
    local name, unit = A.ItemInfo(link or id)
    if unit == 0 then return nil end
    return {bag=bag, slot=slot, itemID=id, count=count, link=link, name=name, unit=unit,
        classID=class, subclass=subclass, equipLoc=loc, quality=quality or A.ItemQuality(id),
        lock=locked and "busy" or (not clear or not class or locked == nil or bound ~= false) and "unknown" or nil,
        why=not clear and "quest" or "item"}
end

-- A request, not proof of sale. Verify
-- the open merchant window, unlocked slot, exact itemID, and optional stack count before calling UseContainerItem.
function A.SellBagSlot(bag, slot, expectedItemID, expectedCount)
    if not A.MerchantOpen() or A.InCombat() == true then return false end
    if type(bag) ~= "number" or type(slot) ~= "number" or type(expectedItemID) ~= "number" then return false end
    local id, count, _, locked = slotInfo(bag, slot)
    if locked then return false end
    if id == nil then id = A.ContainerItemID(bag, slot) end
    if id ~= expectedItemID then return false end
    if expectedCount ~= nil and count ~= expectedCount then return false end
    local use = A.Resolve("C_Container.UseContainerItem")
    if type(use) ~= "function" then use = A.Resolve("UseContainerItem") end
    if type(use) ~= "function" then return false end
    local ok = pcall(use, bag, slot)
    return ok and true or false
end

-- Hooks the default bags so paint(button, bag, slot) runs whenever a slot is drawn. Returns the names of the
-- paths installed (empty when the client has no default bag update function to hook).
function A.HookBags(paint)
    local installed = {}
    local function classic(frame)
        local bag, name = A.Method(frame, "GetID"), A.Method(frame, "GetName")
        local size = type(frame) == "table" and rawget(frame, "size")
        if type(name) ~= "string" or type(size) ~= "number" then return end
        for i = 1, size do
            local button = A.Resolve(name .. "Item" .. i)
            if type(button) == "table" then paint(button, bag, A.Method(button, "GetID")) end
        end
    end
    local function modern(frame)
        local ok, iter, state, start = pcall(function() return frame:EnumerateValidItems() end)
        if not ok or type(iter) ~= "function" then return end
        pcall(function()
            for _, button in iter, state, start do
                local bag = A.Method(button, "GetBagID")
                if bag == nil then bag = A.Method(frame, "GetID") end
                paint(button, bag, A.Method(button, "GetID"))
            end
        end)
    end
    for _, name in ipairs({ "ContainerFrame_Update", "ContainerFrame_UpdateItems" }) do
        if #installed == 0 and A.HookGlobal(name, classic) then installed[1] = name end
    end
    if #installed == 0 then
        local frames = { A.Resolve("ContainerFrameCombinedBags") }
        for i = 1, number("NUM_CONTAINER_FRAMES") or 13 do frames[#frames + 1] = A.Resolve("ContainerFrame" .. i) end
        local any = false
        for _, f in pairs(frames) do any = A.HookMethod(f, "UpdateItems", modern) or any end
        if any then installed[1] = "ContainerFrame:UpdateItems" end
    end
    return installed
end
