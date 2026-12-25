-- Every player-facing sentence is L["The whole English sentence"]: no variable keys, none missing from enUS.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local root = H.ROOT
local ns = {}
H.load("Locales/enUS.lua", ns)
local files = io.popen("find " .. root .. " -name '*.lua' -not -path '*/Libs/*' -not -path '*/Locales/*' -not -name Rules.lua")
local used = {}
for path in files:lines() do
    local text = io.open(path):read("*a"):gsub("%-%-[^\n]*", "")
    for key in text:gmatch('L%["(.-[^\\])"%]') do used[key] = path end
    local bad = text:match("[^%w_]L%[[^\"]")
    H.n = H.n + 1
    assert(not bad, "variable L key in " .. path)
    if path:find("/UI/", 1, true) then
        local masked = text:gsub('L%["(.-[^\\])"%]', "__LOCALE_SENTENCE__"):gsub("\\.", ""):gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
        local concat = masked:match("__LOCALE_SENTENCE__%s*%.%.") or masked:match("%.%.%s*__LOCALE_SENTENCE__")
        H.n = H.n + 1
        assert(not concat, "G5.10 UI locale concatenation in " .. path)
    end
end
files:close()
local count = 0
for key, path in pairs(used) do
    count = count + 1
    local plain = key:gsub('\\"', '"')
    H.n = H.n + 1
    assert(rawget(ns.L, plain) ~= nil, "missing from enUS: " .. key .. " (" .. path .. ")")
end
for key in pairs(ns.L) do
    local found = false
    for k in pairs(used) do if k:gsub('\\"', '"') == key then found = true break end end
    H.n = H.n + 1
    assert(found, "unused enUS key: " .. key)
end
assert(count > 50, "found the sentences")

-- Verify every community localization pack: guard check, 100% key parity, exact format specifier order, valid string.format, and no raw '|'.
local function isFormatted(s)
    return s:find("%%[0-9%.%-]*[dsfxDSFX]") ~= nil
end

local function specifiers(s, formatted)
    local out = {}
    local pat = formatted and "%%[0-9%.%- ]*[a-zA-Z%%]" or "%%[0-9%.%-]*[dsfxDSFX]"
    for spec in s:gmatch(pat) do out[#out + 1] = spec end
    return table.concat(out, " ")
end

local function verifyFormatString(label, key, s)
    if not isFormatted(key) then return end
    local args = {}
    for spec in s:gmatch("%%[0-9%.%-]*[dsfxDSFX%%]") do
        if spec ~= "%%" then
            local kind = spec:sub(-1):lower()
            args[#args + 1] = kind == "s" and "x" or 1
        end
    end
    local ok, err = pcall(string.format, s, unpack(args))
    H.n = H.n + 1
    assert(ok, label .. " invalid string.format (" .. tostring(err) .. ") in: " .. s)
end

for k, enVal in pairs(ns.L) do
    verifyFormatString("enUS", k, enVal)
end

local PACKS = { "deDE", "frFR", "esES", "ruRU", "zhCN" }
local prevGetLocale = _G.GetLocale
for _, loc in ipairs(PACKS) do
    local path = "Locales/" .. loc .. ".lua"
    -- Under enUS, the pack must not overwrite any key
    _G.GetLocale = function() return "enUS" end
    local guardNs = { L = {} }
    H.load(path, guardNs)
    H.n = H.n + 1
    assert(next(guardNs.L) == nil, loc .. " must not load under enUS")

    -- Under its own locale, every enUS key must be present with matching format specifiers and no raw '|'
    _G.GetLocale = function() return loc end
    local locNs = { L = {} }
    H.load(path, locNs)
    for k, enVal in pairs(ns.L) do
        local v = rawget(locNs.L, k)
        H.n = H.n + 1
        assert(type(v) == "string" and v ~= "", loc .. " missing key: " .. k)
        H.n = H.n + 1
        local fmt = isFormatted(k)
        assert(specifiers(v, fmt) == specifiers(enVal, fmt), loc .. " format specifier mismatch for: " .. k)
        H.n = H.n + 1
        assert(not v:find("|", 1, true), loc .. " contains raw '|' in: " .. k)
        verifyFormatString(loc, k, v)
    end
    for k in pairs(locNs.L) do
        H.n = H.n + 1
        assert(rawget(ns.L, k) ~= nil, loc .. " has extra key not in enUS: " .. k)
    end
end
_G.GetLocale = prevGetLocale

H.done()
