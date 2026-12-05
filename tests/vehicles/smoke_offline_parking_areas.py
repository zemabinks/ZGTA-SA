#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Execute the installed parking registry through cold room restore, doors, and return."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def method(source, marker):
    start = source.index(marker)
    end = source.index("{", start) + 1
    depth = 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end].replace("private ", "")


def main():
    controller = (ROOT / "ios/App/NativeGameViewController.swift").read_text()
    renderer = (ROOT / "ios/App/NativeWorldRenderer.swift").read_text()
    start = controller.index("\n", controller.index("renderer.enableInstalledWeaponPickups(resuming:"))
    setup = controller[start:controller.index("                        } else if self.view.window", start)]
    transition = method(controller, "                    if try renderer.advanceInstalledInteriorDoor() {")
    refresh = method(controller, "    private func refreshInstalledParking(")
    registered = method(controller, "    private var registeredCars:")
    starter = method(renderer, "    func makeInstalledParkedVehicles(")
    hide = method(renderer, "    func hideInstalledExteriorParking(") if "func hideInstalledExteriorParking(" in renderer else ""
    parked_state = method(renderer, "    func installedParkedState(")
    traffic = (ROOT / "ios/App/NativeAmbientTrafficScene.swift").read_text()
    displaced_prefix = next(line for line in traffic.splitlines() if "static let displacedVehiclePrefix" in line)
    section = (ROOT / "ios/App/NativeInstalledWorldSection.swift").read_text()
    warmup = section[section.index("    private var parkingWarmup:"):section.index("    func parkedVehicleChoice(")]
    source = (ROOT / "tests/vehicles/smoke_offline_parking_areas.swift").read_text()
    for marker, value in [("WARMUP", warmup), ("START", setup), ("DOOR", transition), ("REFRESH", refresh),
                          ("REGISTERED", registered), ("MAKE", starter), ("HIDE", hide),
                          ("PARKED_STATE", parked_state), ("DISPLACED_PREFIX", displaced_prefix)]:
        source = source.replace("// " + marker + "\n", value + "\n")
    output = ROOT / "local-only/research/parking-areas"
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        main = Path(temporary) / "main.swift"
        main.write_text(source)
        binary = main.with_name("verify")
        subprocess.run(["xcrun", "swiftc", "-j", "1", "-num-threads", "1", "-module-cache-path",
                        str(output / "modules"), str(ROOT / "native-installer/swift/NativeOriginalZoneInitialization.swift"), str(main), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
    placement = method(renderer, "    private func placeInstalledPlayer(")
    assert placement.index("excluded.formUnion(groundVehicle.otherColliders)") < placement.index("let resolved:")
    assert "guard installedOffline, installedGameplayArea == 0" in method(renderer, "    func installedParkedVehicles(")
    assert "refreshInstalledParking(renderer)" in method(controller, "    private func respawnInInstalledWorld()")


if __name__ == "__main__":
    main()
