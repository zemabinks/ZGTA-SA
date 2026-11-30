#!/usr/bin/env python3
"""Detect a native library built for older bridge sources after a git pull."""
import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def source_hash():
    digest = hashlib.sha256()
    paths = [ROOT / "Cargo.toml", ROOT / "Cargo.lock"]
    paths += sorted((ROOT / "src").glob("**/*.rs"))
    paths += sorted(p for p in (ROOT / "include").glob("*") if p.is_file())
    for path in paths:
        digest.update(str(path.relative_to(ROOT)).encode())
        digest.update(b"\0")
        digest.update(path.read_bytes())
        digest.update(b"\0")
    return digest.hexdigest()


def current(directory):
    try:
        expected = json.loads((directory / "source-stamp.json").read_text())["sourceSHA256"]
        return expected == source_hash() and (directory / "libzgtasa_native_physics.a").is_file()
    except (OSError, ValueError, TypeError, KeyError):
        return False


def check_sdk(platform, rebuild):
    targets = {"iphoneos": ("ios-device", "ios"), "iphonesimulator": ("ios-simulator", "sim")}
    if platform not in targets:
        print(f"error: Unsupported native physics SDK {platform!r}.", file=sys.stderr)
        return 2
    directory, target = targets[platform]
    library = ROOT.parent / "local-only" / "native-physics" / directory
    if current(library):
        return 0
    if rebuild:
        result = subprocess.run(["/bin/zsh", str(ROOT / "build.sh"), target])
        if result.returncode:
            return result.returncode
        if current(library):
            return 0
    print(f"error: The {directory} native physics archive is missing or stale. "
          f"From the project root, run zsh native-physics/build.sh {target}.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["check", "write", "verify-sdk", "prepare-sdk"])
    parser.add_argument("target")
    args = parser.parse_args()
    if args.mode in ("verify-sdk", "prepare-sdk"):
        raise SystemExit(check_sdk(args.target, rebuild=args.mode == "prepare-sdk"))
    directory = Path(args.target)
    stamp = directory / "source-stamp.json"
    if args.mode == "write":
        directory.mkdir(parents=True, exist_ok=True)
        stamp.write_text(json.dumps({"sourceSHA256": source_hash(), "rust": "1.100.0"}) + "\n")
    else:
        raise SystemExit(0 if current(directory) else 1)
