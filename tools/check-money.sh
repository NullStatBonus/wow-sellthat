#!/bin/sh
# Fails if any file in SellThat/ outside Model/Rules.lua (and Libs/) performs money, basis-point,
# or price-zone ratio multiplication/division (docs/guardrails.md G2.10).
set -eu

python3 - <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path("tools").resolve()))
import inspect_guardrails as ig

sec = ig.inspect_g2_10()
allowed = {"ui_alpha", "ui_screen_size"}
bad = [h for h in sec["outside_money_math"] if h["context"] not in allowed]
if bad:
    for h in bad:
        print(f"MONEY    {h['path']}:{h['line']} [{h['kind']}]: {h['code']}", file=sys.stderr)
    sys.exit(1)
for m in sec["strategy_modules"]:
    if not m["exists"] or not m["delegates_to_rules"]:
        print(f"MONEY    {m['path']} must exist and delegate money math to Model/Rules.lua", file=sys.stderr)
        sys.exit(1)
print("ok       SellThat/ money arithmetic only in Model/Rules.lua")
PY
