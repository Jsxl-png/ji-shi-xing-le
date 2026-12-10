#!/usr/bin/env python3
"""Normalize ONLY package ownership/modes after genuine native Theos compilation."""
from pathlib import Path
import argparse,hashlib,os,subprocess,tempfile,shutil
from verify_package import ar,unpack,check

def normalize(deb,scheme):
 deb=Path(deb).resolve(strict=True);before=hashlib.sha256(deb.read_bytes()).hexdigest()
 # Parse before raw-extract: never let a malformed tar write outside temp root.
 c,d=ar(deb.read_bytes());unpack(c,True,require_root_owner=False);payload,_=unpack(d,require_root_owner=False)
 with tempfile.TemporaryDirectory(prefix='lsbg-normalize-') as t:
  root=Path(t)/'root';subprocess.run(['dpkg-deb','--raw-extract',str(deb),str(root)],check=True)
  for p in root.rglob('*'):
   if p.is_symlink():raise ValueError('symlink not allowed')
   if p.is_dir():p.chmod(0o755)
   elif p.is_file():p.chmod(0o755 if p.name in ('LockScreenBG.dylib','LockScreenBGPrefs','postinst') else 0o644)
   else:raise ValueError('nonregular file')
  out=Path(t)/'normalized.deb';subprocess.run(['dpkg-deb','--root-owner-group','-Zxz','--build',str(root),str(out)],check=True)
  _,after=ar(out.read_bytes());after,_=unpack(after)
  if {n:b[0] for n,b in payload.items()}!={n:b[0] for n,b in after.items()}:raise ValueError('normalization changed payload bytes')
  check(out,scheme)
  shutil.copyfile(out,deb)
 return {'original_deb_sha256':before,'normalized_deb_sha256':hashlib.sha256(deb.read_bytes()).hexdigest(),'payload_bytes_unchanged':True}
if __name__=='__main__':
 import json
 a=argparse.ArgumentParser();a.add_argument('deb');a.add_argument('--scheme',choices=('rootless','roothide'),required=True);v=a.parse_args();print(json.dumps(normalize(v.deb,v.scheme)))
