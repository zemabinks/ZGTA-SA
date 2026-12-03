#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Check text and streamed world placement with independently authored fixtures on a Mac."""
from pathlib import Path
import subprocess
import tempfile
import sys


ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration


def sector_index_fixture():
    source = (ROOT / "ios/App/NativeISOGeographicSection.swift").read_text()
    groups = declaration(source, "    struct PlacementGroups {")
    reader = declaration(source, "    static func read(from input:")
    start = reader.index("        let groupPaths =")
    end = reader.index("        guard value.houseImportIssue", start)
    selection = reader[start:end]
    overlap = next(line for line in reader.splitlines() if "Duplicate or excessive adjacent cell resources." in line)
    fixture = Path(__file__).with_suffix(".swift").read_text()
    return fixture.replace("// PLACEMENT_GROUPS", groups).replace(
        "// SELECT_PLACEMENT_GROUPS", selection).replace("// CHECK_MODEL_OVERLAP", overlap)


def main():
    subprocess.run(["python3", "build_installer_bridge.py", "--platform", "host"], cwd=ROOT, check=True)
    scratch = ROOT / "local-only/research/world-placement"
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="placements-", dir=scratch) as temporary:
        binary = Path(temporary) / "placements"
        fixture = Path(temporary) / "WorldPlacementSmoke.swift"
        fixture.write_text(sector_index_fixture())
        sources = [f"native-installer/swift/{name}.swift" for name in (
            "NativeISOExtraction", "NativeRawResourceSelection", "NativeVER2Archive",
            "NativeWorldPlacement", "NativeWorldStreamIPL",
        )]
        subprocess.run([
            "xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-Onone",
            "-module-cache-path", str(scratch / "modules"), "-j", "1", "-num-threads", "1",
            "-D", "ZGTA_PLACEMENT_SUITE", "-I", "native-installer/include", *sources,
            "tests/resources/smoke_native_world_stream_ipl.swift",
            str(fixture),
            "local-only/native-installer/host/libzgtasa_installer.a", "-lz", "-o", str(binary),
        ], cwd=ROOT, check=True)
        subprocess.run([str(binary)], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
