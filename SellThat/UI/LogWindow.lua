-- Scrollable, copyable log window opened by /st log (instead of spamming chat).
-- LTT owns the log, read-only snapshots and confirmation.
local _, ns = ...
local A, L, W = ns.Adapter, ns.L, ns.Widgets
local LW = { W = 600, H = 400 }
ns.LogWindow = LW

-- Sanitize before filtering so a search cannot reveal hidden values.
-- Preserve known diagnostic categories without trusting arbitrary area names.
local areas = {core=true, profile=true, sweep=true, audit=true, prices=true, quickscan=true,
    probe=true, loop=true, flips=true, merchant=true, money=true, settings=true, ui=true,
    auctionator=true, keepthat=true, checkthat=true, mail=true, tooltip=true, rebuild=true}
local function displayLine(line)
    local prefix,level,body=line:match("^(%d%d:%d%d:%d%d %[SellThat%] %[(%u+)%] )(.*)$")
    if not prefix then prefix,level,body="","INFO",line end
    if level=="INFO" then
        if body=="[core] login" or body:match("^%[sweep%] items=%d+ fresh=%d+$")
            or body:match("^%[audit%] checks=%d+ problems=%d+$")
            or body:match("^%[merchant%] visit [%l_=%d ]+$") then return line,true end
        if body:match("^%[quickscan%] done scanned=%d+/%d+ updated=%d+ gone=%d+ deals=%d+ elapsed=%d+%.%ds$")
            or body:match("^%[prices%] trimmed days=%d+ items=%d+ bytes=%d+$") then return line end
    elseif level~="TRACE" and level~="DEBUG" and level~="WARN" and level~="ERROR" and level~="FATAL" then
        prefix=""
    end
    local area=body:match("^%[([a-z]+)%] ")
    if areas[area] then prefix=prefix.."["..area.."] " end
    return L["%sDetails hidden."]:format(prefix)
end

local function visibleEvents()
    return LW.shareable or L["No shareable events in this filter."]
end

