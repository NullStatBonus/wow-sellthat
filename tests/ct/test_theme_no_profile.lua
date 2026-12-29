-- Old players without a profile of their own: settings from before profiles, or none at all.
local ct = ...
local V = require("theme_look")

ct.test("theme tab: an old player with settings before profiles keeps Classic at 80%", { savedVariables = { SellThatDB = { v = 1, settings = { minProfit = 1 }, profiles = { Other = {} } } } }, V.keepsClassic)
ct.test("theme tab: an old player with no profile keeps Classic at 80%", { savedVariables = { SellThatDB = { v = 1, profiles = { Other = {} } } } }, V.keepsClassic)
