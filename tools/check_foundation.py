"""Check the compiled foundation plan that a player will import, via ct decode."""
import json
import sys

plan = json.load(sys.stdin)
steps = [step for section in plan["sections"] for step in section["steps"]]
if plan["addon"] != "SellThat" or plan["title"] != "SellThat foundation plan" or plan["commands"] != ["/st", "/sellthat"]:
    sys.exit("Foundation identity or command registration changed")
commands = []
for step in steps:
    if not step.get("auto") or step.get("verify") != ["assertions"] or not any(
        not check.get("diagnostic") for check in step.get("assertions", [])
    ):
        sys.exit(f'{step["id"]} needs an automatic, required assertion')
    action = step["action"]
    if action["kind"] not in ("manual", "wait-event") or set(action) - {"commands", "kind", "text"}:
        sys.exit(f'{step["id"]} has an unreviewed action')
    commands.extend((step["id"], command) for command in action.get("commands", []))

if commands != [("st.f3.2", "/st qs 4306"), ("st.f4.2", "/reload"), ("st.f4.3", "/st audit")]:
    sys.exit(f"Review the player actions in the foundation plan: {commands!r}")
print(f"foundation: {len(steps)} automatic steps, {len(commands)} Run commands")