-- NewWindow measures the actions before it calls render. Use the same
-- snapshot for the controls, text, and export until the next refresh.
local function prepare()
    local lines,visible,safe=ns.Log.Lines(),{},{}
    local query=(LW.query or ""):lower()
    for _,line in ipairs(lines) do
        local text,shareable=displayLine(line)
        if query=="" or text:lower():find(query,1,true) then
            visible[#visible+1]=text
            if shareable then safe[#safe+1]=text end
        end
    end
    LW.visible,LW.empty=visible,#lines==0
    LW.text = LW.empty and L["The log is empty."] or #visible==0 and L["No matching events."] or table.concat(visible,"\n")
    LW.shareable = #safe>0 and table.concat(safe,"\n") or nil
    LW.clearReason = not ns.Libraries.Provider(17,"NewConfirmation")
        and L["Clear needs confirmation. Update SellThat and reload."] or nil
end

local function logStatus()
    if LW.unavailable then return L["Log unavailable. Close and reopen /st log."] end
    if LW.clearReason then return LW.clearReason end
    if #LW.visible == 0 then return LW.empty and L["The log is empty."] or L["No matching events."] end
    if not LW.shareable then return L["No shareable events in this filter."] end
    return ns.Log.Status()
end

function LW.Refresh()
    prepare()
    if LW.shared then LW.shared.Refresh() end
end

function LW.Changed()
    if LW.pending or not LW.frame or not LW.frame:IsShown() then return end
    LW.pending = true
    local function update()
        LW.pending = nil
        if LW.frame:IsShown() then pcall(LW.Refresh) end
    end
    if not A.After(0, update) then update() end
end

function LW.Status()
    local s, auctions = ns.Core.Settings(), ns.Core.AuctionsOn()
    if A.SelfFound() and not s.vendorsEnabled then return L["Auction House features are paused for this Self-Found character."] end
    if not (auctions or s.vendorsEnabled) then return L["Both features are off. Open /st settings."] end
    local mode = not auctions and L["Vendors only"]
        or s.vendorsEnabled and L["Vendors and Auction House"] or L["Auction House"]
    -- A loaded KeepThat that cannot answer holds every merchant sale.
    if not auctions and ns.KeepThat.Detect() and not ns.KeepThat.CanCheck() then
        return L["%s · %s"]:format(mode, ns.Integrations.Enabled("keepthat")
            and L["Merchant sales are on hold. Update KeepThat, then /reload."]
            or L["Merchant sales are on hold. Turn on Enable KeepThat."])
    end
    local nextStep
    local today = ns.Core.Today()
    if A.SelfFound() then nextStep = L["Visit a merchant."]
    elseif not ns.Integrations.Active("auctionator") then
        nextStep = L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."]
    elseif today and ns.db.scan.day == today then
        nextStep = not auctions and L["Prices are from today. Visit a merchant."]
            or s.vendorsEnabled and L["Prices are from today. Visit a merchant or the Auction House."]
            or L["Prices are from today. Open the Auction House."]
    else
        nextStep = not auctions and L["Visit a merchant."] or L["Run Full Scan in Auctionator."]
    end
    return L["%s · %s"]:format(mode,nextStep)
end

local function summary()
    local lines = { ns.Libraries.Report(), LW.Status(), ns.Log.Status() }
    local build, _, _, interface = A.Call("GetBuildInfo")
    lines[#lines+1] = ("client=%s interface=%s scope=%s foundation=%s"):format(build or "-",interface or "-",
        ns.Core.CharacterProfileOn() and "character" or "account", tostring(ns.CheckThat.FoundationActive()))
    local stats = ns.Core.lastSweep
    lines[#lines+1] = ("fresh=%s"):format(stats and stats.fresh or "-")
    for _,key in ipairs({"auctionator","keepthat","outside","checkthat"}) do
        local status = ns.Integrations.Status(key)
        lines[#lines+1] = key.."="..(status:match("^failed") and "failed" or status)
    end
    -- Counts only: held reasons, appearance answers and judged stacks of the last merchant visit.
    lines[#lines+1] = "merchant "..(ns.Merchant.lastSummary or "-")
    -- Never include an exception message, custom name or character identifier.
    local area = ns.Log.lastFailure
    if area then lines[#lines+1] = "failure="..(areas[area] and area or "other") end
    return table.concat(lines,"\n")
end

local function closeCopy()
    if LW.copy then pcall(LW.copy.Close) end
    LW.copy = nil
end

function LW.Copy(scope)
    local title, text
    if scope == false then title, text = L["Library versions"], ns.Libraries.Report()
    elseif scope == "visible" then title, text = L["Visible events"], visibleEvents()
    else title, text = L["SellThat debug report"], summary() end
    -- LibStub can replace the constructor in place between two previews.
    closeCopy()
    local copy=ns.Libraries.Provider(17,"NewCopyWindow") and ns.Libraries.Call("NewCopyWindow",nil,{
        native=true,compactActions=true,selectTitle=L["Select all"],style=ns.Theme.Style(),closeStyle=ns.Libraries.CloseStyle(),
    })
    if type(copy) == "table" and type(copy.Close) == "function" then
        LW.copy = copy
        local ok, shown = pcall(copy.Show, "diagnostics", title, text, L["Press Ctrl+A to select everything, then Ctrl+C to copy."])
        if ok and shown then return true end
        closeCopy()
    end
    A.Print(L["Log unavailable. Close and reopen /st log."])
    return false
end

function LW.ProfileChanged()
    closeCopy()
    if LW.confirmation then LW.confirmation.Close() end
end

local function confirmClear(accept, cancel)
    if not LW.frame or not LW.frame:IsVisible() then return false end
    LW.confirmation = LW.confirmation or ns.Libraries.Widget("NewConfirmation","Open Close Refresh",LW.frame,{style=ns.Theme.Style()})
    if not LW.confirmation then return false end
    local scope, history, writer = ns.db.settings, ns.db.log, ns.Log.Logger()
    local function current()
        return ns.db.settings == scope and ns.db.log == history and ns.Log.Logger() == writer
            and LW.frame:IsVisible(), L["Unavailable"]
    end
    return LW.confirmation.Open({
        title=L["Clear the recording?"], label=L["SellThat Log"],
        summary=L["This removes all recorded events, also the hidden ones. Sales, settings and profiles stay."],
        confirmTitle=L["Clear recording"],cancelTitle=L["Cancel"],canConfirm=current,
        confirm=function()
            if not current() then return cancel() end
            accept()
            if #ns.Log.Lines() == 0 then A.Print(L["Recording cleared."]) end
        end,
        cancel=cancel,
    }) == true
end

function LW.Command(clear)
    local active = ns.Log.Logger()
    if clear then
        if not LW.frame or not LW.frame:IsVisible() then
            if not LW.Open() then return false end
        end
        if LW.confirmation and LW.confirmation.frame:IsShown() then return true end
    end
    if active then
        return active.HandleCommand(clear and "log clear" or "log", {show=LW.Open,confirmClear=confirmClear})
    end
    if not clear then return LW.Open() end
    return confirmClear(function() ns.db.log = {}; LW.Refresh() end, function() end)
end

local function requestClear()
    local ok, shown = pcall(LW.Command,true)
    if not ok or not shown then A.Print(L["Log unavailable. Close and reopen /st log."]) end
end

local function sharedLog()
    local B = ns.Libraries
    if not B or not B.Widget then return end
    local function tab(direction)
        local v=LW.shared
        if not v or not B.Provider(17,"NewWindow") or type(v.FocusAction)~="function"
            or type(v.BlurAction)~="function" or A.InCombat() then return end
        v.BlurAction()
        for i=1,5 do
            if v.FocusAction(direction==-1 and 6-i or i) then return end
        end
    end
    local function render(body,w,v,available)
        if LW.unavailable then return 1 end
        if not LW.search then
            LW.search = B.Widget("NewControl","Refresh",body,{
                kind="search",tip=L["Search log"],width=w,
                get=function() return LW.query or "" end,
                set=function(value) LW.query=value; v.scroll:SetVerticalScroll(0); LW.Refresh() end,
                nextField=tab,
            })
        end
        if not LW.history then
            LW.history=B.Widget("NewMultiline","Refresh SelectAll",body,{
                mode="history",get=function() return LW.text end,
                nextField=tab,escape=v.Close,
            })
        end
        if not LW.search or not LW.history then
            LW.unavailable=true
            if LW.search then LW.search.frame:Hide() end
            if LW.history then LW.history.frame:Hide() end
            return 1
        end
        LW.search.frame:Show()
        LW.history.frame:Show()
        W.Rect(LW.search.frame,body,0,0)
        local top=LW.search.Refresh(w)+6
        W.Rect(LW.history.frame,body,0,top)
        return top+assert(LW.history.Refresh(w,nil,math.max(0,available-top)))
    end
    local v=B.Widget("NewWindow","Open Close Refresh",{
        title=L["SellThat Log"],width=LW.W,height=LW.H,style=ns.Theme.Style(),render=render,status=logStatus,compactActions=true,
        closeStyle=B.CloseStyle(),
        actions={
            {title=L["Refresh"],run=function() LW.unavailable=nil; LW.Refresh() end},
            {title=L["Select all"],disabled=function() return (LW.unavailable or #LW.visible==0) and logStatus() end,
                run=function() LW.history.SelectAll() end},
            {title=L["Clear"],disabled=function() return LW.unavailable and logStatus() or LW.clearReason end,run=requestClear},
            {title=L["Support summary"],run=function() LW.Copy() end},
            {title=L["Visible events"],disabled=function() return not LW.shareable and logStatus() end,
                run=function() LW.Copy("visible") end},
        },
    })
    if not v then return end
    LW.shared,LW.frame=v,v.frame
    return v
end

function LW.Open()
    prepare()
    local lib=ns.Libraries.Provider(17,"NewWindow")
    if LW.shared and (not lib or lib.NewWindow~=LW.factory) then
        LW.shared.Close()
        LW.frame,LW.shared,LW.search,LW.history,LW.confirmation=nil,nil,nil,nil,nil
    end
    if not lib then return false end
    LW.factory,LW.unavailable=lib.NewWindow,nil
    local v = LW.shared or sharedLog()
    if not v then return false end
    local ok, result = pcall(v.Open)
    if LW.unavailable and ok then v.Refresh() end
    if not ok or result == false then
        v.Close()
        return false
    end
    return true
end
