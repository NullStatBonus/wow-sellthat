-- The window already reserves its status and actions. Only search precedes history.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local function noop() end
local frame = { Show=noop }
local available, search, lines, room = 240, 28, 26
local function widget(name, _, options)
    if name == "NewWindow" then
        H.eq(options.compactActions, true, "compact log commands")
        H.eq(options.style, "theme", "the log follows the theme")
        H.eq(options.closeStyle, "glyph", "shared close icon on the log")
        return { frame=frame, Open=function() return true end, render=options.render }
    elseif name == "NewControl" then
        return { frame=frame, Refresh=function() return search end }
    end
    assert(name == "NewMultiline")
    return { frame=frame, Refresh=function(_, reason, height)
        H.eq(reason, nil, "history stays selectable")
        room = height
        return math.max(lines, height or 0)
    end }
end
local log = H.load("UI/LogWindow.lua", {
    L={}, Theme={Style=function() return "theme" end}, Log={Lines=function() return {} end},
    Libraries={Provider=function() return {} end, CloseStyle=function() return "glyph" end, Widget=widget, Call=function(name, _, options)
        H.eq(name, "NewCopyWindow", "shared snapshot")
        H.eq(options.compactActions, true, "compact copy commands")
        H.eq(options.rgb, nil, "no color of its own")
        H.eq(options.style, "theme", "the copy window follows the theme")
        H.eq(options.closeStyle, "glyph", "shared close icon on the copy window")
        return { Show=function() return true end, Close=noop }
    end, Report=function() return "versions" end},
    Widgets={Rect=noop, Surface=noop, Opacity=noop},
}).LogWindow
assert(log.Open())
local function render() return log.shared.render({}, 340, log.shared, available) end
H.eq(render(), 240, "short history fills remaining space")
H.eq(room, 206, "subtract search and its gap")
available, search, lines = 120, 40, 450
H.eq(render(), 496, "long history grows the window scroll child")
H.eq(room, 74, "recompute after resize")
available = 12
render()
H.eq(room, 0, "no negative room on a short screen")
assert(log.Copy(false))
H.done()
