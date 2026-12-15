#!/usr/bin/env python3
"""Host-only tests. No synthetic installer, no signing, no package execution."""
import argparse
import io
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tarfile
import tempfile
import verify_deb027 as v

HASH17 = {'rootless':'a181313cbcc2314ed3782eca6fce39ef034aca67ac91439a45c4d8a6c4c4fd42',
          'roothide':'b65bdd1a45b2aba2b66ea55b27b8715cdf74390fe9106589cf0990cba61c354a'}
rejected = []


def reject(message, fn, *args):
    try:
        fn(*args)
    except AssertionError as error:
        assert message in str(error), (message, str(error))
        rejected.append(message)
        return
    raise RuntimeError('Unexpected acceptance: ' + message)


def tar_fixture(changes):
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode='w:xz', format=tarfile.USTAR_FORMAT, preset=0) as archive:
        for path, typ, mode, uid in [('.', tarfile.DIRTYPE, 0o755, 0)]+changes:
            m = tarfile.TarInfo(path)
            m.mode, m.uid, m.type = mode, uid, typ
            m.size = int(typ == tarfile.REGTYPE)
            archive.addfile(m, io.BytesIO(b'x'))
    return output.getvalue()


def test_host():
    for option in ('-O','-OO'):
        p = subprocess.run([sys.executable, '-B', option, v.BASE/'verify_deb027.py', '--help'], capture_output=True)
        assert p.returncode and b'Validation requires assertions' in p.stderr
    valid = ('./control', tarfile.REGTYPE, 0o644, 0)
    permitted = {'control':0o644}
    assert v.read_tar(tar_fixture([valid]), permitted, 32768) == {'control':b'x'}
    for why, entries in [
        ('unexpected/duplicate path', [valid,valid]), ('missing members', []),
        ('unexpected/duplicate path', [valid,('./postinst',tarfile.REGTYPE,0o644,0)]),
        ('unexpected/duplicate path', [('../control',tarfile.REGTYPE,0o644,0)]),
        ('ownership/mode', [('./control',tarfile.REGTYPE,0o755,0)]),
        ('ownership/mode', [('./control',tarfile.REGTYPE,0o644,1)]),
        ('regular file required', [('./control',tarfile.SYMTYPE,0o644,0)]),
        ('regular file required', [('./control',tarfile.LNKTYPE,0o644,0)])]:
        reject(why, v.read_tar, tar_fixture(entries), permitted, 32768)
    reject('XZ size', v.read_tar, tar_fixture([valid])+b'extra', permitted, 32768)
    reject('XZ size', v.read_tar, tar_fixture([valid]), permitted, 4096)
    manifest = json.loads((v.BASE/'manifest.json').read_bytes())
    assert manifest['ids'] == v.REF and len(set(v.legacy.KEYS+v.REF)) == 40
    generator = v.legacy.icon_module(v.SRC)
    assert dict(generator.SETTINGS_ICONS) == v.ICONS
    for name, size in v.ICONS.items():
        png = generator.icon_png(size)
        assert v.icon_check(png, size, generator) == v.sha(png)
        reject('PNG CRC', v.icon_check, png[:-1]+bytes([png[-1]^1]), size, generator)
    for scheme, other in zip(v.SCHEMES, reversed(v.SCHEMES)):
        with tempfile.TemporaryDirectory() as td:
            src = v.prepare(scheme, Path(td))
            control = (src/'control').read_bytes().rstrip()+b'\nInstalled-Size: 2000\n'
            parsed = v.control_check(control, src, scheme)
            assert ('Icon' in parsed) == (scheme == 'rootless')
            reject('wrong architecture', v.control_check, control, src, other)
            reject('version 0.2.10', v.control_check, control.replace(b'0.2.10',b'0.2.6'), src, scheme)
            reject('duplicate control field', v.control_check, control + b'version: 0.2.10\n', src, scheme)
            reject('control differs', v.control_check, control.replace(b'mobilesubstrate, ',b''), src, scheme)
            reject('control differs', v.control_check, control.replace('40款'.encode(),'23款'.encode()), src, scheme)
            payload = {k:plistlib.dumps(plistlib.loads((src/n).read_bytes()),fmt=plistlib.FMT_BINARY) for k,n in v.PLISTS.items()}
            info = v.info_check(payload, src)
            info['CFBundleVersion'] = '9'
            reject('Info version/build', v.info_check, {**payload, v.BUNDLE+'Info.plist':plistlib.dumps(info)}, src)
            reject('plist differs', v.info_check, {**payload, v.ENTRY:plistlib.dumps({})}, src)
            assert len(v.expected_files(scheme)[1]) == 9
    print('PASS: host contract checks;', len(rejected), 'specific rejections; -O and -OO refused')


