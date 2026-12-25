package guardrails.g1_11_test

import data.guardrails.g1_11

valid_input := {"g1_11": {
	"ui_files": [{
		"path": "SellThat/UI/Settings.lua",
		"set_parent_nil_lines": [],
		"unpooled_redraw_creates": [],
	}],
	"chart_resize": {
		"path": "SellThat/UI/Widgets.lua",
		"found": true,
		"has_dimension_early_return": true,
	},
	"report_overview": {
		"path": "SellThat/UI/Report.lua",
		"found": true,
		"calls_findata": false,
		"calls_realized7d": true,
	},
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g1_11_allows_pooled_ui if {
	count(g1_11.deny) == 0 with input as valid_input
}

test_g1_11_denies_set_parent_nil_frame_leak if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g1_11/ui_files/0/set_parent_nil_lines",
		"value": [{"line": 412, "code": "child:SetParent(nil)"}],
	}])
	msgs := g1_11.deny with input as bad
	any_msg_contains(msgs, "SetParent(nil)")
}

test_g1_11_denies_unpooled_create_in_redraw if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g1_11/ui_files/0/unpooled_redraw_creates",
		"value": [{"fn": "S.Redraw", "line": 1430, "call": "CreateFrame", "code": "A.CreateFrame('Frame', nil, body)"}],
	}])
	msgs := g1_11.deny with input as bad
	any_msg_contains(msgs, "allocates CreateFrame inside S.Redraw")
}

test_g1_11_denies_chart_resize_without_dimension_guard if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g1_11/chart_resize/has_dimension_early_return",
		"value": false,
	}])
	msgs := g1_11.deny with input as bad
	any_msg_contains(msgs, "Chart:Resize must return early")
}

test_g1_11_denies_overview_calling_findata if {
	bad := json.patch(valid_input, [{
		"op": "replace",
		"path": "/g1_11/report_overview/calls_findata",
		"value": true,
	}])
	msgs := g1_11.deny with input as bad
	any_msg_contains(msgs, "must not call FinData()")
}

test_g1_11_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		[],
		{},
		{"g1_11": null},
		{"g1_11": "bad"},
		{"g1_11": {}},
		{"g1_11": {"ui_files": [], "chart_resize": null, "report_overview": 123}},
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/ui_files/0/path", "value": ""}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/ui_files/0/set_parent_nil_lines", "value": [{}]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/ui_files/0/unpooled_redraw_creates", "value": [null]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/chart_resize/found", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/report_overview/found", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g1_11/report_overview/calls_realized7d", "value": false}]),
	]
	every tc in malformed_cases {
		msgs := g1_11.deny with input as tc
		count(msgs) > 0
	}
}
