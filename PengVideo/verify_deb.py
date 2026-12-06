#!/usr/bin/env python3
"""Verify actual native rootless/RootHide DEBs, both Mach-O slices and packaged resources.
No dependency on lipo/otool. Static package verification, never a device test.
"""
import argparse, hashlib, io, json, pathlib, plistlib, re, struct, subprocess, tarfile
from verify_source import SCENES, SUPPORT, VERSION, check_disabled_controls, require

def macho(data, scheme="rootless"):
    require(scheme in ('rootless','roothide'), 'unsupported native scheme')
    require(len(data) >= 8, 'truncated Mach-O')
    magic = data[:4]; slices = []
    if magic in (b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf'):
        count = struct.unpack_from('>I', data, 4)[0]; wide = magic[-1] == 0xbf; stride = 32 if wide else 20
        require(count == 2 and len(data) >= 8+count*stride, 'expected exactly two FAT slices')
        for i in range(count):
            cpu, sub, off, size = struct.unpack_from('>IIQQ' if wide else '>IIII', data, 8+i*stride)
            require(off >= 8+count*stride and off+size <= len(data) and size >= 32, 'invalid FAT slice bounds')
            require(not any(off < o+s and o < off+size for _,_,o,s in slices), 'overlapping FAT slices')
            slices.append((cpu,sub,off,size))
    else: raise ValueError('universal arm64 + arm64e Mach-O required')
    rows = []
    for fatcpu, fatsub, off, size in slices:
        b = data[off:off+size]
        require(b[:4] == b'\xcf\xfa\xed\xfe', 'expected little-endian 64-bit Mach-O')
        cpu, sub, filetype, ncmds, sizeofcmds = struct.unpack_from('<IIIII', b, 4)
        require((cpu,sub) == (fatcpu,fatsub), 'FAT and Mach-O architecture disagree')
        require(cpu == 0x100000c and sub & 0xffffff in (0,2), 'unexpected CPU')
        if sub & 0xffffff == 2: require(sub & 0x80000000, 'arm64e must use new ptrauth ABI')
        require(filetype in (6,8) and 32+sizeofcmds <= size, 'not valid dylib/bundle load commands')
        pos = 32; versions = []; deps = []; rpaths = []; sections = {}
        for _ in range(ncmds):
            require(pos+8 <= 32+sizeofcmds, 'truncated load command')
            cmd, length = struct.unpack_from('<II', b, pos)
            require(length >= 8 and length % 4 == 0 and pos+length <= 32+sizeofcmds, 'bad load-command length')
            if cmd == 0x32:
                require(length >= 24, 'short LC_BUILD_VERSION')
                platform, minimum, sdk = struct.unpack_from('<III', b, pos+8)
                require(platform == 2, 'non-iOS Mach-O platform'); versions.append(minimum)
            elif cmd == 0x25:
                require(length >= 16, 'short LC_VERSION_MIN_IPHONEOS'); versions.append(struct.unpack_from('<I',b,pos+8)[0])
            elif cmd in (0xc,0x80000018,0x8000001f,0x20,0x80000023):
                require(length >= 24, 'short dylib load command'); start=struct.unpack_from('<I',b,pos+8)[0]
                require(24 <= start < length, 'bad dylib name offset')
                raw=b[pos+start:pos+length]; require(b'\0' in raw, 'unterminated dylib name')
                deps.append(raw.split(b'\0',1)[0].decode())
            elif cmd == 0x8000001c:
                require(length >= 12, 'short LC_RPATH')
                start=struct.unpack_from('<I',b,pos+8)[0]
                require(12 <= start < length, 'invalid rpath')
                raw=b[pos+start:pos+length]; require(b'\0' in raw, 'unterminated rpath')
                rpaths.append(raw.split(b'\0',1)[0].decode())
            elif cmd == 0x19:
                require(length >= 72, 'short segment'); nsections=struct.unpack_from('<I',b,pos+64)[0]
                require(72+nsections*80 <= length, 'truncated sections')
                for j in range(nsections):
                    sec=pos+72+j*80; name=b[sec:sec+16].split(b'\0',1)[0].decode(); amount=struct.unpack_from('<Q',b,sec+40)[0]; start=struct.unpack_from('<I',b,sec+48)[0]
                    if name in ('__objc_methname','__objc_classname','__cstring'):
                        require(start+amount <= size, 'section out of bounds')
                        sections[name] = b[start:start+amount]
            pos += length
        require(pos == 32+sizeofcmds, 'load-command count/size mismatch')
        require(versions and all(v == 15<<16 for v in versions), 'every slice must deploy to iOS 15.0')
        if scheme == 'roothide':
            require(not any('/var/jb' in x for x in deps+rpaths), 'RootHide has rootless load path')
            require(not any(x.endswith('/libroot.dylib') for x in deps), 'RootHide links ordinary libroot')
            require(all(x == '@loader_path/.jbroot/usr/lib/libroothide.dylib' for x in deps if x.endswith('/libroothide.dylib')), 'RootHide library load path')
            if sub & 0xffffff == 2: require(sub & 0x80000000, 'RootHide arm64e must use new ptrauth ABI')
        else:
            # Pinned Theos rootless/instance/rules.mk adds these exact v2 RPATHs.
            # They are rootless relocation search paths, NOT libroothide linkage.
            rootless_v2 = {'@loader_path/.jbroot/Library/Frameworks', '@loader_path/.jbroot/usr/lib'}
            require(not any('.jbroot' in x or x.endswith('/libroothide.dylib') for x in deps), 'rootless links RootHide runtime')
            require(not any(x.endswith('/libroothide.dylib') or ('.jbroot' in x and x not in rootless_v2) for x in rpaths), 'rootless has unapproved RootHide rpath')
        rows.append({'cpu_subtype_raw':sub,'rpaths':rpaths,'architecture':'arm64e' if sub&0xffffff == 2 else 'arm64', 'min_os':'15.0', 'dependencies':deps, '_sections':sections})
    require({r['architecture'] for r in rows} == {'arm64','arm64e'}, 'missing dual architectures')
    return rows

def check(deb, version=VERSION, scheme="rootless"):
    require(scheme in ("rootless","roothide"), "unsupported native scheme")
    deb=pathlib.Path(deb).resolve()
    require(version == VERSION, 'this verifier is pinned to 0.3.0')
    def field(key): return subprocess.check_output(['dpkg-deb','-f',str(deb),key],text=True).strip()
    require(field('Package') == 'com.penggg.lockvideo' and field('Version') == version and field('Architecture') == {'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[scheme], 'DEB identity/version/architecture')
    depends=field('Depends')
    require('preferenceloader' in depends and 'mobilesubstrate' in depends and 'firmware (>= 15.0)' in depends, 'DEB dependencies')
    require('libsandy' not in depends.lower(), 'video does not use libSandy')
    # Read tar without extraction: symlinks/path traversal cannot escape a directory.
    proc=subprocess.run(['dpkg-deb','--fsys-tarfile',str(deb)],check=True,capture_output=True)
    files={}
    with tarfile.open(fileobj=io.BytesIO(proc.stdout),mode='r:') as tar:
        for m in tar:
            name=m.name.removeprefix('./'); p=pathlib.PurePosixPath(name)
            require(not p.is_absolute() and '..' not in p.parts, 'unsafe tar path')
            if m.isdir(): continue
            require(name not in files and m.isfile(), 'duplicate/non-regular payload '+name)
            require(name.startswith('var/jb/Library/' if scheme == 'rootless' else 'Library/'), 'payload outside rootless Library: '+name)
            require(m.size < 30_000_000, 'unexpectedly large payload')
            files[name]=tar.extractfile(m).read()
    base='var/jb/Library/' if scheme == 'rootless' else 'Library/'; bundle=base+'PreferenceBundles/PengVideoPrefs.bundle/'
    required=(base+'MobileSubstrate/DynamicLibraries/PengLockVideo.dylib', base+'MobileSubstrate/DynamicLibraries/PengLockVideo.plist', bundle+'PengVideoPrefs', bundle+'Info.plist', bundle+'Root.plist', base+'PreferenceLoader/Preferences/PengLockVideo.plist')
    require(all(n in files for n in required), 'missing real rootless package files')
    # Do not distribute media, captures, credentials or source in a tweak package.
    for name in files:
        require(not re.search(r'\.(mp4|mov|m4v|deb|pem|key|p12|sh|py|xm|m)$',name,re.I), 'unexpected payload '+name)
        require(not re.search(r'(cookie|secret|token|\.env)',name,re.I), 'credential-like payload path')
    info=plistlib.loads(files[bundle+'Info.plist'])
    require(info['CFBundleShortVersionString'] == version and info['CFBundleVersion'] == '6' and info['MinimumOSVersion'] == '15.0', 'packaged Info version/build/min OS')
    require(info['CFBundleExecutable'] == 'PengVideoPrefs' and info['NSPrincipalClass'] == 'PVRootListController', 'prefs executable/principal class')
    entry=plistlib.loads(files[base+'PreferenceLoader/Preferences/PengLockVideo.plist'])['entry']
    require(entry['bundle'] == 'PengVideoPrefs' and entry['detail'] == 'PVRootListController', 'Settings entry')
    filt=plistlib.loads(files[base+'MobileSubstrate/DynamicLibraries/PengLockVideo.plist'])['Filter']['Bundles']
    require(set(filt) == {'com.apple.springboard','com.apple.Preferences'} and len(filt) == 2, 'injection must be SpringBoard plus Settings only')
    items=plistlib.loads(files[bundle+'Root.plist'])['items']; keys={i.get('key') for i in items}; actions={i['action'] for i in items if 'action' in i}
    check_disabled_controls(items)
    expected={op+s[0].upper()+s[1:]+'Video' for s in SCENES for op in ('import','preview','clear')}
    require(expected <= actions, 'missing seven-slot packaged settings actions')
    require({'show'+s[0].upper()+s[1:]+'Library' for s in SCENES} <= actions, 'missing seven independent library entry actions')
    indexed={i['key']:i for i in items if 'key' in i}
    for scene in SCENES:
        slider=indexed.get(scene+'Volume',{})
        require(slider.get('min') == 0 and slider.get('max') == 1, 'packaged volume slider range')
        if scene in SCENES[3:]:
            require(indexed.get(scene+'Enabled',{}).get('default') is False and indexed.get(scene+'SoundEnabled',{}).get('default') is False and slider.get('default') == 0, 'new packaged scene not default off/muted')
    require(all(s+k in keys for s in SCENES for k in ('Enabled','SoundEnabled','Volume')), 'missing independent scene settings')
    require(not any(re.match(r'(widget|media)(Enabled|VideoPath|SoundEnabled|Volume)$',str(k)) for k in keys), 'unapproved scene UI')
    reports={}
    for label, name in [('tweak',required[0]),('prefs',bundle+'PengVideoPrefs')]:
        rows=macho(files[name],scheme)
        for row in rows:
            sections=row.pop('_sections'); methods=set(sections.get('__objc_methname',b'').split(b'\0')); classes=set(sections.get('__objc_classname',b'').split(b'\0'))
            if label == 'prefs':
                require(any('/Preferences.framework/Preferences' in d for d in row['dependencies']), 'prefs missing actual Preferences framework load command')
                require(all(a.encode() in methods for a in actions), 'settings action selector missing in slice')
                require({b'PVRootListController',b'PVVideoLibraryController'} <= classes, 'prefs class metadata absent')
            else:
                require(b'mainScreen' not in methods, 'unsafe mainScreen selector in runtime')
                cstrings=set(sections.get('__cstring',b'').split(b'\0'))
                for scene in SCENES:
                    for suffix in ('Enabled','SoundEnabled','Volume', 'Path' if scene in SCENES[:3] else 'VideoPath'):
                        full=(scene+suffix).encode() in cstrings
                        components=scene.encode() in cstrings and suffix.encode() in cstrings
                        require(full or components, 'runtime scene key/components absent from real slice: '+scene+suffix)
                require({b'NCNotificationShortLookView',b'PLPlatterActionButton'} <= cstrings, 'notification host lookup metadata absent')
            require(not any(d.startswith('/Library/') for d in row['dependencies']), 'unrelocated rootful library dependency')
        reports[label]=rows
    return {'passed':True,'package':field('Package'),'version':version,'sha256':hashlib.sha256(deb.read_bytes()).hexdigest(),'bytes':deb.stat().st_size,'scheme':scheme,'native_layout':True,'scenes':SCENES,'scene_contract':'configuration slots, not seven implemented renderers','support':SUPPORT,'settings_actions':sorted(actions),'binaries':reports,'device_tested':False,'limits':['Selectors/classes/keys are metadata checks, not proof of method execution or private class availability.','No visual match, performance, audio routing or iOS 15-17 device compatibility claim.']}
def main():
    a=argparse.ArgumentParser(description=__doc__); a.add_argument('deb'); a.add_argument('--version',default=VERSION); a.add_argument('--scheme',choices=('rootless','roothide'),default='rootless'); args=a.parse_args()
    try: print(json.dumps(check(args.deb,args.version,args.scheme),ensure_ascii=False,indent=2))
    except Exception as e: a.exit(1,'DEB CHECK FAILED: '+str(e)+'\n')
if __name__ == '__main__': main()
