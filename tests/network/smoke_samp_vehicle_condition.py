#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual native damage state and renderer condition callback, without a GPU."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.movement.smoke_native_climb_runtime import function

out = ROOT / "local-only/research/samp-vehicle-condition"
out.mkdir(parents=True, exist_ok=True)
paths = ["ios/App/NativeVehicleDamage.swift", "ios/App/NativeWorldRenderer.swift",
         "tests/network/smoke_samp_vehicle_condition.py"]
before = {name: (ROOT / name).read_bytes() for name in paths}
method = function(before[paths[1]].decode(), "    func observeNetworkVehicleCondition(")
fixture = """
import Foundation
import simd
final class ConditionGate {
    final class Ground {
        final class Damage { let state = NativeVehicleDamage(mass:1500) }
        let damageController: Damage? = Damage()
    }
    var groundVehicle: Ground? = Ground()
    var driving = true
    var currentVehicleID = "17"
    var vehicleHealth = 1000
    var activeVehicleDamage = ""
    // ACTUAL_CALLBACK
}
let gate = ConditionGate()
let damage = gate.groundVehicle!.damageController!.state
let appearance = "3124001210211110101"
gate.observeNetworkVehicleCondition(id:"18",health:200,appearance:appearance)
precondition(damage.health == 1000 && gate.activeVehicleDamage.isEmpty)
gate.driving = false
gate.observeNetworkVehicleCondition(id:"17",health:200,appearance:appearance)
precondition(damage.health == 1000)
gate.driving = true
gate.observeNetworkVehicleCondition(id:"17",health:200.5,appearance:appearance)
precondition(damage.health == 200.5 && gate.vehicleHealth == 200)
precondition(damage.text() == appearance && damage.wheels == [0,1,0,1])
damage.letGo(0,angle:0.22)
let hinge = damage.doors[0].angle
let events = damage.events.count
gate.observeNetworkVehicleCondition(id:"17",health:nil,appearance:appearance)
precondition(damage.health == 200.5 && damage.doors[0].angle == hinge && damage.events.count == events)
gate.observeNetworkVehicleCondition(id:"17",health:800.5,appearance:nil)
precondition(damage.health == 800.5 && damage.text() == appearance)
gate.observeNetworkVehicleCondition(id:"17",health:.nan,appearance:"bad")
precondition(damage.health == 800.5 && damage.text() == appearance)
gate.observeNetworkVehicleCondition(id:"17",health:1000,appearance:String(repeating:"0",count:19))
precondition(damage.health == 1000 && damage.text() == String(repeating:"0",count:19))
print("PASS active-driver server damage, partial health, repair, hinge preservation and retired vehicle ownership")
""".replace("// ACTUAL_CALLBACK", method)
with tempfile.TemporaryDirectory(dir=out) as folder:
    work = Path(folder)
    (work / "main.swift").write_text(fixture)
    (work / "NativeVehicleDamage.swift").write_bytes(before[paths[0]])
    result = subprocess.run(["xcrun", "swiftc", "-Onone", "-j", "1", "-num-threads", "1",
        "-module-cache-path", str(out / "modules"), str(work / "NativeVehicleDamage.swift"),
        str(work / "main.swift"), "-o", str(work / "verify")], capture_output=True, text=True)
    (out / "compile.log").write_text(result.stdout + result.stderr)
    result.check_returncode()
    result = subprocess.run([str(work / "verify")], capture_output=True, text=True)
    same = all((ROOT / name).read_bytes() == data for name, data in before.items())
    report = {"status": "PASS" if result.returncode == 0 and same else "FAIL",
              "sourceUnchanged": same, "sourceSHA256": {name: hashlib.sha256(data).hexdigest() for name, data in before.items()},
              "output": result.stdout + result.stderr,
              "limits": "Actual callback and damage state with a reduced vehicle owner. Rendering, physics integration and a live server are separate gates."}
    (out / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(result.stdout + result.stderr, end="")
    result.check_returncode()
    assert same
