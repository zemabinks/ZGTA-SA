#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Test all three native model and placement installation stages using owner-local PC media."""
import argparse
from pathlib import Path
import subprocess
import shutil
import tempfile
import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path:
    _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from tests.resources.smoke_native_iso_avatar import host_inputs

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("archive", type=Path, nargs="?")
    parser.add_argument("--source-record-only", action="store_true",
                        help="Check coordinated source identity and resume-record compatibility without importing an ISO")
    args = parser.parse_args()
    if (args.archive is None) != args.source_record_only:
        parser.error("Supply an archive for region import or use --source-record-only to inspect the source")
    iso = args.iso.resolve(strict=True)
    archive = "--source-record-only" if args.source_record_only else str(args.archive.resolve(strict=True))
    subprocess.run(["python3", "build_installer_bridge.py", "--platform", "host"], cwd=ROOT, check=True)
    out = ROOT / "local-only/research/iso-model-install"
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out, prefix="region-") as temporary:
        binary = Path(temporary) / "check"
        command = ["xcrun", "swiftc", "-parse-as-library", "-D", "ZGTA_ISO_SUITE", "-whole-module-optimization", "-j", "1", "-num-threads", "1",
                   "-module-cache-path", str(out / "modules"), "-I", "native-installer/include"]
        sources, links = host_inputs(whole_section=True, verify_physics=False)
        sources += [f"tests/resources/smoke_native_iso_{name}.swift" for name in ["model_install", "archive_model", "region"]]
        snapshot = [shutil.copyfile(ROOT / path, Path(temporary) / Path(path).name) for path in sources]
        command += snapshot + links + ["-o", str(binary)]
        subprocess.run(command, cwd=ROOT, check=True)
        subprocess.run([str(binary), str(iso), archive], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
