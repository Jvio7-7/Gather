#!/usr/bin/env python3
"""Build deterministic Lambda ZIPs for Terraform. Run from any working directory.

Requires the layer's dependencies already installed via:
    npm ci --prefix lambda/layer/nodejs --omit=dev
No cloud credentials required.
"""
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import re

ROOT = Path(__file__).resolve().parents[1]
LAMBDA = ROOT / "lambda"
ZIP_TIME = (2020, 1, 1, 0, 0, 0)


def archive(out_path, entries):
    with ZipFile(out_path, "w", compression=ZIP_DEFLATED, compresslevel=9) as z:
        for src, arcname in entries:
            info = ZipInfo(arcname, ZIP_TIME)
            info.compress_type = ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            z.writestr(info, src.read_bytes())
    print(f"{out_path.relative_to(ROOT)} ({len(entries)} entries)")


def main():
    nodejs = LAMBDA / "layer" / "nodejs"
    if not (nodejs / "node_modules" / "pg").is_dir():
        raise SystemExit("Missing Lambda layer modules; run npm ci --prefix lambda/layer/nodejs --omit=dev first")
    files = [(p, p.relative_to(LAMBDA / "layer").as_posix())
             for p in sorted(nodejs.rglob("*")) if p.is_file() and p.name != '.DS_Store']
    archive(LAMBDA / "layer.zip", files)

    zips = set()
    for directory in sorted(LAMBDA.iterdir()):
        index = directory / "index.js"
        if directory.is_dir() and index.is_file():
            archive(LAMBDA / (directory.name + ".zip"), [(index, "index.js")])
            zips.add(directory.name + ".zip")
    for f in (ROOT / "terraform" / "aws").glob("*.tf"):
        refs = re.findall(r'\.\./\.\./lambda/([A-Za-z0-9-]+\.zip)', f.read_text(encoding="utf-8"))
        missing = [ref for ref in refs if not (LAMBDA / ref).is_file()]
        if missing:
            raise SystemExit(f"Missing ZIPs referenced by {f.name}: {missing}")
    print("All Lambda ZIPs ready.")

if __name__ == "__main__":
    main()
