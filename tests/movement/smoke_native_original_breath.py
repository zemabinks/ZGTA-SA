#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual original breath owner and literal renderer destination selection."""
import argparse, hashlib, json, os, subprocess, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-source', type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    paths = [ROOT/'ios/App/NativeSwimController.swift', ROOT/'ios/App/NativeWorldRenderer.swift',
             Path(__file__), Path(__file__).with_suffix('.swift')]
    frozen = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    renderer = paths[1].read_text()
    def block(marker):
        start = renderer.index(marker); opening = renderer.index('{',start); depth = 1; end = opening+1
        while depth:
            depth += (renderer[end]=='{')-(renderer[end]=='}'); end += 1
        return renderer[start:end]
    assert renderer.count('configureInstalledBreath()') == 2
    assert block('private var installedPlayerMode:').count('configureInstalledBreath()') == 1
    owner = block('private var usesClassicPlayerMovement:')+'\n'+block('private func configureInstalledBreath()')
    common = block('enum NativeInstalledPlayerMode {')+'\n'+paths[3].read_text().replace('// ACTUAL_ORIGINAL_BREATH_OWNER',owner)
    out = ROOT/'local-only/research/original-breath'/str(time.time_ns()); out.mkdir(parents=True)
    results = []
    def run(label, controller):
        source = controller+'\n'+common
        generated = out/(label+'.swift'); generated.write_text(source)
        with (out/(label+'-compile.log')).open('x') as log:
            built = subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization',
                '-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),
                str(generated),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
        assert built.returncode == 0, 'Compilation failure is not breath acceptance: '+label
        executed = subprocess.run([str(out/label)],capture_output=True,text=True,timeout=30)
        (out/(label+'-runtime.log')).write_text(executed.stdout+executed.stderr)
        row = dict(label=label,compileExit=built.returncode,exit=executed.returncode,output=executed.stdout+executed.stderr,
                   generatedSHA256=hashlib.sha256(source.encode()).hexdigest()); results.append(row)
        if label == 'preceding':
            assert executed.returncode == 2 and 'original breath capacity' in executed.stdout, row
        else: assert executed.returncode == 0 and 'PASS' in executed.stdout, row
    if args.negative_source:
        old = args.negative_source.read_text()
        assert 'selectOriginalBreathProfile' not in old
        # Interface-only adapter for the unchanged preceding1150 controller.
        # It cannot select a new budget or alter any old update behavior.
        old += '''\nextension NativeSwimController {
            var maximumBreath:Double { 1150 }
            var remainingBreath:Double { breath * 1150 }
            @discardableResult func selectOriginalBreathProfile(staminaStat:Double?,lungCapacity:Int=0)->Bool { false }
        }\n'''
        run('preceding',old)
    run('current',paths[0].read_text())
    held = all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in frozen.items())
    assert held
    report = dict(status='PASS',results=results,inputs=frozen,inputsHeld=held,
                  scope='Actual controller and literal destination dispatch; observed original cap witness plus authored boundaries/fixed motor schedules. No device/world/retail swimming timing claim.')
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    (out.parent/'latest.json').write_text(json.dumps(dict(path=str(out),status='PASS'))+'\n')
    print(json.dumps({k:v for k,v in report.items() if k!='inputs'}))

if __name__ == '__main__': main()
