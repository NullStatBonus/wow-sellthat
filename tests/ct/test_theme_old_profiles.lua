-- Old players with profiles: every default stored, look values missing, or empty profiles.
local ct = ...
local V = require("theme_look")

ct.test("theme tab: an old player with stored defaults keeps Classic at 80%", { savedVariables = { SellThatDB = { v = 1, themeColorMigrated = true, profileKeys = {}, profiles = {
    Default = { minProfit = 1, theme = "classic", bgAlpha = 80, textAlpha = 100, iconAlpha = 100, reportScale = 100 }, Other = { minProfit = 2 } } } } }, V.keepsClassic)
ct.test("theme tab: an old player with no look values keeps Classic at 80%", { savedVariables = { SellThatDB = { v = 1, profileKeys = {}, profiles = { Default = { minProfit = 1 }, Other = { minProfit = 2 } } } } }, V.keepsClassic)
ct.test("theme tab: an old player with empty profiles keeps Classic at 80%", { savedVariables = { SellThatDB = { v = 1, profileKeys = {}, profiles = { Default = {}, Other = {} } } } }, V.keepsClassic)
