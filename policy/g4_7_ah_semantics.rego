# G4.7 — Capability-based AH selection and unit-vs-stack normalization across Classic Era
# (StartAuction) and WoW Forever (C_AuctionHouse.PostItem, PostCommodity, GetOwnedAuctions).
package guardrails.g4_7

valid_root if {
	is_object(input)
	is_object(object.get(input, "g4_7", null))
}

sec := input.g4_7 if valid_root

deny contains "G4.7: missing or non-object input.g4_7 section" if {
	not valid_root
}

valid_post_item if {
	valid_root
	pi := object.get(sec, "post_item_hook", null)
	is_object(pi)
	is_boolean(object.get(pi, "found", null))
	is_boolean(object.get(pi, "stacks_uses_quantity", null))
}

deny contains "G4.7: missing or invalid input.g4_7.post_item_hook" if {
	valid_root
	not valid_post_item
}

deny contains "G4.7: C_AuctionHouse.PostItem hook missing in SellThat/Core/Adapter_AH.lua" if {
	valid_post_item
	sec.post_item_hook.found != true
}

deny contains msg if {
	valid_post_item
	sec.post_item_hook.found == true
	q := object.get(sec.post_item_hook, "qty_per_auction", null)
	q != 1
	msg := sprintf("G4.7: C_AuctionHouse.PostItem posts 1 unit per auction; expected qty_per_auction == 1, got %v", [q])
}

deny contains "G4.7: C_AuctionHouse.PostItem must set stacks = quantity for multisell item posts" if {
	valid_post_item
	sec.post_item_hook.found == true
	sec.post_item_hook.stacks_uses_quantity != true
}

deny contains msg if {
	valid_post_item
	sec.post_item_hook.found == true
	dq := object.get(sec.post_item_hook, "deposit_qty_arg", null)
	dq != 1
	msg := sprintf("G4.7: C_AuctionHouse.CalculateItemDeposit per-stack deposit must pass quantity 1, got %v", [dq])
}

valid_post_commodity if {
	valid_root
	pc := object.get(sec, "post_commodity_hook", null)
	is_object(pc)
	is_boolean(object.get(pc, "found", null))
	is_boolean(object.get(pc, "qty_uses_quantity", null))
	is_boolean(object.get(pc, "passes_unit_price", null))
}

deny contains "G4.7: missing or invalid input.g4_7.post_commodity_hook" if {
	valid_root
	not valid_post_commodity
}

deny contains "G4.7: C_AuctionHouse.PostCommodity hook missing or misconfigured (requires qty = quantity, stacks = 1, unitPrice)" if {
	valid_post_commodity
	not post_commodity_ok
}

post_commodity_ok if {
	valid_post_commodity
	sec.post_commodity_hook.found == true
	sec.post_commodity_hook.qty_uses_quantity == true
	object.get(sec.post_commodity_hook, "stacks", null) == 1
	sec.post_commodity_hook.passes_unit_price == true
}

deny contains "G4.7: Core.OnPosted must multiply commodity unitPrice by qty through Rules.Mul / Flips.Mul" if {
	valid_root
	object.get(sec, "on_posted_multiplies_unit_via_rules", null) != true
}

deny contains "G4.7: Adapter.OwnedAuctions must normalize C_AuctionHouse commodity per-unit buyoutAmount via Rules.Mul(buyout, qty)" if {
	valid_root
	object.get(sec, "owned_auctions_normalizes_commodity", null) != true
}

deny contains "G4.7: input.g4_7.client_name_branches must be an array" if {
	valid_root
	not is_array(object.get(sec, "client_name_branches", null))
}

deny contains msg if {
	valid_root
	branches := object.get(sec, "client_name_branches", null)
	is_array(branches)
	some hit in branches
	msg := format_branch_hit(hit)
}

format_branch_hit(hit) := msg if {
	is_object(hit)
	p := object.get(hit, "path", "<unknown>")
	ln := object.get(hit, "line", "?")
	sym := object.get(hit, "symbol", "<symbol>")
	cd := object.get(hit, "code", "")
	msg := sprintf("G4.7: %v:%v branches on client identifier %v (%v); check function existence instead", [p, ln, sym, cd])
} else := "G4.7: malformed entry in input.g4_7.client_name_branches"

valid_tests if {
	valid_root
	t := object.get(sec, "tests", null)
	is_object(t)
	is_boolean(object.get(t, "unit_cancel_covers_commodity_qty", null))
	is_boolean(object.get(t, "ct_hooks_covers_era", null))
	is_boolean(object.get(t, "ct_hooks_covers_forever", null))
}

deny contains "G4.7: missing or invalid input.g4_7.tests coverage flags" if {
	valid_root
	not valid_tests
}

deny contains "G4.7: unit/ct tests must cover multi-quantity commodity owned auctions and both Era and Forever post hooks" if {
	valid_tests
	not all_ah_tests_present
}

all_ah_tests_present if {
	valid_tests
	sec.tests.unit_cancel_covers_commodity_qty == true
	sec.tests.ct_hooks_covers_era == true
	sec.tests.ct_hooks_covers_forever == true
}
