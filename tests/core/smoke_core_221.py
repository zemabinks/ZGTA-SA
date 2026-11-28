#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Moving bike contacts and original-clip BMX launch ownership."""
from pathlib import Path
import os,subprocess,sys
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
if '--with-physics' in sys.argv[1:]:
    for test in ['tests/vehicles/smoke_native_bike_surfaces.py','tests/vehicles/smoke_native_bmx_hop.py']:
        subprocess.run([sys.executable,test],cwd=ROOT,check=True)
subprocess.run([sys.executable,'tests/core/smoke_core_220.py',*sys.argv[1:]],cwd=ROOT,check=True)
