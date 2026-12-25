-- Pure text helpers for money, margin and age. Money text uses Rules.Split (projected amounts round down).
local _, ns = ...
local R = ns.Rules
local L = ns.L
local Fmt = {}
ns.Format = Fmt

-- "12g 5s 3c". mode "projected" drops the copper (rounded down); nil is "unknown".
function Fmt.Money(copper, mode)
    local g, s, c, neg = R.Split(copper, mode)
    if not g then return L["unknown"] end
    local text
    if mode == "compact" and g > 0 and s == 0 and c == 0 then
        text = L["%dg"]:format(g)
    elseif g > 0 then
        text = (mode == "compact" and c == 0 or mode == "projected") and L["%dg %ds"]:format(g, s) or L["%dg %ds %dc"]:format(g, s, c)
    elseif s > 0 then
        text = (mode == "compact" and c == 0 or mode == "projected") and L["%ds"]:format(s) or L["%ds %dc"]:format(s, c)
    else
        text = mode == "projected" and L["0s"] or L["%dc"]:format(c)
    end
    return neg and ("-" .. text) or text
end

-- Display amounts use the same native textures as the three money inputs.
-- Keep Fmt.Money plain for editable text, exports and CheckThat entries.
local gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
local silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t"
local bronze = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t"

function Fmt.Coins(copper, mode)
    local g, s, c, neg = R.Split(copper, mode)
    if not g then return L["unknown"] end
    local parts = {}
    if g > 0 then parts[1] = g .. gold end
    if s > 0 or mode == "projected" or g > 0 and (mode ~= "compact" or c > 0) then
        parts[#parts + 1] = s .. silver
    end
    if mode ~= "projected" and (mode ~= "compact" or c > 0 or #parts == 0) then
        parts[#parts + 1] = c .. bronze
    end
    return (neg and "-" or "") .. table.concat(parts, " ")
end

-- Restore only our three constant textures after chat has escaped every pipe.
function Fmt.ChatCoins(line)
    if not line:find("||T",1,true) then return line end
    for _,icon in ipairs({gold,silver,bronze}) do
        local escaped = icon:gsub("|","||"):gsub("%-","%%-")
        line = line:gsub("(%d)"..escaped,"%1"..icon)
    end
    return line
end

function Fmt.StackCount(n)
    return n == 1 and L["1 stack"] or L["%d stacks"]:format(n)
end

function Fmt.ItemCount(n)
    return n == 1 and L["1 item"] or L["%d items"]:format(n)
end

local function isFinite(x)
    return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end

-- Basis points as a percent with one decimal, rounded down (negative losses round away from zero so a loss is never understated); nil is "n/a".
function Fmt.Percent(bp)
    if not isFinite(bp) then return L["n/a"] end
    local neg = bp < 0
    local a = neg and -bp or bp
    local tenths = neg and math.ceil(a / 10) or math.floor(a / 10)
    local text = L["%d.%d%%"]:format(math.floor(tenths / 10), tenths % 10)
    return (neg and tenths > 0) and ("-" .. text) or text
end

-- A rate in thousandths per day as "0.14", rounded down (142 -> "0.14"); nil is "unknown".
function Fmt.Rate(milli)
    if not isFinite(milli) or milli < 0 then return L["unknown"] end
    return L["%d.%02d"]:format(math.floor(milli / 1000), math.floor(milli % 1000 / 10))
end

-- The age of data in days: 0 is today.
function Fmt.Age(days)
    if not isFinite(days) then return L["unknown age"] end
    if days == 0 then return L["today"] end
    if days == 1 then return L["1 day old"] end
    return L["%d days old"]:format(days)
end

-- Hours, as a short age of the last scan: nil is "never".
function Fmt.Since(seconds)
    if not isFinite(seconds) then return L["never"] end
    if seconds < 3600 then return L["under an hour ago"] end
    local h = math.floor(seconds / 3600)
    if h < 48 then return L["%d hours ago"]:format(h) end
    return L["%d days ago"]:format(math.floor(h / 24))
end

-- Hold duration in hours as a compact span: nil is "unknown".
function Fmt.Duration(hours)
    if not isFinite(hours) or hours < 0 then return L["unknown"] end
    if hours < 48 then return L["%dh"]:format(hours) end
    return L["%dd"]:format(math.floor(hours / 24))
end
