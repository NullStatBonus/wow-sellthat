package guardrails.g4_7_test

import data.guardrails.g4_7

valid_input := {"g4_7": {
	"post_item_hook": {
		"found": true,
		"qty_per_auction": 1,
		"stacks_uses_quantity": true,
		"deposit_qty_arg": 1,
	},
	"post_commodity_hook": {
		"found": true,
		"qty_uses_quantity": true,
		"stacks": 1,
		"passes_unit_price": true,
	},
	"on_posted_multiplies_unit_via_rules": true,
	"owned_auctions_normalizes_commodity": true,
	"client_name_branches": [],
	"tests": {
		"unit_cancel_covers_commodity_qty": true,
		"ct_hooks_covers_era": true,
		"ct_hooks_covers_forever": true,
	},
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g4_7_allows_normalized_dual_client_ah if {
	count(g4_7.deny) == 0 with input as valid_input
}

test_g4_7_denies_post_item_stack_misbooking if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g4_7/post_item_hook/qty_per_auction", "value": 5},
		{"op": "replace", "path": "/g4_7/post_item_hook/stacks_uses_quantity", "value": false},
	])
	msgs := g4_7.deny with input as bad
	any_msg_contains(msgs, "qty_per_auction == 1")
	any_msg_contains(msgs, "stacks = quantity")
}

test_g4_7_denies_unnormalized_commodity_owned_auctions if {
	bad := json.patch(valid_input, [{"op": "replace", "path": "/g4_7/owned_auctions_normalizes_commodity", "value": false}])
	msgs := g4_7.deny with input as bad
	any_msg_contains(msgs, "OwnedAuctions must normalize")
}

test_g4_7_denies_client_name_sniffing if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g4_7/client_name_branches",
		"value": [{"path": "SellThat/Core/Adapter_AH.lua", "line": 12, "symbol": "WOW_PROJECT_ID", "code": "if WOW_PROJECT_ID == 2 then"}],
	}])
	msgs := g4_7.deny with input as bad
	any_msg_contains(msgs, "WOW_PROJECT_ID")
}

test_g4_7_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g4_7": null},
		{"g4_7": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/post_item_hook/found", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/post_item_hook/deposit_qty_arg", "value": null}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/post_commodity_hook/stacks", "value": 2}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/on_posted_multiplies_unit_via_rules", "value": "true"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/client_name_branches", "value": [123]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g4_7/tests/ct_hooks_covers_forever", "value": false}]),
	]
	every tc in malformed_cases {
		msgs := g4_7.deny with input as tc
		count(msgs) > 0
	}
}
