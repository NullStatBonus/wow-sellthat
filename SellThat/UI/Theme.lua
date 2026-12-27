-- LTT owns the themes and recolors its own windows. This file gives SellThat's own text and fills the same colors.
local _, ns = ...
local L, B = ns.L, ns.Libraries
local T = { texts = setmetatable({}, { __mode = "k" }) }
ns.Theme = T

-- LTT Classic: the library's default colors (its docs/design-contract.json, 1.0.20). A theme replaces them by group.
local CLASSIC = {
    surface = { .055, .059, .067 }, row = { .075, .078, .094 }, edge = { .27, .29, .34 }, selection = { .78, .63, .29 },
    text = { 1, .94, .81 }, muted = { .76, .74, .70 }, heading = { .98, .82, .53 },
    info = { .478, .796, 1 }, warning = { 1, .596, .243 }, error = { 1, .58, .48 }, success = { .51, .898, .675 },
}
local INK = { "text", "muted", "heading", "info", "warning", "error", "success" }

-- Other files keep these tables, so a new theme changes the values in place.
local COLORS = {}
for name, c in pairs(CLASSIC) do COLORS[name] = { r = c[1], g = c[2], b = c[3] } end
T.COLORS = COLORS

local function light(c)
    local function linear(v) return v <= .03928 and v / 12.92 or ((v + .055) / 1.055) ^ 2.4 end
    return .2126 * linear(c.r) + .7152 * linear(c.g) + .0722 * linear(c.b)
end

-- Some palettes have an error color that is too dark for small text. Lift it to a contrast of 4.5 on a row.
local function readable(c)
    local row = light(COLORS.row)
    for _ = 1, 20 do
        if (light(c) + .05) / (row + .05) >= 4.5 then return end
        c.r, c.g, c.b = c.r + (1 - c.r) * .1, c.g + (1 - c.g) * .1, c.b + (1 - c.b) * .1
    end
end

local function sync()
    local style = T.themes.Style()
    T.themed = next(style) ~= nil
    for name, c in pairs(CLASSIC) do
        local v, out = style[name] or c, COLORS[name]
        out.r, out.g, out.b = v[1], v[2], v[3]
    end
    if T.themed then for _, name in ipairs(INK) do readable(COLORS[name]) end end
end

local function themes()
    if not T.themes then
        T.themes = B.Call("NewThemes", {
            get = function() return ns.Core.Settings().theme end,
            set = function(id) return ns.Settings.SetValue("theme", id) end,
            applied = function() ns.Settings.Repaint() end,
            strings = { applying = L["Applying theme"] },
        })
        if T.themes then sync() end
    end
    return T.themes
end

-- The style of a window that follows the theme. Pass it to LTT unchanged.
function T.Style() return themes() and T.themes.Style() end
function T.Choices() return themes() and T.themes.Field().choices end
function T.Selected() return themes() and T.themes.Selected() end

-- The player's own window color wins over the theme.
function T.Surface() return ns.Core.Settings().surface or COLORS.surface end

-- A dark fill with a hint of a signal color.
function T.Tint(name)
    local s, c = COLORS.surface, COLORS[name]
    return { r = s.r * .82 + c.r * .18, g = s.g * .82 + c.g * .18, b = s.b * .82 + c.b * .18 }
end

function T.Hex(name)
    local c = COLORS[name]
    return ("|cff%02x%02x%02x"):format(math.floor(c.r * 255 + .5), math.floor(c.g * 255 + .5), math.floor(c.b * 255 + .5))
end

function T.Set(fs, name)
    local c = COLORS[name]
    fs:SetTextColor(c.r, c.g, c.b)
end

local function same(a, b) return type(a) == "number" and type(b) == "number" and math.abs(a - b) < .002 end

local function dress(fs, d)
    local r, g, b = fs:GetTextColor()
    local untouched = same(r, d.now[1]) and same(g, d.now[2]) and same(b, d.now[3])
    local c = COLORS[d.group or T.themed and d.font]
    d.now = c and { c.r, c.g, c.b } or d.own
    -- A draw that colored this text since owns it.
    if untouched and not (same(r, d.now[1]) and same(g, d.now[2]) and same(b, d.now[3])) then
        local alpha = fs:GetAlpha()
        fs:SetTextColor(d.now[1], d.now[2], d.now[3])
        fs:SetAlpha(alpha)
    end
end

-- Text without a color of its own follows its game font: gold is a heading, white is text.
function T.Text(fs, font, group)
    if type(fs.GetTextColor) ~= "function" then return end
    -- The font object knows its color before the text has one.
    local object = ns.Adapter.Resolve(font)
    local own = { (type(object) == "table" and object.GetTextColor and object or fs):GetTextColor() }
    local d = { own = own, now = own, group = group, font = font:find("Highlight") and "text" or font:find("Normal") and "heading" or nil }
    T.texts[fs] = d
    dress(fs, d)
end

-- Gives a text its resting color again.
function T.Reset(fs)
    local d = T.texts[fs]
    if d then fs:SetTextColor(d.now[1], d.now[2], d.now[3]) end
end

-- Shows the saved theme after a change of the choice or the profile.
function T.Refresh()
    if not themes() then return end
    sync()
    for fs, d in pairs(T.texts) do dress(fs, d) end
    T.themes.Refresh()
end
