#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Run the native offline cheat, drop and collection owners with deterministic world queries."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sources = ROOT / "ios/App"
renderer = (sources / "NativeWorldRenderer.swift").read_text()
controller = (sources / "NativeGameViewController.swift").read_text()

def body(source, marker):
    start = source.index(marker)
    cursor = source.index("{", start) + 1
    depth = 1
    while depth:
        depth += (source[cursor] == "{") - (source[cursor] == "}")
        cursor += 1
    return source[start:cursor].replace("private ", "").replace("@objc ", "")

paths = ["var canDropJetpack:", "var hasInstalledJetpack:", "struct DroppedJetpack {",
         "var canEquipInstalledJetpack:", "func equipInstalledJetpack()", "var canDropInstalledJetpack:",
         "func dropInstalledJetpack()", "func updateInstalledDroppedJetpacks()", "func setFlightGear(",
         "func touchesInstalledPickup("]
gear = "\n".join(body(renderer, marker) for marker in paths)
action = body(controller, "private func toggleVehicle()")
# Keep the two literal flight-gear branches. Unrelated vehicle-approach tasks
# can precede traffic acquisition without becoming part of this jetpack gate.
route = body(action,"if installedWorld == .offline, renderer.wearingJetpack")+'\n'+body(action,"if renderer.canDropJetpack")
options = body(controller, "private func openOptions()")
visibility = (sources / "NativeOptionsViewController.swift").read_text()
assert 'menuButton("ENTER CHEAT CODE")' in visibility and 'sheet.addTextField' in visibility
assert 'self?.onCheatCode?(code)' in visibility
assert 'renderer?.updateInstalledDroppedJetpacks()' in controller
assert 'droppedJetpacks.removeAll()' in body(renderer, "func endInstalledGameplay()")
assert 'section.encodeDroppedJetpack' in body(renderer, "func drawInstalledWeaponPickups(")
section = (sources / "NativeInstalledWorldSection.swift").read_text()
assert "encodePickup(installedJetpack?.mesh" in body(section, "func encodeDroppedJetpack(")
assert "model.encode(drawIndex:" in body(section, "func encodePickup(")
template = Path(__file__).with_suffix(".swift").read_text()
carrier = template.replace("// PRODUCTION GEAR", gear).replace("// PRODUCTION ROUTE", route)
carrier = carrier.replace("// PRODUCTION OPTIONS", options)
out = ROOT / "local-only/research/installed-jetpack"
out.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=out) as work:
    folder = Path(work)
    (folder / "main.swift").write_text(carrier)
    executable = folder / "verify"
    subprocess.run(["xcrun", "swiftc", "-j", "1", "-module-cache-path", str(out / "modules"),
                    str(sources / "NativePersonalFlightController.swift"), str(folder / "main.swift"),
                    "-o", str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
