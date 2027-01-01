-- The only place game functions are called (with Adapter_*.lua). Every read is guarded and in pcall; a missing
-- function or an error gives nil. Tests replace ns.Adapter.env with a fake table.
local addonName, ns = ...

local A = { env = _G }
ns.Adapter = A

local function getField(t, k) return t[k] end

-- Resolves "C_Container.GetContainerItemID" (or a plain global name) in env; nil when missing.
function A.Resolve(path, env)
    local t = env or A.env
    if type(path) ~= "string" then return nil end
    if not path:find(".", 1, true) then
        if type(t) ~= "table" then return nil end
        local ok, v = pcall(getField, t, path)
        return ok and v or nil
    end
    local pos = 1
    while true do
        if type(t) ~= "table" then return nil end
        local dot = path:find(".", pos, true)
        local part = dot and path:sub(pos, dot - 1) or path:sub(pos)
        local ok, v = pcall(getField, t, part)
        if not ok then return nil end
        t = v
        if not dot then break end
        pos = dot + 1
    end
    return t
end

function A.Has(path) return type(A.Resolve(path)) == "function" end

local function afterPcall(ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r)
    if not ok then return nil end
    return a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r
end

-- Calls the function at path; returns its results, or nil when it is missing or errors.
function A.Call(path, ...)
    local fn = A.Resolve(path)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r
end

-- Calls obj:method(...) in pcall; nil when missing or failing.
function A.Method(obj, name, ...)
    if type(obj) ~= "table" then return nil end
    local okM, fn = pcall(getField, obj, name)
    if not okM or type(fn) ~= "function" then return nil end
    return afterPcall(pcall(fn, obj, ...))
end

function A.AddOnTitle(name)
    return A.Call("C_AddOns.GetAddOnMetadata", name, "Title") or A.Call("GetAddOnMetadata", name, "Title")
end

function A.Version()
    local v = A.Call("C_AddOns.GetAddOnMetadata", addonName, "Version") or A.Call("GetAddOnMetadata", addonName, "Version")
    return type(v) == "string" and v or nil
end

function A.IsAddOnLoaded(name)
    local v = A.Call("C_AddOns.IsAddOnLoaded", name)
    if v == nil then v = A.Call("IsAddOnLoaded", name) end
    return v and true or false
end

function A.ServerTime()
    local t = A.Call("GetServerTime") or A.Call("time")
    return type(t) == "number" and math.floor(t) or nil
end

-- Copper carried, or nil when unknown.
function A.Money()
    local m = A.Call("GetMoney")
    return type(m) == "number" and m or nil
end

local function text(v) return type(v) == "string" and v ~= "" and v or nil end

-- The realm name, or nil where the client has none (WoW Forever: regionally unique names, no realm).
function A.RealmName()
    return text(A.Call("GetRealmName")) or text(A.Call("GetNormalizedRealmName"))
end

function A.PlayerName()
    local name = A.Call("UnitName", "player")
    return text(name)
end

function A.PlayerFaction()
    local f = A.Call("UnitFactionGroup", "player")
    return (f == "Alliance" or f == "Horde" or f == "Neutral") and f or nil
end

