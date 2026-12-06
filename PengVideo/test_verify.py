#!/usr/bin/env python3
"""Synthetic format/parser negative tests; these are NOT real compile/device evidence."""
import pathlib, struct, unittest
from verify_deb import macho
from verify_source import require

def thin(sub, minimum=15<<16, dep='/System/Library/PrivateFrameworks/Preferences.framework/Preferences'):
    if sub == 2: sub |= 0x80000000
    raw=dep.encode()+b'\0'; size=(24+len(raw)+7)//8*8
    commands=struct.pack('<IIIIII',0x32,24,2,minimum,16<<16,0)
    commands+=struct.pack('<IIIIII',0xc,size,24,0,0,0)+raw+b'\0'*(size-24-len(raw))
    return struct.pack('<IIIIIIII',0xfeedfacf,0x100000c,sub,6,2,len(commands),0,0)+commands

def universal(a=None,b=None):
    a=thin(0) if a is None else a; b=thin(2) if b is None else b; offset=48
    return b'\xca\xfe\xba\xbe'+struct.pack('>I',2)+struct.pack('>IIIII',0x100000c,0,offset,len(a),0)+struct.pack('>IIIII',0x100000c,0x80000002,offset+len(a),len(b),0)+a+b

class MachOTests(unittest.TestCase):
    def test_valid_structural_fixture(self):
        rows=macho(universal()); self.assertEqual({r['architecture'] for r in rows},{'arm64','arm64e'})
        self.assertIn('Preferences.framework/Preferences',rows[1]['dependencies'][0])
    def test_wrong_minos_first(self):
        with self.assertRaises(ValueError): macho(universal(a=thin(0,16<<16)))
    def test_wrong_minos_second(self):
        with self.assertRaises(ValueError): macho(universal(b=thin(2,16<<16)))
    def test_thin_not_dual(self):
        with self.assertRaises(ValueError): macho(thin(0))
    def test_arch_mismatch(self):
        with self.assertRaises(ValueError): macho(universal(b=thin(0)))
    def test_truncated_payload(self):
        with self.assertRaises(ValueError): macho(universal()[:-1])
    def test_invalid_command_size(self):
        b=bytearray(thin(0)); struct.pack_into('<I',b,36,0)
        with self.assertRaises(ValueError): macho(universal(a=bytes(b)))
    def test_fat_overlap(self):
        b=bytearray(universal()); struct.pack_into('>I',b,36,48)
        with self.assertRaises(ValueError): macho(bytes(b))
    def test_source_failure_is_not_assert_statement(self):
        with self.assertRaises(ValueError): require(False,'guard remains under python -O')

