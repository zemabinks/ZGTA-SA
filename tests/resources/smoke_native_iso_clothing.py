#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Convert six original clothing stores from an owned ISO and cold-test native rendering."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.resources.smoke_native_iso_avatar import host_inputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("exterior_archive", type=Path, help="Retained original gta3.img")
    args = parser.parse_args()
    supplied = [args.iso.resolve(strict=True), args.exterior_archive.resolve(strict=True)]
    output = ROOT / "local-only/research/original-clothing" / str(time.time_ns())
    output.mkdir(parents=True)
    files, links = host_inputs(True, True)
    files += ["ios/App/NativeInstalledWorldGeometry.swift", "ios/App/NativeInstalledWalkResume.swift",
              "ios/App/NativePersonalModLibrary.swift", "ios/App/NativeModZIP.swift"]
    probe = Path(__file__).with_suffix(".swift")
    inputs = {name: (ROOT / name).read_bytes() for name in files}
    inputs[str(probe.relative_to(ROOT))] = probe.read_bytes()
    source = output / "source"
    compiled = []
    for name in files:
        target = source / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(inputs[name])
        compiled.append(str(target))
    test = source / "main.swift"
    test.write_bytes(probe.read_bytes())
    command = ["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-j", "1",
               "-num-threads", "1", "-module-cache-path", str(output / "modules"),
               "-I", "native-installer/include", "-I", "native-physics/include",
               *compiled, str(test), *links, "-o", str(output / "verify")]
    with (output / "compile.log").open("x") as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=900)
    def run(arguments, name, timeout):
        with (output / name).open("x") as log:
            subprocess.run([str(output / "verify"), *arguments], cwd=ROOT,
                           stdout=log, stderr=subprocess.STDOUT, check=True, timeout=timeout)
    resources = output / "resources"
    resources.mkdir()
    (resources / "staging").mkdir()
    before = {p: (p.stat().st_ino, p.stat().st_size, p.stat().st_mtime_ns, p.stat().st_ctime_ns) for p in supplied}
    for length in (0, 256 * 1024 + 1, 0xffffffff):
        fixture = output / ("header-" + str(length))
        fixture.mkdir()
        (fixture / "installed-original-zip-v1.zgta").write_bytes(b"ZGTA-LA1" + length.to_bytes(4, "little"))
        result = subprocess.run([str(output / "verify"), "verify", str(fixture), "zip"],
                                cwd=ROOT, capture_output=True, text=True, timeout=30)
        assert result.returncode != 0 and "Invalid installed placement header size." in result.stderr
    run(["install", str(resources), *map(str, supplied)], "conversion.log", 1800)
    for name in ("sub-urban", "prolaps", "binco", "zip", "didier-sachs", "victim"):
        run(["verify", str(resources), name], "cold-" + name + ".log", 300)
    assert all((p.stat().st_ino, p.stat().st_size, p.stat().st_mtime_ns, p.stat().st_ctime_ns) == value for p, value in before.items())
    assert all((ROOT / name).read_bytes() == data for name, data in inputs.items())
    (output / "report.json").write_text(json.dumps({
        "passed": True,
        "scope": "Original ISO compatibility, six cold Metal/collision frames, exact paired exits, timed shadow and header bounds. Native iOS menu acceptance is separate.",
        "sourceSHA256": {name: hashlib.sha256(data).hexdigest() for name, data in inputs.items()},
    }, indent=2) + "\n")
    print("PASS six original clothing stores; report", output / "report.json")


if __name__ == "__main__":
    main()
