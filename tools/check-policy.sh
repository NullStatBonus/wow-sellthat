#!/bin/sh
# Evaluates all OPA/Conftest Rego guardrail policies (policy/*.rego) and their unit tests
# (policy/*_test.rego) against the live repository state extracted by tools/inspect_guardrails.py.
set -eu

mkdir -p build
python3 tools/inspect_guardrails.py -o build/guardrails_input.json

if command -v conftest >/dev/null 2>&1; then
  conftest verify --policy policy
  conftest test build/guardrails_input.json --policy policy --all-namespaces
  echo "ok       policy/*.rego verified and passed (conftest)"
elif command -v opa >/dev/null 2>&1; then
  opa check --strict policy
  STRICT_FLAG=""
  if opa test --help 2>&1 | grep -q -- "--strict-builtin-errors"; then
    STRICT_FLAG="--strict-builtin-errors"
  fi
  # shellcheck disable=SC2086
  opa test $STRICT_FLAG policy
  python3 - "$STRICT_FLAG" <<'PY'
import json, subprocess, sys
strict = [sys.argv[1]] if sys.argv[1] else []
out = subprocess.check_output(
    ["opa", "eval", "--format=json", *strict, "-d", "policy", "-i", "build/guardrails_input.json", "data.guardrails"],
    text=True,
)
guardrails = json.loads(out)["result"][0]["expressions"][0]["value"]
denies = []
for pkg, vals in sorted(guardrails.items()):
    for msg in vals.get("warn", []):
        print(f"WARN     [{pkg}] {msg}")
    for msg in vals.get("deny", []):
        print(f"FAIL     [{pkg}] {msg}", file=sys.stderr)
        denies.append(msg)
if denies:
    sys.exit(1)
PY
  echo "ok       policy/*.rego verified and passed (opa)"
else
  echo "POLICY   neither 'conftest' nor 'opa' is installed on PATH" >&2
  exit 1
fi
