# G7.1 — Companion untrusted plugin, HTTP and SavedVariables safety limits: sandboxed plugins, one paced
# web client that protects data providers, bounded HTTP bodies (<= 64 MiB),
# calendar-day span cap (<= 366), Lua 53-bit copper limit, parser recursion cap (<= 64),
# https:// attribution URLs, Lua control/pipe escaping, and CSV formula neutralization.
package guardrails.g7_1

max_allowed_http_bytes := 67108864 # 64 MiB

max_allowed_calendar_days := 366

expected_max_lua_copper_str := "9007199254740991" # 2^53 - 1

max_allowed_parse_depth := 64

expected_source_paths := {
	"companion/src/web.rs",
}

# Lowest and highest value of each published plugin limit (companion/plugins/spec/v1). A wider limit needs a decision here.
plugin_limit_ranges := {
	"memory_mb": [16, 512],
	"script_seconds": [1, 30],
	"script_kb": [1, 1024],
	"rows": [1, 2000000],
	"redirects": [0, 3],
	"connect_seconds": [1, 10],
	"reply_seconds": [1, 45],
	"requests": [1, 10],
	"sync_requests": [1, 60],
	"request_spacing_ms": [1000, 60000],
	"min_interval_minutes": [15, 1440],
	"backoff_max_minutes": [1440, 10080],
	"hold_max_minutes": [1440, 10080],
	"cache_mb": [1, 256],
}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g7_1", null))
}

sec := input.g7_1 if valid_root

deny contains "G7.1: missing or non-object input.g7_1 section" if {
	not valid_root
}

deny contains msg if {
	valid_root
	n := object.get(sec, "max_http_body_bytes", null)
	not valid_http_limit(n)
	msg := sprintf("G7.1: the plugin reply limit in bytes (%v) must be an integer in [1048576, %v]", [n, max_allowed_http_bytes])
}

valid_http_limit(n) if {
	is_number(n)
	round(n) == n
	n >= 1048576
	n <= max_allowed_http_bytes
}

valid_source_clients if {
	valid_root
	sc := object.get(sec, "source_clients", null)
	is_array(sc)
	count(sc) >= 1
}

deny contains "G7.1: input.g7_1.source_clients must list the companion HTTP source" if {
	valid_root
	not valid_source_clients
}

deny contains msg if {
	valid_source_clients
	present := {p |
		some sc in sec.source_clients
		is_object(sc)
		p := object.get(sc, "path", null)
		is_string(p)
	}
	some req in expected_source_paths
	not req in present
	msg := sprintf("G7.1: missing companion source client inspection for %v", [req])
}

deny contains msg if {
	valid_source_clients
	some idx, sc in sec.source_clients
	not valid_source_client_record(sc)
	msg := sprintf("G7.1: malformed source_clients[%v] record", [idx])
}

deny contains msg if {
	valid_source_clients
	some sc in sec.source_clients
	valid_source_client_record(sc)
	not sc.path in expected_source_paths
	msg := sprintf("G7.1: %v opens its own connection. Only companion/src/web.rs may go online", [sc.path])
}

deny contains msg if {
	valid_root
	limits := object.get(sec, "plugin_limits", {})
	some name, range in plugin_limit_ranges
	not in_range(object.get(limits, name, null), range)
	msg := sprintf("G7.1: plugin limit %v must be a number in [%v, %v]", [name, range[0], range[1]])
}

in_range(n, range) if {
	is_number(n)
	n >= range[0]
	n <= range[1]
}

# The refresh job, and the button that opens the plugins folder.
expected_process_starters := {"companion/src/gui/source.rs", "companion/src/schedule.rs"}

deny contains msg if {
	valid_root
	found := object.get(sec, "process_starters", null)
	not only_expected_starters(found)
	msg := sprintf("G7.1: Companion files that start programs (%v) must be exactly %v", [found, expected_process_starters])
}

only_expected_starters(found) if {
	is_array(found)
	{f | some f in found} == expected_process_starters
}

deny contains "G7.1: companion plugin.rs must run plugins in the Luau sandbox with memory and time limits and as text only" if {
	valid_root
	object.get(sec, "sandboxes_plugins", null) != true
}

deny contains "G7.1: companion web.rs must keep one connection, pause between requests, check each redirect and stop after 429 or 503" if {
	valid_root
	object.get(sec, "sends_one_paced_request_at_a_time", null) != true
}

valid_source_client_record(sc) if {
	is_object(sc)
	is_string(object.get(sc, "path", null))
	is_boolean(object.get(sc, "uses_bounded_reader", null))
	is_boolean(object.get(sc, "uses_unbounded_reqwest_json", null))
}

deny contains msg if {
	valid_source_clients
	some sc in sec.source_clients
	valid_source_client_record(sc)
	not valid_source_client_bounds(sc)
	msg := sprintf("G7.1: companion source %v must read each reply with a size limit and never call .json(), .bytes() or .text()", [sc.path])
}

valid_source_client_bounds(sc) if {
	sc.uses_bounded_reader == true
	sc.uses_unbounded_reqwest_json == false
}

deny contains msg if {
	valid_root
	d := object.get(sec, "max_calendar_span_days", null)
	not valid_span_limit(d)
	msg := sprintf("G7.1: MAX_CALENDAR_SPAN_DAYS (%v) must be an integer in [30, %v]", [d, max_allowed_calendar_days])
}

valid_span_limit(d) if {
	is_number(d)
	round(d) == d
	d >= 30
	d <= max_allowed_calendar_days
}

deny contains msg if {
	valid_root
	c := object.get(sec, "max_lua_copper_str", null)
	c != expected_max_lua_copper_str
	msg := sprintf("G7.1: MAX_LUA_COPPER (%v) must equal %v (2^53 - 1)", [c, expected_max_lua_copper_str])
}

deny contains msg if {
	valid_root
	d := object.get(sec, "max_parse_depth", null)
	not valid_depth_limit(d)
	msg := sprintf("G7.1: SavedVariables MAX_PARSE_DEPTH (%v) must be an integer in [8, %v]", [d, max_allowed_parse_depth])
}

valid_depth_limit(d) if {
	is_number(d)
	round(d) == d
	d >= 8
	d <= max_allowed_parse_depth
}

deny contains "G7.1: companion lua_export.rs must validate attribution URLs against https://" if {
	valid_root
	object.get(sec, "validates_https_attribution_url", null) != true
}

deny contains "G7.1: companion lua_export.rs must escape ASCII control bytes (0x00..0x1f, 0x7f) with 3-digit decimal escapes" if {
	valid_root
	object.get(sec, "escapes_lua_control_bytes", null) != true
}

deny contains "G7.1: companion lua_export.rs must double WoW '|' pipes ('||') in user/realm/source strings" if {
	valid_root
	object.get(sec, "escapes_wow_pipes", null) != true
}

deny contains "G7.1: companion finance_export.rs must neutralize spreadsheet formula prefixes ('=', '+', '-', '@')" if {
	valid_root
	object.get(sec, "sanitizes_csv_formulas", null) != true
}
