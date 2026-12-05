#!/usr/bin/env python3
"""Validate built rootless deb without executing its binaries."""
import sys,subprocess,tempfile,pathlib,plistlib,struct,hashlib,json,io,tarfile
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
  for i in range(n):
   entry=8+i*stride
   off,size=struct.unpack('>II',b[entry+8:entry+16]) if stride==20 else struct.unpack('>QQ',b[entry+8:entry+24])
   thin=b[off:off+size]
   assert len(thin)==size and struct.unpack('<I',thin[:4])[0]==0xfeedfacf,'Expected 64-bit little-endian Mach-O'
   ncmds=struct.unpack('<I',thin[16:20])[0];pos=32;minos=None;dependencies=[];rpaths=[]
   for _ in range(ncmds):
    cmd,cmdsize=struct.unpack('<II',thin[pos:pos+8]);assert cmdsize>=8 and pos+cmdsize<=len(thin)
    if cmd==0x32:
     platform,minos=struct.unpack('<II',thin[pos+8:pos+16]);assert platform==2,'Not iPhoneOS'
    elif cmd==0x25:minos=struct.unpack('<I',thin[pos+8:pos+12])[0]
    if cmd in (0xc,0x8000001c):
     start=struct.unpack('<I',thin[pos+8:pos+12])[0]
     assert 8<=start<cmdsize
     value=thin[pos+start:pos+cmdsize].split(b'\0',1)[0].decode()
     (dependencies if cmd==0xc else rpaths).append(value)
    pos+=cmdsize
   assert minos==15<<16,f'Expected iOS15.0 deployment target, got {minos}: {f}'
   assert '@rpath/libsandy.dylib' in dependencies,(f,dependencies)
   assert '/var/jb/usr/lib' in rpaths,(f,rpaths)
   for marker in [b'thumbScale',b'sharingan3',b'mangekyo3',b'mangekyo6']:
    assert marker+b'\0' in thin,(f,i,marker)
   if f.name=='PengSwitchPrefs':
    for selector in [b'thumbSizeChanged:',b'thumbSizeCommitted:',b'resetThumbSize:',b'toggleThemeGallery:',b'galleryThemeTapped:',b'previousThemeTapped:',b'nextThemeTapped:']:
     assert selector+b'\0' in thin,(f,i,selector)
  return b
 tweak=jb/'Library/MobileSubstrate/DynamicLibraries/PengSwitch.dylib';tb=fatcheck(tweak)
 bundle=jb/'Library/PreferenceBundles/PengSwitchPrefs.bundle'
 info=plistlib.loads((bundle/'Info.plist').read_bytes())
 assert info['NSPrincipalClass']=='PSPrefsController',info
 assert info['CFBundleExecutable']=='PengSwitchPrefs',info
 assert info['CFBundleShortVersionString']=='0.2.1',info
 assert info['CFBundleVersion']=='4',info
 assert info['MinimumOSVersion']=='15.0',info
 assert info['CFBundleIconFile']=='icon.png',info
 for name,size in [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)]:
  image=(bundle/name).read_bytes()
  assert image[:8]==b'\x89PNG\r\n\x1a\n' and len(image)>100,(name,'real PNG icon required')
  assert image[12:16]==b'IHDR' and struct.unpack('>II',image[16:24])==(size,size),(name,'icon dimensions')
 pb=fatcheck(bundle/info['CFBundleExecutable'])
 assert b'PSPrefsController' in pb and b'PSPreviewSwitch' in pb
 assert b'PSPreviewRenderer' in pb and b'PSViewController' in pb
 assert b'PSCardController' not in pb
 assert not (bundle/'Root.plist').exists(), 'Unused secondary menu resource must not be shipped'
 assert b'PSRuntimeRenderer' in tb and b'nativeValueChanged:' in tb and b'scheduleRefresh' in tb
 for marker in [b'thumbScale',b'ps.position',b'ps.fade',b'PengSwitch.Decoration']:
  assert marker in tb and marker in pb, marker
 for selector in [b'thumbSizeChanged:',b'thumbSizeCommitted:',b'resetThumbSize:',b'toggleThemeGallery:',b'galleryThemeTapped:',b'previousThemeTapped:',b'nextThemeTapped:']:
  assert selector+b'\0' in pb, selector
 for selector in [b'beginTrackingWithTouch:withEvent:',b'endTrackingWithTouch:withEvent:']:
  assert selector+b'\0' in pb, selector
 assert b'applyPreferences:on:bounds:rtl:enabled:active:animated:' in tb
 assert b'applyPreferences:on:bounds:rtl:enabled:active:animated:' in pb
 assert b'libsandy.dylib' in tb and b'libsandy.dylib' in pb
 assert b'libSandy_applyProfile' in tb and b'libSandy_applyProfile' in pb
 filt=plistlib.loads((tweak.parent/'PengSwitch.plist').read_bytes())
 assert filt['Filter']['Bundles']==['com.apple.UIKit']
 entry=plistlib.loads((jb/'Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist').read_bytes())
 assert entry['entry']['detail']=='PSPrefsController'
 assert entry['entry']['bundle']=='PengSwitchPrefs'
 assert entry['entry']['isController'] is True
 assert entry['entry']['cell']=='PSLinkCell'
 assert entry['entry']['icon']=='/var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png'
 assert (root/entry['entry']['icon'].lstrip('/')).is_file(), 'Settings icon path must resolve inside the package'
 for key in (b'thumbOn',b'thumbOff',b'trackOn',b'trackOff'):
  assert key in tb and key in pb,f'Missing material key {key}'
 profile_rel='var/jb/Library/libSandy/PengSwitch_ReadOnly.plist'
 profile=plistlib.loads((root/profile_rel).read_bytes())
 assert profile['AllowedProcesses']==['*']
 extensions=profile['Extensions']
 assert len(extensions)==2
 assert {x['path'] for x in extensions}=={'/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist','/var/mobile/Library/Application Support/PengSwitch'}
 assert all(x['type']=='file' and x['extension_class']=='com.apple.app-sandbox.read' for x in extensions)
 with tarfile.open(fileobj=io.BytesIO(subprocess.check_output(['dpkg-deb','--fsys-tarfile',str(p)]))) as archive:
  assert not any(m.name.endswith(('.tbd','/libsandy.dylib')) for m in archive.getmembers()),'Never bundle dependency interface or replacement runtime'
  member=next(m for m in archive.getmembers() if m.name.lstrip('./')==profile_rel)
  assert member.isfile() and (member.uid,member.gid)==(0,0),('libSandy requires root:wheel profile',member.type,member.uid,member.gid)
  assert member.mode&0o777==0o644,('Profile must be read-only for non-root users',oct(member.mode))
 control=subprocess.check_output(['dpkg-deb','-f',str(p)]).decode()
 assert 'Package: com.penggg.dynamicswitch' in control
 assert subprocess.check_output(['dpkg-deb','-f',str(p),'Version'],text=True).strip()=='0.2.1'
 assert 'Architecture: iphoneos-arm64' in control
 assert 'Description: 可自定义全局开关的动态效果，支持15款内置主题、图片/GIF和拇指大小调节。' in control, 'Chinese package description'
 assert 'firmware (>= 15.0)' in control
 assert 'com.opa334.libsandy (>= 1.1.6-4)' in control
 print(json.dumps({'result':'PASS','bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'info':info,'control':control},ensure_ascii=False,indent=2))
