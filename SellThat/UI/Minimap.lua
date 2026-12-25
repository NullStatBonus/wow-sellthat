-- Minimap button and Blizzard Addon Compartment entry so players can always find and open SellThat.
-- Left-click: toggle /st report. Right-click: open Settings. Shift-click: run price scan. Drag: move around ring.
local _, ns = ...
local A, L, Fmt = ns.Adapter, ns.L, ns.Format
local M = { ICON = "Interface\\Icons\\INV_Misc_Coin_02", RADIUS = 80 }
ns.Minimap = M

local function position(btn, angle)
    local rad = math.rad(angle or 220)
    local x = math.cos(rad) * M.RADIUS
    local y = math.sin(rad) * M.RADIUS
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", A.Minimap(), "CENTER", x, y)
end

local function dataStatusLine()
    local now = ns.Core and ns.Core.Now()
    local parts = {}
    if ns.db and ns.db.scan and ns.db.scan.time and now then
        parts[#parts + 1] = L["Last scan: %s"]:format(Fmt.Since(math.max(0, now - ns.db.scan.time)))
    end
    if ns.OutsideData and ns.Integrations and ns.Integrations.Active("outside") then
        local gen = ns.OutsideData.GeneratedAt and ns.OutsideData.GeneratedAt()
        if gen and now then
            parts[#parts + 1] = L["Outside data: %s"]:format(Fmt.Since(math.max(0, now - gen)))
        end
    end
    if #parts == 0 then return L["No price scan on record yet."] end
    return table.concat(parts, "  ·  ")
end

local function showTip(btn)
    if ns.db and ns.db.settings.auctionsEnabled == false then
        A.ShowTooltip(btn, { { L["SellThat"] }, { dataStatusLine() }, { L["Settings"] } }, "ANCHOR_LEFT")
        return
    end
    A.ShowTooltip(btn, {
        { dataStatusLine(), 0.94, 0.75, 0.35, true },
        { L["SellThat"], 0.85, 0.83, 0.79 },
        { " ", 1, 1, 1, false },
        { L["Left-click: Open report"], 1, 1, 1, false },
        { L["Right-click: Open settings"], 1, 1, 1, false },
        { L["Shift-click: Scan prices"], 1, 1, 1, false },
        { L["Drag: Move button"], 0.65, 0.63, 0.59, false },
    }, "ANCHOR_LEFT")
end

local function hideTip()
    A.HideTooltip()
end

local function onClick(button)
    if ns.db and ns.db.settings.auctionsEnabled == false then return ns.Settings.Open("home") end
    if A.ShiftDown() then
        local finished = false
        local ok = ns.Core and ns.Core.Sweep("command", function(_, stats)
            finished = true
            A.Print(ns.Core.ScanSummary(stats))
        end)
        if not ok then A.Print(L["No price source is active."])
        elseif not finished then A.Print(L["Scanning prices."]) end
        return
    end
    if button == "RightButton" then
        if ns.Settings then ns.Settings.Open() end
    else
        if ns.View then ns.View.Toggle() end
    end
end

function M.Build()
    if M.button then return M.button end
    local mm = A.Minimap()
    if not mm then return nil end
    local b = A.CreateFrame("Button", "SellThatMinimapButton", mm)
    if not b then return nil end
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(M.ICON)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    if b.SetHighlightTexture then
        b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    end

    b:SetScript("OnClick", function(_, button) onClick(button) end)
    b:SetScript("OnEnter", function(self) showTip(self) end)
    b:SetScript("OnLeave", hideTip)
    b:SetScript("OnDragStart", function(self)
        self._dragging = true
        self:SetScript("OnUpdate", function()
            local mx, my = A.Method(mm, "GetCenter")
            local cx, cy = A.CursorPosition()
            local scale = A.Method(mm, "GetEffectiveScale") or 1
            if mx and my and cx and cy then
                local deg = math.floor(math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx)) % 360)
                if deg ~= self._lastDeg then
                    self._lastDeg = deg
                    local s = ns.Core and ns.Core.Settings() or (ns.db and ns.db.settings)
                    if s then s.minimapAngle = deg end
                    position(self, deg)
                end
            end
        end)
    end)
    local function stopDrag(self)
        self._dragging = nil
        self._lastDeg = nil
        self:SetScript("OnUpdate", nil)
    end
    b:SetScript("OnDragStop", stopDrag)
    b:SetScript("OnHide", stopDrag)

    M.button = b
    return b
end

function M.Refresh()
    local s = ns.Core and ns.Core.Settings() or ns.Defaults.settings
    if s.minimap == false then
        if M.button then M.button:Hide() end
        return
    end
    local b = M.Build()
    if not b then return end
    position(b, s.minimapAngle or 220)
    b:Show()
end

local function registerCompartment()
    if M.compartmentRegistered then return end
    M.compartmentRegistered = A.RegisterAddonCompartment({
        text = L["SellThat"],
        icon = M.ICON,
        notCheckable = true,
        func = function(_, menuInputData, _, _, mouseButton)
            local btn = type(menuInputData) == "table" and menuInputData.buttonName or mouseButton
            onClick(btn)
        end,
    })
end

A.OnEvent("PLAYER_LOGIN", function()
    pcall(M.Refresh)
    pcall(registerCompartment)
end)
