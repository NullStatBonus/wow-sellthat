# G6.8 — TOC version parity, TOC file-order parity, CHANGELOG.md version section, Model/Layout.lua
# region coverage in docs/ux-layout.md, and foundation plan version floor + CheckThat drift warnings.
package guardrails.g6_8

expected_tocs := {"SellThat/SellThat_Vanilla.toc", "SellThat/SellThat_Camelot.toc"}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g6_8", null))
}

sec := input.g6_8 if valid_root

deny contains "G6.8: missing or non-object input.g6_8 section" if {
	not valid_root
}

valid_toc_entry(t) if {
	is_object(t)
	p := object.get(t, "path", null)
	is_string(p)
	ver := object.get(t, "version", null)
	is_string(ver)
	regex.match("^[0-9]+\\.[0-9]+\\.[0-9]+(-(alpha|beta|rc)(\\.?[0-9]+)?)?$", ver) # the names tools/release_channel.sh accepts
	vint := object.get(t, "version_int", null)
	is_number(vint)
	vint >= 100
	round(vint) == vint
	files := object.get(t, "files", null)
	is_array(files)
	count(files) > 0
	every f in files {
		is_string(f)
		trim_space(f) != ""
	}
}

valid_tocs if {
	valid_root
	tocs := object.get(sec, "tocs", null)
	is_array(tocs)
	count(tocs) == 2
	every t in tocs {
		valid_toc_entry(t)
	}
}

deny contains "G6.8: input.g6_8.tocs must contain valid Vanilla and Camelot TOC records" if {
	valid_root
	not valid_tocs
}

deny contains msg if {
	valid_tocs
	present := {t.path | some t in sec.tocs}
	some req in expected_tocs
	not req in present
	msg := sprintf("G6.8: missing required TOC file %v", [req])
}

deny contains msg if {
	valid_tocs
	t0 := sec.tocs[0]
	t1 := sec.tocs[1]
	not same_toc_version(t0, t1)
	msg := sprintf("G6.8: TOC version mismatch (%v has '%v'/%v, %v has '%v'/%v)", [t0.path, t0.version, t0.version_int, t1.path, t1.version, t1.version_int])
}

same_toc_version(a, b) if {
	a.version == b.version
	a.version_int == b.version_int
}

deny contains msg if {
	valid_tocs
	t0 := sec.tocs[0]
	t1 := sec.tocs[1]
	t0.files != t1.files
	msg := sprintf("G6.8: file load order differs between %v and %v", [t0.path, t1.path])
}

valid_changelog if {
	valid_root
	cv := object.get(sec, "changelog_versions", null)
	is_array(cv)
	every v in cv {
		is_string(v)
	}
}

deny contains "G6.8: input.g6_8.changelog_versions must be an array of strings" if {
	valid_root
	not valid_changelog
}

deny contains msg if {
	valid_tocs
	valid_changelog
	ver := sec.tocs[0].version
	versions := {v | some v in sec.changelog_versions}
	not ver in versions
	msg := sprintf("G6.8: CHANGELOG.md has no '## %v' section matching the TOC version", [ver])
}

valid_layout_lists if {
	valid_root
	opp := object.get(sec, "layout_opp_regions", null)
	doc := object.get(sec, "ux_layout_documented_regions", null)
	is_array(opp)
	count(opp) > 0
	every r in opp {
		is_string(r)
	}
	is_array(doc)
	every d in doc {
		is_string(d)
	}
}

deny contains "G6.8: layout_opp_regions and ux_layout_documented_regions must be valid string arrays" if {
	valid_root
	not valid_layout_lists
}

deny contains msg if {
	valid_layout_lists
	documented := {d | some d in sec.ux_layout_documented_regions}
	some region in sec.layout_opp_regions
	not region in documented
	msg := sprintf("G6.8: Model/Layout.lua region '%v' is not documented in docs/ux-layout.md", [region])
}

valid_plan if {
	valid_root
	fp := object.get(sec, "foundation_plan", null)
	is_object(fp)
	is_boolean(object.get(fp, "exists", null))
	is_array(object.get(fp, "tocs_listed", null))
}

deny contains "G6.8: missing or invalid input.g6_8.foundation_plan metadata" if {
	valid_root
	not valid_plan
}

deny contains "G6.8: plans/sellthat.foundation.yaml is missing" if {
	valid_plan
	sec.foundation_plan.exists != true
}

deny contains msg if {
	valid_plan
	sec.foundation_plan.exists == true
	listed := {t | some t in sec.foundation_plan.tocs_listed; is_string(t)}
	some req in expected_tocs
	not req in listed
	msg := sprintf("G6.8: plans/sellthat.foundation.yaml offline.tocs does not list %v", [req])
}

deny contains msg if {
	valid_tocs
	valid_plan
	sec.foundation_plan.exists == true
	toc_int := sec.tocs[0].version_int
	s1_min := object.get(sec.foundation_plan, "s1_version_min", null)
	not valid_s1_floor(s1_min, toc_int)
	msg := sprintf("G6.8: plans/sellthat.foundation.yaml st.f1.1 floor (%v) must be an integer in [100, %v]", [s1_min, toc_int])
}

valid_s1_floor(s1_min, toc_int) if {
	is_number(s1_min)
	round(s1_min) == s1_min
	s1_min >= 100
	s1_min <= toc_int
}

warn contains msg if {
	valid_tocs
	valid_plan
	sec.foundation_plan.exists == true
	floor := object.get(sec.foundation_plan, "s1_version_min", null)
	offline := object.get(sec.foundation_plan, "offline_version_min", null)
	offline != floor
	msg := sprintf("G6.8: offline version minimum (%v) differs from the foundation plan minimum (%v)", [offline, floor])
}

warn contains msg if {
	valid_tocs
	toc_int := sec.tocs[0].version_int
	ct_ver := object.get(sec, "ct_startup_version", null)
	ct_ver != toc_int
	msg := sprintf("G6.8: tests/ct/test_startup.lua version check (%v) trails TOC version (%v); sync during CheckThat contract update", [ct_ver, toc_int])
}
