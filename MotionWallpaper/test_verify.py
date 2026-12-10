#!/usr/bin/env python3
"""Synthetic parser and malicious-archive regressions. NOT native build evidence."""
import hashlib, importlib.util, io, pathlib, plistlib, struct, subprocess, sys, tarfile, tempfile, unittest, zlib
from verify_deb import macho, archive, deb_archives, verify_sandy_versions
from verify_source import require, check_control, check_entry, check_info, check_profile, png, LOADS
ROOT=pathlib.Path(__file__).resolve().parent

def thin(sub,minimum=15<<16,dep='/System/Library/PrivateFrameworks/Preferences.framework/Preferences',rpath=None,link_version=0,cmd=0xc):
    if sub==2: sub|=0x80000000
    raw=dep.encode()+b'\0'; length=(24+len(raw)+7)//8*8
    commands=struct.pack('<IIIIII',0x32,24,2,minimum,16<<16,0)
    commands+=struct.pack('<IIIIII',cmd,length,24,0,link_version,link_version)+raw+b'\0'*(length-24-len(raw)); count=2
    if rpath:
        raw=rpath.encode()+b'\0'; length=(12+len(raw)+7)//8*8
        commands+=struct.pack('<III',0x8000001c,length,12)+raw+b'\0'*(length-12-len(raw)); count+=1
    return struct.pack('<IIIIIIII',0xfeedfacf,0x100000c,sub,6,count,len(commands),0,0)+commands

def universal(a=None,b=None):
    a=thin(0) if a is None else a; b=thin(2) if b is None else b; offset=48
    return b'\xca\xfe\xba\xbe'+struct.pack('>I',2)+struct.pack('>IIIII',0x100000c,0,offset,len(a),0)+struct.pack('>IIIII',0x100000c,0x80000002,offset+len(a),len(b),0)+a+b

def tar(entries):
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for name,kind,uid,gid,mode in entries:
            m=tarfile.TarInfo(name); m.uid=uid; m.gid=gid; m.mode=mode
            if kind=='dir': m.type=tarfile.DIRTYPE; t.addfile(m)
            elif kind in ('sym','hard','dev','fifo'):
                m.type={'sym':tarfile.SYMTYPE,'hard':tarfile.LNKTYPE,'dev':tarfile.CHRTYPE,'fifo':tarfile.FIFOTYPE}[kind]; m.linkname='/tmp/escape'; t.addfile(m)
            else: m.size=1; t.addfile(m,io.BytesIO(b'x'))
    return out.getvalue()

class NativeTests(unittest.TestCase):
    def test_positive_structural_only_both_schemes(self):
        for scheme in ('rootless','roothide'): self.assertEqual(len(macho(universal(),scheme)),2)
    def test_wrong_minimum_each_slice(self):
        for i in (0,1):
            with self.subTest(i=i), self.assertRaises(ValueError): macho(universal(**{'a' if i==0 else 'b':thin(0 if i==0 else 2,16<<16)}))
    def test_thin_rejected(self):
        with self.assertRaises(ValueError): macho(thin(0))
    def test_truncated(self):
        with self.assertRaises(ValueError): macho(universal()[:-1])
    def test_fat_overlap(self):
        b=bytearray(universal()); struct.pack_into('>I',b,36,48)
        with self.assertRaises(ValueError): macho(b)
    def test_fat_thin_mismatch(self):
        with self.assertRaises(ValueError): macho(universal(b=thin(0)))
    def test_old_abi_both_schemes(self):
        b=bytearray(universal()); off=struct.unpack_from('>I',b,36)[0]; struct.pack_into('>I',b,32,2); struct.pack_into('<I',b,off+8,2)
        for s in ('rootless','roothide'):
            with self.assertRaisesRegex(ValueError,'new ptrauth ABI'): macho(b,s)
    def test_bad_load_length(self):
        b=bytearray(thin(0)); struct.pack_into('<I',b,36,0)
        with self.assertRaises(ValueError): macho(universal(a=b))
    def test_rootless_not_roothide_runtime(self):
        with self.assertRaises(ValueError): macho(universal(b=thin(2,dep='@loader_path/.jbroot/usr/lib/libroothide.dylib')))
    def test_roothide_not_rootless(self):
        for dep in ('/var/jb/usr/lib/libsubstrate.dylib','@rpath/libroot.dylib','@rpath/libroothide.dylib'):
            with self.subTest(dep=dep), self.assertRaises(ValueError): macho(universal(b=thin(2,dep=dep)),'roothide')
    def test_roothide_var_jb_rpath(self):
        for i in (0,1):
            with self.assertRaises(ValueError): macho(universal(**{'a' if i==0 else 'b':thin(0 if i==0 else 2,rpath='/var/jb/usr/lib')}),'roothide')
    def test_rootless_v2_rpaths(self):
        for p in ('@loader_path/.jbroot/usr/lib','@loader_path/.jbroot/Library/Frameworks'): macho(universal(b=thin(2,rpath=p)))
    def test_sandy_native_versions(self):
        for scheme,dep in LOADS.items(): verify_sandy_versions(universal(thin(0,dep=dep),thin(2,dep=dep)),scheme)
    def test_sandy_invented_version_or_weak(self):
        for extra in ({'link_version':65536},{'cmd':0x80000018}):
            with self.assertRaises(ValueError): verify_sandy_versions(universal(thin(0,dep=LOADS['rootless']),thin(2,dep=LOADS['rootless'],**extra)),'rootless')
    def test_unknown_scheme(self):
        with self.assertRaises(ValueError): macho(universal(),'rootful')

