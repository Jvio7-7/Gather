#!/usr/bin/env python3
"""Gather AWS Lambda CD: reconcile deterministic function ZIPs against deployed code.

This intentionally leaves the shared Lambda Layer under Terraform ownership.

Run from any working directory after scripts/package_lambda.py:
  python scripts/deploy_aws_lambda.py --check   # local manifest sanity check (no AWS)
  python scripts/deploy_aws_lambda.py --deploy  # uses AWS CLI credentials (CD job)
"""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LAMBDA = ROOT / 'lambda'

# Folder-name suffixes and actual Lambda function-name suffixes from terraform/aws/main.tf
FUNCTIONS = {
    'events': 'create-event',
    'bookings': 'book-event',
    'list-events': 'list-events',
    'health': 'health',
    'replicate-events': 'replicate-events',
    'replicate-bookings': 'replicate-bookings',
    'replicate-users': 'replicate-users',
    'reconcile': 'reconcile',
    'register': 'register',
    'login': 'login',
    'me': 'me',
    'forgot-password': 'forgot-password',
    'reset-password': 'reset-password',
    'update-profile': 'update-profile',
    'delete-account': 'delete-account',
    'change-password': 'change-password',
    'cancel-event': 'cancel-event',
    'cancel-booking': 'cancel-booking',
    'my-events': 'my-events',
    'my-bookings': 'my-bookings',
    'payments': 'payments',
    'replicate-payments': 'replicate-payments',
    'list-notifications': 'list-notifications',
}


def run_aws(*arguments):
    result = subprocess.run(['aws', *arguments, '--output', 'json'],
                            check=True, text=True, capture_output=True)
    return json.loads(result.stdout) if result.stdout.strip() else {}


def verify_layout(require_zips):
    actual = {path.name for path in LAMBDA.iterdir()
              if path.is_dir() and (path / 'index.js').is_file()}
    expected = set(FUNCTIONS)
    if actual != expected:
        raise RuntimeError(f'Unexpected Lambda folders. Missing={sorted(expected - actual)}; '
                           f'Extra={sorted(actual - expected)}')
    if require_zips:
        missing = [f'{name}.zip' for name in FUNCTIONS if not (LAMBDA / (name + '.zip')).is_file()]
        if missing:
            raise RuntimeError(f'Missing Lambda ZIPs; run package_lambda.py: {missing}')
    print(f'Validated Gather Lambda manifest: {len(FUNCTIONS)} functions')


def deploy():
    verify_layout(require_zips=True)
    updated = 0
    unchanged = 0
    for folder, suffix in sorted(FUNCTIONS.items()):
        name = f'gather-{suffix}'
        archive = LAMBDA / f'{folder}.zip'
        digest = base64.b64encode(hashlib.sha256(archive.read_bytes()).digest()).decode('ascii')
        config = run_aws('lambda', 'get-function-configuration', '--function-name', name)
        if config.get('CodeSha256') == digest:
            unchanged += 1
            print(f'UNCHANGED {name}')
            continue
        revision_id = config.get('RevisionId')
        if not revision_id:
            raise RuntimeError(f'Missing RevisionId for {name}; refusing unguarded update')
        print(f'UPDATING {name}', flush=True)
        run_aws('lambda', 'update-function-code', '--function-name', name,
                '--zip-file', f'fileb://{archive.as_posix()}', '--revision-id', revision_id)
        subprocess.run(['aws', 'lambda', 'wait', 'function-updated', '--function-name', name], check=True)
        after = run_aws('lambda', 'get-function-configuration', '--function-name', name)
        if after.get('CodeSha256') != digest:
            raise RuntimeError(f'Deployed hash mismatch for {name}')
        updated += 1
        print(f'UPDATED {name}', flush=True)
    print(f'Finished: {updated} function(s) updated, {unchanged} unchanged')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--check', action='store_true', help='Check Lambda folder map without AWS access')
    mode.add_argument('--deploy', action='store_true', help='Deploy changed ZIPs to AWS')
    args = parser.parse_args()
    try:
        if args.check:
            verify_layout(require_zips=False)
        else:
            deploy()
    except (OSError, ValueError, subprocess.CalledProcessError, RuntimeError) as error:
        print(f'ERROR: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
