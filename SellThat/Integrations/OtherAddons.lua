-- Other addons can hold an item: LibThatThat's "keep-item" question (its docs/MESSAGES.md). KeepThat is not asked
-- here. Its own check and the player's KeepThat switch are the only word on it (Integrations/KeepThat.lua).
local _, ns = ...
local A, L = ns.Adapter, ns.L

local O = {}
ns.OtherAddons = O

-- Text of another addon as plain text for one line: no color codes, no line breaks, no raw "|".
local function plain(text, limit)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("[%c%s]+", " "):match("^ ?(.-) ?$")
    local out, n = {}, 0
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        if n > limit then out[limit] = "…"; break end
        out[n] = char
    end
    return (table.concat(out):gsub("|", "||"))
end

local function title(id)
    local name = plain(A.AddOnTitle(id), 40)
    return name ~= "" and name or plain(id, 40)
end

local bus

-- nil when no other addon holds the item; else { short, text } for the player.
-- An addon that failed did not say no, so it holds the item too. Ask again right before each sale.
function O.Hold(itemID)
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    if not lib or type(lib.RegisterMessages) ~= "function" then return nil end
    bus = bus or lib.RegisterMessages("SellThat")
    local ok, answers, failed
    if bus then ok, answers, failed = pcall(bus.AskAll, "keep-item", { itemID = itemID }) end
    if not ok or type(answers) ~= "table" or type(failed) ~= "table" then
        local text = L["Protection unknown. Check the item before selling."]
        return { short = text, text = text }
    end
    local ids = {}
    for id, answer in pairs(answers) do
        if id ~= "KeepThat" and type(answer) == "table" and answer.keep == true then ids[#ids + 1] = id end
    end
    local kept = #ids > 0
    if not kept then
        for id, why in pairs(failed) do
            if id ~= "KeepThat" and why ~= "none" then ids[#ids + 1] = id end
        end
    end
    if #ids == 0 then return nil end
    table.sort(ids)
    local name = title(ids[1])
    local hold = { short = L["Held by %s"]:format(name) }
    local reason = kept and plain(answers[ids[1]].reason, 80) or ""
    if not kept then hold.text = L["%s could not check this item."]:format(name)
    elseif reason ~= "" then hold.text = L["%s holds this item: %s"]:format(name, reason)
    else hold.text = L["%s holds this item."]:format(name) end
    return hold
end
