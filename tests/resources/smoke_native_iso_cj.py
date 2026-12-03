#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Compare ISO-supplied fixed CJ and its installed subreceipt against an owned fixed profile."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.resources.smoke_native_iso_avatar import host_inputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("gta3_img", type=Path, help="Matching previously extracted GTA3.IMG")
    parser.add_argument("reference_profile", type=Path, help="Independent prepared original CJ profile directory")
    args = parser.parse_args()
    inputs = [p.resolve(strict=True) for p in (args.iso, args.gta3_img, args.reference_profile)]
    cache = ROOT / "local-only/research/iso-model-install"
    cache.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, "build_installer_bridge.py", "--platform", "host"], cwd=ROOT, check=True)
    files, links = host_inputs(False, False)
    files.append("tests/resources/smoke_native_iso_cj.swift")
    with tempfile.TemporaryDirectory(prefix="original-cj-", dir=cache) as tmp:
        directory = Path(tmp)
        binary = directory / "check"
        subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization",
                        "-j", "1", "-num-threads", "1", "-module-cache-path", str(cache / "modules"),
                        "-I", "native-installer/include", *files, *links, "-o", str(binary)],
                       cwd=ROOT, check=True)
        subprocess.run([str(binary), *map(str, inputs), str(directory)], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
