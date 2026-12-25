package guardrails.g2_11_test

import data.guardrails.g2_11

test_known_good if {
	count(g2_11.deny) == 0 with input as {"g2_11": g2_11.expected}
}

test_missing_or_malformed if {
	every bad in [null, {}, {"g2_11": []}, {"g2_11": {}}] {
		count(g2_11.deny) > 0 with input as bad
	}
}

test_omitted_unknown_cost_is_not_evidence if {
	bad := object.remove(g2_11.expected, {"uncosted_net"})
	count(g2_11.deny) == 1 with input as {"g2_11": bad}
}

# Independently inject one regression at a time. Reject each for its own reason.
test_trading_regressions if {
	every key, value in {
		"faction_profit": 24011, "unknown_profit": 24002,
		"era_own": false, "forever_own": false,
		"era_partial": false, "forever_partial": false,
		"era_unit": 18000, "forever_unit": 18000,
		"loss_picks": 1, "low_margin_picks": 1, "partial_clearance_picks": 1,
		"no_exit_picks": 1, "expired_picks": 1, "fresh_picks": 0, "changed_depth_picks": 1,
		"units": 8, "profit": 24102, "burn": 0, "target": 18800,
		"find_matches": 0, "bag_gap": 4, "removed_units": 0, "removed_closed": 1,
		"uncosted_closed": 1, "uncosted_net": 0, "mixed_closed": 1, "relist_net": 80,
		"relist_wins": 1, "rejected_hits": 1, "rejected_checks": 1, "retried_hits": 0,
		"first_seen": 1, "six_seen": 0, "future_due": 1,
		"sample_warning": false, "mail_delay": false,
		"test_exports": 1, "test_dispatches": 1, "test_sessions": 1, "test_signals": 1,
		"test_marks": true, "play_exports": 0, "play_dispatches": 0,
	} {
		bad := object.union(g2_11.expected, {key: value})
		messages := g2_11.deny with input as {"g2_11": bad}
		count(messages) == 1
		some message in messages
		contains(message, key)
	}
}