-- "Name-Realm" for the gold history and the owner of lots; nil when unknown. Where the client has no realm (WoW
-- Forever's regionally unique names) the second part is the name's other half that UnitFullName or UnitName gives
-- (the surname, unique in the region). Saved variables only, never logged.
function A.CharKey()
    local name, second = A.Call("UnitName", "player")
    name = text(name)
    if not name then return nil end
    local _, full = A.Call("UnitFullName", "player")
    local realm = A.RealmName() or text(full) or text(second)
    return realm and (name .. "-" .. realm) or nil
end

-- True only when the client says that this character is Self-Found. Anything else is a normal character.
function A.SelfFound() return A.Call("C_PlayerInfo.IsSelfFoundActive") == true end

function A.AFK() return A.Call("UnitIsAFK", "player") end

function A.LoggedIn() return A.Call("IsLoggedIn") and true or false end

local function rawItemInfo(itemID)
    if A.Has("C_Item.GetItemInfo") then return A.Call("C_Item.GetItemInfo", itemID) end
    return A.Call("GetItemInfo", itemID)
end

local function rawItemInstant(itemID)
    if A.Has("C_Item.GetItemInfoInstant") then return A.Call("C_Item.GetItemInfoInstant", itemID) end
    return A.Call("GetItemInfoInstant", itemID)
end

-- True when the client reports the item data is already in local memory (or when the client has no cache probe).
function A.IsItemCached(itemID)
    if type(itemID) ~= "number" then return false end
    if A.Has("C_Item.IsItemDataCachedByID") then
        return A.Call("C_Item.IsItemDataCachedByID", itemID) == true
    end
    return true
end

-- name, vendor sell price (copper, 0 when it cannot be sold) for an item, or nil while it is not loaded.
function A.ItemInfo(itemID)
    local name, _, _, _, _, _, _, _, _, _, sell = rawItemInfo(itemID)
    if name == nil then
        A.Call("C_Item.RequestLoadItemDataByID", itemID)
        return nil
    end
    return name, type(sell) == "number" and sell or nil
end

-- Cached item name without requesting server item loads (G1.1); nil when uncached.
function A.CachedItemName(itemID)
    local name = rawItemInfo(itemID)
    return type(name) == "string" and name ~= "" and name or nil
end

-- The vendor SELL price (copper) of an item the client already has cached; nil when it is not. Never asks the client to
-- load the item: the sweep reads this for every qualifying scan item, and off-screen items must not load (G1.1).
function A.CachedSellPrice(itemID)
    local _, _, _, _, _, _, _, _, _, _, sell = rawItemInfo(itemID)
    return type(sell) == "number" and sell or nil
end

function A.RequestItemData(itemID)
    if type(itemID) ~= "number" then return false end
    A.Call("C_Item.RequestLoadItemDataByID", itemID)
    return true
end

-- Name, quality and icon for an item on screen or in the bags; asks the client to load it when missing (only
-- called for watched or visible items, G1.1). nil while it is not loaded.
function A.ItemDetails(itemID)
    local name, _, quality, _, _, _, _, _, _, icon = rawItemInfo(itemID)
    if name == nil then
        A.Call("C_Item.RequestLoadItemDataByID", itemID)
        return nil
    end
    return name, quality, icon
end

-- The icon of any item without loading its data from the server (GetItemInfoInstant); nil when unknown.
function A.ItemIcon(itemID)
    local _, _, _, _, icon = rawItemInstant(itemID)
    return icon
end

-- The numeric item classID without loading item data from the server (GetItemInfoInstant); nil when unknown.
function A.ItemClass(itemID)
    local _, _, _, loc, _, classID, subclass = rawItemInstant(itemID)
    -- Both clients can return this for ordinary Junk. A missing location stays unknown.
    if loc == "INVTYPE_NON_EQUIP_IGNORE" then loc = "" end
    return type(classID) == "number" and classID or nil, subclass, loc
end

-- The cached numeric item quality (0=Poor..4=Epic) without triggering server requests; nil when uncached.
function A.ItemQuality(itemID)
    if not A.IsItemCached(itemID) then return nil end
    local _, _, quality = rawItemInfo(itemID)
    return type(quality) == "number" and quality or nil
end

-- r, g, b of an item quality, from the client's own table; nil when unknown.
function A.QualityColor(quality)
    if type(quality) ~= "number" then return nil end
    local r, g, b = A.Call("C_Item.GetItemQualityColor", quality)
    if r == nil then r, g, b = A.Call("GetItemQualityColor", quality) end
    if type(r) == "number" then return r, g, b end
    local t = A.Resolve("ITEM_QUALITY_COLORS")
    local c = type(t) == "table" and t[quality]
    if type(c) == "table" then return c.r, c.g, c.b end
end

-- The localized quality name ("Common"), or nil.
function A.QualityName(quality)
    if quality == 0 then return ns.L["Junk"] end
    local v = type(quality) == "number" and A.Resolve("ITEM_QUALITY" .. quality .. "_DESC")
    return type(v) == "string" and v or nil
end

function A.ShiftDown() return A.Call("IsShiftKeyDown") and true or false end
function A.InCombat() return A.Call("InCombatLockdown") and true or false end

function A.ItemIDFromLink(link)
    local id = type(link) == "string" and link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

-- Only trusted, complete game links bypass the shared formatter's pipe escaping.
local function localLine(first, rest)
    local title = ns.L["SellThat"]
    local lib = ns.Libraries and ns.Libraries.Provider(12, "FormatChatLine")
    if lib then
        local ok, line = pcall(lib.FormatChatLine, title, first, rest or "")
        if ok and type(line) == "string" then return line end
        return
    end
    local value = type(first) == "table" and first.link or first:gsub("|", "||")
    return "[" .. title .. "] " .. value .. (rest or ""):gsub("|", "||")
end

local function dispatch(line)
    if not line then return end
    local frame = A.Resolve("DEFAULT_CHAT_FRAME")
    if type(frame) == "table" and type(frame.AddMessage) == "function" then
        A.Method(frame, "AddMessage", line)
    else
        A.Call("print", line)
    end
end

function A.VendorReceipt(row, copper, stacks, units, stopped)
    local L = ns.L
    local coins = A.Call("C_CurrencyInfo.GetCoinTextureString", copper)
        or A.Call("GetCoinTextureString", copper) or A.Call("GetMoneyString", copper)
    if type(coins) ~= "string" or coins == "" then coins = ns.Format.Coins(copper) end
    local line
    if row then
        local link = row.link
        local bare = type(link) == "string" and (link:match("^|c%x%x%x%x%x%x%x%x(.-)|r$") or link)
        local id = bare and bare:match("^|Hitem:(%d+)[^|]*|h%[[^|]+%]|h$")
        local item = id and tonumber(id) == row.itemID and not link:find("%c") and {link=link}
            or L["[%s]"]:format(row.name)
        local qty = row.count > 1 and L["%s ×%d"]:format("", row.count) or ""
        line = localLine(item, L["%s: %s"]:format(qty, ""))
    else
        local fmt = stopped and L["Junk sales stopped · %s · %s · %s"] or L["Junk · %s · %s · %s"]
        line = localLine(fmt:format(ns.Format.StackCount(stacks), ns.Format.ItemCount(units), ""))
    end
    -- The game supplies this suffix. It is neither user text nor an item link.
    if line then dispatch(line .. coins) end
end

function A.Print(text, coins)
    if type(text) ~= "string" or text:find("%c") or not text:find("%S") then return end
    local line = localLine(text)
    if line and coins then line = ns.Format.ChatCoins(line) end
    dispatch(line)
end

-- A chat line the player should not miss: amber text after the addon tag.
function A.Warn(text)
    local line = localLine(text)
    if not line then return end
    local first, last = line:find(text, 1, true)
    if first then line = line:sub(1, first - 1) .. "|cffff8000" .. text .. "|r" .. line:sub(last + 1) end
    dispatch(line)
end

function A.After(seconds, fn)
    local f = A.Resolve("C_Timer.After")
    if type(f) ~= "function" then return false end
    return (pcall(f, seconds, fn))
end

-- The one frame that receives game events. handlers[event] = list of functions, each in pcall.
local handlers = {}
local frame
function A.OnEvent(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
    if not frame then
        frame = A.Call("CreateFrame", "Frame")
        if not frame then return false end
        A.Method(frame, "SetScript", "OnEvent", function(_, ev, ...)
            for _, f in ipairs(handlers[ev] or {}) do
                local ok, err = pcall(f, ev, ...)
                if not ok then ns.Log.Failure("event " .. tostring(ev), err) end
            end
        end)
    end
    return pcall(function() frame:RegisterEvent(event) end)
end

-- Slash commands: names like { "/st", "/sellthat" }.
function A.Slash(key, names, fn)
    local env = A.env
    for i, name in ipairs(names) do env["SLASH_" .. key .. i] = name end
    local list = A.Resolve("SlashCmdList")
    if type(list) ~= "table" then return false end
    list[key] = fn
    return true
end

function A.CreateFrame(kind, name, parent, template)
    local f = A.Call("CreateFrame", kind, name, parent or A.Resolve("UIParent"), template)
    return f
end

-- Addressable UI screen size (UIParent width, height), or nil when unavailable.
function A.ScreenSize()
    local u = A.Resolve("UIParent")
    if type(u) ~= "table" then return nil, nil end
    local okW, w = pcall(u.GetWidth, u)
    local okH, h = pcall(u.GetHeight, u)
    if okW and okH and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
        return w, h
    end
    return nil, nil
end

-- Seconds on the game clock (for a short de-duplication window), or nil.
function A.Clock() return A.Call("GetTime") end

function A.HookGlobal(name, fn)
    if not A.Has(name) then return false end
    return (pcall(A.Resolve("hooksecurefunc"), name, fn))
end

function A.HookMethod(target, method, fn)
    local hook = A.Resolve("hooksecurefunc")
    if type(hook) ~= "function" or type(target) ~= "table" then return false end
    local ok, f = pcall(function() return target[method] end)
    if not ok or type(f) ~= "function" then return false end
    return (pcall(hook, target, method, fn))
end

-- "2026-12-07" for a day number (days since 1970), or nil.
function A.DateText(day)
    local t = A.Call("date", "%Y-%m-%d", day * 86400)
    return type(t) == "string" and t or nil
end

-- Opens the Blizzard ColorPickerFrame (modern SetupColorPickerAndShow or legacy SetColorRGB).
-- When onPreview is provided, swatch drags invoke onPreview(r, g, b) without committing until picker close (onAccept),
-- and Cancel invokes onCancel(r, g, b). Without onPreview, behaves compatibly by calling onAccept on change and cancel.
local colorPickerCloseFn
function A.OpenColorPicker(r, g, b, onAccept, onPreview, onCancel)
    local cp = A.Resolve("ColorPickerFrame")
    if type(cp) ~= "table" then return false end
    r, g, b = r or 0, g or 0, b or 0
    local prev = { r = r, g = g, b = b }
    local curR, curG, curB = r, g, b
    local active, cancelled = true, false
    if onPreview and not cp._sellThatHideHooked then
        cp._sellThatHideHooked = true
        A.Method(cp, "HookScript", "OnHide", function()
            if colorPickerCloseFn then colorPickerCloseFn() end
        end)
    end
    colorPickerCloseFn = onPreview and function()
        if not active then return end
        active = false
        if not cancelled and type(onAccept) == "function" then onAccept(curR, curG, curB) end
    end or nil
    local function onSwatch()
        local nr, ng, nb = cp:GetColorRGB()
        curR, curG, curB = nr or curR, ng or curG, nb or curB
        if type(onPreview) == "function" then onPreview(curR, curG, curB)
        elseif type(onAccept) == "function" then onAccept(curR, curG, curB) end
    end
    local function onAbort(p)
        cancelled, active = true, false
        local pr, pg, pb = p and p.r or prev.r, p and p.g or prev.g, p and p.b or prev.b
        if type(onCancel) == "function" then onCancel(pr, pg, pb)
        elseif type(onPreview) == "function" then onPreview(pr, pg, pb)
        elseif type(onAccept) == "function" then onAccept(pr, pg, pb) end
    end
    if type(cp.SetupColorPickerAndShow) == "function" then
        return (pcall(cp.SetupColorPickerAndShow, cp, {
            r = r, g = g, b = b, hasOpacity = false,
            swatchFunc = onSwatch,
            cancelFunc = function() onAbort(prev) end,
        }))
    end
    return (pcall(function()
        cp.hasOpacity = false
        cp.previousValues = prev
        cp.func = onSwatch
        cp.cancelFunc = onAbort
        cp:SetColorRGB(r, g, b)
        cp:Show()
    end))
end

-- Registers SellThat in Blizzard's Addon Compartment dropdown (when available on the client).
function A.RegisterAddonCompartment(info)
    local comp = A.Resolve("AddonCompartmentFrame")
    if type(comp) ~= "table" or type(comp.RegisterAddon) ~= "function" then return false end
    return (pcall(comp.RegisterAddon, comp, info))
end

function A.Minimap() return A.Resolve("Minimap") end
function A.CursorPosition() return A.Call("GetCursorPosition") end

-- Creates or updates a WoW macro and places it on the cursor for easy bar placement (out of combat only).
-- Returns true, "created"|"updated" or false, "combat"|"full"|"unavailable".
function A.EnsureMacro(name, icon, body)
    if A.Call("InCombatLockdown") then return false, "combat" end
    local getIdx = A.Resolve("GetMacroIndexByName")
    local create = A.Resolve("CreateMacro")
    local edit = A.Resolve("EditMacro")
    if type(getIdx) ~= "function" or type(create) ~= "function" then return false, "unavailable" end
    local ok, idx = pcall(getIdx, name)
    if ok and type(idx) == "number" and idx > 0 then
        if type(edit) == "function" then pcall(edit, idx, name, icon, body) end
        A.Call("PickupMacro", idx)
        return true, "updated"
    end
    local numGlobal, numChar = A.Call("GetNumMacros")
    local perChar = false
    if type(numGlobal) == "number" and numGlobal >= 120 then
        if type(numChar) == "number" and numChar >= 18 then return false, "full" end
        perChar = true
    end
    local cok, newIdx = pcall(create, name, icon, body, perChar)
    if cok and type(newIdx) == "number" and newIdx > 0 then
        A.Call("PickupMacro", newIdx)
        return true, "created"
    end
    return false, "full"
end
