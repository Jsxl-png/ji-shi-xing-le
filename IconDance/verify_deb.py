#!/usr/bin/env python3
"""Non-executing native DEB checks. Generic parser audited from public reference;
new IconDance payload/controller/icon/dependency policy follows below.
"""
import argparse, hashlib, io, json, pathlib, plistlib, re, struct, tarfile
from verify_source import require, check_control, check_info, check_entry, check_png, ROOT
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
        require(sub in (0,0x80000002), 'exact arm64/new ptrauth ABI subtype required')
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


def deb_archives(data):
    require(data.startswith(b'!<arch>\n'),'DEB ar signature'); pos=8; members={}
    while pos<len(data):
        require(pos+60<=len(data),'truncated ar header'); h=data[pos:pos+60]; require(h[58:]==b'`\n','ar trailer')
        name=h[:16].decode('ascii').strip().removesuffix('/'); require(name not in members,'duplicate ar member')
        require(re.fullmatch(rb'[0-9 ]+',h[48:58]) is not None,'ar size'); size=int(h[48:58]); pos+=60
        require(size>=0 and pos+size<=len(data),'ar bounds'); members[name]=data[pos:pos+size]; pos+=size
        if size%2: require(data[pos:pos+1]==b'\n','ar padding'); pos+=1
    require(set(members) in ({'debian-binary','control.tar.gz','data.tar.xz'},{'debian-binary','control.tar.xz','data.tar.xz'},{'debian-binary','control.tar.gz','data.tar.gz'},{'debian-binary','control.tar.xz','data.tar.gz'}),'exact supported DEB members (gzip/xz only)')
    require(members['debian-binary']==b'2.0\n','DEB version')
    return next(v for k,v in members.items() if k.startswith('control.tar.')),next(v for k,v in members.items() if k.startswith('data.tar.'))
def archive(data,scheme,control=False):
    require(scheme in ('rootless','roothide'),'unsupported native scheme'); files={}; names=set(); total=0
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:*') as tar:
        for index,m in enumerate(tar):
            require(index<100,'unexpectedly many archive members')
            raw=m.name; require(raw and not raw.startswith('/'),'absolute/empty tar path')
            name=raw[2:] if raw.startswith('./') else raw; name=name.rstrip('/')
            if name=='.': name=''
            parts=pathlib.PurePosixPath(name).parts
            require('..' not in parts and (not name or str(pathlib.PurePosixPath(name))==name),'noncanonical/traversal tar path')
            require(name not in names,'duplicate tar member '+name); names.add(name)
            require(m.isfile() or m.isdir(),'no links/devices/FIFO in archive')
            require((m.uid,m.gid)==(0,0),'archive ownership must be 0:0: '+name)
            require(not m.pax_headers,'no hidden pax overrides')
            require(m.mode&0o7777 in ((0o755,) if m.isdir() else (0o644,0o755)),'archive permissions '+name)
            if not name: require(m.isdir(),'archive root is directory'); continue
            require('.jbroot' not in parts,'dynamic jbroot must never be packaged')
            if control:
                require(m.isfile() and name in ('control','md5sums'),'unexpected control member/script '+name)
                require(m.mode&0o7777==0o644,'control file mode')
            else:
                allowed=('','var','var/jb','var/jb/Library') if scheme=='rootless' else ('','Library')
                prefix='var/jb/Library/' if scheme=='rootless' else 'Library/'
                require(name in allowed or name.startswith(prefix),'payload outside native Library: '+name)
            if m.isfile():
                require(0<=m.size<30_000_000,'oversized payload'); total+=m.size; require(total<80_000_000,'oversized archive')
                files[name]=tar.extractfile(m).read()
    require(len(names)<100,'unexpectedly many archive members')
    return files

