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
 assert info['CFBundleExecutable']=='PengSwitchPrefs',info
 assert info['CFBundleShortVersionString']=='0.1.1',info
 assert info['CFBundleVersion']=='2',info
 pb=fatcheck(bundle/info['CFBundleExecutable'])
 assert b'PSPrefsController' in pb and b'PSCardController' in pb
 assert b'PSListController' in pb and b'PSViewController' in pb
 rootprefs=plistlib.loads((bundle/'Root.plist').read_bytes())
 items=rootprefs['items']
 master=next(x for x in items if x.get('id')=='PengSwitchEnabled')
 assert master['cell']=='PSSwitchCell' and master['key']=='enabled' and master['default'] is False
 assert master['defaults']=='com.penggg.dynamicswitch'
 assert master['PostNotification']=='com.penggg.dynamicswitch/changed'
 assert any(x.get('detail')=='PSCardController' and x.get('cell')=='PSLinkCell' for x in items)
 assert b'PSDecoration' in tb and b'nativeValueChanged:' in tb and b'scheduleRefresh' in tb
 assert b'PengSwitch.Decoration' in tb
 filt=plistlib.loads((tweak.parent/'PengSwitch.plist').read_bytes())
 assert sorted(filt['Filter']['Bundles'])==['com.apple.Preferences','com.apple.springboard']
 entry=plistlib.loads((jb/'Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist').read_bytes())
 assert entry['entry']['detail']=='PSPrefsController'
 assert entry['entry']['bundle']=='PengSwitchPrefs'
 assert entry['entry']['isController'] is True
 assert entry['entry']['cell']=='PSLinkCell'
 for key in (b'thumbOn',b'thumbOff',b'trackOn',b'trackOff'):
  assert key in tb and key in pb,f'Missing material key {key}'
 control=subprocess.check_output(['dpkg-deb','-f',str(p)]).decode()
 assert 'Package: com.penggg.dynamicswitch' in control
 assert subprocess.check_output(['dpkg-deb','-f',str(p),'Version'],text=True).strip()=='0.1.1'
 assert 'Architecture: iphoneos-arm64' in control
 print(json.dumps({'result':'PASS','bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'info':info,'control':control},ensure_ascii=False,indent=2))
