package guardrails.g5_10_test

import data.guardrails.g5_10

clean_pack(loc) := {
	"locale": loc,
	"exists": true,
	"has_locale_guard": true,
	"key_count": 666,
	"missing_keys": [],
	"extra_keys": [],
	"raw_pipe_keys": [],
	"invalid_format_keys": [],
	"mismatched_specifier_keys": [],
}

valid_input := {"g5_10": {
	"packs": [
		clean_pack("enUS"),
		clean_pack("deDE"),
		clean_pack("frFR"),
		clean_pack("esES"),
		clean_pack("ruRU"),
		clean_pack("zhCN"),
	],
	"ui_concatenations": [],
	"variable_keys": [],
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g5_10_allows_valid_locales_and_whole_sentences if {
	count(g5_10.deny) == 0 with input as valid_input
}

test_g5_10_denies_unescaped_percent_in_format_string if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g5_10/packs/1/invalid_format_keys",
		"value": [{"key": "%d bag items below 85%% trend", "error": "invalid format token '% '"}],
	}])
	msgs := g5_10.deny with input as bad
	any_msg_contains(msgs, "invalid string.format syntax")
}

test_g5_10_denies_ui_sentence_concatenation_and_raw_pipe if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g5_10/packs/2/raw_pipe_keys", "value": ["Bad | pipe"]},
		{"op": "replace", "path": "/g5_10/ui_concatenations", "value": [{"path": "SellThat/UI/Settings.lua", "line": 88, "code": "L['Integrations'] .. ' > ' .. label"}]},
	])
	msgs := g5_10.deny with input as bad
	any_msg_contains(msgs, "raw '|'")
	any_msg_contains(msgs, "concatenates L[...] fragment")
}

test_g5_10_denies_missing_guard_or_key_drift if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g5_10/packs/1/has_locale_guard", "value": false},
		{"op": "replace", "path": "/g5_10/packs/3/missing_keys", "value": ["Open the auction house to trade."]},
		{"op": "replace", "path": "/g5_10/packs/4/extra_keys", "value": ["Orphan sentence"]},
		{"op": "replace", "path": "/g5_10/packs/5/mismatched_specifier_keys", "value": ["%d items (%s)"]},
	])
	msgs := g5_10.deny with input as bad
	count(msgs) == 4
}

test_g5_10_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g5_10": null},
		{"g5_10": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/packs/5", "value": {"locale": "zhCN", "exists": false}}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/packs/1", "value": {}}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/packs/1/key_count", "value": 10}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/packs/1/invalid_format_keys", "value": [123]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/ui_concatenations", "value": [null]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/variable_keys", "value": [{"path": "SellThat/UI/Rows.lua", "line": 10, "code": "L[k]"}]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g5_10/variable_keys", "value": [123]}]),
	]
	every tc in malformed_cases {
		msgs := g5_10.deny with input as tc
		count(msgs) > 0
	}
}
