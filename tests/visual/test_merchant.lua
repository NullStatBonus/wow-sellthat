local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()

ct.test("Merchant companion browser journey", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, ids, prices = ctx.ns, {}, {}
    for slot = 1, 17 do
        ids[slot] = 60000 + slot
        prices[ids[slot]] = 600
    end
    H.market(ctx, prices, {vendor = 637})
    H.history(ctx, ids, 580)
    ns.Adapter.ItemClass = function() return 7, 0, "" end
    if C_TooltipInfo then C_TooltipInfo.GetBagItem = function() return {lines={{leftText="Item"}}} end end
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and #ids or 0 end
    C_Container.GetContainerItemID = function(_, slot) return ids[slot] end
    C_Container.GetContainerItemInfo = function(_, slot)
        return {itemID=ids[slot], stackCount=1, isLocked=false, isBound=false, quality=0}
    end
    local requests = 0
    C_Container.UseContainerItem = function() requests = requests + 1 end

    local host = CreateFrame("Frame", "MerchantFrame", UIParent)
    host:SetSize(330, 454)
    host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -85)
    host:Show()
    ctx.fire("MERCHANT_SHOW")
    for _ = 1, 7 do ctx.advance(.1) end
    local u, visit = ns.MerchantUI, ns.Merchant.visit
    ctx.ok(u.panel and u.panel.frame:IsVisible(), "shared merchant companion")
    ctx.eq(u.list.frame:GetParent(), u.panel.content)
    ctx.eq(u.tabs[1].title, "Junk (17)")
    ctx.eq(u.refresh, nil, "no manual refresh button")
    local right = u.body:GetLeft()
    for i, id in ipairs({"grey", "profit", "held", "sold"}) do
        local tab = u.strip.buttons[i]
        ctx.eq(u.tabs[i].id, id)
        ctx.ok(tab:GetLeft() >= right, id.." clears the previous tab")
        ctx.ok(tab:GetBottom() >= u.headers[1]:GetTop(), id.." clears the column labels")
        right = tab:GetRight()
    end
    ctx.ok(right <= u.body:GetRight(), "Sold fits inside the companion")
    ctx.eq(u.scope:GetText(), "17 sellable stacks · 17 unique items")
    local total = "Payout " .. ns.Format.Coins(10829) .. " · 0 locked"
    ctx.eq(u.total:GetText(), total)
    ctx.eq(u.total:GetParent(), u.panel.detail)
    local top = u.total:GetTop()
    ctx.eq(u.scroll:GetVerticalScroll(), 0)
    ctx.eq(u.scroll:GetVerticalScrollRange(), 12 * 32)
    local capture = ctx.capture or function() return false end
    capture("merchant-open")
    ctx.ok(u.list.shared.Reveal(u.list.entries[17].key))
    ctx.eq(u.scroll:GetVerticalScroll(), 12 * 32)
    ctx.eq(u.total:GetTop(), top, "payout stays fixed while the stacks scroll")
    ctx.eq(u.total:GetText(), total)
    local last = u.rows[5]
    ctx.eq(last.data.itemID, ids[17])
    local _, _, _, _, y = last:GetParent():GetPoint()
    ctx.eq(-y + last:GetHeight(), u.scroll:GetVerticalScroll() + u.scroll:GetHeight(),
        "last stack reaches the viewport edge")
    if not capture("merchant-last") then ctx.click(last:GetParent()) end
    ctx.eq(visit.detail, last.data)
    ctx.ok(u.detail:IsVisible() and u.all:IsVisible())
    if not capture("merchant-detail") then ctx.click(ns.Widgets.Control(u.all).buttons[1]) end
    ctx.eq(#visit.pending, 17)
    ctx.ok(u.confirmation.frame:IsVisible() and u.confirmation.cancel:IsVisible())
    ctx.eq(requests, 0)
    if not capture("merchant-confirm") then ctx.click(u.confirmation.cancel) end
    ctx.advance(1)
    ctx.eq(visit.pending, nil)
    ctx.ok(not u.confirmation.frame:IsVisible() and u.all:IsVisible())
    ctx.eq(u.scroll:GetVerticalScroll(), 12 * 32)
    ctx.eq(u.total:GetText(), total)
    ctx.eq(requests, 0)
    ctx.eq(visit.sold, 0)
    ctx.eq(visit.received, 0)
    capture("merchant-cancelled")
end)