class ArchiveTests(unittest.TestCase):
    def test_valid_root_and_library(self):
        for s,p in (('rootless','var/jb/Library/x'),('roothide','Library/x')):
            self.assertEqual(archive(tar([('.', 'dir',0,0,0o755),(p,'file',0,0,0o644)]),s),{p:b'x'})
    def reject(self,name='var/jb/Library/x',kind='file',uid=0,gid=0,mode=0o644,scheme='rootless'):
        with self.assertRaises(ValueError): archive(tar([(name,kind,uid,gid,mode)]),scheme)
    def test_unsafe_paths(self):
        for n in ('/','/var/jb/Library/x','../escape','var/jb/Library/../x','var//jb/Library/x'): self.reject(n)
    def test_root_file(self): self.reject('.')
    def test_link_device_fifo(self):
        for k in ('sym','hard','dev','fifo'): self.reject(kind=k)
    def test_owner(self):
        self.reject(uid=501); self.reject(gid=501)
    def test_permissions(self):
        for m in (0o777,0o4755,0o600,0o664): self.reject(mode=m)
    def test_scheme_layout(self):
        self.reject('Library/x'); self.reject('var/jb/Library/x',scheme='roothide'); self.reject('rootfs/Library/x',scheme='roothide')
    def test_duplicate(self):
        with self.assertRaises(ValueError): archive(tar([('var/jb/Library/x','file',0,0,0o644)]*2),'rootless')
    def test_duplicate_root_alias(self):
        with self.assertRaises(ValueError): archive(tar([('.','dir',0,0,0o755),('./','dir',0,0,0o755)]),'rootless')
    def test_no_dynamic_jbroot(self): self.reject('var/jb/Library/.jbroot/x')
    def test_no_maintainer_scripts(self):
        with self.assertRaises(ValueError): archive(tar([('postinst','file',0,0,0o755)]),'rootless',True)
    def test_ar_truncation(self):
        for d in (b'',b'!<arch>\n',b'!<arch>\nx'):
            with self.assertRaises(ValueError): deb_archives(d)

class ContractTests(unittest.TestCase):
    def test_source_control_rootless(self): check_control((ROOT/'control').read_text(),'roothide' if 'Architecture: iphoneos-arm64e' in (ROOT/'control').read_text() else 'rootless')
    def test_control_duplicate_case(self):
        with self.assertRaises(ValueError): check_control((ROOT/'control').read_text()+'pAckage: wrong\n')
    def test_control_substring_dependency_not_enough(self):
        with self.assertRaises(ValueError): check_control((ROOT/'control').read_text().replace('preferenceloader','not-preferenceloader'))
    def test_entry_absolute_icon_rejected(self):
        e=plistlib.loads((ROOT/'build-support/resources/Library/PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist').read_bytes()); e['entry']['icon']='/var/jb/Library/x'
        with self.assertRaises(ValueError): check_entry(e)
    def test_profile_write_rejected(self):
        obj={'AllowedProcesses':['SpringBoard'],'Extensions':[{'type':'file','extension_class':'com.apple.app-sandbox.read-write','path':'/'}]}
        with self.assertRaises(ValueError): check_profile(obj,'rootless')
    def test_optimized_guards(self):
        p=subprocess.run([sys.executable,'-O','-c','from verify_source import require; require(False,"guard")'],cwd=ROOT,capture_output=True); self.assertNotEqual(p.returncode,0)
    def test_prepare_roothide_and_idempotence(self):
        import shutil
        with tempfile.TemporaryDirectory() as t:
            p=pathlib.Path(t)/'p'; p.mkdir(); shutil.copy(ROOT/'control',p/'control')
            for d in ('build-support',): shutil.copytree(ROOT/d,p/d,ignore=shutil.ignore_patterns('__pycache__'))
            spec=importlib.util.spec_from_file_location('prep',ROOT/'build-support/prepare_variant.py'); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
            m.prepare(p,'roothide'); before={str(x):x.read_bytes() for x in p.rglob('*') if x.is_file()}; m.prepare(p,'roothide'); self.assertEqual(before,{str(x):x.read_bytes() for x in p.rglob('*') if x.is_file()})
            check_control((p/'control').read_text(),'roothide'); check_profile(plistlib.loads((p/m.PROFILE).read_bytes()),'roothide')
            with self.assertRaises(ValueError): m.prepare(p,'rootless')


