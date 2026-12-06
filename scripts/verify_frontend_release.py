#!/usr/bin/env python3
"""Verify the two public-host HTTPS endpoints against one static export.

No cloud credentials or writes. --connect-to changes the network destination,
not the public Host header, SNI name, or certificate validation.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import re
import subprocess
import time
from urllib.parse import quote


def hostname(value):
    if not re.fullmatch(r"[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?", value) or "." not in value:
        raise argparse.ArgumentTypeError("Use a hostname, not a URL or port.")
    return value


def expected_files(root):
    """Check all exported page indexes, Next chunks and navigation payloads.

    Do not test internal error pages as successful 200 routes.
    """
    if not (root / "index.html").is_file():
        raise ValueError("Missing index.html in the expected static export.")
    items = []
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(root)
        if rel.parts[0] == "_not-found":
            continue
        if rel.name == "index.html":
            route = "/" if len(rel.parts) == 1 else "/" + quote(rel.parent.as_posix(), safe="/") + "/"
        elif rel.parts[:2] == ("_next", "static") or (rel.name.startswith("__next") and rel.suffix == ".txt"):
            route = "/" + quote(rel.as_posix(), safe="/")
        else:
            continue
        items.append((route, hashlib.sha256(path.read_bytes()).hexdigest()))
    if not any(route.startswith("/_next/static/") for route, _ in items):
        raise ValueError("Expected static export has no Next.js static assets.")
    return items


def check_one(public, host, route, expected_hash):
    try:
        result = subprocess.run(
            ["curl", "--silent", "--show-error", "--fail", "--compressed",
             "--connect-timeout", "8", "--max-time", "20", "--noproxy", "*",
             "--connect-to", f"{public}:443:{host}:443",
             "--write-out", "\n%{http_code}", f"https://{public}{route}"],
            capture_output=True, check=False, timeout=25,
        )
        body, sep, status = result.stdout.rpartition(b"\n")
        if result.returncode or not sep or status != b"200":
            error = result.stderr.decode("utf-8", errors="replace").strip()
            return f"HTTP {status.decode(errors='replace')}; curl exit {result.returncode}: {error}"
        if hashlib.sha256(body).hexdigest() != expected_hash:
            return "SHA-256 mismatch"
        return None
    except (OSError, subprocess.TimeoutExpired) as error:
        return str(error)


def verify(root, public, aws, azure, rounds=8, delay=15):
    if aws == azure or public in (aws, azure):
        raise ValueError("Use two distinct direct endpoint hostnames, not the shared hostname.")
    items = expected_files(root)
    pending = [(label, host, route, digest)
               for label, host in (("AWS", aws), ("Azure", azure))
               for route, digest in items]
    total = len(pending)
    for attempt in range(1, rounds + 1):
        with ThreadPoolExecutor(max_workers=8) as pool:
            errors = list(pool.map(lambda task: check_one(public, *task[1:]), pending))
        failed = [(task, error) for task, error in zip(pending, errors) if error is not None]
        print(f"Attempt {attempt}/{rounds}: {total - len(failed)}/{total} endpoint-file checks passed.", flush=True)
        if not failed:
            print(f"PASS: both HTTPS endpoints match {len(items)} exported pages/assets each.")
            return True
        if attempt == rounds:
            for (label, _host, route, _digest), error in failed:
                print(f"FAIL {label} {route}: {error}")
            return False
        pending = [task for task, _error in failed]
        time.sleep(delay)
    return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path("out"))
    parser.add_argument("--public-host", type=hostname, required=True)
    parser.add_argument("--aws-host", type=hostname, required=True)
    parser.add_argument("--azure-host", type=hostname, required=True)
    args = parser.parse_args()
    try:
        return 0 if verify(args.root, args.public_host, args.aws_host, args.azure_host) else 1
    except ValueError as error:
        parser.error(str(error))


if __name__ == "__main__":
    raise SystemExit(main())
