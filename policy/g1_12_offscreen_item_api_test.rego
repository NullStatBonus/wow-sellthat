package guardrails.g1_12_test

import data.guardrails.g1_12

valid_input := {"g1_12": {
	"model_data_game_calls": [],
	"flip_prequal": {
		"path": "SellThat/Core/Core.lua",
		"found": true,
		"uses_static_vendor_data": true,
		"pre_qual_loading_calls": [],
	},
	"search_filter": {
		"path": "SellThat/UI/Report.lua",
		"uses_debounce": true,
		"debounce_seconds": 0.15,
		"uses_cached_item_name": true,
		"filter_loading_calls": [{
			"line": 1212,
			"call": "C.ItemName(",
			"guarded_by_watch_or_picked": true,
			"code": "if (C.watch and C.watch[id]) or (C.picked and C.picked[id]) then return C.ItemName(id) end",
		}],
	},
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g1_12_allows_cached_and_debounced_paths if {
	count(g1_12.deny) == 0 with input as valid_input
}

test_g1_12_denies_game_call_inside_model_or_data if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g1_12/model_data_game_calls",
		"value": [{"path": "SellThat/Model/Engine.lua", "line": 42, "symbol": "GetItemInfo", "code": "GetItemInfo(id)"}],
	}])
	msgs := g1_12.deny with input as bad
	any_msg_contains(msgs, "SellThat/Model/Engine.lua:42")
}

test_g1_12_denies_prequal_vendor_sell_price_storm if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g1_12/flip_prequal/uses_static_vendor_data", "value": false},
		{"op": "replace", "path": "/g1_12/flip_prequal/pre_qual_loading_calls", "value": [{"line": 210, "call": "VendorSellPrice", "code": "Core.VendorSellPrice(id)"}]},
	])
	msgs := g1_12.deny with input as bad
	any_msg_contains(msgs, "VendorData.SellPrice")
	any_msg_contains(msgs, "VendorSellPrice")
}

test_g1_12_denies_unguarded_search_item_name_or_missing_debounce if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g1_12/search_filter/debounce_seconds", "value": 0},
		{"op": "replace", "path": "/g1_12/search_filter/filter_loading_calls/0/guarded_by_watch_or_picked", "value": false},
	])
	msgs := g1_12.deny with input as bad
	any_msg_contains(msgs, "debounce_seconds")
	any_msg_contains(msgs, "without watch/picked guard")
}

test_g1_12_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g1_12": null},
		{"g1_12": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/model_data_game_calls", "value": [null]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/model_data_game_calls", "value": [{}]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/flip_prequal/found", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/flip_prequal/pre_qual_loading_calls", "value": [123]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/search_filter/uses_debounce", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/search_filter/debounce_seconds", "value": "fast"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/search_filter/uses_cached_item_name", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_12/search_filter/filter_loading_calls", "value": [{}]}]),
	]
	every tc in malformed_cases {
		msgs := g1_12.deny with input as tc
		count(msgs) > 0
	}
}
