#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Related obstacle-jump synchronization and streamed-world rendering checks."""
from pathlib import Path
import os, subprocess, sys
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
subprocess.run([sys.executable,'tests/resources/smoke_native_world_lod.py'],cwd=ROOT,check=True)
if '--with-physics' in sys.argv[1:]:
    subprocess.run([sys.executable,'tests/network/smoke_native_obstacle_jump_sync.py'],cwd=ROOT,check=True)
subprocess.run([sys.executable,'tests/core/smoke_core_210.py',*sys.argv[1:]],cwd=ROOT,check=True)
