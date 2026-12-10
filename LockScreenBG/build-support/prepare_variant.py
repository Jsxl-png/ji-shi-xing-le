#!/usr/bin/env python3
"""Prepare metadata only for an isolated, native Theos build; never convert binaries."""
from pathlib import Path
import argparse,json,re
ROOT=Path(__file__).resolve().parents[1]
VERSION='2.6.2~repair1'
ARCH={'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}
def require(c,m):
 if not c:raise ValueError(m)
def fields(text):
 out={}
 for line in text.splitlines():
  require(bool(line) and ':' in line and not line[0].isspace(),'bad control line')
  k,v=line.split(':',1);require(k not in out,'duplicate control field');out[k]=v.strip()
 return out
def prepare(root,scheme):
 root=Path(root).resolve(strict=True);p=root/'control';require(not p.is_symlink(),'symlink control')
 f=fields(p.read_text());require(f.get('Package')=='com.saoqiang.lockscreenbg' and f.get('Version')==VERSION,'wrong identity')
 require(f.get('Architecture')=='iphoneos-arm64','use clean rootless metadata copy')
 require(not (root/'layout/DEBIAN/control').exists(),'duplicate control source')
 f['Architecture']=ARCH[scheme]
 f['Depends']='mobilesubstrate | ellekit, preferenceloader, firmware (>= 15.0)'+(', roothide (>= 0.0.9)' if scheme=='roothide' else '')
 p.write_text(''.join(k+': '+v+'\n' for k,v in f.items()))
 return {'scheme':scheme,'architecture':ARCH[scheme],'native_build_required':True,'binary_conversion':False}
if __name__=='__main__':
 a=argparse.ArgumentParser();a.add_argument('source',type=Path);a.add_argument('--scheme',choices=ARCH,required=True);v=a.parse_args();print(json.dumps(prepare(v.source,v.scheme)))
