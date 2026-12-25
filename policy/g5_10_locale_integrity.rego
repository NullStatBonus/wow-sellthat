# G5.10 — All 6 locales (enUS, deDE, frFR, esES, ruRU, zhCN) maintain 100% key parity, valid
# Lua string.format specifiers (no unescaped '%'), no raw '|', and zero UI L[...] concatenation.
package guardrails.g5_10

required_locales := {"enUS", "deDE", "frFR", "esES", "ruRU", "zhCN"}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g5_10", null))
}

sec := input.g5_10 if valid_root

deny contains "G5.10: missing or non-object input.g5_10 section" if {
	not valid_root
}

valid_packs_array if {
	valid_root
	is_array(object.get(sec, "packs", null))
}

deny contains "G5.10: input.g5_10.packs must be an array" if {
	valid_root
	not valid_packs_array
}

deny contains msg if {
	valid_packs_array
	present := {loc |
		some p in sec.packs
		is_object(p)
		loc := object.get(p, "locale", null)
		is_string(loc)
		object.get(p, "exists", null) == true
	}
	some loc in required_locales
	not loc in present
	msg := sprintf("G5.10: required locale pack %v is missing", [loc])
}

valid_pack(p) if {
	is_object(p)
	is_string(object.get(p, "locale", null))
	object.get(p, "exists", null) == true
	is_boolean(object.get(p, "has_locale_guard", null))
	is_number(object.get(p, "key_count", null))
	is_array(object.get(p, "missing_keys", null))
	is_array(object.get(p, "extra_keys", null))
	is_array(object.get(p, "raw_pipe_keys", null))
	is_array(object.get(p, "invalid_format_keys", null))
	is_array(object.get(p, "mismatched_specifier_keys", null))
}

missing_pack_entry(p) if {
	is_object(p)
	is_string(object.get(p, "locale", null))
	object.get(p, "exists", null) == false
}

deny contains msg if {
	valid_packs_array
	some idx, p in sec.packs
	not valid_pack(p)
	not missing_pack_entry(p)
	msg := sprintf("G5.10: malformed locale pack record at packs[%v]", [idx])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	p.locale != "enUS"
	p.has_locale_guard != true
	msg := sprintf("G5.10: locale pack %v is missing its GetLocale() ~= '%v' guard", [p.locale, p.locale])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	p.key_count < 50
	msg := sprintf("G5.10: locale pack %v has suspiciously few keys (%v < 50)", [p.locale, p.key_count])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	some k in p.missing_keys
	msg := sprintf("G5.10: locale %v is missing enUS key '%v'", [p.locale, k])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	some k in p.extra_keys
	msg := sprintf("G5.10: locale %v defines extra key '%v' not in enUS", [p.locale, k])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	some k in p.raw_pipe_keys
	msg := sprintf("G5.10: locale %v contains raw '|' in key '%v'; double pipes for WoW chat/UI safety", [p.locale, k])
}

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	some fk in p.invalid_format_keys
	msg := format_invalid_fmt(p.locale, fk)
}

format_invalid_fmt(loc, fk) := msg if {
	is_object(fk)
	k := object.get(fk, "key", "<unknown>")
	err := object.get(fk, "error", "<error>")
	msg := sprintf("G5.10: locale %v has invalid string.format syntax in '%v' (%v)", [loc, k, err])
} else := sprintf("G5.10: locale %v has malformed invalid_format_keys entry", [loc])

deny contains msg if {
	valid_packs_array
	some p in sec.packs
	valid_pack(p)
	some k in p.mismatched_specifier_keys
	msg := sprintf("G5.10: locale %v format specifiers do not match enUS for '%v'", [p.locale, k])
}

valid_ast_arrays if {
	valid_root
	is_array(object.get(sec, "ui_concatenations", null))
	is_array(object.get(sec, "variable_keys", null))
}

deny contains "G5.10: input.g5_10.ui_concatenations and variable_keys must be arrays" if {
	valid_root
	not valid_ast_arrays
}

deny contains msg if {
	valid_ast_arrays
	some hit in sec.ui_concatenations
	msg := format_concat_hit(hit)
}

format_concat_hit(hit) := msg if {
	is_object(hit)
	p := object.get(hit, "path", "<unknown>")
	ln := object.get(hit, "line", "?")
	cd := object.get(hit, "code", "")
	msg := sprintf("G5.10: %v:%v concatenates L[...] fragment (%v); use whole English sentences with string.format", [p, ln, cd])
} else := "G5.10: malformed entry in input.g5_10.ui_concatenations"

deny contains msg if {
	valid_ast_arrays
	some hit in sec.variable_keys
	msg := format_var_key_hit(hit)
}

format_var_key_hit(hit) := msg if {
	is_object(hit)
	p := object.get(hit, "path", "<unknown>")
	ln := object.get(hit, "line", "?")
	cd := object.get(hit, "code", "")
	msg := sprintf("G5.10: %v:%v indexes L[...] with a non-literal key (%v)", [p, ln, cd])
} else := "G5.10: malformed entry in input.g5_10.variable_keys"