def test_release17(folder):
    for scheme, other in zip(v.SCHEMES, reversed(v.SCHEMES)):
        before = len(rejected)
        arch = v.legacy.variant_contract(scheme)['architecture']
        path = folder/f'com.penggg.dynamicswitch_0.2.6_{arch}.deb'
        data = path.read_bytes()
        assert v.sha(data) == HASH17[scheme], 'not the real build #17'
        # Build 17 used the previous dylib basename. Only this hash-pinned
        # historical test can unpack that layout, never the admission gate.
        from unittest.mock import patch
        prefix, files = v.expected_files(scheme)
        old = {key.replace('DynamicLibraries/PengSwitchCore.', 'DynamicLibraries/PengSwitch.'): value for key,value in files.items()}
        with patch.object(v, 'expected_files', return_value=(prefix,old)):
            control, payload = v.unpack(data, scheme)
        assert len(payload) == 9 and v.fields(control)['Version'] == '0.2.6'
        reject('unexpected/duplicate path', v.validate, path, scheme)
        reject('Info version/build', v.info_check, payload, v.SRC)
        reject('unexpected/duplicate path', v.unpack, data, other)
        reject('ar trailer', v.unpack, data+b'x', scheme)
        reject('ar bounds', v.unpack, data[:-1], scheme)
        v.legacy.verify_entry(plistlib.loads(payload[v.ENTRY])['entry'],scheme)
        v.legacy.verify_profile(plistlib.loads(payload[v.PROFILE]),scheme)
        for name,size in v.ICONS.items():
            v.legacy.verify_png(payload[v.BUNDLE+name],size)
        for name in v.BINS:
            name=name.replace('DynamicLibraries/PengSwitchCore.', 'DynamicLibraries/PengSwitch.')
            fat = payload[name]
            meta = v.legacy.fatcheck(fat, Path(name).name, scheme)
            assert meta['architectures'] == ['arm64','arm64e']
            reject('Exact native libSandy',v.legacy.fatcheck,fat,Path(name).name,other)
            for arch_name,(code,info) in v.slices(fat).items():
                reject('missing 027 marker',v.features,code,name==v.PREFS)
                print('PASS: #17',scheme,Path(name).name,arch_name,info['page_hashes'],'; 027 markers rejected')
            reject('missing 027 marker', v.check_binary, fat,Path(name).name,scheme)
            changed = bytearray(fat)
            changed[struct.unpack_from('>I',fat,16)[0]+4096] ^= 1
            reject('code page mismatch', v.slices, bytes(changed))
            changed = bytearray(fat)
            struct.pack_into('>I',changed,32,2)
            reject('unexpected CPU subtype', v.slices,bytes(changed))
        print('PASS: historical package only',scheme, v.sha(data), len(rejected)-before,'specific rejections')


def test_objects(folder):
    objects = json.loads((folder/'objects.json').read_text())
    assert len(objects) == 4
    for arch in v.ARCH.values():
        for unit in ('Tweak.mm','PSPrefs.m'):
            name = f'{unit}.{arch}.o'
            data = (folder/name).read_bytes()
            detail = objects[name]
            assert v.sha(data)==detail['sha256'] and detail['kind']=='MH_OBJECT' and detail['arch']==arch
            prefs = unit == 'PSPrefs.m'
            count = v.features(data, prefs)
            markers = v.legacy.COMMON + (v.legacy.PREF_SELECTORS + v.legacy.PREF_DECORATION_MARKERS if prefs else [])
            for marker in markers:
                assert b'\0'+marker.encode()+b'\0' in data, (unit,marker)
            reject('missing 027 marker',v.features,data.replace(b'ref_pixel',b'ref_empty'),prefs)
            reject('retired theme',v.features,data+b'\0ref_ivory\0',prefs)
            if prefs:
                reject('home label',v.features,data.replace('开关控制台'.encode('utf-16-le'),b'_'*10),prefs)
            print('PASS: object only',name,len(markers),'inherited +',count,'027 markers')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--release17',type=Path)
    parser.add_argument('--objects',type=Path)
    args = parser.parse_args()
    test_host()
    if args.release17:
        test_release17(args.release17)
    if args.objects:
        test_objects(args.objects)
    print('PASS: total reason-checked rejections:',len(rejected),'; no 027 DEB or device tested')
