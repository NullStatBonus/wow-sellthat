package guardrails.g7_4_test

import data.guardrails.g7_4

valid_input := {"g7_4": {
	"cargo_lock_exists": true,
	"makefile": {
		"has_check_policy": true,
		"check_runs_policy": true,
		"has_check_companion": true,
		"companion_denies_warnings": true,
		"check_runs_vendor_check": true,
		"check_runs_money_check": true,
		"test_runs_contract": true,
	},
	"ci": {
		"runs_make_check": true,
		"runs_make_mutate": true,
		"runs_policy_gate": true,
		"runs_cargo_test_locked": true,
		"denies_rust_warnings": true,
	},
}}

any_msg_contains(msgs, needle) if {
	some m in msgs
	contains(m, needle)
}

test_g7_4_allows_wired_makefile_and_ci_gates if {
	count(g7_4.deny) == 0 with input as valid_input
}

test_g7_4_denies_missing_warnings_flag_or_unwired_policy_gate if {
	bad := json.patch(valid_input, [
		{"op": "replace", "path": "/g7_4/makefile/check_runs_policy", "value": false},
		{"op": "replace", "path": "/g7_4/makefile/companion_denies_warnings", "value": false},
		{"op": "replace", "path": "/g7_4/ci/denies_rust_warnings", "value": false},
		{"op": "replace", "path": "/g7_4/ci/runs_policy_gate", "value": false},
	])
	msgs := g7_4.deny with input as bad
	count(msgs) == 4
}

test_g7_4_denies_absent_null_and_wrong_types if {
	malformed_cases := [
		null,
		{},
		{"g7_4": null},
		{"g7_4": {}},
		json.patch(valid_input, [{"op": "replace", "path": "/g7_4/cargo_lock_exists", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_4/makefile", "value": null}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_4/makefile/check_runs_vendor_check", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_4/makefile/test_runs_contract", "value": false}]),
		json.patch(valid_input, [{"op": "replace", "path": "/g7_4/ci", "value": "none"}]),
	]
	every tc in malformed_cases {
		msgs := g7_4.deny with input as tc
		count(msgs) > 0
	}
}
