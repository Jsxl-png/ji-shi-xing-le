#!/usr/bin/env python3
import sys, pathlib, io, tarfile, plistlib, struct, hashlib
p=pathlib.Path(sys.argv[1]); raw=p.read_bytes(); assert raw[:8]==b'!<arch>\n'
a={}; pos=8
while pos<len(raw):
 h=raw[pos:pos+60]; assert h[58:60]==b'`\n'; size=int(h[48:58]); name=h[:16].decode().strip().rstrip('/'); pos+=60; a[name]=raw[pos:pos+size]; pos+=size+(size%2)
assert a['debian-binary']==b'2.0\n'
def untar(prefix):
 name=next(n for n in a if n.startswith(prefix+'.tar'))
 t=tarfile.open(fileobj=io.BytesIO(a[name]),mode='r:*')
 return {m.name.lstrip('./'):t.extractfile(m).read() for m in t if m.isfile()}
c=untar('control'); d=untar('data'); ctl=c['control'].decode(); assert 'Package: com.penggg.islanddance' in ctl and 'Version: 0.1.0' in ctl
base='var/jb/Library/'
assert all(n.startswith('var/jb/') for n in d),list(d)
def fatcheck(data):
 assert data[:4]==b'\xca\xfe\xba\xbe',data[:4].hex()
 n=struct.unpack('>I',data[4:8])[0]; arches=[]
 for i in range(n):
  cpu,sub,off,size,align=struct.unpack('>IIIII',data[8+20*i:28+20*i]); assert off+size<=len(data); arches.append((cpu,sub&0xffffff))
 assert (0x100000c,0) in arches and (0x100000c,2) in arches,arches
fatcheck(d[base+'MobileSubstrate/DynamicLibraries/PengIslandDance.dylib'])
pref=base+'PreferenceBundles/PengIslandDancePrefs.bundle/'
fatcheck(d[pref+'PengIslandDancePrefs'])
info=plistlib.loads(d[pref+'Info.plist']); assert info['NSPrincipalClass']=='PengIslandDancePrefsController'
root=plistlib.loads(d[pref+'Root.plist']); items=root['items']; assert len(items)>=8
entry=plistlib.loads(d[base+'PreferenceLoader/Preferences/PengIslandDance.plist']); assert entry['entry']['detail']=='PengIslandDancePrefsController'
for s in (b'Enabled',b'Size',b'Speed',b'AssetPath',b'com.penggg.islanddance/Reload'):
 assert s in d[base+'MobileSubstrate/DynamicLibraries/PengIslandDance.dylib'],s
assert b'PengIslandDancePrefsController' in d[pref+'PengIslandDancePrefs']
print('PASS rootless layout, arm64+arm64e for both binaries, settings metadata, preference markers')
print('bytes',len(raw),'sha256',hashlib.sha256(raw).hexdigest(),'settings',len(items))
