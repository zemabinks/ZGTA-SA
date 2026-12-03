#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise completed-room publication in a private copy of owned installed resources."""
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
    parser.add_argument("resources", type=Path,
        help="Installed world plus a retained conversion containing the missing shared room")
    args = parser.parse_args()
    supplied = args.resources.resolve(strict=True)
    output = ROOT / "local-only/research/room-publication" / str(time.time_ns())
    output.mkdir(parents=True)
    fixture = output / "resources"
    # COW keeps original files intact and avoids duplicating the installed world.
    subprocess.run(["/bin/cp", "-c", "-p", "-R", str(supplied), str(fixture)], check=True)
    files, links = host_inputs(True, True)
    inputs = {name: (ROOT / name).read_bytes() for name in files}
    probe = Path(__file__).with_suffix(".swift")
    inputs[str(probe.relative_to(ROOT))] = probe.read_bytes()
    source = output / "source"
    source.mkdir()
    compiled = []
    for name in files:
        destination = source / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        contents = inputs[name]
        if name == "ios/App/NativeISOGeographicSection.swift":
            contents += b"\n" + probe.read_bytes()
        destination.write_bytes(contents)
        compiled.append(str(destination))
    command = ["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-j", "1",
               "-num-threads", "1", "-module-cache-path", str(output / "modules"),
               "-I", "native-installer/include", "-I", "native-physics/include",
               *compiled, *links, "-o", str(output / "verify")]
    with (output / "compile.log").open("x") as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=900)
    scratch = output / "scratch"
    scratch.mkdir()
    with (output / "runtime.log").open("x") as log:
        subprocess.run([str(output / "verify"), str(fixture), str(scratch)],
                       cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=1800)
    assert all((ROOT / name).read_bytes() == data for name, data in inputs.items())
    report = {
        "passed": True,
        "scope": "Original-room publication, cancellation, concurrent replacement and cold read on the host.",
        "sourceSHA256": {name: hashlib.sha256(data).hexdigest() for name, data in inputs.items()},
    }
    (output / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print((output / "runtime.log").read_text(), end="")
    print("Report", output / "report.json")


if __name__ == "__main__":
    main()
