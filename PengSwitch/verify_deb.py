#!/usr/bin/env python3
"""Validate built rootless deb without executing its binaries."""
import sys,subprocess,tempfile,pathlib,plistlib,struct,hashlib,json
p=pathlib.Path(sys.argv[1]).resolve()
assert p.is_file() and p.stat().st_size>4000
with tempfile.TemporaryDirectory() as d:
 subprocess.run(['dpkg-deb','-x',str(p),d],check=True)
 root=pathlib.Path(d)
 for x in root.iterdir(): assert x.name=='var',f'Unexpected non-rootless top-level {x.name}'
 jb=root/'var/jb'
 def fatcheck(f):
  b=f.read_bytes();magic=struct.unpack('>I',b[:4])[0]
  assert magic in (0xcafebabe,0xcafebabf),f'Expected universal Mach-O: {f}'
  n=struct.unpack('>I',b[4:8])[0]; stride=20 if magic==0xcafebabe else 32
  arches=[struct.unpack('>II',b[8+i*stride:16+i*stride]) for i in range(n)]
  assert (0x100000c,0) in [(a,t&0xffffff) for a,t in arches],arches
  assert (0x100000c,2) in [(a,t&0xffffff) for a,t in arches],arches
  return b
 tweak=jb/'Library/MobileSubstrate/DynamicLibraries/PengSwitch.dylib';tb=fatcheck(tweak)
 bundle=jb/'Library/PreferenceBundles/PengSwitchPrefs.bundle'
 info=plistlib.loads((bundle/'Info.plist').read_bytes())
 assert info['NSPrincipalClass']=='PSPrefsController',info
 pb=fatcheck(bundle/info['CFBundleExecutable'])
 assert b'PSPrefsController' in pb
 filt=plistlib.loads((tweak.parent/'PengSwitch.plist').read_bytes())
 assert sorted(filt['Filter']['Bundles'])==['com.apple.Preferences','com.apple.springboard']
 entry=plistlib.loads((jb/'Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist').read_bytes())
 assert entry['entry']['detail']=='PSPrefsController'
 assert entry['entry']['bundle']=='PengSwitchPrefs'
 for key in (b'thumbOn',b'thumbOff',b'trackOn',b'trackOff'):
  assert key in tb and key in pb,f'Missing material key {key}'
 control=subprocess.check_output(['dpkg-deb','-f',str(p)]).decode()
 assert 'Package: com.penggg.dynamicswitch' in control
 assert 'Version: 0.1.0' in control
 assert 'Architecture: iphoneos-arm64' in control
 print(json.dumps({'result':'PASS','bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'info':info,'control':control},ensure_ascii=False,indent=2))
