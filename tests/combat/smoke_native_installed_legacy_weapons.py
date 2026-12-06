#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the installed metadata binding and actual legacy inventory owner."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--owned-table", type=Path)
    args = parser.parse_args()
    output = ROOT / "local-only/research/installed-legacy-weapons"
    output.mkdir(parents=True, exist_ok=True)

    app = ROOT / "ios/App"
    owners = [app / (name + ".swift") for name in (
        "ServerAddress", "NativeConnectionRecovery", "NativeInventoryPrediction",
        "NativeOriginalWorldArsenal", "NativeWeaponState",
    )]
    model_path = app / "NativeISOWeaponModels.swift"
    controller_path = app / "NativeGameViewController.swift"
    fixture_path = Path(__file__).with_suffix(".swift")
    inputs = owners + [model_path, controller_path, Path(__file__), fixture_path]
    hashes = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}
    model = model_path.read_text()
    controller = controller_path.read_text()

    # Compile the same decoder and controller binding as the app. Only the
    # graphics/installation and asynchronous transport boundaries are fixtures.
    start = model.index("    private static let names =")
    constants = model[start:model.index("    private static func dictionary(", start)]
    start = model.index("    private static let projectileInventoryIDs:")
    constants += model[start:model.index("\n\n    static func firearmID", start)]
    decoder = "\n".join([
        "enum NativeMeleeDefinitions { enum OriginalWeapons { static let modelNames: [Int:String] = [:] } }",
        "enum NativeISOExtraction { enum Failure: Error { case invalid(String) } }",
        "enum NativeISOWeaponModels {", constants, "private static let tableLimit = 64 << 10",
        declaration(model, "    struct Firearm {"),
        declaration(model, "    static func decodeFirearms("), "}",
    ])
    start = controller.index("                        let originalFirearms = section.installedFirearms.compactMap")
    end = controller.index("                        self.waitingForInstalledPlay =", start)
    fixture = fixture_path.read_text().replace("// ACTUAL_INSTALLED_LEGACY_BINDING", controller[start:end])
    fixture = fixture.replace("// ACTUAL_FIREARM_PRESENTATION",
                              declaration(controller, "    private func installedFirearmPresentation("))
    with tempfile.TemporaryDirectory(dir=output) as directory:
        work = Path(directory)
        source, binary = work / "Gate.swift", work / "gate"
        source.write_text(decoder + "\n" + fixture)
        command = ["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-Onone",
                   "-j", "1", "-num-threads", "1", "-module-cache-path", str(output / "modules"),
                   *map(str, owners), str(source), "-o", str(binary)]
        with (output / "compile.log").open("w") as log:
            subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=600)
        arguments = [str(args.owned_table.resolve(strict=True))] if args.owned_table else []
        result = subprocess.run([str(binary), *arguments], capture_output=True, text=True, timeout=30)
        (output / "runtime.log").write_text(result.stdout + result.stderr)
        if result.returncode:
            raise RuntimeError(result.stdout + result.stderr)

    assert all(hashlib.sha256(Path(path).read_bytes()).hexdigest() == digest for path, digest in hashes.items())
    report = dict(passed=True, sourceHashes=hashes, ownedDataUsed=bool(args.owned_table), output=result.stdout,
                  scope="ISO table decoder, controller binding and inventory owner. Graphics and transport use fixtures.")
    (output / "proof.json").write_text(json.dumps(report, indent=2) + "\n")
    print(result.stdout, end="")


if __name__ == "__main__":
    main()