class ArchiveRejectionTests(unittest.TestCase):
    """Actual dpkg archive negative tests; deliberately no fake successful tweak."""
    def build_and_reject(self, name, version='0.3.0', symlink=False, scheme='rootless'):
        import shutil, subprocess, tempfile
        from verify_deb import check
        if not shutil.which('dpkg-deb'): self.skipTest('requires dpkg-deb')
        with tempfile.TemporaryDirectory() as t:
            root=pathlib.Path(t)/'payload'; (root/'DEBIAN').mkdir(parents=True)
            architecture={'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[scheme]
            (root/'DEBIAN/control').write_text('Package: com.penggg.lockvideo\nVersion: '+version+'\nArchitecture: '+architecture+'\nMaintainer: Test <test@example.invalid>\nDescription: negative fixture, not a build\nDepends: firmware (>= 15.0), mobilesubstrate, preferenceloader\n')
            target=root/name; target.parent.mkdir(parents=True,exist_ok=True)
            if symlink: target.symlink_to('/etc/passwd')
            else: target.write_bytes(b'negative fixture')
            deb=pathlib.Path(t)/'negative.deb'
            subprocess.run(['dpkg-deb','--build',str(root),str(deb)],check=True,capture_output=True)
            expected='payload outside' if scheme=='roothide' and name.startswith('var/jb/') else '.'
            with self.assertRaisesRegex(ValueError,expected): check(deb,scheme=scheme)
    def test_actual_deb_rejects_old_version(self): self.build_and_reject('var/jb/Library/missing',version='0.2.2')
    def test_actual_deb_rejects_rootful_payload(self): self.build_and_reject('Library/forbidden')
    def test_actual_deb_rejects_symlink(self): self.build_and_reject('var/jb/Library/link',symlink=True)
    def test_actual_deb_rejects_missing_binary(self): self.build_and_reject('var/jb/Library/empty')
    def test_roothide_arch_label_cannot_hide_var_jb_payload(self): self.build_and_reject('var/jb/Library/forbidden',scheme='roothide')
    def test_roothide_rejects_missing_binary(self): self.build_and_reject('Library/empty',scheme='roothide')

def with_rpath(data, path):
    raw=path.encode()+b'\0'; size=(12+len(raw)+7)//8*8
    b=bytearray(data); count,total=struct.unpack_from('<II',b,16)
    struct.pack_into('<II',b,16,count+1,total+size)
    return bytes(b)+struct.pack('<III',0x8000001c,size,12)+raw+b'\0'*(size-12-len(raw))

class NativeNegativeTests(unittest.TestCase):
    def test_old_arm64e_abi_rejected_both_schemes(self):
        data=bytearray(universal()); off=struct.unpack_from('>I',data,36)[0]
        struct.pack_into('>I',data,32,2); struct.pack_into('<I',data,off+8,2)
        for scheme in ('rootless','roothide'):
            with self.subTest(scheme=scheme), self.assertRaisesRegex(ValueError,'new ptrauth ABI'):
                macho(bytes(data),scheme)
    def test_roothide_var_jb_rpath_rejected_each_slice(self):
        for which in ('a','b'):
            data=universal(**{which:with_rpath(thin(0 if which=='a' else 2),'/var/jb/usr/lib')})
            with self.subTest(slice=which), self.assertRaisesRegex(ValueError,'RootHide has rootless load path'):
                macho(data,'roothide')
    def test_roothide_var_jb_dependency_rejected(self):
        with self.assertRaisesRegex(ValueError,'rootless load path'):
            macho(universal(b=thin(2,dep='/var/jb/usr/lib/libsubstrate.dylib')),'roothide')
    def test_roothide_ordinary_libroot_rejected(self):
        with self.assertRaisesRegex(ValueError,'ordinary libroot'):
            macho(universal(b=thin(2,dep='@rpath/libroot.dylib')),'roothide')
    def test_roothide_wrong_runtime_path_rejected(self):
        with self.assertRaisesRegex(ValueError,'RootHide library load path'):
            macho(universal(b=thin(2,dep='@rpath/libroothide.dylib')),'roothide')
    def test_rootless_rejects_roothide_runtime(self):
        with self.assertRaisesRegex(ValueError,'rootless links RootHide runtime'):
            macho(universal(b=thin(2,dep='@loader_path/.jbroot/usr/lib/libroothide.dylib')))
    def test_roothide_structural_fixture_only(self):
        rows=macho(universal(b=thin(2,dep='@loader_path/.jbroot/usr/lib/libroothide.dylib')),'roothide')
        self.assertEqual(rows[1]['cpu_subtype_raw'],0x80000002)
    def test_rootless_pinned_theos_v2_rpaths(self):
        for path in ('@loader_path/.jbroot/Library/Frameworks','@loader_path/.jbroot/usr/lib'):
            rows=macho(universal(b=with_rpath(thin(2),path)),'rootless')
            self.assertIn(path,rows[1]['rpaths'])
    def test_rootless_rejects_nonstandard_jbroot_rpaths(self):
        for path in ('@rpath/.jbroot/usr/lib','@loader_path/.jbroot/usr/lib/other','@loader_path/.jbroot/usr/lib/libroothide.dylib'):
            with self.subTest(path=path), self.assertRaisesRegex(ValueError,'unapproved RootHide rpath'):
                macho(universal(b=with_rpath(thin(2),path)),'rootless')
    def test_unknown_scheme_rejected(self):
        with self.assertRaisesRegex(ValueError,'unsupported native scheme'): macho(universal(),'rootful')
    def test_unterminated_load_string_rejected(self):
        data=bytearray(thin(2)); data[80:]=b'x'*(len(data)-80)
        with self.assertRaisesRegex(ValueError,'unterminated dylib name'): macho(universal(b=bytes(data)))

class DisabledControlsTests(unittest.TestCase):
    def items(self):
        import plistlib
        return plistlib.loads(pathlib.Path(__file__).with_name('prefs').joinpath('Resources/Root.plist').read_bytes())['items']
    def test_exactly_three_disabled_and_libraries_retained(self):
        from verify_source import check_disabled_controls, SCENES
        items=self.items(); check_disabled_controls(items)
        self.assertTrue({'show'+s[0].upper()+s[1:]+'Library' for s in SCENES} <= {i.get('action') for i in items})
    def test_enabling_unimplemented_control_rejected(self):
        from verify_source import check_disabled_controls
        items=self.items()
        next(i for i in items if i.get('key')=='notificationClearEnabled')['enabled']=True
        with self.assertRaisesRegex(ValueError,'only notificationClear'): check_disabled_controls(items)
    def test_disabling_other_scene_rejected(self):
        from verify_source import check_disabled_controls
        items=self.items(); next(i for i in items if i.get('key')=='homeEnabled')['enabled']=False
        with self.assertRaisesRegex(ValueError,'only notificationClear'): check_disabled_controls(items)

class MergeRejectionTests(unittest.TestCase):
    def invoke(self, mode):
        import subprocess, sys, tempfile
        with tempfile.TemporaryDirectory() as t:
            root=pathlib.Path(t); left=root/'rootless'; right=root/'roothide'; out=root/'release'
            left.mkdir(); right.mkdir()
            if mode=='missing-rootless': (right/'fixture.deb').write_bytes(b'not a build')
            if mode=='missing-roothide': (left/'fixture.deb').write_bytes(b'not a build')
            if mode=='same-directory': right=left
            cmd=[sys.executable,str(pathlib.Path(__file__).with_name('build-support')/'assemble_release.py'),'--rootless',str(left),'--roothide',str(right),'--output',str(out)]
            result=subprocess.run(cmd,capture_output=True,text=True)
            self.assertNotEqual(result.returncode,0); self.assertFalse(out.exists())
            return result.stderr
    def test_missing_rootless_rejected_before_validation(self):
        self.assertIn('both native schemes require exactly one DEB',self.invoke('missing-rootless'))
    def test_missing_roothide_rejected_before_validation(self):
        self.assertIn('both native schemes require exactly one DEB',self.invoke('missing-roothide'))
    def test_same_artifact_directory_rejected(self):
        self.assertIn('two isolated artifacts required',self.invoke('same-directory'))

if __name__ == '__main__': unittest.main()
