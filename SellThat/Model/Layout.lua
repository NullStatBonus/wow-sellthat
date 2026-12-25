-- Report geometry as plain numbers (docs/ux-layout.md): host rectangles, the row cells, the detail pane, the finance
-- slots and drawer bounds. Pure Lua, no frames and no money: UI/Report.lua,
-- UI/Widgets.lua, UI/Window.lua and UI/SellBar.lua place frames from these numbers, and tests check them.
local _, ns = ...
local Lay = { WIDE_MIN = 708, ROW_H = 40, SECTION_H = 24, BUDGET_H = 28, STEP = 4, NAV_H = 24 }
ns.Layout = Lay

-- The host's free interior for the report: x, y, right margin, bottom margin inside the outer frame.
Lay.HOSTS = {
    era = { x = 20, y = 72, right = 8, bottom = 36 },
    forever = { x = 8, y = 28, right = 8, bottom = 8 },
}

-- x, y, w, h of the report R inside an outer frame of outerW x outerH (right and bottom margins stay fixed).
function Lay.Host(kind, outerW, outerH)
    local h = Lay.HOSTS[kind]
    return h.x, h.y, outerW - h.x - h.right, outerH - h.y - h.bottom
end

-- The shared report keeps a single content column until it can fit a real inspector.
function Lay.Sidebar(w)
    return w >= 600 and math.max(144, math.min(180, math.floor(w * 0.19))) or 0
end

Lay.BANNER_H = 28

function Lay.Opp(W, H)
    local compact = H < 420
    local gap = H < 290 and 4 or 8
    local stepH = H < 290 and 32 or 38
    local y = 32 + gap
    local stepper = { 8, y, W - 16, stepH }
    y = y + stepH + gap
    local filter = { 8, y, W - 16, W<546 and 56 or 28 }
    y = y + filter[4] + gap
    local status = { 8, y, W - 16, 16 }
    y = y + 16 + gap
    local split = W >= 624
    local dw = split and math.min(340, math.floor(W * 0.34)) or W - 16
    local C = W - 44 - (split and dw + 6 or 0)
    local header = { 8, y, C, 20 }
    y = y + 20
    local D = H - header[2] - 8
    local listH = H - y - 8
    return {
        C = C, D = D, listH = listH, compact = compact, split = split,
        stepper = stepper, filter = filter, status = status,
        header = header, list = { 8, y, C + 28, listH },
        detail = { W - 8 - dw, H - 8 - D, dw, D },
        pane = { 8, 4, dw - 36, D - 8 },
    }
end

-- The first-line cells, left to right: { x, w } per key. Wide adds the unit prices and the trend (536 fixed units),
-- compact keeps 300 and gives the rest to the name.
local ORDER = { "icon", "name", "qty", "basis", "sale", "profit", "margin", "trend", "action" }
local FIXED = { icon = 32, qty = 40, basis = 84, sale = 84, profit = 100, margin = 64, trend = 68, action = 64 }
Lay.CELL_ORDER = ORDER

function Lay.Cells(C, wide)
    local fixed, widths = 0, {}
    for key,w in pairs(FIXED) do
        if not wide and (key=="basis" or key=="sale" or key=="trend") then w=0 end
        if C<354 and key=="margin" then w=0 end
        if C<280 then
            if key=="profit" then w=80 elseif key=="qty" then w=30 end
        end
        widths[key]=w
        fixed=fixed+w
    end
    local cells,x={},0
    for _,key in ipairs(ORDER) do
        local w=widths[key] or (C-fixed)
        cells[key] = { x = x, w = w }
        x = x + w
    end
    cells.total = x
    return cells
end

-- Wide mode: the usable width is at least 708 and the measured text fits (fits is false when it does not).
function Lay.IsWide(C, fits) return C >= Lay.WIDE_MIN and fits ~= false end

-- A body text of a cell: 2 units in from each edge, line 1 at y 2, 18 high.
function Lay.Text(cell) return cell.x + 2, 2, math.max(0, cell.w - 4), 18 end

-- Second line of a row: confidence, age and source, badges. The badges take the rest up to 36 before the edge.
function Lay.Second(C)
    if C < 308 then
        return { conf={x=34,w=52}, age={x=90,w=math.max(0,C-158)}, badges={x=C-64,w=0} }
    end
    if C < 500 then
        return { conf = { x = 34, w = 72 }, age = { x = 110, w = 102 }, badges = { x = 216, w = C - 284 } }
    end
    return { conf = { x = 34, w = 84 }, age = { x = 122, w = 176 }, badges = { x = 302, w = math.max(0, C - 370) } }
end

-- The Sell/Buy button inside the row.
function Lay.Action(C) return C - 62, 7, 60, 24 end

-- The scroll child height: never below its viewport, grows with the measured content.
function Lay.Extent(viewH, contentH) return math.max(viewH, contentH) end

-- Finance: F = W - 36. Money slots 136 wide from F 700, else 120; Source takes the rest.
function Lay.Fin(W, H)
    local F = W - 36
    local money = F >= 700 and 136 or math.min(120, math.floor((F - 124) / 3))
    -- the Chart / Daily values pair moves to its own line when it would meet the range menu
    local scope,range=math.min(176,math.floor((W-20)/2)),math.min(156,math.floor((W-20)/2))
    local stacked = W - 204 < 344 + 4
    local y0 = 32
    local top = stacked and (y0 + 84) or (y0 + 56) -- source selectors stay above the scroll
    local viewH = math.max(40, H - top - 8)
    return {
        F = F, money = money, source = F - 3 * money, stacked = stacked,
        scope = { 8, y0, scope, 24 }, range = { 12+scope, y0, range, 24 },
        chart = { W - 204, stacked and (y0 + 28) or y0, 72, 24 }, values = { W - 128, stacked and (y0 + 28) or y0, 120, 24 },
        view = { 8, top, F, viewH }, bar = { W - 24, top, 16, viewH },
        closing = { 0, 0, F, 24 }, onHand = { 0, 0, 100, 24 }, coverage = { 0, 28, F, 16 }, title = { 0, 48, F, 20 },
        block = { 0, 72, F, 144 }, plot = { 88, 4, F - 100, 116 }, hi = { 0, 0, 84, 16 }, lo = { 0, 108, 84, 16 },
        t0 = { 88, 124, 120, 16 }, t1 = { F - 132, 124, 120, 16 },
        flowChart = 220, flowValues = 76,
        day = { 120, 144, math.max(0,F - 264) },
    }
end

-- Column x and width of the four source-table slots.
function Lay.Slots(F, money)
    local src = F - 3 * money
    return { { 0, src }, { src, money }, { src + money, money }, { src + 2 * money, money } }
end
