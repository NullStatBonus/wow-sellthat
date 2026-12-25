-- KeepThat (optional). Its public decision is tri-state. Older reports also
-- accept a legacy classification. Merchant actions need an explicit answer.
local _, ns = ...
local A = ns.Adapter

local K = {}
ns.KeepThat = K

function K.Detect() return A.IsAddOnLoaded("KeepThat") end

-- true when KeepThat marks the item as one to keep; false when it does not; nil when it cannot say.
function K.Hoard(itemID)
    if not ns.Integrations.Active("keepthat") then return nil end
    local bridge = A.Resolve("KeepThat_ShouldKeep")
    if type(bridge) == "function" then
        local ok, answer = pcall(bridge, itemID)
        if not ok then ns.Integrations.Fail("keepthat", answer); return nil end
        if type(answer) == "boolean" then return answer end
        return nil
    end
    local classify = A.Resolve("KeepThat.Classify")
    if type(classify) ~= "function" then return nil end
    local ok, result = pcall(classify, itemID)
    if not ok then ns.Integrations.Fail("keepthat", result); return nil end
    if type(result) == "table" then return result.endgame ~= nil or result.leveling ~= nil end
    if type(result) == "boolean" then return result end
    return nil
end

-- The legacy classifier alone cannot clear a merchant or auction sale.
function K.CanCheck()
    return ns.Integrations.Active("keepthat") and K.Detect() and type(A.Resolve("KeepThat_ShouldKeep")) == "function"
end

local function explicitLock(itemID)
    if type(A.Resolve("KeepThat_ShouldKeep")) ~= "function" then return "offline" end
    local keep = K.Hoard(itemID)
    if keep == nil then return "offline" end
    if keep then return "keep" end
end

-- Merchant sales always need clearance from a loaded KeepThat.
function K.MerchantLock(itemID)
    if K.Detect() then return explicitLock(itemID) end
end

-- Auctions allow standalone use and an explicit opt-out. Losing an active
-- provider or its public check must not turn prior clearance into permission.
function K.AuctionLock(itemID)
    local status = ns.Integrations.Status("keepthat")
    if status == "off" or status == "not detected" then return nil end
    if status ~= "working" or not K.Detect() then return "offline" end
    return explicitLock(itemID)
end

ns.Integrations.Register("keepthat", { setting = "keepThat", detect = K.Detect })
