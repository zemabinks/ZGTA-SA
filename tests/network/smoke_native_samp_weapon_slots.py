#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Test the normal legacy inventory owner, reporting cadence and packet bytes."""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration


def main():
    app = ROOT / "ios/App"
    out = ROOT / "local-only/research/samp-weapon-slots"
    out.mkdir(parents=True, exist_ok=True)
    client = (app / "NativeSAMPClient.swift").read_text()
    names = ["ServerAddress", "NativeConnectionRecovery", "NativeInventoryPrediction",
             "NativeOriginalWorldArsenal", "NativeWeaponState", "NativeSAMPProtocol"]
    fixture = Path(__file__).with_suffix(".swift").read_text()
    methods = "\n".join(declaration(client, prefix) for prefix in (
        "    private func resetWeaponReports()", "    func syncWeaponSlots("))
    for prefix in ("    func disconnect()", "    @discardableResult private func acceptServerSpawn("):
        assert "resetWeaponReports()" in declaration(client, prefix)
    controller = (app / "NativeGameViewController.swift").read_text()
    assert "legacyClient.syncWeaponSlots(now: link.timestamp, snapshot: weapons.legacyWeaponSlotSnapshot)" in controller
    with tempfile.TemporaryDirectory(dir=out) as work:
        source = Path(work) / "Gate.swift"
        executable = Path(work) / "gate"
        source.write_text(fixture.replace("// REPORTING_METHODS", methods))
        subprocess.run(["xcrun", "swiftc", "-whole-module-optimization", "-Onone", "-j", "1", "-num-threads", "1", "-parse-as-library",
                        "-module-cache-path", str(out / "modules"),
                        *[str(app / (name + ".swift")) for name in names],
                        str(source), "-o", str(executable)], check=True, timeout=600)
        subprocess.run([str(executable)], check=True, timeout=30)


if __name__ == "__main__":
    main()
