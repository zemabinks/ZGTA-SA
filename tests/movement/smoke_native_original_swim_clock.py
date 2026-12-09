#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the actual swim animation owner; optionally reject its predecessor."""
import argparse, hashlib, json, os, subprocess, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

def block(text, marker):
    start = text.index(marker); opening = text.index('{',start); end = opening+1; depth = 1
    while depth:
        depth += (text[end]=='{')-(text[end]=='}'); end += 1
    return text[start:end]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-source',type=Path)
    parser.add_argument('--negative-sprint-source',type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    app = ROOT/'ios/App'
    paths = [app/'NativeSwimAnimation.swift',app/'NativeFootAnimation.swift',
             app/'NativeWorldRenderer.swift',Path(__file__),Path(__file__).with_suffix('.swift'),app/'NativeSprintController.swift']
    hashes = {str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    foot = paths[1].read_text(); renderer = paths[2].read_text()
    assert 'swimAnimation.usesOriginalPlayerTiming = style.originalPlayerTiming' in foot
    assert 'stroke.weight * (footAnimator?.originalSwimStrokeRate ?? 1)' in renderer
    assert '.forMode(swimController.under ? .underwater : .water,originalPlayer:usesClassicPlayerMovement)' in renderer
    assert 'swimAnimation.strokeSpeed' in block(foot,'var originalSwimStrokeRate:')
    common = 'import Foundation\n'+block(foot,'struct NativeSkeletalBlend {')+'\n'+paths[4].read_text()
    out = ROOT/'local-only/research/original-swim-clock'/str(time.time_ns());out.mkdir(parents=True)
    results = []
    def run(label, animation, sprint=None):
        source = out/(label+'.swift'); source.write_text(animation+'\n'+(sprint or paths[-1].read_text())+'\n'+common)
        with (out/(label+'-compile.log')).open('x') as log:
            built = subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization',
                '-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),
                str(source),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
        assert built.returncode == 0,'Compilation failure is not acceptance: '+label
        ran = subprocess.run([str(out/label)],capture_output=True,text=True,timeout=30)
        (out/(label+'-runtime.log')).write_text(ran.stdout+ran.stderr)
        row = dict(label=label,compileExit=built.returncode,exit=ran.returncode,output=ran.stdout+ran.stderr)
        results.append(row)
        if label == 'preceding': assert ran.returncode == 2 and 'Original first stroke used current sprint rate' in ran.stdout,row
        elif label == 'preceding-water': assert ran.returncode == 2 and 'Original water held input manufactured tap boost' in ran.stdout,row
        else: assert ran.returncode == 0 and 'PASS' in ran.stdout,row
    if args.negative_source:
        old = args.negative_source.read_text()
        assert 'usesOriginalPlayerTiming' not in old and 'strokeSpeed' not in old
        # Interface-only additions leave the old animation clock unchanged.
        old = old.replace('    var showing: Bool', '    var usesOriginalPlayerTiming = false\n    var strokeSpeed: Double { 1 }\n    var showing: Bool',1)
        run('preceding',old)
    if args.negative_sprint_source:
        run('preceding-water',paths[0].read_text(),args.negative_sprint_source.read_text())
    run('current',paths[0].read_text())
    assert hashes == {str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    report = dict(status='PASS',results=results,inputs=hashes,inputsHeld=True,
                  scope='Actual production animation owner, authored clock boundaries and fixed motor/display schedules. No retail timing or device parity claim.')
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    (out.parent/'latest.json').write_text(json.dumps(dict(path=str(out),status='PASS'))+'\n')
    print(json.dumps({k:v for k,v in report.items() if k!='inputs'}))

if __name__ == '__main__': main()
