-- Pure express mailbox queue (ST-011): orders collectable auction house mails (highest inbox index first so taking
-- mail from the end never shifts lower indices) and summarizes pending AH gold, purchases, and expired items.
local _, ns = ...
local M = {}
ns.MailQueue = M

local VALID_KIND = { sale = true, purchase = true, expired = true, cancelled = true }

-- mails = list of mail objects as returned by Adapter.InboxMail(i).
-- Returns { queue = { ... }, summary = { total, sales, purchases, expired, pendingGold } }.
function M.Build(mails)
    local q = {}
    local sum = { total = 0, sales = 0, purchases = 0, expired = 0, pendingGold = 0 }
    if type(mails) ~= "table" then return { queue = q, summary = sum } end

    for _, m in ipairs(mails) do
        -- Reject any COD mail (or malformed COD field) or untrusted/spoofed subject mail before queuing for 1-click collection.
        local codOk = type(m) == "table" and (m.cod == 0 or (m.cod == nil and m.trusted == nil and (m.kind == "sale" or m.kind == "purchase")))
        local trusted = type(m) == "table" and (m.trusted == true or (m.trusted == nil and (m.kind == "sale" or m.kind == "purchase")))
        if type(m) == "table" and VALID_KIND[m.kind] and trusted and codOk and type(m.index) == "number" and m.index >= 1 then
            local hasMoney = type(m.money) == "number" and m.money > 0
            local hasItems = type(m.items) == "number" and m.items > 0
            if hasMoney or hasItems then
                q[#q + 1] = {
                    index = m.index,
                    kind = m.kind,
                    itemID = m.itemID,
                    itemName = m.itemName,
                    money = hasMoney and m.money or 0,
                    items = hasItems and m.items or 0,
                    count = m.count,
                }
                sum.total = sum.total + 1
                if m.kind == "sale" then
                    sum.sales = sum.sales + 1
                    if hasMoney then sum.pendingGold = sum.pendingGold + m.money end
                elseif m.kind == "purchase" then
                    sum.purchases = sum.purchases + 1
                else
                    sum.expired = sum.expired + 1
                end
            end
        end
    end

    -- Highest inbox index first: collecting from the tail prevents inbox index shifting on subsequent clicks.
    table.sort(q, function(a, b) return a.index > b.index end)
    return { queue = q, summary = sum }
end
