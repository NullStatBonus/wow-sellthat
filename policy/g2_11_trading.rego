package guardrails.g2_11

# Nine at 87s22c. Clearing them must leave a profitable exit after cut and deposit.
# The good case leaves 9 * (12000 - 600 - 8722) - 100 = 24002 copper.
expected := {
	"faction_profit": 24002,
	"unknown_profit": 13202,
	"era_own": true, "forever_own": true,
	"era_partial": true, "forever_partial": true,
	"era_unit": 9000, "forever_unit": 9000,
	"loss_picks": 0,
	"low_margin_picks": 0,
	"partial_clearance_picks": 0,
	"no_exit_picks": 0,
	"expired_picks": 0,
	"fresh_picks": 1,
	"units": 9,
	"target": 12000,
	"burn": 100,
	"profit": 24002,
	"changed_depth_picks": 0,

	"find_matches": 1,
	"bag_gap": 1,
	"removed_units": 9,
	"removed_closed": 0,
	"uncosted_closed": 0,
	"uncosted_net": null,
	"relist_net": -20,
	"relist_wins": 0,
	"mixed_closed": 0,

	"rejected_hits": 0,
	"rejected_checks": 0,
	"retried_hits": 1,
	"first_seen": 0,
	"six_seen": 1,
	"future_due": 0,
	"sample_warning": true,
	"mail_delay": true,

	"test_exports": 0,
	"test_dispatches": 0,
	"test_sessions": 0,
	"test_signals": 0,
	"test_marks": false,
	"play_exports": 1,
	"play_dispatches": 1,
}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g2_11", null))
}

deny contains "G2.11: missing trading observations" if {
	not valid_root
}

deny contains msg if {
	valid_root
	some key, wanted in expected
	got := object.get(input.g2_11, key, "<missing>")
	got != wanted
	msg := sprintf("G2.11: %s expected %v, observed %v", [key, wanted, got])
}
