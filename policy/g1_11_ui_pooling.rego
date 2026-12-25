# G1.11 — Dynamic UI panels pool frames/regions, Chart:Resize guards unchanged dimensions,
# and shared overview cards never run inactive Finance queries (FinData).
package guardrails.g1_11

valid_root if {
	is_object(input)
	is_object(object.get(input, "g1_11", null))
}

sec := input.g1_11 if valid_root

deny contains "G1.11: missing or non-object input.g1_11 section" if {
	not valid_root
}

valid_ui_files if {
	valid_root
	files := object.get(sec, "ui_files", null)
	is_array(files)
	count(files) > 0
}

deny contains "G1.11: input.g1_11.ui_files must be a non-empty array" if {
	valid_root
	not valid_ui_files
}

valid_ui_file_entry(f) if {
	is_object(f)
	path := object.get(f, "path", null)
	is_string(path)
	trim_space(path) != ""
	is_array(object.get(f, "set_parent_nil_lines", null))
	is_array(object.get(f, "unpooled_redraw_creates", null))
}

deny contains msg if {
	valid_ui_files
	some idx, f in sec.ui_files
	not valid_ui_file_entry(f)
	msg := sprintf("G1.11: malformed ui_files[%v] entry (requires non-empty string path and array violation lists)", [idx])
}

deny contains msg if {
	valid_ui_files
	some f in sec.ui_files
	valid_ui_file_entry(f)
	some idx, hit in f.set_parent_nil_lines
	not valid_line_hit(hit)
	msg := sprintf("G1.11: %v has malformed set_parent_nil_lines[%v] entry", [f.path, idx])
}

valid_line_hit(hit) if {
	is_object(hit)
	is_number(object.get(hit, "line", null))
	is_string(object.get(hit, "code", null))
}

deny contains msg if {
	valid_ui_files
	some f in sec.ui_files
	valid_ui_file_entry(f)
	some hit in f.set_parent_nil_lines
	valid_line_hit(hit)
	msg := sprintf("G1.11: %v:%v orphans a C++ frame via :SetParent(nil) (%v); pool and Hide() instead", [f.path, hit.line, hit.code])
}

valid_create_hit(hit) if {
	is_object(hit)
	is_string(object.get(hit, "fn", null))
	is_number(object.get(hit, "line", null))
	is_string(object.get(hit, "call", null))
	is_string(object.get(hit, "code", null))
}

deny contains msg if {
	valid_ui_files
	some f in sec.ui_files
	valid_ui_file_entry(f)
	some idx, hit in f.unpooled_redraw_creates
	not valid_create_hit(hit)
	msg := sprintf("G1.11: %v has malformed unpooled_redraw_creates[%v] entry", [f.path, idx])
}

deny contains msg if {
	valid_ui_files
	some f in sec.ui_files
	valid_ui_file_entry(f)
	some hit in f.unpooled_redraw_creates
	valid_create_hit(hit)
	msg := sprintf("G1.11: %v:%v allocates %v inside %v (%v); pool frames/regions outside Redraw/Refresh", [f.path, hit.line, hit.call, hit.fn, hit.code])
}

valid_chart_resize if {
	valid_root
	cr := object.get(sec, "chart_resize", null)
	is_object(cr)
	is_boolean(object.get(cr, "found", null))
	is_boolean(object.get(cr, "has_dimension_early_return", null))
}

deny contains "G1.11: Chart:Resize metadata missing or invalid in input.g1_11.chart_resize" if {
	valid_root
	not valid_chart_resize
}

deny contains "G1.11: Chart:Resize not found in SellThat/UI/Widgets.lua" if {
	valid_chart_resize
	sec.chart_resize.found != true
}

deny contains "G1.11: Chart:Resize must return early when (w, h) are unchanged before clearing self.sig" if {
	valid_chart_resize
	sec.chart_resize.found == true
	sec.chart_resize.has_dimension_early_return != true
}

valid_overview if {
	valid_root
	ov := object.get(sec, "report_overview", null)
	is_object(ov)
	is_boolean(object.get(ov, "found", null))
	is_boolean(object.get(ov, "calls_findata", null))
	is_boolean(object.get(ov, "calls_realized7d", null))
}

deny contains "G1.11: DrawOverview metadata missing or invalid in input.g1_11.report_overview" if {
	valid_root
	not valid_overview
}

deny contains "G1.11: View:DrawOverview not found in SellThat/UI/Report.lua" if {
	valid_overview
	sec.report_overview.found != true
}

deny contains "G1.11: View:DrawOverview must not call FinData() during Sell/Buy redraws; use lightweight Realized7d()" if {
	valid_overview
	sec.report_overview.calls_findata == true
}

deny contains "G1.11: View:DrawOverview must read 7-day realized total through Realized7d()" if {
	valid_overview
	sec.report_overview.found == true
	sec.report_overview.calls_realized7d != true
}
