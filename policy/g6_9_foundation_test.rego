package guardrails.g6_9_test

import data.guardrails.g6_9

ids := ["st.f1.1", "st.f1.3", "st.f1.4", "st.f2.1", "st.f2.2",
	"st.f3.1", "st.f3.2", "st.f4.2", "st.f4.3", "st.f5.1"]

fixture_plan := {
	"addon": "SellThat",
	"offline": {"tocs": {"era": "SellThat/SellThat_Vanilla.toc", "forever": "SellThat/SellThat_Camelot.toc"}},
	"title": "SellThat foundation plan",
	"commands": ["/st", "/sellthat"],
	"sections": [{"steps": [item |
		some id in ids
		item := {
			"id": id, "auto": true, "verify": ["assertions"],
			"assertions": g6_9.evidence[id],
			"action": {"kind": "manual", "commands": object.get(g6_9.commands, id, [])},
		}
	]}],
}

workflow := `jobs:
  addon-gates:
    steps:
      - uses: actions/checkout@v4
        with:
          repository: NullStatBonus/wow-checkthat
          ref: abcdef0123456789abcdef0123456789abcdef01
          path: .checkthat
      - run: make check ci CT=.checkthat/tools/ct
`

fixture := {"g6_9": {
	"plan": yaml.marshal(fixture_plan),
	"workflow": workflow,
	"targets": g6_9.required,
	"mutation_timeouts": [10],
}}

test_valid_foundation if {
	count(g6_9.deny) == 0 with input as fixture
}

test_invalid_evidence if {
	every bad in [null, {}, {"g6_9": []}, {"g6_9": {"plan": "[", "workflow": "["}}] {
		count(g6_9.deny) > 0 with input as bad
	}
}

test_unreviewed_actions_and_manual_judgment if {
	every path, value in {
		"/auto": false,
		"/verify": ["manual"],
		"/assertions": [{"kind": "log", "diagnostic": true}],
		"/action/kind": "secure-macro",
		"/action/macro": "/click SellThatActionBtn",
		"/action/commands": ["/st qs 4306", "/st list"],
	} {
		plan := json.patch(fixture_plan, [{"op": "add", "path": concat("", ["/sections/0/steps/6", path]), "value": value}])
		bad := object.union(fixture, {"g6_9": {"plan": yaml.marshal(plan)}})
		messages := g6_9.deny with input as bad
		some msg in messages
		contains(msg, "st.f3.2")
	}
}

test_wrong_or_incomplete_evidence if {
	every path, value in {
		"/offline/tocs/era": "SellThat/SellThat_Camelot.toc",
		"/offline/tocs/forever": null,
		"/sections/0/steps/6/assertions": [g6_9.fact("entry.integration", "eq", "working")],
		"/sections/0/steps/6/assertions/0/pattern": "done scanned=",
		"/sections/0/steps/6/assertions/0/absent": true,
		"/sections/0/steps/7/assertions/0/capture": "other",
		"/sections/0/steps/8/assertions/1/diagnostic": true,
		"/sections/0/steps/8/assertions/0/equals": "anything",
		"/sections/0/steps/9/assertions/0/absent": false,
	} {
		changed := json.patch(fixture_plan, [{"op": "add", "path": path, "value": value}])
		bad := object.union(fixture, {"g6_9": {"plan": yaml.marshal(changed)}})
		count(g6_9.deny) > 0 with input as bad
	}
}

test_missing_step if {
	short := json.patch(fixture_plan, [{"op": "remove", "path": "/sections/0/steps/9"}])
	bad := object.union(fixture, {"g6_9": {"plan": yaml.marshal(short)}})
	count(g6_9.deny) > 0 with input as bad
}

test_missing_gate if {
	every target, _ in g6_9.required {
		bad := object.union(fixture, {"g6_9": {"targets": {target: []}}})
		count(g6_9.deny) > 0 with input as bad
	}
}

test_unpinned_or_skipped_ci if {
	every change in [
		["abcdef0123456789abcdef0123456789abcdef01", "main"],
		["check ci", "check"],
		["    steps:", "    continue-on-error: true\n    steps:"],
		["    steps:", "    if: false\n    steps:"],
		[".checkthat/tools/ct", "ct"],
	] {
		bad := object.union(fixture, {"g6_9": {"workflow": replace(workflow, change[0], change[1])}})
		count(g6_9.deny) > 0 with input as bad
	}
}

test_unbounded_mutations if {
	every timeouts in [[], [null], [0], [10, 11], ["10"]] {
		bad := object.union(fixture, {"g6_9": {"mutation_timeouts": timeouts}})
		count(g6_9.deny) > 0 with input as bad
	}
}

test_incomplete_guardrail_inputs if {
	every key in ["plan", "workflow", "targets", "mutation_timeouts"] {
		partial := object.remove(fixture.g6_9, {key})
		count(g6_9.deny) > 0 with input as {"g6_9": partial}
		every value in [null, 42] {
			count(g6_9.deny) > 0 with input as {"g6_9": object.union(partial, {key: value})}
		}
	}
}
