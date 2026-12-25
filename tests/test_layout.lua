-- The layout sheet's numbers (docs/ux-layout.md) as Model/Layout.lua computes them: host rectangles, list and detail
-- sizes at the three reference sizes, row cells that touch and never overlap, the finance slots, and the shared drawer extent.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Layout.lua", ns)
local Lay = ns.Layout

-- Host rectangles.
local x, y, w, h = Lay.Host("era", 832, 447)
eq(x .. "," .. y .. "," .. w .. "," .. h, "20,72,804,339", "Era R")
x, y, w, h = Lay.Host("forever", 800, 538)
eq(x .. "," .. y .. "," .. w .. "," .. h, "8,28,784,502", "Forever R")
-- Both reference auction hosts show the inspector beside the list. It overlays small windows.
for _, w in ipairs({ 290, 340, 404, 500, 599, 600, 604, 704, 760, 784, 804, 980, 1440 }) do
    for _, h in ipairs({ 256, 339, 356, 502 }) do
        local width = w - Lay.Sidebar(w)
        for _, reminder in ipairs({ false, true }) do
            local available = h - (reminder and Lay.BANNER_H or 0)
            local g = Lay.Opp(width, available)
            eq(g.listH >= 40, true, "one full row fits")
            eq(g.C >= 246, true, "minimum list width")
            eq(g.pane[3] >= 172, true, "room for inspector controls")
            eq(g.detail[2] + g.detail[4], available - 8, "inspector bottom")
            if g.split then
                eq(g.list[1] + g.list[3] + 6, g.detail[1], "inspector beside list")
            else
                eq(g.detail[2],g.header[2],"compact inspector covers list and header")
            end
        end
    end
end
-- Cells: adjacent, in order, no overlap; the wide ones sum to C.
for _, C in ipairs({ 768, 748, 568, 708, 300, 246 }) do
    for _, wide in ipairs({ true, false }) do
      if not (wide and C < Lay.WIDE_MIN) then
        local cells = Lay.Cells(C, wide)
        local edge = 0
        for _, key in ipairs(Lay.CELL_ORDER) do
            local c = cells[key]
            eq(c.x, edge, ("C=%d wide=%s %s starts where the last ends"):format(C, tostring(wide), key))
            H.n = H.n + 1
            assert(c.w >= 0, "negative width " .. key)
            edge = c.x + c.w
        end
        eq(edge, C, ("C=%d wide=%s cells fill the row"):format(C, tostring(wide)))
      end
    end
end
local era = Lay.Cells(768, true)
eq(era.name.w, 232, "Era name cell")
eq(Lay.Cells(748, true).name.w, 212, "Forever name cell")
eq(Lay.Cells(568, false).name.w, 268, "standalone name cell")
eq(Lay.Cells(568, false).basis.w, 0, "compact has no unit prices")
eq(Lay.Cells(568, false).trend.w, 0, "and no trend")
eq(Lay.IsWide(707, true), false, "wide needs 708")
eq(Lay.IsWide(708, true), true, "wide at 708")
eq(Lay.IsWide(768, false), false, "and the text must fit")
local tx, ty, tw, th = Lay.Text(era.qty)
eq(tx .. "," .. ty .. "," .. tw .. "," .. th, "266,2,36,18", "body text is 2 in from each cell edge")
local s = Lay.Second(768)
eq(s.badges.w, 398, "Era badges")
eq(Lay.Second(748).badges.w, 378, "Forever badges")
eq(Lay.Second(568).badges.w, 198, "standalone badges")
eq(s.conf.x + s.conf.w + 4, s.age.x, "confidence and age do not touch")
eq(s.age.x + s.age.w + 4, s.badges.x, "age and badges do not touch")
local ax, ay, aw, ah = Lay.Action(768)
eq(ax .. "," .. ay .. "," .. aw .. "," .. ah, "706,7,60,24", "the action button")

-- Finance slots.
local g = Lay.Fin(804, 339)
eq(g.F, 768, "Era F")
eq(g.money, 136, "money slots 136 from F 700")
eq(g.source, 360, "Era source slot")
eq(Lay.Fin(784, 502).source, 340, "Forever source slot")
local st = Lay.Fin(604, 356)
eq(st.money, 120, "standalone money slot")
eq(st.source, 208, "standalone source slot")
eq(st.stacked, false, "the Chart pair fits beside the menus")
eq(Lay.Fin(500, 356).stacked, true, "a narrow report moves the pair to its own line")
eq(Lay.Fin(500, 356).view[2], 116, "the stacked controls clear the source selectors")
local slots = Lay.Slots(768, 136)
eq(slots[2][1], 360, "Received starts after Source")
eq(slots[4][1] + slots[4][2], 768, "four slots fill F")
eq(g.plot[3], 668, "Era plot width")
eq(Lay.Fin(784, 502).plot[3], 648, "Forever plot width")
eq(st.plot[3], 468, "standalone plot width")

eq(Lay.Extent(72, 40), 72, "a short text leaves the viewport height")
eq(Lay.Extent(72, 300), 300, "a long text grows the scroll child")

H.done()
