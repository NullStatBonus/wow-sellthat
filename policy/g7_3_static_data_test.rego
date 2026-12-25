package guardrails.g7_3_test

import data.guardrails.g7_3

valid_input := {"g7_3": {
	"sell_prices": [
		{"item_id": 14341, "sell": 12500},
		{"item_id": 18256, "sell": 12500},
	],
	"limited_stock": [
		{"item_id": 14341, "npc_buy": 50000, "faction": "both", "name": "Rune Thread"},
		{"item_id": 16084, "npc_buy": 100000, "faction": "alliance", "name": "Expert First Aid - Under Wraps"},
	],
	"vendor_data_exists": true,
	"vendor_data_matches_generator": true,
	"third_party_credits_present": true,
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g7_3_allows_valid_vendor_data_invariants if {
	count(g7_3.deny) == 0 with input as valid_input
}

test_g7_3_denies_sell_greater_or_equal_npc_buy if {
	bad := json.patch(valid_input, [{"op": "replace", "path": "/g7_3/sell_prices/0/sell", "value": 50000}])
	msgs := g7_3.deny with input as bad
	any_msg_contains(msgs, "sellPrice (50000) >= npcBuy (50000)")
}

test_g7_3_denies_duplicate_ids_and_hand_edited_vendor_lua if {
	bad := json.patch(valid_input, [
		{"op": "add", "path": "/g7_3/limited_stock/-", "value": {"item_id": 14341, "npc_buy": 60000, "faction": "horde", "name": "Dup"}},
		{"op": "replace", "path": "/g7_3/vendor_data_matches_generator", "value": false},
	])
	msgs := g7_3.deny with input as bad
	any_msg_contains(msgs, "duplicate item_id 14341")
	any_msg_contains(msgs, "differs from tools/gen_vendor_data.py")
}

test_g7_3_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g7_3": null},
		{"g7_3": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/sell_prices", "value": []}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/sell_prices/0/sell", "value": 0}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/sell_prices/1/item_id", "value": 14341}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/limited_stock/0/faction", "value": "neutral"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/limited_stock/0/name", "value": "   "}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/vendor_data_exists", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_3/third_party_credits_present", "value": false}]),
	]
	every tc in malformed_cases {
		msgs := g7_3.deny with input as tc
		count(msgs) > 0
	}
}
