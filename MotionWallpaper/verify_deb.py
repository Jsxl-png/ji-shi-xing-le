#!/usr/bin/env python3
"""Strict non-executing DEB/archive/Mach-O validation. Not a device support claim."""
import argparse, hashlib, io, json, pathlib, plistlib, re, struct, subprocess, tarfile
from verify_source import require, check_control, check_info, check_entry, check_profile, check_icons, check_filter, ROOT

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

def check(deb,scheme='rootless',store_icon=None,expected_tag=None,source_root=ROOT):
    path=pathlib.Path(deb); raw=path.read_bytes(); ctl,payload=deb_archives(raw)
    controls=archive(ctl,scheme,True); require('control' in controls,'missing control')
    fields=check_control(controls['control'].decode(),scheme,expected_tag,True); files=archive(payload,scheme)
    base='var/jb/Library/' if scheme=='rootless' else 'Library/'; bundle=base+'PreferenceBundles/PengMotionWallpaperPrefs.bundle/'
    tweak=base+'MobileSubstrate/DynamicLibraries/PengMotionWallpaper.dylib'
    filt=base+'MobileSubstrate/DynamicLibraries/PengMotionWallpaper.plist'
    entry=base+'PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist'
    profile=base+'libSandy/PengMotionWallpaper_ReadOnly.plist'
    expected={tweak,filt,entry,profile,bundle+'Info.plist',bundle+'PengMotionWallpaperPrefs'}|{bundle+n for n in ('icon.png','icon@2x.png','icon@3x.png')}
    # Programmatic UI needs no Root.plist. If prefs adds it, only exact reviewed source is allowed.
    source_resource=pathlib.Path(source_root)/'prefs/Resources/Root.plist'
    if source_resource.is_file():
        expected.add(bundle+'Root.plist'); require(files.get(bundle+'Root.plist')==source_resource.read_bytes(),'packaged Root.plist source mismatch')
    require(set(files)==expected,'exact payload file allowlist: missing='+str(sorted(expected-set(files)))+' extra='+str(sorted(set(files)-expected)))
    if 'md5sums' in controls:
        sums={}
        for line in controls['md5sums'].decode().splitlines():
            require(re.fullmatch(r'[0-9a-f]{32}  [^\r\n]+',line) is not None,'md5sums syntax')
            digest,name=line.split('  ',1); require(name not in sums,'duplicate md5sum'); sums[name]=digest
        require(set(sums)==set(files),'complete md5sums')
        require(all(hashlib.md5(files[n]).hexdigest()==sums[n] for n in files),'payload md5sum mismatch')
    check_info(plistlib.loads(files[bundle+'Info.plist'])); check_entry(plistlib.loads(files[entry])); check_profile(plistlib.loads(files[profile]),scheme); check_filter(plistlib.loads(files[filt]))
    icons=check_icons({n:files[bundle+n] for n in ('icon.png','icon@2x.png','icon@3x.png')},source_root)
    reports={}
    from verify_source import LOADS, png, icon_generator
    for label,name in (('tweak',tweak),('prefs',bundle+'PengMotionWallpaperPrefs')):
        rows=macho(files[name],scheme)
        for row in rows:
            sections=row.pop('_sections'); deps=row['dependencies']
            require(not any(d.startswith('/Library/') or '\\' in d or '..' in pathlib.PurePosixPath(d).parts for d in deps),'unsafe/rootful load path')
            if label=='tweak': require(LOADS[scheme] in deps,'exact native libSandy dependency')
            require(all(d==LOADS[scheme] for d in deps if d.endswith('/libsandy.dylib')),'cross-scheme libSandy dependency')
            if label=='prefs':
                require(any('/Preferences.framework/Preferences' in d for d in deps),'real Preferences framework dependency')
                classes=set(sections.get('__objc_classname',b'').split(b'\0')); require(b'PMPrefsController' in classes,'prefs class metadata in each slice')
            if label=='tweak' and scheme=='rootless': require('/var/jb/usr/lib' in row['rpaths'],'rootless libsandy rpath')
        reports[label]=rows
    # Demand strong LC_LOAD_DYLIB with official zero compatibility/current versions.
    verify_sandy_versions(files[tweak],scheme)
    store={'verified':False,'reason':'external PNG not provided; URL syntax only'}
    if store_icon is not None:
        data=pathlib.Path(store_icon).read_bytes(); png(data,512); require(data==icon_generator(source_root).icon_png(512),'original 512px store artwork')
        store={'verified':True,'sha256':hashlib.sha256(data).hexdigest()}
    # Retain archive modes and validate executable bit according to exact role.
    directories={''}
    for name in expected:
        directories.update(str(x) for x in pathlib.PurePosixPath(name).parents if str(x)!='.')
    with tarfile.open(fileobj=io.BytesIO(payload),mode='r:*') as tar:
        for m in tar:
            n=m.name.removeprefix('./').rstrip('/')
            if n=='.': n=''
            if m.isdir(): require(n in directories,'unexpected empty directory '+n)
            if m.isfile():
                require(m.mode&0o7777==(0o755 if n in (tweak,bundle+'PengMotionWallpaperPrefs') else 0o644),'payload role permissions '+n)
    return {'passed':True,'version':'0.1.1','build':'2','scheme':scheme,'sha256':hashlib.sha256(raw).hexdigest(),'bytes':len(raw),'files':len(files),'binaries':reports,'icons':icons,'store_icon':store,'device_tested':False}

def verify_sandy_versions(data,scheme):
    from verify_source import LOADS
    wide=data[:4]==b'\xca\xfe\xba\xbf'; stride=32 if wide else 20
    for i in range(2):
        off,size=struct.unpack_from('>QQ' if wide else '>II',data,8+i*stride+8); b=data[off:off+size]; n=struct.unpack_from('<I',b,16)[0]; pos=32; found=0
        for _ in range(n):
            cmd,length=struct.unpack_from('<II',b,pos)
            if cmd in (0xc,0x80000018,0x8000001f,0x20,0x80000023):
                start=struct.unpack_from('<I',b,pos+8)[0]; name=b[pos+start:pos+length].split(b'\0',1)[0].decode()
                if name==LOADS[scheme]:
                    found+=1; require(cmd==0xc,'libSandy must be strongly loaded'); require(struct.unpack_from('<II',b,pos+16)==(0,0),'official libSandy link versions are zero')
            pos+=length
        require(found==1,'exactly one native libSandy load per slice')
def main():
    a=argparse.ArgumentParser(description=__doc__); a.add_argument('deb'); a.add_argument('--scheme',choices=('rootless','roothide'),required=True); a.add_argument('--store-icon'); a.add_argument('--expected-tag'); v=a.parse_args()
    try: print(json.dumps(check(v.deb,v.scheme,v.store_icon,v.expected_tag),ensure_ascii=False,indent=2))
    except Exception as e: a.exit(1,'DEB CHECK FAILED: '+str(e)+'\n')
if __name__=='__main__': main()
