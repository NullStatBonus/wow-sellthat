package guardrails.g7_1_test

import data.guardrails.g7_1

valid_input := {"g7_1": {
	"max_http_body_bytes": 67108864,
	"source_clients": [
		{"path": "companion/src/web.rs", "uses_bounded_reader": true, "uses_unbounded_reqwest_json": false},
	],
	"plugin_limits": {
		"memory_mb": 512, "script_seconds": 30, "script_kb": 1024, "rows": 2000000, "redirects": 3,
		"connect_seconds": 10, "reply_seconds": 45, "requests": 10, "sync_requests": 60,
		"request_spacing_ms": 1000, "min_interval_minutes": 15, "backoff_max_minutes": 1440,
		"hold_max_minutes": 10080, "cache_mb": 256,
	},
	"process_starters": ["companion/src/gui/source.rs", "companion/src/schedule.rs"],
	"sandboxes_plugins": true,
	"sends_one_paced_request_at_a_time": true,
	"max_calendar_span_days": 366,
	"max_lua_copper_str": "9007199254740991",
	"max_parse_depth": 64,
	"validates_https_attribution_url": true,
	"escapes_lua_control_bytes": true,
	"escapes_wow_pipes": true,
	"sanitizes_csv_formulas": true,
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g7_1_allows_hardened_companion_bounds if {
	count(g7_1.deny) == 0 with input as valid_input
}

test_g7_1_denies_unbounded_http_calendar_and_copper_limits if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g7_1/max_http_body_bytes", "value": 536870912},
		{"op": "replace", "path": "/g7_1/source_clients/0/uses_unbounded_reqwest_json", "value": true},
		{"op": "replace", "path": "/g7_1/max_calendar_span_days", "value": 50000},
		{"op": "replace", "path": "/g7_1/max_lua_copper_str", "value": "18446744073709551615"},
	])
	msgs := g7_1.deny with input as bad
	any_msg_contains(msgs, "reply limit in bytes")
	any_msg_contains(msgs, "companion/src/web.rs")
	any_msg_contains(msgs, "MAX_CALENDAR_SPAN_DAYS")
	any_msg_contains(msgs, "MAX_LUA_COPPER")
}

test_g7_1_denies_missing_escaping_url_or_csv_formula_guards if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g7_1/max_parse_depth", "value": 1024},
		{"op": "replace", "path": "/g7_1/validates_https_attribution_url", "value": false},
		{"op": "replace", "path": "/g7_1/escapes_lua_control_bytes", "value": false},
		{"op": "replace", "path": "/g7_1/escapes_wow_pipes", "value": false},
		{"op": "replace", "path": "/g7_1/sanitizes_csv_formulas", "value": false},
	])
	msgs := g7_1.deny with input as bad
	count(msgs) == 5
}

test_g7_1_denies_each_missing_or_wider_plugin_limit if {
	every name, range in g7_1.plugin_limit_ranges {
		path := sprintf("/g7_1/plugin_limits/%v", [name])
		every bad in [range[0] - 1, range[1] + 1, null, "10"] {
			msgs := g7_1.deny with input as json.patch(valid_input, [{"op": "replace", "path": path, "value": bad}])
			any_msg_contains(msgs, name)
		}
		gone := g7_1.deny with input as json.patch(valid_input, [{"op": "remove", "path": path}])
		any_msg_contains(gone, name)
	}
}

test_g7_1_denies_a_second_web_client_or_missing_protection if {
	second := {"path": "companion/src/radar.rs", "uses_bounded_reader": true, "uses_unbounded_reqwest_json": false}
	msgs := g7_1.deny with input as json.patch(valid_input, [
		{"op": "add", "path": "/g7_1/source_clients/-", "value": second},
		{"op": "replace", "path": "/g7_1/sandboxes_plugins", "value": false},
		{"op": "remove", "path": "/g7_1/sends_one_paced_request_at_a_time"},
	])
	count(msgs) == 3
	any_msg_contains(msgs, "companion/src/radar.rs opens its own connection")
}

test_g7_1_denies_other_files_that_start_programs if {
	every bad in [null, "x", [], ["companion/src/plugin.rs", "companion/src/gui/source.rs", "companion/src/schedule.rs"]] {
		msgs := g7_1.deny with input as json.patch(valid_input, [{"op": "replace", "path": "/g7_1/process_starters", "value": bad}])
		any_msg_contains(msgs, "start programs")
	}
}

test_g7_1_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g7_1": null},
		{"g7_1": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/max_http_body_bytes", "value": "64MB"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/source_clients", "value": []}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/source_clients/0", "value": {}}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/source_clients/0/path", "value": "companion/src/other.rs"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/max_calendar_span_days", "value": null}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_1/max_parse_depth", "value": 3}]),
	]
	every tc in malformed_cases {
		msgs := g7_1.deny with input as tc
		count(msgs) > 0
	}
}
