-- The bag mark: one small sky-blue square at the bottom-left inside the icon of a bag item that SellThat would sell
-- (design: away from the stack count and KeepThat's purple and green marks; text elsewhere carries the meaning).
-- An owned, mouse-transparent texture, hidden when the slot is reused or the opportunity ends.
local _, ns = ...
local A = ns.Adapter
local Overlay = { COLOR = { r = 0.40, g = 0.78, b = 0.96 }, SIZE = 8 }
ns.Overlay = Overlay

local records = setmetatable({}, { __mode = "k" })

local function wanted(itemID)
    local r = itemID and ns.byItem and ns.byItem[itemID]
    if not (ns.db and ns.db.settings.mask and r ~= nil and r.kind == "sell") then return false end
    if not ns.Tooltip.Advice(itemID) then return false end
    return not (r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend")
end

local function clear(rec)
    if rec.mark then pcall(rec.mark.Clear) end
    if rec.tex then rec.tex:Hide() end
end

local function paint(button, rec)
    local a = (ns.db and ns.db.settings.iconAlpha or 100) / 100
    if a <= 0 or not wanted(rec.itemID) or A.InCombat() and A.Method(button, "IsProtected") then
        return clear(rec)
    end
    -- Keep the bottom-left target and layer. The shared tint tracks this square, not the whole icon.
    if not rec.tex then
        rec.tex = button:CreateTexture(nil, "OVERLAY", nil, 2)
        rec.tex:SetSize(Overlay.SIZE, Overlay.SIZE)
        rec.tex:SetPoint("BOTTOMLEFT", button.icon or button.Icon or button, "BOTTOMLEFT", 2, 2)
    end
    local lib = ns.Libraries.Provider(17, "NewIconOverlay")
    local create = lib and lib.NewIconOverlay
    if rec.create ~= create then
        if rec.mark then pcall(rec.mark.Release) end
        rec.mark, rec.create = nil, create
        if create then
            local ok, mark, why = pcall(create, rec.tex, { parent = button, tintLayer = "OVERLAY", tintSublevel = 2 })
            if why == "combat" then rec.create = nil; return clear(rec) end
            if ok and type(mark) == "table" and type(mark.Update) == "function"
                and type(mark.Clear) == "function" and type(mark.Release) == "function" then
                rec.mark = mark
                rec.tex:SetTexture("Interface\\Buttons\\WHITE8X8")
                rec.tex:SetAlpha(0)
            end
        end
    end
    rec.tex:Show()
    local c = Overlay.COLOR
    if rec.mark then
        local ok, drawn, why = pcall(rec.mark.Update, { color = {c.r, c.g, c.b}, opacity = a })
        if ok and drawn then return end
        if why == "combat" then return clear(rec) end
        pcall(rec.mark.Release)
        rec.mark = nil
    end
    rec.create=nil
    clear(rec)
end

local function refreshButton(button)
    local rec = records[button]
    if rec.bag and rec.slot then rec.itemID = A.ContainerItemID(rec.bag, rec.slot) end
    local ok, err = pcall(paint, button, rec)
    if not ok then ns.Log.Failure("overlay", err) end
end

function Overlay.Apply(button, itemID, bag, slot)
    if type(button) ~= "table" then return end
    local rec = records[button]
    if not rec then
        if not itemID then return end
        rec = {}
        records[button] = rec
        -- LTT clears its tint when the parent hides. Recheck the slot on the next show.
        A.Method(button, "HookScript", "OnShow", refreshButton)
    end
    rec.itemID, rec.bag, rec.slot = itemID, bag, slot
    paint(button, rec)
end

function Overlay.Refresh()
    for button in pairs(records) do refreshButton(button) end
end

function Overlay.TextureFor(button) return records[button] and records[button].tex end

function Overlay.Start()
    local paths = A.HookBags(function(button, bag, slot)
        local ok, err = pcall(Overlay.Apply, button, A.ContainerItemID(bag, slot), bag, slot)
        if not ok then ns.Log.Failure("overlay", err) end
    end)
    ns.state.maskHooks = paths
    ns.Core.OnRefresh(Overlay.Refresh)
    A.OnEvent("PLAYER_REGEN_ENABLED", Overlay.Refresh)
    return #paths > 0
end

A.OnEvent("PLAYER_LOGIN", function() Overlay.Start() end)
