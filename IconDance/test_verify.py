#!/usr/bin/env python3
"""IconDance-specific offline safety regressions. Synthetic binaries test rejection;
they are NOT build artifacts and are never published or called real compilation."""
import copy,importlib.util,io,json,pathlib,plistlib,struct,sys,tarfile,tempfile,unittest
from unittest.mock import patch
from verify_source import ROOT,check_control,check_info,check_entry,check_png
from verify_deb import macho,archive,deb_archives
sys.path.insert(0,str(ROOT/'build-support'))
from prepare_variant import prepare
from prepare_entry import entry
from source_preflight import inventory
import publish_release as publisher

def cmd(kind,data):
    size=(len(data)+8+7)//8*8
    return struct.pack('<II',kind,size)+data+b'\0'*(size-8-len(data))
def fixture_macho(subtypes=(0,0x80000002),minimum=15<<16):
    parts=[]
    for subtype in subtypes:
        load=cmd(0x32,struct.pack('<IIII',2,minimum,0x100500,0))
        parts.append(struct.pack('<IIIIIIII',0xfeedfacf,0x100000c,subtype,6,1,len(load),0,0)+load)
    head=bytearray(struct.pack('>II',0xcafebabe,2));offset=48
    for subtype,part in zip(subtypes,parts):
        head+=struct.pack('>IIIII',0x100000c,subtype,offset,len(part),0);offset+=len(part)
    return bytes(head)+b''.join(parts)
def fixture_tar(entries):
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w:gz',format=tarfile.USTAR_FORMAT) as t:
        for name,kind,mode in entries:
            m=tarfile.TarInfo(name);m.uid=m.gid=0;m.mode=mode;m.type=kind
            if kind==tarfile.REGTYPE:m.size=1;t.addfile(m,io.BytesIO(b'x'))
            else:t.addfile(m)
    return out.getvalue()
class MachOSafety(unittest.TestCase):
    def test_two_exact_architectures(self):
        rows=macho(fixture_macho());self.assertEqual([x['cpu_subtype_raw'] for x in rows],[0,0x80000002])
    def test_reject_old_abi(self):
        with self.assertRaises(ValueError):macho(fixture_macho((0,2)))
    def test_reject_minimum_drift(self):
        for minimum in [14<<16,16<<16]:
            with self.subTest(minimum=minimum),self.assertRaises(ValueError):macho(fixture_macho(minimum=minimum))
    def test_reject_missing_arm64e(self):
        with self.assertRaises(ValueError):macho(fixture_macho((0,0)))
    def test_reject_thin(self):
        with self.assertRaises(ValueError):macho(fixture_macho()[48:])
    def test_reject_overlap(self):
        b=bytearray(fixture_macho());struct.pack_into('>I',b,36,48)
        with self.assertRaises(ValueError):macho(bytes(b))
    def test_reject_fat_header_mismatch(self):
        b=bytearray(fixture_macho());struct.pack_into('<I',b,56,2)
        with self.assertRaises(ValueError):macho(bytes(b))
    def test_reject_truncated(self):
        for n in [0,7,47,49,90]:
            with self.subTest(n=n),self.assertRaises(ValueError):macho(fixture_macho()[:n])
class ArchiveSafety(unittest.TestCase):
    def test_directory_root_and_native_paths(self):
        for scheme,name in [('rootless','./var/jb/Library/x'),('roothide','./Library/x')]:
            self.assertEqual(archive(fixture_tar([('.',tarfile.DIRTYPE,0o755),(name,tarfile.REGTYPE,0o644)]),scheme)[name[2:]],b'x')
    def test_unsafe_paths(self):
        for name in ['/Library/x','../x','Library/../x','Library//x','var/jb/Library/x','Library/.jbroot/x']:
            with self.subTest(name=name),self.assertRaises(ValueError):archive(fixture_tar([(name,tarfile.REGTYPE,0o644)]),'roothide')
    def test_links_devices_fifo(self):
        for kind in [tarfile.SYMTYPE,tarfile.LNKTYPE,tarfile.FIFOTYPE,tarfile.CHRTYPE]:
            with self.subTest(kind=kind),self.assertRaises(ValueError):archive(fixture_tar([('Library/x',kind,0o644)]),'roothide')
    def test_permissions(self):
        for mode in [0o777,0o4755,0o600]:
            with self.subTest(mode=mode),self.assertRaises(ValueError):archive(fixture_tar([('Library/x',tarfile.REGTYPE,mode)]),'roothide')
    def test_duplicate_alias(self):
        with self.assertRaises(ValueError):archive(fixture_tar([('Library/x',tarfile.REGTYPE,0o644),('./Library/x',tarfile.REGTYPE,0o644)]),'roothide')
    def test_root_must_directory(self):
        with self.assertRaises(ValueError):archive(fixture_tar([('.',tarfile.REGTYPE,0o644)]),'rootless')
    def test_no_maintainer_scripts(self):
        with self.assertRaises(ValueError):archive(fixture_tar([('postinst',tarfile.REGTYPE,0o755)]),'rootless',True)
    def test_bad_ar(self):
        for raw in [b'',b'!<arch>\n'+b' '*60]:
            with self.subTest(raw=raw),self.assertRaises(ValueError):deb_archives(raw)
