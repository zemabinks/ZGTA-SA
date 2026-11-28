#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Correct rotating support and handhold speeds with offset body mass centres."""
from pathlib import Path
import os,subprocess,sys
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
if '--with-physics' in sys.argv[1:]:
    subprocess.run([sys.executable,'tests/vehicles/smoke_native_support_origin.py'],cwd=ROOT,check=True)
subprocess.run([sys.executable,'tests/core/smoke_core_221.py',*sys.argv[1:]],cwd=ROOT,check=True)
