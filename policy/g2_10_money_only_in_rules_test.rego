package guardrails.g2_10_test

import data.guardrails.g2_10

valid_input := {"g2_10": {
	"addon_rules_sha256": "abc123",
	"shared_rules_sha256": "abc123",
	"outside_money_math": [{
		"path": "SellThat/UI/Widgets.lua",
		"line": 604,
		"kind": "fee_or_zone_float_mul",
		"context": "ui_alpha",
		"code": "self.trendLine:SetColorTexture(0.94, 0.75, 0.35, alpha * 0.85)",
	}],
	"strategy_modules": [
		{"path": "SellThat/Model/Reset.lua", "exists": true, "delegates_to_rules": true},
		{"path": "SellThat/Model/Cancel.lua", "exists": true, "delegates_to_rules": true},
		{"path": "SellThat/Model/Sniper.lua", "exists": true, "delegates_to_rules": true},
		{"path": "SellThat/Model/VendorArb.lua", "exists": true, "delegates_to_rules": true},
		{"path": "SellThat/Model/Flips.lua", "exists": true, "delegates_to_rules": true},
		{"path": "SellThat/Model/Engine.lua", "exists": true, "delegates_to_rules": true},
	],
	"rules_exports": [
		"BuyRoute",
		"CutCeil",
		"CutRateBp",
		"ExpectedDepositBurn",
		"FlipProjection",
		"IDiv",
		"Mul",
		"NeutralArb",
		"ResetProjection",
		"RisingTrend",
		"RobustTrend",
		"SUGGEST_HOLD_BP",
		"SellProjection",
		"Share",
		"ShouldCancel",
		"SuggestPrice",
		"UnitCeil",
	],
	"mutant_count": 217,
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g2_10_allows_rules_only_money_math if {
	count(g2_10.deny) == 0 with input as valid_input
}

test_g2_10_denies_rules_copy_drift if {
	bad := json.patch(valid_input, [{"op": "replace", "path": "/g2_10/shared_rules_sha256", "value": "different999"}])
	msgs := g2_10.deny with input as bad
	any_msg_contains(msgs, "differs from shared/Model/Rules.lua")
}

test_g2_10_denies_money_or_zone_math_outside_rules if {
	bad := json.patch(valid_input, [{
		"op": "add",
		"path": "/g2_10/outside_money_math/-",
		"value": {
			"path": "SellThat/Model/Reset.lua",
			"line": 44,
			"kind": "bp_divisor_10000",
			"context": "money_or_unknown",
			"code": "local cut = math.ceil(target * cutBp / 10000)",
		},
	}])
	msgs := g2_10.deny with input as bad
	any_msg_contains(msgs, "SellThat/Model/Reset.lua:44")
}

test_g2_10_denies_strategy_bypassing_rules_or_missing_export if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g2_10/strategy_modules/0/delegates_to_rules", "value": false},
		{"op": "replace", "path": "/g2_10/rules_exports", "value": ["Mul"]},
	])
	msgs := g2_10.deny with input as bad
	any_msg_contains(msgs, "does not delegate money arithmetic")
	any_msg_contains(msgs, "Rules.ResetProjection")
}

test_g2_10_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g2_10": null},
		{"g2_10": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/addon_rules_sha256", "value": ""}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/outside_money_math", "value": [{}]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/strategy_modules/0/exists", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/strategy_modules/0/path", "value": "SellThat/Model/Cancel.lua"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/strategy_modules/0", "value": {}}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/rules_exports", "value": [123]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/mutant_count", "value": 150}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g2_10/mutant_count", "value": "217"}]),
	]
	every tc in malformed_cases {
		msgs := g2_10.deny with input as tc
		count(msgs) > 0
	}
}
