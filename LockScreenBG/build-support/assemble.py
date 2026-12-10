#!/usr/bin/env python3
from pathlib import Path
import argparse,json,hashlib,shutil,zipfile,os
from prepare_variant import require,ARCH
from verify_package import check
ROOT=Path(__file__).resolve().parents[1]
def assemble(incoming,out):
 incoming=Path(incoming);out=Path(out);require(not out.exists(),'output exists; never merge old assets')
 packages=[];reports={}
 for scheme,arch in ARCH.items():
  p=incoming/scheme;expected='com.saoqiang.lockscreenbg_2.6.2~repair1_'+arch+'.deb'
  require(p.is_dir() and not p.is_symlink(),'incoming scheme directory')
  require({q.name for q in p.iterdir()}=={expected,'native-verification.json','SHA256SUMS'},'incoming file allowlist')
  for q in p.iterdir():require(q.is_file() and not q.is_symlink(),'incoming symlink/nonregular')
  checks={}
  for line in (p/'SHA256SUMS').read_text().splitlines():
   require(len(line)>66 and line[64:66]=='  ','manifest syntax');h,n=line[:64],line[66:];n=n.removeprefix('./');require(n in (expected,'native-verification.json') and n not in checks,'manifest item');require(hashlib.sha256((p/n).read_bytes()).hexdigest()==h,'incoming hash');checks[n]=h
  require(set(checks)=={expected,'native-verification.json'},'manifest completeness')
  reports[scheme]=check(p/expected,scheme)
  previous=json.loads((p/'native-verification.json').read_bytes());require(previous==reports[scheme],'native report mismatch')
  packages.append(p/expected)
 out.mkdir()
 for p in packages:shutil.copyfile(p,out/p.name)
 (out/'PACKAGE-VERIFICATION.json').write_text(json.dumps(reports,indent=2)+'\n')
 (out/'TEST-BUILD-NOTICE.txt').write_text('LockScreenBG 2.6.2~repair1 TEST ONLY.\nNative package verification is not device verification.\nRootless: iphoneos-arm64. RootHide-native: iphoneos-arm64e.\nDo not install on a primary device. Keep recovery access.\nSix-scene rendering, decode and touch behaviour have NOT been verified.\n')
 with zipfile.ZipFile(out/'LockScreenBG-2.6.2-repair1-source.zip','w',zipfile.ZIP_DEFLATED) as z:
  for p in sorted(ROOT.rglob('*')):
   if p.is_file() and not any(part in ('.theos','packages','__pycache__') for part in p.relative_to(ROOT).parts) and p.suffix not in ('.deb','.pyc','.o'):z.write(p,'LockScreenBG/'+str(p.relative_to(ROOT)))
 (out/'SHA256SUMS').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name+'\n' for p in sorted(out.iterdir()) if p.name!='SHA256SUMS'))
 return {'passed':True,'assets':sorted(p.name for p in out.iterdir()),'device_verified':False}
if __name__=='__main__':
 a=argparse.ArgumentParser();a.add_argument('incoming');a.add_argument('out');v=a.parse_args();print(json.dumps(assemble(v.incoming,v.out),indent=2))
