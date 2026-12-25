package guardrails.g7_2_test

import data.guardrails.g7_2

valid_input := {"g7_2": {
	"outside_stub": {
		"path": "SellThat/Data/OutsidePrices.lua",
		"exists": true,
		"non_comment_lines": 2,
		"contains_generated_dataset": false,
	},
	"forbidden_addon_files": [],
	"emits_generated_at_monotonic_guard": true,
	"emits_shared_primary_items_local": true,
	"atomic_writer": {
		"defined": true,
		"uses_pid": true,
		"uses_atomic_seq": true,
		"calls_sync_all": true,
		"calls_rename": true,
	},
	"raw_fs_writes": [],
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g7_2_allows_atomic_monotonic_delivery if {
	count(g7_2.deny) == 0 with input as valid_input
}

test_g7_2_denies_generated_dataset_inside_addon_or_non_atomic_write if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g7_2/outside_stub/contains_generated_dataset", "value": true},
		{"op": "replace", "path": "/g7_2/outside_stub/non_comment_lines", "value": 4200},
		{"op": "replace", "path": "/g7_2/raw_fs_writes", "value": [{"path": "companion/src/lua_export.rs", "line": 310, "code": "fs::write(dest, lua)?"}]},
	])
	msgs := g7_2.deny with input as bad
	any_msg_contains(msgs, "contains generated price data")
	any_msg_contains(msgs, "non-comment lines")
	any_msg_contains(msgs, "non-atomic fs::write")
}

test_g7_2_denies_missing_monotonic_guard_shared_local_or_sync_all if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g7_2/emits_generated_at_monotonic_guard", "value": false},
		{"op": "replace", "path": "/g7_2/emits_shared_primary_items_local", "value": false},
		{"op": "replace", "path": "/g7_2/atomic_writer/calls_sync_all", "value": false},
	])
	msgs := g7_2.deny with input as bad
	count(msgs) == 3
}

test_g7_2_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g7_2": null},
		{"g7_2": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/outside_stub/exists", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/outside_stub/non_comment_lines", "value": -1}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/forbidden_addon_files", "value": ["SellThat/OutsidePrices.lua"]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/forbidden_addon_files", "value": null}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/atomic_writer", "value": null}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_2/raw_fs_writes", "value": [123]}]),
	]
	every tc in malformed_cases {
		msgs := g7_2.deny with input as tc
		count(msgs) > 0
	}
}
