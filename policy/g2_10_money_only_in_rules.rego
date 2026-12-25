# G2.10 — All fee, trend, profit, margin, reset, and price-zone ratio math lives exclusively in
# Model/Rules.lua (byte-identical to shared/Model/Rules.lua) and is backed by mutation testing.
package guardrails.g2_10

allowed_non_money_contexts := {"ui_alpha", "ui_screen_size"}

required_strategy_paths := {
	"SellThat/Model/Cancel.lua",
	"SellThat/Model/Engine.lua",
	"SellThat/Model/Flips.lua",
	"SellThat/Model/Reset.lua",
	"SellThat/Model/Sniper.lua",
	"SellThat/Model/VendorArb.lua",
}

required_rules_exports := {
	"BuyRoute",
	"CutCeil",
	"CutRateBp",
	"ExpectedDepositBurn",
	"FlipProjection",
	"IDiv",
	"Mul",
	"NeutralArb",
	"ResetProjection",
	"RisingTrend",
	"RobustTrend",
	"SUGGEST_HOLD_BP",
	"SellProjection",
	"Share",
	"ShouldCancel",
	"SuggestPrice",
	"UnitCeil",
}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g2_10", null))
}

sec := input.g2_10 if valid_root

deny contains "G2.10: missing or non-object input.g2_10 section" if {
	not valid_root
}

valid_hashes if {
	valid_root
	a := object.get(sec, "addon_rules_sha256", null)
	s := object.get(sec, "shared_rules_sha256", null)
	is_string(a)
	trim_space(a) != ""
	is_string(s)
	trim_space(s) != ""
}

deny contains "G2.10: missing SHA-256 digests for SellThat/Model/Rules.lua or shared/Model/Rules.lua" if {
	valid_root
	not valid_hashes
}

deny contains msg if {
	valid_hashes
	sec.addon_rules_sha256 != sec.shared_rules_sha256
	msg := sprintf("G2.10: SellThat/Model/Rules.lua (%v) differs from shared/Model/Rules.lua (%v)", [sec.addon_rules_sha256, sec.shared_rules_sha256])
}

deny contains "G2.10: input.g2_10.outside_money_math must be an array" if {
	valid_root
	not is_array(object.get(sec, "outside_money_math", null))
}

valid_math_hit(hit) if {
	is_object(hit)
	is_string(object.get(hit, "path", null))
	trim_space(hit.path) != ""
	is_number(object.get(hit, "line", null))
	is_string(object.get(hit, "kind", null))
	is_string(object.get(hit, "context", null))
	is_string(object.get(hit, "code", null))
}

deny contains msg if {
	valid_root
	hits := object.get(sec, "outside_money_math", null)
	is_array(hits)
	some idx, hit in hits
	not valid_math_hit(hit)
	msg := sprintf("G2.10: malformed outside_money_math[%v] entry", [idx])
}

deny contains msg if {
	valid_root
	hits := object.get(sec, "outside_money_math", null)
	is_array(hits)
	some hit in hits
	valid_math_hit(hit)
	not hit.context in allowed_non_money_contexts
	msg := sprintf("G2.10: money/rate arithmetic outside Rules.lua at %v:%v [%v]: %v", [hit.path, hit.line, hit.kind, hit.code])
}

valid_strategies if {
	valid_root
	mods := object.get(sec, "strategy_modules", null)
	is_array(mods)
	count(mods) >= 6
}

deny contains "G2.10: input.g2_10.strategy_modules must be an array of at least 6 strategy modules" if {
	valid_root
	not valid_strategies
}

valid_strategy_entry(m) if {
	is_object(m)
	is_string(object.get(m, "path", null))
	trim_space(m.path) != ""
	is_boolean(object.get(m, "exists", null))
	is_boolean(object.get(m, "delegates_to_rules", null))
}

deny contains msg if {
	valid_strategies
	some idx, m in sec.strategy_modules
	not valid_strategy_entry(m)
	msg := sprintf("G2.10: malformed strategy_modules[%v] entry", [idx])
}

deny contains msg if {
	valid_strategies
	present := {m.path | some m in sec.strategy_modules; valid_strategy_entry(m)}
	some req in required_strategy_paths
	not req in present
	msg := sprintf("G2.10: missing strategy module inspection for %v", [req])
}

deny contains msg if {
	valid_strategies
	some m in sec.strategy_modules
	valid_strategy_entry(m)
	m.exists != true
	msg := sprintf("G2.10: strategy module %v is missing", [m.path])
}

deny contains msg if {
	valid_strategies
	some m in sec.strategy_modules
	valid_strategy_entry(m)
	m.exists == true
	m.delegates_to_rules != true
	msg := sprintf("G2.10: strategy module %v does not delegate money arithmetic to Model/Rules.lua", [m.path])
}

valid_exports if {
	valid_root
	ex := object.get(sec, "rules_exports", null)
	is_array(ex)
	every sym in ex {
		is_string(sym)
	}
}

deny contains "G2.10: input.g2_10.rules_exports must be an array of strings" if {
	valid_root
	not valid_exports
}

deny contains msg if {
	valid_exports
	exported := {sym | some sym in sec.rules_exports}
	some req in required_rules_exports
	not req in exported
	msg := sprintf("G2.10: Model/Rules.lua is missing required export Rules.%v", [req])
}

valid_mutant_count(mc) if {
	is_number(mc)
	mc >= 200
	round(mc) == mc
}

deny contains msg if {
	valid_root
	mc := object.get(sec, "mutant_count", null)
	not valid_mutant_count(mc)
	msg := sprintf("G2.10: tools/mutate_rules.py mutant_count (%v) must be an integer >= 200", [mc])
}
