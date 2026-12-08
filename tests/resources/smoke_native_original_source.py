#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the real durable-source store and no-follow file/identity helpers."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
ROOT=Path(__file__).resolve().parents[2]
def block(source,marker):
 start=source.index(marker);end=source.index('{',start)+1;depth=1
 while depth:
  depth+=(source[end]=='{')-(source[end]=='}');end+=1
 return source[start:end].replace('private ','')
def binding_source():
 geo=(ROOT/'ios/App/NativeISOGeographicSection.swift').read_text()
 region=(ROOT/'ios/App/NativeISORegionInstallation.swift').read_text()
 probe=(ROOT/'tests/resources/smoke_native_original_source_binding.swift').read_text()
 section='\n'.join(block(region,m)for m in ('    static func digest(', '    static func exact(', '    private static func fail('))
 methods='\n'.join(block(geo,m)for m in ('    private struct OriginalSourceBinding:', '    static func installedOriginalSourceID(', '    static func bindInstalledOriginalSource(', '    private static func primaryIndex(', '    private static func openCell(', '    private static func installedReceiptStamp(', '    private static func fail(', '    private static func posixError('))
 for name in ('magic','ordinaryHeaderLimit','originalSourceBindingName'):
  line=next(line for line in geo.splitlines()if 'let '+name+' 'in line or 'let '+name+'='in line)
  methods+='\n'+line.replace('private ','')
 return probe.replace('// ACTUAL_SECTION_HELPERS',section).replace('// ACTUAL_BINDING_HELPERS',methods)

def main():
 out=ROOT/'local-only/research/original-source-609';out.mkdir(parents=True,exist_ok=True)
 files=[ROOT/'ios/App/NativeRawResourceLease.swift',ROOT/'ios/App/NativeOriginalSourceStore.swift',Path(__file__).with_suffix('.swift')]
 transaction=[ROOT/'ios/App/NativeISOWalkingWorldInstallation.swift',ROOT/'tests/resources/smoke_native_playable_install_transaction.swift']
 binding=[ROOT/'ios/App/NativeISOGeographicSection.swift',ROOT/'ios/App/NativeISORegionInstallation.swift',ROOT/'ios/App/NativeResourceManifest.swift',ROOT/'tests/resources/smoke_native_original_source_binding.swift']
 frozen={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()for p in files+transaction+binding}
 with tempfile.TemporaryDirectory(prefix='gate-',dir=out)as folder:
  work=Path(folder);binary=work/'verify';evidence=work/'files';evidence.mkdir()
  command=['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(out/'modules'),*map(str,files),'-o',str(binary)]
  c=subprocess.run(command,capture_output=True,text=True,timeout=180);(out/'compile.log').write_text(c.stdout+c.stderr)
  if c.returncode:print(c.stdout+c.stderr);c.check_returncode()
  r=subprocess.run([str(binary),str(evidence)],capture_output=True,text=True,timeout=60)
  if r.returncode:print(r.stdout+r.stderr);r.check_returncode()
  c=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-module-cache-path',str(out/'modules'),*map(str,transaction),'-o',str(work/'transaction')],capture_output=True,text=True,timeout=180)
  (out/'transaction-compile.log').write_text(c.stdout+c.stderr)
  if c.returncode:print(c.stdout+c.stderr);c.check_returncode()
  t=subprocess.run([str(work/'transaction')],capture_output=True,text=True,timeout=30)
  probe=work/'binding.swift';probe.write_text(binding_source())
  c=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-module-cache-path',str(out/'modules'),str(files[0]),str(ROOT/'ios/App/NativeResourceManifest.swift'),str(probe),'-o',str(work/'binding')],capture_output=True,text=True,timeout=180)
  (out/'binding-compile.log').write_text(c.stdout+c.stderr)
  if c.returncode:print(c.stdout+c.stderr);c.check_returncode()
  b=subprocess.run([str(work/'binding'),str(work/'world')],capture_output=True,text=True,timeout=30)
  held=all(hashlib.sha256((ROOT/p).read_bytes()).hexdigest()==v for p,v in frozen.items())
  output=r.stdout+r.stderr+t.stdout+t.stderr+b.stdout+b.stderr
  (out/'report.json').write_text(json.dumps(dict(status='PASS'if r.returncode==0 and t.returncode==0 and b.returncode==0 and held else'FAIL',sourceHashes=frozen,sourceHeld=held,output=output),indent=2)+'\n')
  print(output);t.check_returncode();b.check_returncode();assert held
if __name__=='__main__':main()