class Metadata(unittest.TestCase):
    def test_rootless_control(self):self.assertEqual(check_control((ROOT/'control').read_text(),'rootless')['version'],'0.1.0-1')
    def test_wrong_dependency_and_identity(self):
        text=(ROOT/'control').read_text()
        for old,new in [('com.penggg.icondance','com.penggg.other'),('0.1.0-1','0.1.0'),('preferenceloader','preferenceloader, com.opa334.libsandy')]:
            with self.subTest(new=new),self.assertRaises(ValueError):check_control(text.replace(old,new),'rootless')
    def test_duplicate_control(self):
        with self.assertRaises(ValueError):check_control((ROOT/'control').read_text()+'Package: evil\n','rootless')
    def test_info_actual_controller(self):
        p=plistlib.loads((ROOT/'prefs/Info.plist').read_bytes());check_info(p);p['NSPrincipalClass']='Wrong'
        with self.assertRaises(ValueError):check_info(p)
    def test_stage_entry_relative(self):
        p=entry();check_entry(p);self.assertEqual(p['entry']['icon'],'icon.png')
        p['entry']['icon']='/var/jb/Library/PreferenceBundles/IDPrefs.bundle/icon.png'
        with self.assertRaises(ValueError):check_entry(p)
    def test_native_metadata_not_conversion(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/'control';p.write_text((ROOT/'control').read_text());r=prepare(d,'roothide');self.assertFalse(r['binary_conversion']);check_control(p.read_text(),'roothide')
            with self.assertRaises(ValueError):prepare(d,'rootless')
    def test_invalid_scheme_before_mutation(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/'control';p.write_text((ROOT/'control').read_text());before=p.read_bytes()
            with self.assertRaises(ValueError):prepare(d,'rootful')
            self.assertEqual(p.read_bytes(),before)
class PublicationSafety(unittest.TestCase):
    def test_wrong_repository_no_remote_calls(self):
        with patch.object(publisher,'gh') as network:
            with self.assertRaises(ValueError):publisher.publish('none','tag','a'*40,'other/repo','none','b'*64)
            network.assert_not_called()
    def test_exact_asset_names_and_ids(self):
        expected={'assets':{'a':{'bytes':4}}};valid=[{'id':1,'name':'a','state':'uploaded','size':4}]
        self.assertEqual(publisher.asset_ids(valid,['a'],expected),{'a':1})
        for field,value in [('size',5),('state','new'),('id',0),('name','b')]:
            bad=copy.deepcopy(valid);bad[0][field]=value
            with self.subTest(field=field),self.assertRaises(ValueError):publisher.asset_ids(bad,['a'],expected)
    def test_workflow_default_no_publish(self):
        text=(ROOT.parent/'.github/workflows/icon-dance.yml').read_text()
        self.assertIn('default: false',text);self.assertIn("github.event_name == 'workflow_dispatch'",text);self.assertIn('AUTHORIZED_SOURCE_SHA',text)
        self.assertNotIn('[icon-dance-reviewed-release]',text)
    def test_preflight_no_private_upload(self):
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d);(root/'IconDance').mkdir();w=root/'.github/workflows';w.mkdir(parents=True);(w/'icon-dance.yml').write_text('name: test\n');(root/'IconDance/Makefile').write_text('test\n')
            a=inventory(root);self.assertFalse(a['sealed']);self.assertFalse(a['uploaded']);self.assertEqual(a['source_sha256'],inventory(root)['source_sha256'])
            (root/'IconDance/private.mp4').write_bytes(b'video')
            with self.assertRaises(ValueError):inventory(root)
    def test_preflight_symlink(self):
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d);(root/'IconDance').mkdir();(root/'IconDance/a.py').symlink_to('/etc/passwd')
            with self.assertRaises(ValueError):inventory(root)
class ArtworkSafety(unittest.TestCase):
    def test_original_generated_bundle_sizes(self):
        from prefs.generate_icon import png_bytes
        for size in [29,58,87,512]:
            data=png_bytes(size,bytes([0,0,0,255])*(size*size));check_png(data,size)
            with self.assertRaises(ValueError):check_png(data,size+1)
    def test_corrupt_crc_and_truncation(self):
        from prefs.generate_icon import png_bytes
        data=png_bytes(29,bytes([0,0,0,255])*(29*29))
        for bad in [data[:-1],data+b'private metadata',data[:30]+bytes([data[30]^1])+data[31:]]:
            with self.assertRaises(ValueError):check_png(bad,29)
    def test_generated_paths_do_not_change_source_manifest(self):
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d);(root/'IconDance/prefs').mkdir(parents=True);w=root/'.github/workflows';w.mkdir(parents=True);(w/'icon-dance.yml').write_text('name: test\n');(root/'IconDance/Makefile').write_text('test\n')
            before=inventory(root)['source_sha256']
            for name in ['prefs/icon.png','prefs/icon@2x.png','prefs/icon@3x.png','IconDance-icon.png']:(root/'IconDance'/name).write_bytes(b'generated')
            self.assertEqual(inventory(root)['source_sha256'],before)
            (root/'IconDance/prefs/private.png').write_bytes(b'private')
            with self.assertRaises(ValueError):inventory(root)
    def test_bad_download_identity_has_no_network(self):
        import verify_download
        with patch.object(verify_download,'fetch') as network:
            with self.assertRaises(ValueError):verify_download.download('unused','short','a'*64)
            network.assert_not_called()
if __name__=='__main__':unittest.main(verbosity=2)
