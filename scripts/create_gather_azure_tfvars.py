#!/usr/bin/env python3
"""Create Gather Azure terraform.tfvars without printing secrets. Python stdlib only.

Run with the subscription ID in GATHER_AZURE_SUBSCRIPTION_ID environment variable.
Expected to run after AWS terraform/aws/terraform.tfvars was created locally.
"""
from __future__ import annotations

import json
import os
import re
import secrets
import sys
from pathlib import Path
from urllib.parse import urlparse

EXPECTED = {
    'azure_region', 'subscription_id', 'project_name', 'sql_admin_username',
    'sql_admin_password', 'aws_base_url', 'jwt_secret', 'replication_secret',
    'aws_base_url_host', 'sql_admin_ip', 'recovery_secret',
}
REQUIRED = {
    'subscription_id', 'sql_admin_password', 'aws_base_url',
    'jwt_secret', 'replication_secret', 'aws_base_url_host', 'recovery_secret',
}
API_URL = 'https://5k0dkgh075.execute-api.ap-southeast-1.amazonaws.com'


def keys_in_hcl(text: str) -> set[str]:
    return set(re.findall(r'(?m)^\s*([a-zA-Z_][\w]*)\s*=', text))


def read_secret(text: str, key: str) -> str:
    m = re.search(rf'(?m)^\s*{re.escape(key)}\s*=\s*("(?:[^"\\]|\\.)*")\s*(?:#.*)?$', text)
    if not m:
        raise ValueError(f'Cannot find a quoted {key} in the AWS terraform.tfvars')
    return json.loads(m.group(1))


def main() -> int:
    repo = Path(os.environ.get('GATHER_REPO', r'D:\Portfolio\Gather'))
    aws_file = repo / 'terraform/aws/terraform.tfvars'
    azure_dir = repo / 'terraform/azure'
    azure_file = azure_dir / 'terraform.tfvars'
    sid = os.environ.get('GATHER_AZURE_SUBSCRIPTION_ID', '').strip()
    if not sid:
        print('ERROR: Set $env:GATHER_AZURE_SUBSCRIPTION_ID from az account show first.')
        return 2
    if not re.fullmatch(r'[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}', sid):
        print('ERROR: Azure subscription ID must be a UUID.')
        return 2
    if not aws_file.is_file():
        print('ERROR: AWS terraform.tfvars file was not found at:', aws_file)
        return 2
    if not azure_dir.is_dir():
        print('ERROR: Azure Terraform directory does not exist:', azure_dir)
        return 2

    declared = set()
    for tf_file in azure_dir.glob('*.tf'):
        declared.update(re.findall(r'variable\s+"([A-Za-z_][\w]*)"\s*\{', tf_file.read_text(encoding='utf-8')))
    if declared != EXPECTED:
        print('ERROR: The local Terraform variables differ from the template.')
        print('Only in Terraform:', ', '.join(sorted(declared - EXPECTED)) or '(none)')
        print('Only in template:', ', '.join(sorted(EXPECTED - declared)) or '(none)')
        return 2

    if azure_file.exists():
        present = keys_in_hcl(azure_file.read_text(encoding='utf-8'))
        print('NOT OVERWRITING existing:', azure_file)
        print('Keys present:', ', '.join(sorted(present)) or '(none)')
        print('Missing required keys:', ', '.join(sorted(REQUIRED - present)) or '(none)')
        return 1 if REQUIRED - present else 0

    aws_text = aws_file.read_text(encoding='utf-8')
    api_url = os.environ.get('GATHER_AWS_API_URL', API_URL).rstrip('/')
    parsed = urlparse(api_url)
    if parsed.scheme != 'https' or not parsed.hostname or parsed.path not in ('', '/'):
        print('ERROR: GATHER_AWS_API_URL should be the https://hostname base URL, no path.')
        return 2

    try:
        jwt_secret = read_secret(aws_text, 'jwt_secret')
        replication_secret = read_secret(aws_text, 'replication_secret')
    except (ValueError, json.JSONDecodeError) as e:
        print('ERROR:', str(e))
        return 2

    values = {
        'subscription_id': sid,
        'azure_region': 'southeastasia',
        'project_name': 'gather',
        'sql_admin_username': 'gatheradmin',
        'sql_admin_password': 'Az9!' + secrets.token_hex(24),
        'aws_base_url': api_url,
        'aws_base_url_host': parsed.hostname,
        'jwt_secret': jwt_secret,
        'replication_secret': replication_secret,
        'recovery_secret': secrets.token_hex(32),
        'sql_admin_ip': '',
    }
    assert set(values) == EXPECTED
    body = '# PRIVATE: Terraform Azure values. Never commit this file.\n' + ''.join(
        f'{k} = {json.dumps(v)}\n' for k, v in values.items()
    )
    # Create exclusively; never overwrite an existing secret file.
    with azure_file.open('x', encoding='utf-8', newline='\n') as f:
        f.write(body)
    print('SUCCESS: created', azure_file)
    print('All 11 Azure Terraform input variables written (values not displayed).')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except Exception as e:
        print('ERROR:', str(e))
        sys.exit(2)
