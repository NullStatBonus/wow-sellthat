-- LTT shows the notices and owns their place and look. An older LTT leaves each message in chat.
local _, ns = ...
local L, B, A = ns.L, ns.Libraries, ns.Adapter
local N = {}
ns.Notices = N
local NEEDS = { "Send", "SetScope", "CopyScope", "ForgetScope", "Migrate", "SettingsTab" }

local function handle()
    if N.source or N.failed or not ns.db then return N.source end
    local v = B.Call("RegisterNotices", "SellThat", { title = L["SellThat"], icon = "Interface\\AddOns\\SellThat\\Media\\icon",
        saved = SellThatDB, category = "money", scope = ns.Core.ActiveProfile() })
    for _, name in ipairs(NEEDS) do
        if type(v) ~= "table" or type(v[name]) ~= "function" then
            if type(v) == "table" and type(v.Release) == "function" then v.Release() end
            N.failed = true
            return
        end
    end
    N.source = v
    N.Call("Migrate", nil) -- SellThat had no toast of its own
    return N.source
end
N.Join = handle

-- A library that fails must not stop a login or a profile change. Later messages then go to chat.
function N.Call(name, ...)
    if not N.source then return end
    local ok, value, detail = pcall(N.source[name], ...)
    if ok then return value, detail end
    N.source, N.failed = nil, true
    ns.Log.Failure("notices", value)
end

-- text is the whole message for chat, when no shared notice can show it.
function N.Show(kind, key, title, detail, text, image)
    if handle() and N.Call("Send", { type = kind, key = key, title = (title:gsub("|", "||")), detail = detail, image = image }) then return end
    A.Print(text)
end

-- The settings follow the active profile. from: the profile that was copied.
function N.ProfileChanged(from)
    handle()
    N.Call("SetScope", ns.Core.ActiveProfile())
    if from then N.Call("CopyScope", from) end
    N.Call("Migrate", nil)
end

-- name: a deleted profile, or nil to start the active one again.
function N.ProfileCleared(name)
    handle()
    N.Call("ForgetScope", name)
    if not name then N.Call("Migrate", nil) end
end

function N.Tab()
    handle()
    return N.Call("SettingsTab", { strings = {
        ["Notices"] = L["Notices"], ["Show sample"] = L["Show sample"], ["This is a sample notice."] = L["This is a sample notice."],
        ["LTT cannot change the settings of this addon now."] = L["LTT cannot change the settings of this addon now."],
        ["This addon is muted."] = L["This addon is muted."],
        ["You cannot move notices in combat."] = L["You cannot move notices in combat."],
        ["Move"] = L["Move"], ["Reset position"] = L["Reset position"], ["Default look"] = L["Default look"],
        ["Show in its own group"] = L["Show in its own group"],
        ["Gives this addon its own place and look."] = L["Gives this addon its own place and look."],
        ["Lock position"] = L["Lock position"], ["The position is locked."] = L["The position is locked."],
        ["Look and place"] = L["Look and place"], ["Change settings for"] = L["Change settings for"],
        ["Only this addon"] = L["Only this addon"], ["All compatible addons"] = L["All compatible addons"],
        ["These settings change the notices of every compatible addon."] = L["These settings change the notices of every compatible addon."],
        ["These settings change the shared notices. This addon keeps its own group."] = L["These settings change the shared notices. This addon keeps its own group."],
        ["These settings change only the notices of this addon."] = L["These settings change only the notices of this addon."],
        ["All addons and recent notices"] = L["All addons and recent notices"],
        ["Highest level"] = L["Highest level"], ["Mute"] = L["Mute"], ["Show at once"] = L["Show at once"],
        ["Stack direction"] = L["Stack direction"], ["By position"] = L["By position"], ["Up"] = L["Up"], ["Down"] = L["Down"],
        ["Very low"] = L["Very low"], ["Low"] = L["Low"], ["Normal"] = L["Normal"], ["High"] = L["High"], ["No limit"] = L["No limit"],
        ["Drag to move"] = L["Drag to move"],
        ["Size"] = L["Size"], ["Background color"] = L["Background color"], ["Background opacity"] = L["Background opacity"],
        ["Text opacity"] = L["Text opacity"], ["Icon opacity"] = L["Icon opacity"],
    } })
end