# These files contain only load commands/metadata, NOT executable plugin code.
def fixture_binary(sub,scheme,prefs=False,bad_min=False):
    dep='/System/Library/PrivateFrameworks/Preferences.framework/Preferences' if prefs else LOADS[scheme]
    b=bytearray(thin(sub,minimum=(16 if bad_min else 15)<<16,dep=dep,rpath='/var/jb/usr/lib' if scheme=='rootless' and not prefs else None))
    if prefs:
        cls=b'PMPrefsController\0'; oldcount,oldsize=struct.unpack_from('<II',b,16); start=len(b)+152
        seg=struct.pack('<II16sQQQQIIII',0x19,152,b'__TEXT',0,0,0,0,0,0,1,0)
        seg+=struct.pack('<16s16sQQIIIIIIII',b'__objc_classname',b'__TEXT',0,len(cls),start,0,0,0,0,0,0,0)
        struct.pack_into('<II',b,16,oldcount+1,oldsize+152); b.extend(seg+cls)
    return bytes(b)

class CompletePackageTests(unittest.TestCase):
    def fixture(self,t,scheme='rootless',change=None):
        import shutil
        from verify_source import icon_generator
        require(shutil.which('dpkg-deb') is not None,'dpkg-deb required for complete regression coverage')
        require((ROOT/'prefs/generate_icon.py').is_file(),'original icon generator required; never skip package regressions')
        r=pathlib.Path(t)/'root'; (r/'DEBIAN').mkdir(parents=True)
        control=(ROOT/'control').read_text(); control='\n'.join(x for x in control.splitlines() if not x.startswith(('Architecture:','Icon:')))+'\nArchitecture: '+('iphoneos-arm64' if scheme=='rootless' else 'iphoneos-arm64e')+'\nIcon: https://github.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-motionwallpaper-build-6/PengMotionWallpaper-icon.png\n'
        (r/'DEBIAN/control').write_text(control)
        base=r/('var/jb/Library' if scheme=='rootless' else 'Library'); bundle=base/'PreferenceBundles/PengMotionWallpaperPrefs.bundle'; bundle.mkdir(parents=True)
        info={'CFBundleIdentifier':'com.penggg.motionwallpaper.prefs','CFBundleExecutable':'PengMotionWallpaperPrefs','NSPrincipalClass':'PMPrefsController','CFBundleShortVersionString':'0.1.5','CFBundleVersion':'6','MinimumOSVersion':'15.0','CFBundleIconFile':'icon.png','CFBundlePackageType':'BNDL'}
        (bundle/'Info.plist').write_bytes(plistlib.dumps(info)); generator=icon_generator(ROOT)
        for name,size in (('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)): (bundle/name).write_bytes(generator.icon_png(size))
        if (ROOT/'prefs/Resources/Root.plist').is_file():
            shutil.copyfile(ROOT/'prefs/Resources/Root.plist',bundle/'Root.plist'); (bundle/'Root.plist').chmod(0o644)
        (bundle/'PengMotionWallpaperPrefs').write_bytes(universal(fixture_binary(0,scheme,True),fixture_binary(2,scheme,True))); (bundle/'PengMotionWallpaperPrefs').chmod(0o755)
        tweak=base/'MobileSubstrate/DynamicLibraries/PengMotionWallpaper.dylib'; tweak.parent.mkdir(parents=True)
        tweak.write_bytes(universal(fixture_binary(0,scheme),fixture_binary(2,scheme))); tweak.chmod(0o755)
        (tweak.parent/'PengMotionWallpaper.plist').write_bytes(plistlib.dumps({'Filter':{'Bundles':['com.apple.springboard']}}))
        entry=base/'PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist'; entry.parent.mkdir(parents=True)
        shutil.copyfile(ROOT/'build-support/resources/Library/PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist',entry); entry.chmod(0o644)
        profile=base/'libSandy/PengMotionWallpaper_ReadOnly.plist'; profile.parent.mkdir(parents=True)
        profile.write_bytes(plistlib.dumps({'AllowedProcesses':['SpringBoard'],'Extensions':[{'type':'file','extension_class':'com.apple.app-sandbox.read','path':('/rootfs' if scheme=='roothide' else '')+p} for p in ('/var/mobile/Library/Preferences/com.penggg.motionwallpaper.plist','/var/mobile/Library/PengMotionWallpaper')]}))
        store=pathlib.Path(t)/'icon.png'; store.write_bytes(generator.icon_png(512))
        if change: change(r,base,bundle,tweak)
        deb=pathlib.Path(t)/'fixture.deb'; subprocess.run(['dpkg-deb','--root-owner-group','-Zxz','--build',str(r),str(deb)],capture_output=True,check=True)
        return deb,store
    def test_positive_synthetic_archive_both_schemes_not_compile_evidence(self):
        from verify_deb import check
        for scheme in ('rootless','roothide'):
            with tempfile.TemporaryDirectory() as t:
                deb,store=self.fixture(t,scheme); self.assertTrue(check(deb,scheme,store,'peng-motionwallpaper-build-6')['passed'])
    def rejection(self,change,scheme='rootless'):
        from verify_deb import check
        with tempfile.TemporaryDirectory() as t:
            deb,store=self.fixture(t,scheme,change)
            with self.assertRaises(ValueError): check(deb,scheme,store,'peng-motionwallpaper-build-6')
    def test_unexpected_media(self): self.rejection(lambda r,b,p,t:(b/'leaked.mp4').write_bytes(b'private'))
    def test_missing_prefs(self): self.rejection(lambda r,b,p,t:(p/'PengMotionWallpaperPrefs').unlink())
    def test_wrong_icon(self): self.rejection(lambda r,b,p,t:(p/'icon.png').write_bytes(b'not PNG'))
    def test_bad_minimum_one_tweak_slice(self): self.rejection(lambda r,b,p,t:t.write_bytes(universal(fixture_binary(0,'rootless'),fixture_binary(2,'rootless',bad_min=True))))
    def test_rootless_renamed_roothide_not_native(self): self.rejection(lambda r,b,p,t:t.write_bytes(universal(fixture_binary(0,'rootless'),fixture_binary(2,'rootless'))),'roothide')
    def test_incorrect_version(self):
        self.rejection(lambda r,b,p,t:(r/'DEBIAN/control').write_text((r/'DEBIAN/control').read_text().replace('Version: 0.1.5','Version: 0.1.0')))
    def test_wrong_principal(self):
        def change(r,b,p,t):
            f=p/'Info.plist'; d=plistlib.loads(f.read_bytes()); d['NSPrincipalClass']='Wrong'; f.write_bytes(plistlib.dumps(d))
        self.rejection(change)
    def test_extra_empty_dir(self): self.rejection(lambda r,b,p,t:(b/'private-empty').mkdir())

class RepairVersionTests(unittest.TestCase):
    def test_source_and_bundle_version_build_are_current(self):
        from verify_source import VERSION, BUILD, check_shared_version
        self.assertEqual((VERSION,BUILD),('0.1.5','6'))
        check_info(plistlib.loads((ROOT/'prefs/Info.plist').read_bytes()))
        check_shared_version((ROOT/'PMShared.h').read_text())
    def test_stale_bundle_version_and_build_rejected(self):
        current=plistlib.loads((ROOT/'prefs/Info.plist').read_bytes())
        for key,value in (('CFBundleShortVersionString','0.1.0'),('CFBundleVersion','1'),
                          ('CFBundleShortVersionString','0.1.1'),('CFBundleVersion','2'),
                          ('CFBundleShortVersionString','0.1.2'),('CFBundleVersion','3'),
                          ('CFBundleShortVersionString','0.1.3'),('CFBundleVersion','4'),
                          ('CFBundleShortVersionString','0.1.4'),('CFBundleVersion','5')):
            with self.subTest(key=key),self.assertRaises(ValueError):
                check_info(dict(current,**{key:value}))
    def test_stale_or_duplicate_shared_macros_rejected(self):
        from verify_source import check_shared_version
        good='#define PM_VERSION @"0.1.5"\n#define PM_BUILD @"6"\n'
        check_shared_version(good)
        for bad in (good.replace('0.1.5','0.1.0'),good.replace('@"6"','@"1"'),
                    good.replace('0.1.5','0.1.1'),good.replace('@"6"','@"2"'),
                    good.replace('0.1.5','0.1.2'),good.replace('@"6"','@"3"'),
                    good.replace('0.1.5','0.1.3'),good.replace('@"6"','@"4"'),
                    good.replace('0.1.5','0.1.4'),good.replace('@"6"','@"5"'),
                    good+'#define PM_BUILD @"6"\n',good.replace('PM_BUILD','OTHER')):
            with self.subTest(bad=bad),self.assertRaises(ValueError): check_shared_version(bad)

if __name__=='__main__': unittest.main()
