#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Verify an original skin, walking IFP and reopened actor using a local Metal device."""
import argparse
import os
from pathlib import Path
import platform
import shutil
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.assets.prepare_native_animations import clips_from_anp3
from tools.assets.prepare_native_skeletons import clip_names


NAMES = sorted(["idle_stance", "walk_civi", "walk_player", "run_civi", "run_player", "sprint_civi", "sprint_panic", "roadcross", "walk_start"])


ACTIVITY_GROUPS = ["swim", "car", "biked", "bikeh", "bikes", "bikev", "bmx", "choppa", "mtb", "wayfarer", "quad",
                   "buddy", "colt45", "flame", "grenade", "python", "rifle", "rocket", "shotgun", "silenced", "sniper", "tec", "uzi", "wuzi",
                   "parachute", "skate", "truck", "bus", "coach", "dozer", "bf_injection", "kart", "tank", "van",
                   "baseball", "knife", "sword", "dildo", "flowers", "chainsaw", "beach", "sunbathe"]
PARK_SITTING = {
    "sunbathe": {"parksit_m_in", "parksit_m_out", "parksit_w_in", "parksit_w_out"},
    "beach": {"parksit_m_loop", "parksit_w_loop"},
}


def reference(ifp, names=NAMES, activity=()):
    def text(name):
        value = name.encode("ascii")
        return struct.pack("<H", len(value)) + value
    clips = {"ped/" + name: row for name, row in clips_from_anp3(ifp, names).items()}
    for group, path in sorted(activity):
        for name, row in clips_from_anp3(path, PARK_SITTING.get(group) or clip_names(path)).items():
            clips[group + "/" + name] = row
    data = bytearray(struct.pack("<4sIII", b"CLP1", len(clips), len(NAMES), 1))
    for name, (duration, tracks) in sorted(clips.items(), key=lambda pair: (not pair[0].startswith("ped/"), pair[0])):
        data.extend(text(name) + struct.pack("<fI", duration, len(tracks)))
        for bone, keys in sorted(tracks.items()):
            positioned = any(key[2] is not None for key in keys)
            data.extend(struct.pack("<iII", bone, len(keys), positioned))
            for time, quaternion, translation in keys:
                data.extend(struct.pack("<5f", time, *quaternion))
                if positioned:
                    data.extend(struct.pack("<3f", *translation))
    for name in NAMES:
        data.extend(text(name) + text("ped/" + name) + text(""))
    return data


def reference_activity(archive, directory):
    with archive.open("rb") as image:
        magic, count = struct.unpack("<4sI", image.read(8))
        if magic != b"VER2" or count > 200_000:
            raise ValueError("Expected the original VER2 archive")
        directory_rows = [struct.unpack("<IHH24s", image.read(32)) for _ in range(count)]
        sources = {}
        for sector, sectors, _, raw_name in directory_rows:
            name = raw_name.split(b"\0")[0].decode("ascii").lower()
            if name not in {group + ".ifp" for group in ACTIVITY_GROUPS}:
                continue
            image.seek(sector * 2048)
            header = image.read(8)
            length = struct.unpack_from("<I", header, 4)[0]
            if header[:4] != b"ANP3" or length > sectors * 2048 - 8:
                raise ValueError(name)
            path = directory / name
            path.write_bytes(header + image.read(length))
            sources[name[:-4]] = path
    if set(sources) != set(ACTIVITY_GROUPS):
        raise ValueError("Missing original activity animation group")
    return sources.items()


