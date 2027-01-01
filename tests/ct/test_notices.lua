-- Two messages are shared notices. Without them each message stays in chat.
local ct = ...
local H = require("helpers")

ct.test("notices: a message is a notice and not a chat line", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, sent, chat = ctx.ns, {}, {}
    ns.Adapter.Print = function(text) chat[#chat + 1] = text end
    local source = assert(ns.Notices.Join())
    local real = source.Send
    source.Send = function(n) sent[#sent + 1] = n; return real(n) end
    ns.Notices.Show("flip_arrived", "flip-1", "A|B", "detail", "whole")
    ctx.eq(#sent, 1); ctx.eq(#chat, 0)
    ctx.eq(sent[1].title, "A||B"); ctx.eq(sent[1].type, "flip_arrived")
    source.Send = function() return false, "full" end
    ns.Notices.Show("flip_arrived", "flip-1", "A", "detail", "whole")
    ctx.eq(chat[1], "whole", "a refused notice stays in chat")
    source.Send = function() return true, "muted" end
    ns.Notices.Show("flip_arrived", "flip-1", "A", "detail", "whole")
    ctx.eq(#chat, 1, "a muted notice stays quiet")
end)

ct.test("notices: an older library leaves the message in chat", function(ctx)
    local ns, chat = ctx.ns, {}
    ns.Notices.source.Release()
    ns.Notices.source = nil
    local call = ns.Libraries.Call
    ns.Libraries.Call = function(name, ...) if name ~= "RegisterNotices" then return call(name, ...) end end
    ctx.fire("PLAYER_LOGIN")
    ns.Adapter.Print = function(text) chat[#chat + 1] = text end
    ns.Notices.Show("listings_changed", "listings", "t", "d", "whole")
    ctx.eq(chat[1], "whole")
    ctx.eq(ns.Notices.Tab(), nil)
end)

ct.test("notices: a library that fails never stops a profile change", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, chat = ctx.ns, {}
    ns.Notices.source.SetScope = function() error("broken") end
    ctx.eq(ns.Core.SwitchProfile("Other"), "Other")
    ns.Adapter.Print = function(text) chat[#chat + 1] = text end
    ns.Notices.Show("listings_changed", "listings", "t", "d", "whole")
    ctx.eq(chat[1], "whole")
end)

ct.test("notices: the settings follow the profile", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local C, source = ctx.ns.Core, assert(ctx.ns.Notices.Join())
    local function locked() return source.Look(false).locked == true end
    ctx.ok(source.SetLook({ locked = true }, false))
    ctx.ok(locked())
    ctx.ok(C.SwitchProfile("Other")); ctx.ok(not locked(), "a new profile starts new")
    ctx.ok(C.CopyProfile("Default")); ctx.ok(locked(), "a copy keeps them")
    C.ResetProfile(); ctx.ok(not locked(), "a reset starts again")
    ctx.ok(C.SwitchProfile("Default")); ctx.ok(locked(), "the first profile kept its own")
end)

ct.test("notices: Appearance has the tab after Theme", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S = ctx.ns.Settings
    S.Open("appearance")
    for _ = 1, 5 do ctx.advance(.1) end
    S.shared.tabs.buttons[2]:Click()
    for _ = 1, 5 do ctx.advance(.1) end
    ctx.ok(H.shows(S.frame, "Notices")); ctx.ok(H.shows(S.frame, "Show in its own group"))
    ctx.eq(ctx.entry("failures"), "none")
end)
