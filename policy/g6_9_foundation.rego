package guardrails.g6_9

# Read the source plan even on machines without the CheckThat CLI.
plan := yaml.unmarshal(input.g6_9.plan) if {
	is_string(input.g6_9.plan)
	yaml.is_valid(input.g6_9.plan)
}

commands := {
	"st.f3.2": ["/st qs 4306"],
	"st.f4.2": ["/reload"],
	"st.f4.3": ["/st audit"],
}

steps := [step | some section in plan.sections; some step in section.steps]

valid_plan if {
	plan.addon == "SellThat"
	plan.offline.tocs.era == "SellThat/SellThat_Vanilla.toc"
	plan.offline.tocs.forever == "SellThat/SellThat_Camelot.toc"
	plan.title == "SellThat foundation plan"
	plan.commands == ["/st", "/sellthat"]
	[step.id | some step in steps] == [
		"st.f1.1", "st.f1.3", "st.f1.4", "st.f2.1", "st.f2.2",
		"st.f3.1", "st.f3.2", "st.f4.2", "st.f4.3", "st.f5.1",
	]
}

deny contains "G6.9: missing or changed foundation plan identity, clients, registrations or step sequence" if {
	not valid_plan
}

# A required but unrelated assertion cannot stand in for a server reply or an audit.
fact(key, op, value) := {"kind": "fact", "source": "facts", "addon": "SellThat", "key": key, "op": op, "value": value}

attempt(source, pattern) := {"kind": "log", "source": source, "scope": "attempt", "pattern": pattern}

evidence := {
	"st.f1.1": [object.remove(fact("entry.version", "ge", 0), {"value"})], # G6.8 checks the version floor
	"st.f1.3": [fact("entry.integration", "eq", "working")],
	"st.f1.4": [attempt("facts", "^%[SellThat%] entry%.hooks=posts:[^;]+;mail:[1-9]%d*;")],
	"st.f2.1": [{"kind": "log", "source": "debug", "scope": "attempt", "contains": "[ah-tab] installed "}],
	"st.f2.2": [attempt("facts", "^%[SellThat%] entry%.ahtab=%a*tab%a*;conflicts=0$")],
	"st.f3.1": [object.union(fact("ah.swept", "ge", 0), {"scope": "run"})],
	"st.f3.2": [attempt("debug", "^%d%d:%d%d:%d%d %[SellThat%] %[INFO%] %[quickscan%] done scanned=1/1 updated=%d+ gone=%d+ deals=%d+ elapsed=")],
	"st.f4.2": [object.union(attempt("facts", "^%[SellThat%] entry%.money=(days:[1-9]%d*;raw:%d+)$"), {"capture": "rec"})],
	"st.f4.3": [
		{"kind": "log", "source": "facts", "scope": "attempt", "equals": "[SellThat] entry.money={rec}"},
		fact("audit.problems", "eq", 0),
	],
	"st.f5.1": [
		{"kind": "log", "source": "errors", "scope": "run", "contains": "[SellThat]", "absent": true},
		fact("entry.failures", "eq", "none"),
	],
}

automatic(step) if {
	step.auto == true
	step.verify == ["assertions"]
	is_array(step.assertions)
	every wanted in evidence[step.id] {
		some check in step.assertions
		is_object(check)
		object.get(check, "diagnostic", false) == false
		object.get(check, "absent", false) == object.get(wanted, "absent", false)
		object.filter(check, object.keys(wanted)) == wanted
	}
}

safe_action(step) if {
	step.action.kind in {"manual", "wait-event"}
	object.keys(step.action) - {"kind", "text", "commands"} == set()
	object.get(step.action, "commands", []) == object.get(commands, step.id, [])
}

deny contains msg if {
	some step in steps
	not automatic(step)
	msg := sprintf("G6.9: %s needs an automatic required assertion", [step.id])
}

deny contains msg if {
	some step in steps
	not safe_action(step)
	msg := sprintf("G6.9: %s has an unreviewed action or command", [step.id])
}

ci_job := yaml.unmarshal(input.g6_9.workflow).jobs["addon-gates"] if {
	is_string(input.g6_9.workflow)
	yaml.is_valid(input.g6_9.workflow)
}

pinned_gate if {
	is_object(ci_job)
	object.get(ci_job, "if", true) == true
	object.get(ci_job, "continue-on-error", false) == false
	ci_steps := ci_job.steps
	is_array(ci_steps)
	some i, checkout in ci_steps
	object.get(checkout, "if", true) == true
	startswith(checkout.uses, "actions/checkout@")
	checkout["with"].repository == "NullStatBonus/wow-checkthat"
	checkout["with"].path == ".checkthat"
	regex.match("^[0-9a-f]{40}$", checkout["with"].ref)
	some j, gate in ci_steps
	j > i
	object.get(gate, "if", true) == true
	some line in split(gate.run, "\n")
	regex.match("^make check ci CT=\\.checkthat/tools/ct$", trim_space(line))
	object.get(gate, "continue-on-error", false) == false
}

deny contains "G6.9: CI must run the two-client smoke test with a commit-pinned CheckThat checkout" if {
	not pinned_gate
}

required := {
	"ci": [
		"ci: test check",
		`$(CT) test "$$stage/SellThat" --tests tests/ct --client both --name "the addon loads, logs in and registers its entries"`,
	],
	"test-full": ["test-full: test check integration mutate check-companion"],
	"integration": ["integration: test-ct plan"],
	"foundation": ["foundation: test check test-ct plan"],
	"test-ct": ["@$(CT) test SellThat --tests tests/ct", "@$(CT) test SellThat --tests tests/perf"],
	"plan": [
		"@$(CT) validate plans/sellthat.foundation.yaml --strict --addon-src SellThat",
		"@$(CT) compile plans/sellthat.foundation.yaml -o build/sellthat.ct",
		"@$(CT) decode build/sellthat.ct | python3 tools/check_foundation.py",
		"@$(CT) replay-flow plans/sellthat.foundation.yaml --hooks plans/sellthat.hooks.lua",
		"@$(CT) lines plans/sellthat.foundation.yaml --addon-src SellThat --strict",
		"@$(CT) offline plans/sellthat.foundation.yaml --addons . --client both",
	],
}

has_line(target, line) if {
	is_array(input.g6_9.targets[target])
	some raw in input.g6_9.targets[target]
	trim_space(raw) == line
}

deny contains msg if {
	some target, lines in required
	some line in lines
	not has_line(target, line)
	msg := sprintf("G6.9: make %s missing %s", [target, line])
}

bounded_mutations if {
	timeouts := input.g6_9.mutation_timeouts
	is_array(timeouts)
	count(timeouts) > 0
	every seconds in timeouts {
		is_number(seconds)
		seconds > 0
		seconds <= 10
	}
}

deny contains "G6.9: bound each Rules mutation subprocess to at most ten seconds" if {
	not bounded_mutations
}