def check(deb,scheme='rootless',store_icon=None,source_root=ROOT):
    source_root=pathlib.Path(source_root); path=pathlib.Path(deb)
    require(path.is_file() and path.stat().st_size<40_000_000,'DEB file size')
    raw=path.read_bytes(); ctl,payload=deb_archives(raw)
    controls=archive(ctl,scheme,True); require('control' in controls,'missing control')
    fields=check_control(controls['control'].decode(),scheme); files=archive(payload,scheme)
    base=('var/jb/' if scheme=='rootless' else '')+'Library/'
    bundle=base+'PreferenceBundles/IDPrefs.bundle/'
    tweak=base+'MobileSubstrate/DynamicLibraries/IconDance.dylib'
    filt=base+'MobileSubstrate/DynamicLibraries/IconDance.plist'
    entry=base+'PreferenceLoader/Preferences/IDPrefs.plist'
    icons={'icon.png':29,'icon@2x.png':58,'icon@3x.png':87}
    expected={tweak,filt,entry,bundle+'Info.plist',bundle+'Root.plist',bundle+'IDPrefs'}|{bundle+n for n in icons}
    require(set(files)==expected,'exact IconDance payload: missing='+str(sorted(expected-set(files)))+' extra='+str(sorted(set(files)-expected)))
    if 'md5sums' in controls:
        sums={}
        for line in controls['md5sums'].decode().splitlines():
            require(re.fullmatch(r'[0-9a-f]{32}  [^\r\n]+',line) is not None,'md5sums syntax')
            digest,name=line.split('  ',1);require(name not in sums,'duplicate md5');sums[name]=digest
        require(set(sums)==set(files),'complete md5sums')
        require(all(hashlib.md5(files[n]).hexdigest()==sums[n] for n in files),'md5 mismatch')
    check_info(plistlib.loads(files[bundle+'Info.plist']));check_entry(plistlib.loads(files[entry]))
    require(plistlib.loads(files[filt])=={'Filter':{'Bundles':['com.apple.springboard']}},'SpringBoard-only package filter')
    require(plistlib.loads(files[bundle+'Root.plist'])==plistlib.loads((source_root/'prefs/Root.plist').read_bytes()),'Root.plist differs from reviewed source')
    icon_hashes={}
    for name,size in icons.items():
        icon_hashes[name]=check_png(files[bundle+name],size)
        require(files[bundle+name]==(source_root/'prefs'/name).read_bytes(),'bundle artwork differs from generated original')
    reports={}
    native='@loader_path/.jbroot/usr/lib/libroothide.dylib'
    for label,name in [('tweak',tweak),('prefs',bundle+'IDPrefs')]:
        rows=macho(files[name],scheme)
        for row in rows:
            sections=row.pop('_sections');deps=row['dependencies']
            require(not any('sandy' in d.lower() for d in deps),'unexpected libSandy linkage')
            require(not any(d.startswith('/Library/') or '\\' in d or '..' in pathlib.PurePosixPath(d).parts for d in deps),'unsafe/rootful load path')
            if scheme=='roothide': require(native in deps,'native RootHide linkage absent: renamed rootless prohibited')
            else: require('/var/jb/usr/lib' in row['rpaths'],'rootless native rpath absent')
            require(any('/UIKit.framework/UIKit' in d for d in deps),'real UIKit dependency')
            if label=='prefs':
                require(any('/Preferences.framework/Preferences' in d for d in deps),'real Preferences framework')
                require(b'IDPrefsController\0' in sections.get('__objc_classname',b''),'actual IDPrefsController implementation missing')
            else:
                for value in (b'com.penggg.icondance',b'com.penggg.icondance/start',b'com.penggg.icondance/stop'):
                    require(value+b'\0' in sections.get('__cstring',b''),'actual runtime notification/domain missing')
        reports[label]=rows
    if store_icon is not None:
        data=pathlib.Path(store_icon).read_bytes();check_png(data,512)
        require(data==(source_root/'IconDance-icon.png').read_bytes(),'store artwork differs from generated original')
    return {'package':fields['package'],'version':fields['version'],'scheme':scheme,'sha256':hashlib.sha256(raw).hexdigest(),'native':reports,'icons':icon_hashes,'device_tested':False}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('deb');p.add_argument('--scheme',choices=('rootless','roothide'),required=True);p.add_argument('--store-icon');a=p.parse_args()
    try: print(json.dumps(check(a.deb,a.scheme,a.store_icon),ensure_ascii=False,sort_keys=True))
    except (ValueError,OSError,tarfile.TarError,struct.error,UnicodeError) as e: p.exit(2,str(e)+'\n')
