#!/usr/bin/env python3
from pathlib import Path
import argparse,hashlib,json,plistlib
from prepare_variant import fields,VERSION,require
ROOT=Path(__file__).resolve().parents[1]
def verify(root):
 root=Path(root).resolve(strict=True)
 manifest=json.loads((root/'build-support/source-pins.json').read_bytes())
 for n,h in manifest['files'].items():
  p=root/n;require(p.is_file() and not p.is_symlink(),'missing/symlink '+n);require(hashlib.sha256(p.read_bytes()).hexdigest()==h,'source drift '+n)
 f=fields((root/'control').read_text());require(f.get('Version')==VERSION and f.get('Architecture')=='iphoneos-arm64','clean baseline metadata')
 require(not (root/'layout/DEBIAN/control').exists(),'duplicate control')
 s=(root/'src/Tweak.xm').read_text();x=(root/'src/LSBGExtraScenes.h').read_text();h=(root/'src/LSBGRepairSupport.h').read_text();p=(root/'prefs/LSBGRootListController.m').read_text()
 for token in ('gCC','LSBGOwnMethod','imp_implementationWithBlock','LSBGSnapshotPreferences','mv.frame=target.bounds','LSBGRetireView','displayLinkWithTarget:proxy','homeEvidence && !gScreenBlanked'):require(token in s,'runtime contract '+token)
 require('LSBGOrigFor' not in s and 'bringSubviewToFront' not in s and 'LSBGEnsureLockWindow' not in s,'unsafe old fallback')
 require('overlayBackgroundView' in x and 'overlayContainerView' in x and 'LSBG_KEY_CC_ENABLED' in p,'control wiring')
 require('LSBGLowerBackgroundSafe(@[background])' in h and 'surface.userInteractionEnabled = NO' in h,'native layer protection')
 post=(root/'layout/DEBIAN/postinst').read_text();require(post=='#!/bin/sh\n# No deletion of other tweaks, no chmod/chown, no forced respring.\nset -eu\nexit 0\n','inert installer')
 info=plistlib.loads((root/'prefs/Resources/Info.plist').read_bytes());require(info.get('CFBundleVersion')=='26201','bundle version')
 for rel in ('Makefile','prefs/Makefile'):
  t=(root/rel).read_text();require('LSBG_NATIVE_ROOTHIDE=1' in t and '-lroothide' in t,'native roothide compilation flag')
 return {'passed':True,'version':VERSION,'pinned_files':len(manifest['files']),'native_build_copy_only':True,'device_verified':False}
if __name__=='__main__':
 a=argparse.ArgumentParser();a.add_argument('source',type=Path,nargs='?',default=ROOT);v=a.parse_args();print(json.dumps(verify(v.source),indent=2))
