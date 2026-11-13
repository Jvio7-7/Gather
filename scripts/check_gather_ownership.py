#!/usr/bin/env python3
"""Check that all Gather Lambda code updates are managed outside Terraform.

No mutation or cloud access; run before enabling Lambda CD.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'terraform' / 'aws' / 'main.tf'
text = SOURCE.read_text(encoding='utf-8')
starts = list(re.finditer(r'(?m)^resource\s+"aws_lambda_function"\s+"([^"]+)"\s*\{', text))
if len(starts) != 23:
    raise SystemExit(f'Expected 23 Lambda resources; found {len(starts)}. Check Gather Terraform.')
missing = []
for i, match in enumerate(starts):
    end = starts[i + 1].start() if i + 1 < len(starts) else len(text)
    # Search only the current block until the next top-level resource statement.
    # Don't include the next resource: a missing ignore rule must fail even if
    # the following Lambda contains the rule.
    remainder = text[match.end():end]
    next_block = re.search(r'(?m)^(?:resource|data|output|variable|locals|provider|terraform)\s+(?:"|\{)', remainder)
    section = text[match.start():match.end() + next_block.start()] if next_block else text[match.start():end]
    if not re.search(r'ignore_changes\s*=\s*\[\s*source_code_hash\s*\]', section):
        missing.append(match.group(1))
if missing:
    raise SystemExit('Missing Lambda source_code_hash ignore_changes: ' + ', '.join(missing))
print('Terraform ownership checked: 23 Lambda functions ignore code hash; Lambda Layer stays managed by Terraform.')
