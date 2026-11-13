#!/usr/bin/env python3
"""Describe Terraform plan actions without printing sensitive values.

The full plan JSON may contain secrets. Keep it on an ephemeral runner; NEVER
upload, commit, or print it. Blocks deletes/replacements unless explicitly allowed.
"""
import argparse
import json
from pathlib import Path
import sys


def summarize(plan: dict, allow_destructive: bool = False) -> tuple[list[str], bool]:
    rows = ["### Terraform plan action summary", "", "| Address | Actions |", "|---|---|"]
    unsafe = []
    for item in plan.get("resource_changes", []):
        address = str(item.get("address", "unknown"))
        actions = item.get("change", {}).get("actions", [])
        if actions == ["no-op"]:
            continue
        safe_address = address.replace("|", "\\|").replace("`", "'")
        safe_actions = ",".join(actions)
        rows.append(f"| `{safe_address}` | `{safe_actions}` |")
        if "delete" in actions:
            unsafe.append(address)
    if len(rows) == 4:
        rows.append("| (none) | no-op |")
    rows.extend(["", f"Destructive actions: {len(unsafe)}"])
    if unsafe and not allow_destructive:
        rows.append("**BLOCKED:** delete/replace actions require explicit destructive approval.")
    elif unsafe:
        rows.append("**WARNING:** destructive actions explicitly permitted for this manual run.")
    return rows, bool(unsafe and not allow_destructive)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan_json", type=Path)
    parser.add_argument("--allow-destructive", action="store_true")
    args = parser.parse_args()
    plan = json.loads(args.plan_json.read_text(encoding="utf-8"))
    rows, blocked = summarize(plan, args.allow_destructive)
    print("\n".join(rows), flush=True)
    return 2 if blocked else 0


if __name__ == "__main__":
    sys.exit(main())
