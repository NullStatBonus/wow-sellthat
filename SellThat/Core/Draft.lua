-- Draft evaluations for the Settings pages (docs/ux-settings-v2.md section C): the bags and the scan evaluated under a
-- draft's settings without touching a live row, the live plan, the saved prices or any stack. Everything reads the same
-- observations Core.Refresh reads. Game state comes only through Core, Adapter and the Draft model.
local _, ns = ...
local A, F, D, Core = ns.Adapter, ns.Flips, ns.Draft, ns.Core

Core.DRAFT_CHUNK = 400

local function thresholds(s) return { minProfit = s.minProfit, minMarginBp = s.minMarginBp } end

-- A session: evaluations of one draft over one reading of the bags. notify() runs when a pending buying plan arrives.
-- Reset() drops every result (a bag or purse change, or a new draft); a plan still being made for the old state is dropped.
function Core.DraftSession(notify)
    local sess = { sell = {}, buy = {}, queue = {}, token = {} }

    function sess.Reset()
        sess.sell, sess.buy, sess.snap, sess.queue, sess.token = {}, {}, nil, {}, {}
        sess.running = false
    end

    -- The sell rows for settings s, or nil while the bags cannot be read.
    function sess.Sell(s)
        if not (ns.db and Core.Today()) then return nil end
        local key = D.SettingsKey(s)
        if sess.sell[key] then return sess.sell[key] end
        if not sess.snap then sess.snap = Core.Snapshot({}) end
        sess.snap.house = Core.House(s)
        local rows = D.EvalSell(sess.snap, s, function(r) return Core.Rate(r, s, sess.snap.prices[r.itemID]) end,
            function(id) return ns.KeepThat.Hoard(id) or ns.OtherAddons.Hold(id) ~= nil end)
        for _, r in ipairs(rows) do
            if Core.IsIgnored(r.itemID) then r.shown = false end
        end
        sess.sell[key] = rows
        return rows
    end

    -- The plan summary under settings s: from the live plan when s is the live settings, by re-planning the cached
    -- candidates when only the budget differs, else from a chunked pass over the saved scan set (a later call returns it).
    function sess.Buy(s)
        local key = D.SettingsKey(s)
        local hit = sess.buy[key]
        if hit then return hit end
        local live = Core.Settings()
        local gold = A.Money()
        if key == D.SettingsKey(live) and ns.plan then
            sess.buy[key] = D.PlanSummary(ns.plan)
            return sess.buy[key]
        end
        if D.FlipKey(s) == D.FlipKey(live) and Core.flips and not Core.rebuilding then
            local shown = {}
            for _, r in ipairs(Core.flips) do
                if r.shown ~= false and not (r.conf and r.conf.hide) and not Core.IsIgnored(r.itemID) then
                    shown[#shown + 1] = r
                end
            end
            sess.buy[key] = D.PlanSummary(F.Plan(shown, F.ScanBudget(s, gold), thresholds(s)))
            return sess.buy[key]
        end
        for _, q in ipairs(sess.queue) do if q.key == key then return nil end end
        sess.queue[#sess.queue + 1] = { key = key, s = s, gold = gold }
        sess.Pump()
        return nil
    end

    -- A new edit: the passes still queued or running are for an older draft. Finished results are kept (they are keyed by settings).
    function sess.Supersede()
        sess.queue, sess.token, sess.running = {}, {}, false
    end

    -- Runs the queued scan passes one at a time, DRAFT_CHUNK items a frame.
    function sess.Pump()
        if sess.running or #sess.queue == 0 then return end
        local job, token = table.remove(sess.queue, 1), sess.token
        local day, ids = Core.Today(), ns.db.scanSet
        if not day then return end
        sess.running = true
        local i, out = 1, {}
        Core.RunChunks(function()
            local last, slice = math.min(#ids, i + Core.DRAFT_CHUNK - 1), {}
            for k = i, last do slice[#slice + 1] = ids[k] end
            for _, r in ipairs((Core.FlipRows(slice, day, job.s))) do
                r.shown = not (r.conf and r.conf.hide) and not Core.IsIgnored(r.itemID)
                out[#out + 1] = r
            end
            i = last + 1
            return i > #ids
        end, function()
            sess.running = false
            if token ~= sess.token then return end -- superseded: the draft or the bags changed meanwhile
            table.sort(out, ns.Engine.Better)
            local shown = {}
            for _, r in ipairs(out) do if r.shown then shown[#shown + 1] = r end end
            sess.buy[job.key] = D.PlanSummary(F.Plan(shown, F.ScanBudget(job.s, job.gold), thresholds(job.s)))
            if #sess.queue > 0 then sess.Pump() elseif notify then notify() end
        end, function(err)
            sess.running = false
            ns.Log.Failure("draft", err)
        end, function() return token == sess.token end)
    end

    return sess
end
