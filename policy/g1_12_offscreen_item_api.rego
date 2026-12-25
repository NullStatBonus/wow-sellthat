# G1.12 — Off-screen filtering, search, and pre-qualification never call server-loading item APIs;
# Model/ and Data/ stay pure Lua with zero game globals or Adapter calls.
package guardrails.g1_12

valid_root if {
	is_object(input)
	is_object(object.get(input, "g1_12", null))
}

sec := input.g1_12 if valid_root

deny contains "G1.12: missing or non-object input.g1_12 section" if {
	not valid_root
}

deny contains "G1.12: input.g1_12.model_data_game_calls must be an array" if {
	valid_root
	not is_array(object.get(sec, "model_data_game_calls", null))
}

deny contains msg if {
	valid_root
	calls := object.get(sec, "model_data_game_calls", null)
	is_array(calls)
	some idx, hit in calls
	msg := format_model_call(idx, hit)
}

format_model_call(_, hit) := msg if {
	is_object(hit)
	p := object.get(hit, "path", "<unknown>")
	ln := object.get(hit, "line", "?")
	sym := object.get(hit, "symbol", "<symbol>")
	cd := object.get(hit, "code", "")
	msg := sprintf("G1.12: pure Model/Data module %v:%v calls game/Adapter symbol %v (%v)", [p, ln, sym, cd])
} else := msg if {
	msg := "G1.12: malformed entry in input.g1_12.model_data_game_calls"
}

valid_flip_prequal if {
	valid_root
	fp := object.get(sec, "flip_prequal", null)
	is_object(fp)
	is_boolean(object.get(fp, "found", null))
	is_boolean(object.get(fp, "uses_static_vendor_data", null))
	is_array(object.get(fp, "pre_qual_loading_calls", null))
}

deny contains "G1.12: missing or invalid input.g1_12.flip_prequal metadata" if {
	valid_root
	not valid_flip_prequal
}

deny contains "G1.12: Core.FlipRows not found in SellThat/Core/Core.lua" if {
	valid_flip_prequal
	sec.flip_prequal.found != true
}

deny contains "G1.12: Core.FlipRows must pre-qualify vendor floors from static VendorData.SellPrice before E.Opportunities" if {
	valid_flip_prequal
	sec.flip_prequal.found == true
	sec.flip_prequal.uses_static_vendor_data != true
}

deny contains msg if {
	valid_flip_prequal
	some hit in sec.flip_prequal.pre_qual_loading_calls
	msg := format_prequal_hit(hit)
}

format_prequal_hit(hit) := msg if {
	is_object(hit)
	c := object.get(hit, "call", "<call>")
	ln := object.get(hit, "line", "?")
	cd := object.get(hit, "code", "")
	msg := sprintf("G1.12: Core.FlipRows calls loading/item API %v at line %v before qualification (%v)", [c, ln, cd])
} else := "G1.12: malformed entry in flip_prequal.pre_qual_loading_calls"

valid_search if {
	valid_root
	sf := object.get(sec, "search_filter", null)
	is_object(sf)
	is_boolean(object.get(sf, "uses_debounce", null))
	is_boolean(object.get(sf, "uses_cached_item_name", null))
	is_array(object.get(sf, "filter_loading_calls", null))
}

deny contains "G1.12: missing or invalid input.g1_12.search_filter metadata" if {
	valid_root
	not valid_search
}

deny contains "G1.12: Report search control must debounce redraws via Adapter.After" if {
	valid_search
	sec.search_filter.uses_debounce != true
}

deny contains msg if {
	valid_search
	sec.search_filter.uses_debounce == true
	d := object.get(sec.search_filter, "debounce_seconds", null)
	not valid_debounce_window(d)
	msg := sprintf("G1.12: search debounce_seconds (%v) must be a number in (0, 0.5]", [d])
}

valid_debounce_window(d) if {
	is_number(d)
	d > 0
	d <= 0.5
}

deny contains "G1.12: Report search filter must resolve off-screen item names via CachedItemName" if {
	valid_search
	sec.search_filter.uses_cached_item_name != true
}

valid_filter_hit(hit) if {
	is_object(hit)
	is_string(object.get(hit, "call", null))
	is_number(object.get(hit, "line", null))
	is_boolean(object.get(hit, "guarded_by_watch_or_picked", null))
	is_string(object.get(hit, "code", null))
}

deny contains msg if {
	valid_search
	some idx, hit in sec.search_filter.filter_loading_calls
	not valid_filter_hit(hit)
	msg := sprintf("G1.12: malformed filter_loading_calls[%v] entry", [idx])
}

deny contains msg if {
	valid_search
	some hit in sec.search_filter.filter_loading_calls
	valid_filter_hit(hit)
	hit.guarded_by_watch_or_picked != true
	msg := sprintf("G1.12: Report search filter calls server-loading %v at line %v without watch/picked guard (%v)", [hit.call, hit.line, hit.code])
}
