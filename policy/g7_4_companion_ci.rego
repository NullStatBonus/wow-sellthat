# G7.4 — Makefile and GitHub Actions CI enforce companion Cargo.lock, zero Rust warnings
# (-D warnings), unit/contract/vendor/money gates, and OPA/Conftest Rego guardrail evaluation.
package guardrails.g7_4

valid_root if {
	is_object(input)
	is_object(object.get(input, "g7_4", null))
}

sec := input.g7_4 if valid_root

deny contains "G7.4: missing or non-object input.g7_4 section" if {
	not valid_root
}

deny contains "G7.4: companion/Cargo.lock is missing" if {
	valid_root
	object.get(sec, "cargo_lock_exists", null) != true
}

valid_makefile if {
	valid_root
	mk := object.get(sec, "makefile", null)
	is_object(mk)
	is_boolean(object.get(mk, "has_check_policy", null))
	is_boolean(object.get(mk, "check_runs_policy", null))
	is_boolean(object.get(mk, "has_check_companion", null))
	is_boolean(object.get(mk, "companion_denies_warnings", null))
	is_boolean(object.get(mk, "check_runs_vendor_check", null))
	is_boolean(object.get(mk, "check_runs_money_check", null))
	is_boolean(object.get(mk, "test_runs_contract", null))
}

deny contains "G7.4: missing or invalid input.g7_4.makefile metadata" if {
	valid_root
	not valid_makefile
}

deny contains "G7.4: Makefile must define check-policy and run it inside make check" if {
	valid_makefile
	not makefile_policy_wired
}

makefile_policy_wired if {
	valid_makefile
	sec.makefile.has_check_policy == true
	sec.makefile.check_runs_policy == true
}

deny contains "G7.4: Makefile must define check-companion with -D warnings" if {
	valid_makefile
	not makefile_companion_wired
}

makefile_companion_wired if {
	valid_makefile
	sec.makefile.has_check_companion == true
	sec.makefile.companion_denies_warnings == true
}

deny contains "G7.4: Makefile check target must run tools/gen_vendor_data.py --check and tools/check-money.sh" if {
	valid_makefile
	not makefile_data_and_money_wired
}

makefile_data_and_money_wired if {
	valid_makefile
	sec.makefile.check_runs_vendor_check == true
	sec.makefile.check_runs_money_check == true
}

deny contains "G7.4: Makefile test target must run tests/acceptance/test_contract.lua against SellThat/" if {
	valid_makefile
	sec.makefile.test_runs_contract != true
}

valid_ci if {
	valid_root
	ci := object.get(sec, "ci", null)
	is_object(ci)
	is_boolean(object.get(ci, "runs_make_check", null))
	is_boolean(object.get(ci, "runs_make_mutate", null))
	is_boolean(object.get(ci, "runs_policy_gate", null))
	is_boolean(object.get(ci, "runs_cargo_test_locked", null))
	is_boolean(object.get(ci, "denies_rust_warnings", null))
}

deny contains "G7.4: missing or invalid input.g7_4.ci metadata" if {
	valid_root
	not valid_ci
}

deny contains "G7.4: .github/workflows/ci.yml must run make check, make mutate, and the OPA/Conftest policy gate" if {
	valid_ci
	not ci_addon_gates_complete
}

ci_addon_gates_complete if {
	valid_ci
	sec.ci.runs_make_check == true
	sec.ci.runs_make_mutate == true
	sec.ci.runs_policy_gate == true
}

deny contains "G7.4: .github/workflows/ci.yml must run cargo test --locked with -D warnings" if {
	valid_ci
	not ci_companion_gates_complete
}

ci_companion_gates_complete if {
	valid_ci
	sec.ci.runs_cargo_test_locked == true
	sec.ci.denies_rust_warnings == true
}
