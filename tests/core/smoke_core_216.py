#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Collision-resolved flight momentum, including wall slides and ceilings."""
from pathlib import Path
import os,subprocess,sys
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
if '--with-physics' in sys.argv[1:]:
    subprocess.run([sys.executable,'tests/movement/smoke_native_flight_collision.py'],cwd=ROOT,check=True)
subprocess.run([sys.executable,'tests/core/smoke_core_215.py',*sys.argv[1:]],cwd=ROOT,check=True)
