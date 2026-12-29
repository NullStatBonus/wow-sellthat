-- LTT owns the themes and recolors its own windows. This file gives SellThat's own text and fills the same colors.
local _, ns = ...
local L, B, A = ns.L, ns.Libraries, ns.Adapter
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

-- The player's look: opacity, size and window color. LTT keeps it from minor 21 on. An older LTT leaves it in the old settings.
local LOOK = { bgAlpha = "opacity", textAlpha = "textOpacity", iconAlpha = "iconOpacity", reportScale = "scale", surface = "color" }
T.LOOK = LOOK

-- The old settings use percent and { r, g, b }.
local function field(key, value)
    if key == "surface" then
        return type(value) == "table" and type(value.r) == "number" and type(value.g) == "number" and type(value.b) == "number"
            and { math.max(0, math.min(1, value.r)), math.max(0, math.min(1, value.g)), math.max(0, math.min(1, value.b)) } or nil
    end
    if type(value) ~= "number" or value ~= value then return end
    if key == "reportScale" then return math.max(.25, math.min(2.5, value / 100)) end
    return math.max(0, math.min(1, value / 100))
end

-- Moves the look of a profile to LTT once. The old values stay for an older version.
local function migrate(s)
    if type(s.look) == "table" and s.look.migrated then return end
    local old = {}
    for key, name in pairs(LOOK) do
        local value = field(key, s[key])
        if value ~= 1 then old[name] = value end
    end
    T.tab.Migrate(old)
end

local function sync()
    if T.tab then
        local s = ns.Core.Settings()
        migrate(s)
        T.owner, T.look = s, T.tab.Look()
        local c = T.look.color
        T.own = c and { r = c[1], g = c[2], b = c[3] }
    end
    local style = T.themes.Style()
    T.themed = style.text ~= nil -- Black changes only the fill
    for name, c in pairs(CLASSIC) do
        local v, out = style[name] or name == "surface" and style["surface.panel.fill"] or c, COLORS[name]
        out.r, out.g, out.b = v[1], v[2], v[3]
    end
    if T.themed then for _, name in ipairs(INK) do readable(COLORS[name]) end end
end

local function themes()
    if not T.themes and ns.db then
        local strings = { applying = L["Applying theme"], classic = L["Classic"] }
        local black = { { id = "black", title = L["Black"], style = { ["surface.panel.fill"] = { 0, 0, 0 } } } }
        local function get() return ns.Core.Settings().theme end
        local function set(id) return ns.Settings.SetValue("theme", id) end
        -- One controller for the Theme tab and every window.
        T.themes = B.Call("NewThemes", {
            id = "SellThat", addon = L["SellThat"], saved = SellThatDB, get = get, set = set, strings = strings, themes = black,
            look = function()
                local s = ns.Core.Settings()
                if type(s.look) ~= "table" then s.look = {} end
                return s.look
            end,
            -- Paint only. Settings.Changed would stop a sale that runs.
            applied = function()
                T.Refresh()
                if ns.Window then ns.Window.Position() end
                ns.Settings.Repaint()
            end,
        })
        if T.themes and T.themes.SettingsTab and T.themes.Migrate then T.tab = T.themes end
        if T.themes then sync() end
    end
    return T.themes
end

-- One look value in the units of the old settings: percent, or { r, g, b } or nil for the window color.
function T.Get(key)
    if not (themes() and T.tab) then return ns.Core.Settings()[key] end
    if T.owner ~= ns.Core.Settings() then sync() end
    if key == "surface" then return T.own end
    return math.floor((T.look[LOOK[key]] or 1) * 100 + .5)
end

-- Changes what shows now: the shared look when the player joined it.
function T.Put(key, value)
    if not (themes() and T.tab) then ns.Core.Settings()[key] = value; return end
    local v = field(key, value)
    if v == nil then v = false end -- false clears the field
    T.tab.SetLook({ [LOOK[key]] = v })
    sync()
end

function T.Alpha(key) return (T.Get(key) or 100) / 100 end

-- The style of a window that LTT paints with the theme, size, color and opacity.
-- An old profile can have a text opacity below the slider's 20%. LTT then leaves out opacity and size,
-- or nobody could read Settings or a question. LTT reads look again at each change.
local WHOLE = setmetatable({}, { __index = function(_, key)
    if key == "look" and T.tab and (T.tab.Look().textOpacity or 1) < .2 then return false end
end })
function T.Style() return themes() and T.themes.Style(WHOLE) end

-- The style of a window whose size and opacity SellThat sets itself.
local PAINTED = { look = false }
function T.PaintedStyle() return themes() and T.themes.Style(PAINTED) end
function T.Choices() return themes() and T.themes.Field().choices end
function T.Selected() return themes() and T.themes.Selected() end

-- The player's own window color wins over the theme.
function T.Surface() return T.Get("surface") or COLORS.surface end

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
