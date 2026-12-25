package guardrails.g6_8_test

import data.guardrails.g6_8

valid_input := {"g6_8": {
	"tocs": [
		{"path": "SellThat/SellThat_Vanilla.toc", "version": "0.16.0", "version_int": 1600, "files": ["embeds.xml", "Model/Rules.lua"]},
		{"path": "SellThat/SellThat_Camelot.toc", "version": "0.16.0", "version_int": 1600, "files": ["embeds.xml", "Model/Rules.lua"]},
	],
	"changelog_versions": ["0.16.0", "0.15.0"],
	"layout_opp_regions": ["nav", "overview", "stepper", "filter", "list", "detail"],
	"ux_layout_documented_regions": ["nav", "overview", "stepper", "filter", "list", "detail"],
	"foundation_plan": {
		"exists": true,
		"offline_version_min": 100,
		"s1_version_min": 100,
		"tocs_listed": ["SellThat/SellThat_Vanilla.toc", "SellThat/SellThat_Camelot.toc"],
	},
	"ct_startup_version": 1600,
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g6_8_allows_synced_repo_without_warnings if {
	count(g6_8.deny) == 0 with input as valid_input
	count(g6_8.warn) == 0 with input as valid_input
}

test_g6_8_allows_a_release_candidate if {
	candidate := json.patch(valid_input, [
		{"op": "replace", "path": "/g6_8/tocs/0/version", "value": "0.16.0-rc1"},
		{"op": "replace", "path": "/g6_8/tocs/1/version", "value": "0.16.0-rc1"},
		{"op": "replace", "path": "/g6_8/changelog_versions", "value": ["0.16.0-rc1"]},
	])
	count(g6_8.deny) == 0 with input as candidate
}

# The two versions have the same number, so only the text tells them apart.
test_g6_8_denies_a_candidate_beside_a_stable_toc if {
	mixed := json.patch(valid_input, [{"op": "replace", "path": "/g6_8/tocs/1/version", "value": "0.16.0-rc1"}])
	count(g6_8.deny) > 0 with input as mixed
}

test_g6_8_denies_an_unknown_suffix if {
	final := json.patch(valid_input, [
		{"op": "replace", "path": "/g6_8/tocs/0/version", "value": "0.16.0-final"},
		{"op": "replace", "path": "/g6_8/tocs/1/version", "value": "0.16.0-final"},
		{"op": "replace", "path": "/g6_8/changelog_versions", "value": ["0.16.0-final"]},
	])
	count(g6_8.deny) > 0 with input as final
}

test_g6_8_warns_when_offline_floor_or_startup_version_drifts if {
	trailing := json.patch(valid_input, [
		{"op": "replace", "path": "/g6_8/foundation_plan/offline_version_min", "value": 200},
		{"op": "replace", "path": "/g6_8/ct_startup_version", "value": 301},
	])
	count(g6_8.deny) == 0 with input as trailing
	warns := g6_8.warn with input as trailing
	count(warns) == 2
}

test_g6_8_denies_toc_mismatch_missing_changelog_and_undocumented_region if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g6_8/tocs/1/version", "value": "0.15.0"},
		{"op": "replace", "path": "/g6_8/tocs/1/files", "value": ["Model/Rules.lua"]},
		{"op": "replace", "path": "/g6_8/changelog_versions", "value": ["0.15.0"]},
		{"op": "replace", "path": "/g6_8/ux_layout_documented_regions", "value": ["nav", "list", "detail"]},
	])
	msgs := g6_8.deny with input as bad
	any_msg_contains(msgs, "TOC version mismatch")
	any_msg_contains(msgs, "file load order differs")
	any_msg_contains(msgs, "CHANGELOG.md has no '## 0.16.0'")
	any_msg_contains(msgs, "region 'filter' is not documented")
}

test_g6_8_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g6_8": null},
		{"g6_8": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/tocs/1/path", "value": "SellThat/SellThat_Vanilla.toc"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/tocs/0/version", "value": "bad-ver"}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/tocs/0/files", "value": [""]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/changelog_versions", "value": [123]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/layout_opp_regions", "value": []}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/foundation_plan/exists", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/foundation_plan/tocs_listed", "value": ["SellThat/SellThat_Vanilla.toc"]}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g6_8/foundation_plan/s1_version_min", "value": 9999}]),
	]
	every tc in malformed_cases {
		msgs := g6_8.deny with input as tc
		count(msgs) > 0
	}
}