def host_inputs(whole_section, verify_physics, *, platform_directory="host"):
    files = [f"native-installer/swift/{name}.swift" for name in ["NativeISOExtraction", "NativeRawResourceSelection", "NativeVER2Archive", "NativeIFPAnimation"]]
    files += [f"ios/App/{name}.swift" for name in ["NativeResourceManifest", "NativeResourceStore", "NativeRawResourceLease", "NativeRenderWareDFF", "NativeRenderWareTXD", "NativeRenderWareModel",
                                                  "NativeRenderWareSkeleton", "NativeRenderWarePedModel", "NativeActorAnimation", "NativeFootAnimation", "NativeGunAnimation", "NativeFlightAnimation", "NativeSwimAnimation",
                                                  "NativeRiderAnimation", "NativeSkeletalActor", "NativeISOArchiveModel", "NativeISOAvatarInstallation",
                                                  "NativeCJAssembly", "NativeCJTextures", "NativeCJClothesRules", "NativeCJResources",
                                                  "NativeCJProfile", "NativeCJPedModel", "NativeISOCJInstallation"]]
    files += ["ios/App/NativeRenderWareCollision.swift"]
    if whole_section:
        files += ["ios/App/NativeRawResourceStore.swift", "native-installer/swift/NativeFXP.swift",
                  "ios/App/NativeOriginalFXTextures.swift", "ios/App/NativeOriginalParticleResources.swift"]
        files += ["native-installer/swift/NativeOriginalZoneInitialization.swift", "native-installer/swift/NativeOriginalWeatherTables.swift", "ios/App/NativeMelee.swift", "ios/App/NativeTrainDynamics.swift"]
        files += ["native-installer/swift/NativeWorldPlacement.swift", "native-installer/swift/NativeWorldStreamIPL.swift", "ios/App/NativeOriginalPathQuery.swift", "ios/App/NativeISOGeographicSection.swift", "ios/App/NativeISOLODInstallation.swift", "ios/App/NativeISORadarInstallation.swift", "ios/App/NativeOriginalVehicleSFX.swift", "ios/App/NativeOriginalFootSFX.swift", "ios/App/NativeOriginalGameplayHUD.swift", "ios/App/NativeWorldFootprint.swift", "native-installer/swift/NativeOriginalVehicleHandling.swift", "ios/App/NativeISOVehicleInstallation.swift", "ios/App/NativeVehiclePaint.swift", "ios/App/NativeRenderWareVehicle.swift", "ios/App/NativeWorldWater.swift", "ios/App/NativeWorldEnvironment.swift", "ios/App/ServerAddress.swift", "ios/App/NativeISOWeaponModels.swift", "ios/App/NativeISOModelInstallation.swift",
                  "ios/App/NativeISORegionInstallation.swift", "ios/App/NativeISOWalkingWorldInstallation.swift"]
        files += ["ios/App/NativeSAMPInstalledAddOn.swift", "ios/App/NativeSAMPRetailTexturePack.swift",
                  "ios/App/NativeSAMPRetailStockCache.swift"]
        files += [f"ios/App/{name}.swift" for name in ["NativeOriginalCarPhysics", "NativeInstalledVehicleRig", "NativeVehicleRig", "NativeInstalledCarRider"]]
    links = [f"local-only/native-installer/{platform_directory}/libzgtasa_installer.a", "-lz"]
    if verify_physics:
        physics_platform = "ios-simulator" if platform_directory == "simulator" else "macos-" + platform.machine()
        physics = ROOT / "local-only/native-physics" / physics_platform
        subprocess.run([sys.executable, "native-physics/source_stamp.py", "check", str(physics)], cwd=ROOT, check=True)
        files += [f"ios/App/{name}.swift" for name in ["SwiftRapierWorld", "NativeRenderWareCollisionWorld", "NativeInstalledSectionCollision"]]
        links += ["-L", str(physics), "-lzgtasa_native_physics", "-framework", "Security", "-framework", "CoreFoundation"]
    return files, links


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ["iso", "archive", "ifp"]:
        parser.add_argument(name, type=Path)
    parser.add_argument("--whole-section", action="store_true", help="also install and reopen the combined Los Santos section from the ISO")
    parser.add_argument("--verify-physics", action="store_true", help="register the reopened section in the locally built matching Rapier host runtime")
    parser.add_argument("--report", type=Path, help="write a JSON summary when the whole-section test passes")
    args = parser.parse_args()
    if args.report and not args.whole_section:
        parser.error("--report requires --whole-section")
    if args.verify_physics and not args.whole_section:
        parser.error("--verify-physics requires --whole-section")
    iso, archive, ifp = [path.resolve(strict=True) for path in [args.iso, args.archive, args.ifp]]
    out = ROOT / "local-only/research/iso-model-install"
    out.mkdir(parents=True, exist_ok=True)
    subprocess.run(["python3", "build_installer_bridge.py", "--platform", "host"], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory(dir=out, prefix="avatar-") as temporary:
        workspace = Path(temporary)
        if args.whole_section:
            transaction = workspace / "playable-install-transaction"
            subprocess.run(["swiftc", "-module-cache-path", str(out / "modules"),
                            str(ROOT / "ios/App/NativeISOWalkingWorldInstallation.swift"),
                            str(ROOT / "tests/resources/smoke_native_playable_install_transaction.swift"),
                            "-o", str(transaction)], check=True)
            subprocess.run([str(transaction)], check=True)
        expected, binary = workspace / "reference.clp1", workspace / "check"
        expected.write_bytes(reference(ifp))
        full = workspace / "reference-complete.clp1"
        full.write_bytes(reference(ifp, clip_names(ifp)))
        activity = workspace / "reference-activities.clp1"
        activity.write_bytes(reference(ifp, clip_names(ifp), reference_activity(archive, workspace)))
        files, links = host_inputs(args.whole_section, args.verify_physics)
        files.append("tests/resources/smoke_native_iso_avatar.swift")
        snapshot = [shutil.copyfile(ROOT / file, workspace / Path(file).name) for file in files]
        command = ["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-j", "1", "-num-threads", "1", "-module-cache-path", str(out / "modules"), "-I", "native-installer/include"]
        if args.whole_section:
            command += ["-D", "ZGTA_ISO_SECTION"]
        if args.verify_physics:
            command += ["-D", "ZGTA_ISO_PHYSICS", "-I", "native-physics/include"]
        subprocess.run(command + snapshot + links + ["-o", str(binary)], cwd=ROOT, check=True)
        environment = os.environ.copy()
        if args.report:
            report = args.report.resolve()
            report.parent.mkdir(parents=True, exist_ok=True)
            environment["ZGTA_SECTION_TEST_REPORT"] = str(report)
        subprocess.run([str(binary), str(iso), str(archive), str(ifp), str(expected), str(full), str(activity)] + (["--whole-section"] if args.whole_section else []), cwd=ROOT, env=environment, check=True)


if __name__ == "__main__":
    main()
