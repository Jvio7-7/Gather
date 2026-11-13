#!/usr/bin/env python3
"""Dependency-free guard for CI/CD mistakes seen in previous Gather PRs.

This is a *structural sanity check*, not a complete GitHub Actions linter.
GitHub remains the authority on workflow syntax and permissions.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
WF = ROOT / '.github' / 'workflows'
CI = WF / 'ci.yml'
content = CI.read_text(encoding='utf-8')
required_callees = ['cd-aws-frontend.yml', 'cd-aws-lambda.yml',
                    'cd-azure-functions.yml', 'cd-azure-frontend.yml']
for name in required_callees:
    destination = WF / name
    if not destination.is_file():
        raise SystemExit(f'Missing reusable workflow: {name}')
    value = destination.read_text(encoding='utf-8')
    if not re.search(r'(?m)^  workflow_call:[ \t]*$', value):
        raise SystemExit(f'Reusable workflow is missing on.workflow_call: {name}')
    if f'uses: ./.github/workflows/{name}' not in content:
        raise SystemExit(f'CI does not reference reusable workflow: {name}')
if not re.search(r'(?m)^[ \t]+done[ \t]*$', content):
    raise SystemExit('Terraform for-loop missing Bash done in CI')
if not (WF / 'terraform-manual.yml').is_file():
    raise SystemExit('Terraform manual workflow missing')
for path in sorted(WF.glob('*.yml')):
    text = path.read_text(encoding='utf-8')
    if '\t' in text:
        raise SystemExit(f'Tab indentation found in {path.name}')
    if not re.search(r'(?m)^on:[ \t]*$', text):
        raise SystemExit(f'Missing on: trigger section in {path.name}')
print(f'Workflow structure OK: {len(list(WF.glob("*.yml")))} YAML files; 4 reusable CD workflows')
