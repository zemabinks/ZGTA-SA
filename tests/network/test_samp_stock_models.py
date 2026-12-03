#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Generated metadata/path/parent checks plus exact owner-file resolution."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

import copy
import json
import pathlib
import struct
import subprocess
import tempfile
from tools.assets.prepare_native_stock_models import generate

ROOT=pathlib.Path(__file__).resolve().parents[2]
out=ROOT/'local-only/research/stock-models/tests';out.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(dir=out,prefix='generated-') as temporary:
    work=pathlib.Path(temporary);data=work/'data';assets=work/'assets';data.mkdir();assets.mkdir()
    (data/'default.dat').write_text('IDE DATA/base.ide\nIDE DATA/vehicles.ide\n')
    (data/'gta.dat').write_text('# Inactive IDE intentionally omitted\n')
    (data/'base.ide').write_text('objs\n1000, test_panel, child, 100, 0\n1001, missing_piece, missing_dict, 100, 0\nend\ntxdp\nchild, parent\nend\n')
    (data/'vehicles.ide').write_text('cars\n400, test_car\ttestdict, car, HANDLING, NAME, null, normal, 10\nend\n')
    (data/'inactive.ide').write_text('objs\n1777, unused, child, 50, 0\nend\n')
    for name in ['test_panel.dff','test_car.dff','child.txd','parent.txd','testdict.txd','vehicle.txd']:
        (assets/name).write_bytes(struct.pack('<III',16 if name.endswith('.dff') else 22,0,0x1803ffff))
    manifest,report=generate(work,assets)
    assert report['models']==3 and report['activeIDEs']==2 and report['modelsWithRawDFF']==2
    fixture=work/'catalog.json';fixture.write_text(json.dumps(manifest))
    bad=[]
    def reject(label,change):
        value=copy.deepcopy(manifest);change(value);p=work/(label+'.json');p.write_text(json.dumps(value));bad.append(str(p))
    reject('schema',lambda v:v.update(schema=9))
    reject('duplicate',lambda v:v['models'].append(v['models'][0]))
    reject('negative-id',lambda v:v['models'][0].update(id=-1000))
    reject('model-path',lambda v:v['models'][0].update(model='../escape'))
    reject('cycle',lambda v:v['parents'].update(parent='child'))
    reject('asset-path',lambda v:v['assets']['child.txd'].update(path='../escape.txd'))
    reject('asset-host',lambda v:v['assets']['child.txd'].update(path='//evil.example/escape.txd'))
    reject('asset-hash',lambda v:v['assets']['child.txd'].update(sha256='wrong'))
    reject('asset-size',lambda v:v['assets']['child.txd'].update(bytes=-1))
    rejection=work/'rejections.json';rejection.write_text(json.dumps(bad))
    # Independent generator failures, no filename-based exceptions.
    (data/'base.ide').write_text('objs\n1000, ../escape, child, 100, 0\nend\n')
    try:generate(work,assets)
    except ValueError:pass
    else:raise AssertionError('Generator accepted path model')
    (data/'base.ide').write_text('objs\n1000, test_panel, child, 100, 0\nend\ntxdp\nchild,parent\nparent,child\nend\n')
    try:generate(work,assets)
    except ValueError:pass
    else:raise AssertionError('Generator accepted parent cycle')
    (data/'base.ide').write_text('objs\n1000, test_panel, child, 100, 0\nend\n')
    (data/'default.dat').write_text('IDE DATA/base.ide\nIDE DATA/default.ide\n')
    (data/'default.ide').write_text('hier\n300, cutobj01, generic\nend\n')
    (data/'supplement.ide').write_text('peds\n300, test_skin, skin_dict\nend\n')
    supplemental,_=generate(work,assets,extra_ides=['data/supplement.ide'])
    assert next(row for row in supplemental['models'] if row['id']==300)=={
        'id':300,'kind':'ped','model':'test_skin','txd':'skin_dict','source':'data/supplement.ide','line':2}
    assert next(row for row in generate(work,assets)[0]['models'] if row['id']==300)['kind']=='hierarchy'
    (data/'supplement.ide').write_text('objs\n300, wrong_kind, child, 100, 0\nend\n')
    try:generate(work,assets,extra_ides=['data/supplement.ide'])
    except ValueError as error:assert 'Duplicate model ID 300' in str(error)
    else:raise AssertionError('Other model kinds may not replace occupied IDs')
    binary=out/'stock-tests'
    compile=subprocess.run(['xcrun','swiftc','-O','-module-cache-path','/private/tmp/zgtasa-core-swift-modules',str(ROOT/'ios/App/NativeSAMPStockModels.swift'),str(ROOT/'tests/stock_models/main.swift'),'-o',str(binary)],capture_output=True,text=True)
    (out/'build.log').write_text(compile.stdout+compile.stderr)
    if compile.returncode:raise SystemExit(compile.stdout+compile.stderr)
    owner_manifest=ROOT/'local-only/original-world-assets/game/native/stock-models.json'
    command=[str(binary),str(fixture),str(rejection)]
    if owner_manifest.is_file():
        command.extend([str(owner_manifest),str(ROOT/'local-only/site')])
    result=subprocess.run(command,capture_output=True,text=True)
    (out/'stdout.log').write_text(result.stdout);(out/'stderr.log').write_text(result.stderr)
    if result.returncode:raise SystemExit(f'Stock lookup test {result.returncode}\n'+result.stdout+result.stderr)
    report=json.loads(result.stdout);(out/'report.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n');print(json.dumps(report,indent=2,sort_keys=True))
