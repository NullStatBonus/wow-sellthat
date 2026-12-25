-- The item tooltip hook, chosen by capability. Guarded; a missing function gives nil.
local _, ns = ...
local A = ns.Adapter

local ITEM_TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }

local function itemFrom(tooltip)
    local _, link = A.Method(tooltip, "GetItem")
    return A.ItemIDFromLink(link)
end

-- Era lacks RefreshData. Only rebuild a link we still own, including the merchant note.
local ownerFrame, ownerItem, ownerNote
local function refreshOwned(tooltip, itemID)
    if not ownerFrame or itemID ~= ownerItem or tooltip ~= A.Resolve("GameTooltip")
        or not A.Method(tooltip, "IsOwned", ownerFrame) or itemFrom(tooltip) ~= itemID then return false end
    return A.ShowItemTooltip(ownerFrame, ownerItem, ownerNote)
end

function A.AttachItemTooltips(tips, minor)
    local attached = false
    for _, name in ipairs(ITEM_TOOLTIPS) do
        local tooltip = A.Resolve(name)
        if tooltip then
            local ok, detach
            if minor >= 11 and type(tips.AttachWithShift) == "function" then
                ok, detach = pcall(tips.AttachWithShift, tooltip, refreshOwned)
            end
            if not (ok and type(detach) == "function") and type(tips.Attach) == "function" then
                ok, detach = pcall(tips.Attach, tooltip)
            end
            if ok and type(detach) == "function" then attached = true end
        end
    end
    return attached
end

-- Hover text for the report (docs/ux-design.md, plot interaction): GameTooltip owned by a report frame. lines[1] is
-- the title. Returns false when the client has no GameTooltip or it refused.
function A.ShowTooltip(owner, lines, anchor)
    ownerFrame, ownerItem, ownerNote = nil, nil, nil
    local tip = A.Resolve("GameTooltip")
    if type(tip) ~= "table" or type(lines) ~= "table" or #lines == 0 then return false end
    return (pcall(function()
        tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
        local first = lines[1]
        if type(first) == "table" then
            tip:SetText(first[1], first[2] or 1, first[3] or 1, first[4] or 1, 1, true)
        else
            tip:SetText(first, 1, 1, 1, 1, true)
        end
        for i = 2, #lines do
            local entry = lines[i]
            if type(entry) == "table" then
                tip:AddLine(entry[1], entry[2] or 0.87, entry[3] or 0.87, entry[4] or 0.87, entry[5] ~= false)
            else
                tip:AddLine(entry, 0.87, 0.87, 0.87, true)
            end
        end
        tip:Show()
    end))
end

-- The game's own item tooltip for a row icon (a visible row only: the caller never passes a flip that is off
-- screen). SetItemByID where the client has it, else SetHyperlink. Returns false when neither works.
function A.ShowItemTooltip(owner, itemID, note, warning)
    local tip = A.Resolve("GameTooltip")
    if type(tip) ~= "table" or type(itemID) ~= "number" then return false end
    return (pcall(function()
        tip:SetOwner(owner, "ANCHOR_RIGHT")
        if type(tip.SetItemByID) == "function" then tip:SetItemByID(itemID) else tip:SetHyperlink("item:" .. itemID) end
        if note and type(tip.AddLine) == "function" then tip:AddLine(note, 1, 0.82, 0) end
        if warning and type(tip.AddLine) == "function" then tip:AddLine(warning, 1, 0.5, 0, true) end
        tip:Show()
        ownerFrame, ownerItem, ownerNote = owner, itemID, note
    end))
end

function A.HideTooltip()
    ownerFrame, ownerItem, ownerNote = nil, nil, nil
    local tip = A.Resolve("GameTooltip")
    if type(tip) == "table" then pcall(function() tip:Hide() end) end
end

-- Height of the screen in UI units (UIParent), or nil. The sell bar uses it to see whether it fits below the window.
function A.ScreenHeight()
    local h = A.Method(A.Resolve("UIParent"), "GetHeight")
    return (type(h) == "number" and h > 0) and h or nil
end
