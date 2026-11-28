#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Moving-body contact response shared by the native movement owners."""
from pathlib import Path
import os,subprocess,sys
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
if '--with-physics' in sys.argv[1:]:
    for test in ['tests/physics/smoke_native_point_velocity.py','tests/movement/smoke_native_registered_contacts.py']:
        subprocess.run([sys.executable,test],cwd=ROOT,check=True)
subprocess.run([sys.executable,'tests/core/smoke_core_218.py',*sys.argv[1:]],cwd=ROOT,check=True)
