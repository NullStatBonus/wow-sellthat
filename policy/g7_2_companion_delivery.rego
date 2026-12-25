# G7.2 — Companion data delivery stays outside SellThat/ (empty stub only), guards
# _G.SellThat_OutsideData by generatedAt monotonicity, shares primary_items by local reference,
# and writes every file atomically via PID-unique temp + sync_all() + rename.
package guardrails.g7_2

valid_root if {
	is_object(input)
	is_object(object.get(input, "g7_2", null))
}

sec := input.g7_2 if valid_root

deny contains "G7.2: missing or non-object input.g7_2 section" if {
	not valid_root
}

valid_stub if {
	valid_root
	st := object.get(sec, "outside_stub", null)
	is_object(st)
	is_string(object.get(st, "path", null))
	is_boolean(object.get(st, "exists", null))
	ncl := object.get(st, "non_comment_lines", null)
	is_number(ncl)
	ncl >= 0
	round(ncl) == ncl
	is_boolean(object.get(st, "contains_generated_dataset", null))
}

deny contains "G7.2: missing or invalid input.g7_2.outside_stub metadata" if {
	valid_root
	not valid_stub
}

deny contains "G7.2: SellThat/Data/OutsidePrices.lua stub is missing (required by TOC load list)" if {
	valid_stub
	sec.outside_stub.exists != true
}

deny contains msg if {
	valid_stub
	sec.outside_stub.contains_generated_dataset == true
	msg := sprintf("G7.2: %v contains generated price data; companion datasets belong only in SellThat_Data/", [sec.outside_stub.path])
}

deny contains msg if {
	valid_stub
	sec.outside_stub.non_comment_lines > 5
	msg := sprintf("G7.2: %v has %v non-comment lines (> 5); keep it an empty stub", [sec.outside_stub.path, sec.outside_stub.non_comment_lines])
}

deny contains "G7.2: input.g7_2.forbidden_addon_files must be an array" if {
	valid_root
	not is_array(object.get(sec, "forbidden_addon_files", null))
}

deny contains msg if {
	valid_root
	files := object.get(sec, "forbidden_addon_files", null)
	is_array(files)
	some f in files
	msg := sprintf("G7.2: forbidden generated data file %v inside SellThat/", [f])
}

deny contains "G7.2: companion lua_export.rs must guard _G.SellThat_OutsideData assignment with generatedAt monotonicity" if {
	valid_root
	object.get(sec, "emits_generated_at_monotonic_guard", null) != true
}

deny contains "G7.2: companion schema v2 export must share primary_items by Lua local reference instead of duplicating tables" if {
	valid_root
	object.get(sec, "emits_shared_primary_items_local", null) != true
}

valid_atomic if {
	valid_root
	aw := object.get(sec, "atomic_writer", null)
	is_object(aw)
	is_boolean(object.get(aw, "defined", null))
	is_boolean(object.get(aw, "uses_pid", null))
	is_boolean(object.get(aw, "uses_atomic_seq", null))
	is_boolean(object.get(aw, "calls_sync_all", null))
	is_boolean(object.get(aw, "calls_rename", null))
}

deny contains "G7.2: missing or invalid input.g7_2.atomic_writer metadata" if {
	valid_root
	not valid_atomic
}

deny contains "G7.2: write_bytes_atomic in companion/src/paths.rs must use PID + atomic sequence + sync_all() + fs::rename" if {
	valid_atomic
	not atomic_writer_complete
}

atomic_writer_complete if {
	valid_atomic
	sec.atomic_writer.defined == true
	sec.atomic_writer.uses_pid == true
	sec.atomic_writer.uses_atomic_seq == true
	sec.atomic_writer.calls_sync_all == true
	sec.atomic_writer.calls_rename == true
}

deny contains "G7.2: input.g7_2.raw_fs_writes must be an array" if {
	valid_root
	not is_array(object.get(sec, "raw_fs_writes", null))
}

deny contains msg if {
	valid_root
	writes := object.get(sec, "raw_fs_writes", null)
	is_array(writes)
	some hit in writes
	msg := format_raw_write(hit)
}

format_raw_write(hit) := msg if {
	is_object(hit)
	p := object.get(hit, "path", "<unknown>")
	ln := object.get(hit, "line", "?")
	cd := object.get(hit, "code", "")
	msg := sprintf("G7.2: non-atomic fs::write in production companion code at %v:%v (%v); use write_bytes_atomic", [p, ln, cd])
} else := "G7.2: malformed entry in input.g7_2.raw_fs_writes"
