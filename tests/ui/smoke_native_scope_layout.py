#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual HUD viewport/draw branches with authored geometry recording spies.

Portable geometry coverage only. UIKit clipping/pixels require the actual App.
"""
from pathlib import Path
import argparse,hashlib,json,os,re,subprocess,time
ROOT=Path(__file__).resolve().parents[2]
def lower_priority():
 # nice(1) adds to an inherited value; hosted runners may already be nice.
 # Keep an already lower priority instead of trying to raise it back to15.
 before=os.getpriority(os.PRIO_PROCESS,0)
 target=max(15,before)
 os.setpriority(os.PRIO_PROCESS,0,target)
 observed=os.getpriority(os.PRIO_PROCESS,0)
 assert observed>=15 and observed>=before
 return {'before':before,'requested':target,'observed':observed}
def body(source,marker):
 start=source.index('{',source.index(marker));depth=1;end=start+1
 while depth:
  if source[end]=='{':depth+=1
  elif source[end]=='}':depth-=1
  end+=1
 return source[start+1:end-1]
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,default=ROOT/'ios/App/NativeGameHUD.swift');p.add_argument('--controller-source',type=Path,default=ROOT/'ios/App/NativeGameViewController.swift');p.add_argument('--draw-only',action='store_true');p.add_argument('--prepare-only',action='store_true');args=p.parse_args()
 source=args.source.read_text();layout=body(source[source.index('final class NativeGameHUD: UIView'):],'override func layoutSubviews()')
 marker='// The HUD leaves space'if'// The HUD leaves space'in layout else'// The parent HUD excludes'
 layout=layout[layout.index(marker):];draw=body(source[source.index('private final class NativeAimHUDView'):],'override func draw(_ rect: CGRect)')
 shots=ROOT/'ios/App/NativeLocalShots.swift'
 projection='enum NativeAimProjection {'+body(shots.read_text(),'enum NativeAimProjection')+'}'
 weapon=body(source[source.index('final class NativeGameHUD: UIView'):],'func updateWeapon(id:')
 scaffold=(ROOT/'tests/ui/smoke_native_scope_layout.swift').read_text();scaffold=scaffold.replace('/* ACTUAL_WEAPON_UPDATE */',weapon).replace('/* ACTUAL_AIM_PROJECTION */',projection).replace('/* ACTUAL_VIEWPORT_LAYOUT */',layout).replace('/* ACTUAL_SIGHT_DRAW */',draw).replace('/* DRAW_ONLY */','true'if args.draw_only else'false')
 hud=source[source.index('final class NativeGameHUD: UIView'):]
 setup=body(hud,'override init(frame: CGRect)')
 children=re.findall(r'addSubview\((?:aim|radar|stats)\)',setup)
 assert len(children)==3
 controller=args.controller_source.read_text()
 insertion=re.findall(r'view\.(?:addSubview\(gameHUD\)|insertSubview\(gameHUD,\s*belowSubview:\s*gameplayTouchControls\))',controller)
 assert len(insertion)==1
 scaffold=scaffold.replace('/* ACTUAL_HUD_CHILDREN */',';'.join(children)).replace('/* ACTUAL_HUD_INSERTION */',insertion[0])
 out=ROOT/'local-only/research/scope-layout-178'/str(time.time_ns());out.mkdir(parents=True);program=out/'main.swift';program.write_text(scaffold)
 frozen={str(path.resolve()):hashlib.sha256(path.read_bytes()).hexdigest()for path in [args.source,args.controller_source,shots,Path(__file__),ROOT/'tests/ui/smoke_native_scope_layout.swift']}
 report={'status':'PREPARED_NOT_COMPILED','source':str(args.source.resolve()),'sourceSHA256':frozen,'drawOnly':args.draw_only,'scope':'Actual source branches plus geometry spies, not UIKit/optical/retail acceptance'}
 if not args.prepare_only:
  report['processPriority']=lower_priority()
  started=time.time();command=['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(out/'modules'),str(program),'-o',str(out/'scope-tests')]
  with(out/'build.log').open('x')as log:r=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=180)
  report['compilerExitCode']=r.returncode
  if r.returncode==0:
   r=subprocess.run([str(out/'scope-tests')],capture_output=True,text=True,timeout=30);(out/'runtime.log').write_text(r.stdout+r.stderr);report.update(exitCode=r.returncode,output=r.stdout+r.stderr)
  report.update(status='PASS'if r.returncode==0 else'FAIL',seconds=time.time()-started,sourcesHeld=all(hashlib.sha256(Path(n).read_bytes()).hexdigest()==h for n,h in frozen.items()))
  (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'path':str(out),**report}));raise SystemExit(r.returncode or(0 if report['sourcesHeld']else 2))
 (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'path':str(out),**report}))
if __name__=='__main__':main()
