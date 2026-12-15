#!/usr/bin/env python3
"""Focused external-class marker regressions; historical 022 != compiled 023.

The production predicate remains exact NUL-delimited byte presence. Only this
historical evidence reader inspects LC_SYMTAB/nlist_64 to establish provenance.
The symbol under test is an independent literal, never copied from deb markers.
"""
import hashlib
import io
import json
import pathlib
import struct
import subprocess
import sys
import tarfile

WORKSPACE = pathlib.Path('/var/minis/workspace')
SOURCE025 = pathlib.Path(__file__).resolve().parent.parent / 'PengSwitch'
sys.path.insert(0, str(SOURCE025))
import verify_deb as deb
import test_switch025_regressions as suite

IMPORTED = b'_OBJC_CLASS_$_PSViewController'
METACLASS = b'_OBJC_METACLASS_$_PSViewController'
BARE = b'PSViewController'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def exact(data, marker):
    return b'\0' + marker + b'\0' in b'\0' + data


def slices(data):
    magic, count = struct.unpack_from('>II', data)
    assert magic in (0xcafebabe, 0xcafebabf) and count == 2
    stride = 20 if magic == 0xcafebabe else 32
    result = []
    for i in range(count):
        entry = 8 + i * stride
        cpu, subtype = struct.unpack_from('>II', data, entry)
        offset, size = struct.unpack_from('>II' if stride == 20 else '>QQ', data, entry + 8)
        assert cpu == 0x100000c and offset + size <= len(data)
        thin = data[offset:offset + size]
        assert struct.unpack_from('<I', thin)[0] == 0xfeedfacf
        result.append((subtype & 0xffffff, thin))
    assert {subtype for subtype, thin in result} == {0, 2}
    return result


def undefined_symbols(thin, wanted):
    """Read nlist_64 evidence only, not a new production verifier/parser."""
    header = struct.unpack_from('<8I', thin)
    pos = 32
    tables = []
    for _ in range(header[4]):
        cmd, size = struct.unpack_from('<II', thin, pos)
        assert size >= 8 and pos + size <= 32 + header[5]
        if cmd == 2:  # LC_SYMTAB
            tables.append(struct.unpack_from('<4I', thin, pos + 8))
        pos += size
    assert len(tables) == 1
    symoff, nsyms, stroff, strsize = tables[0]
    assert symoff + 16 * nsyms <= len(thin) and stroff + strsize <= len(thin)
    strings = thin[stroff:stroff + strsize]
    found = {}
    for i in range(nsyms):
        strx, ntype, sect, desc, value = struct.unpack_from('<IBBHQ', thin, symoff + 16 * i)
        assert strx < len(strings)
        name = strings[strx:].split(b'\0', 1)[0]
        if name in wanted:
            assert ntype == 1 and sect == 0 and value == 0, ('Not N_UNDF | N_EXT', name)
            found[name.decode()] = {'n_type': ntype, 'n_sect': sect, 'n_desc': desc, 'n_value': value}
    assert set(found) == {x.decode() for x in wanted}
    return found


def historical_evidence():
    rows = []
    for scheme, architecture in [('rootless', 'iphoneos-arm64'), ('roothide', 'iphoneos-arm64e')]:
        path = WORKSPACE / 'main-verify-switch022' / f'com.penggg.dynamicswitch_0.2.2_{architecture}.deb'
        control = subprocess.check_output(['dpkg-deb', '-f', str(path)], text=True)
        fields = deb.parse_control(control)
        assert fields['Version'] == '0.2.2' and fields['Architecture'] == architecture
        payload = subprocess.check_output(['dpkg-deb', '--fsys-tarfile', str(path)])
        with tarfile.open(fileobj=io.BytesIO(payload)) as archive:
            members = [m for m in archive.getmembers() if m.name.endswith('/PengSwitchPrefs.bundle/PengSwitchPrefs')]
            assert len(members) == 1 and members[0].isfile()
            binary = archive.extractfile(members[0]).read()
        evidence = []
        for subtype, thin in slices(binary):
            assert exact(thin, IMPORTED) and exact(thin, METACLASS)
            assert not exact(thin, BARE), 'Historical bare-name premise changed'
            for own in (b'PSPrefsController', b'PSPreviewSwitch', b'PSPreviewRenderer'):
                assert exact(thin, own), ('Own class must retain its bare name', own)
            assert exact(thin, b'_libSandy_applyProfile')
            evidence.append({'architecture': 'arm64e' if subtype == 2 else 'arm64',
                             'slice_sha256': sha(thin), 'exact_class_symbol': True,
                             'exact_metaclass_symbol': True, 'bare_class_name': False,
                             'own_class_bare_names': True,
                             'nlist_import_evidence': undefined_symbols(thin, {IMPORTED, METACLASS, b'_libSandy_applyProfile'})})
        rows.append({'scheme': scheme, 'version': fields['Version'], 'path': str(path),
                     'deb_sha256': sha(path.read_bytes()), 'prefs_sha256': sha(binary), 'slices': evidence})
    return rows


def rebuild(parts):
    header = struct.pack('>II', 0xcafebabe, len(parts))
    offset = 8 + 20 * len(parts)
    for subtype, thin in parts:
        header += struct.pack('>5I', 0x100000c, subtype, offset, len(thin), 0)
        offset += len(thin)
    return header + b''.join(thin for subtype, thin in parts)


def replace_import(data, index, replacement):
    parts = slices(data)
    subtype, thin = parts[index]
    needle = b'\0' + IMPORTED + b'\0'
    assert thin.count(needle) == 1
    parts[index] = subtype, thin.replace(needle, b'\0' + replacement + b'\0', 1)
    return rebuild(parts)


def synthetic_tests():
    rows, positives = [], []
    for scheme in ('rootless', 'roothide'):
        original = suite.macho('PengSwitchPrefs', scheme=scheme)
        # Fixtures explicitly encode external symbols, never a bare class name.
        for subtype, thin in slices(original):
            assert exact(thin, IMPORTED) and not exact(thin, BARE)
        deb.fatcheck(original, 'PengSwitchPrefs', scheme)
        positives.append(scheme + '_class_symbol_without_bare')
        with_meta = original
        for index in (0, 1):
            with_meta = replace_import(with_meta, index, IMPORTED + b'\0' + METACLASS)
        deb.fatcheck(with_meta, 'PengSwitchPrefs', scheme)
        positives.append(scheme + '_class_plus_metaclass_without_bare')
        # Each candidate corrupts just one slice; the other keeps the exact import.
        for index, arch in enumerate(('arm64', 'arm64e')):
            cases = {
                'missing_import': b'',
                'bare_only': BARE,
                'wrong_class': b'_OBJC_CLASS_$_PSListController',
                'metaclass_only': METACLASS,
                'prefixed_symbol': b'X' + IMPORTED,
                'suffixed_symbol': IMPORTED + b'Extra',
                'symbol_prefix_only': b'_OBJC_CLASS_$_PSView',
                'symbol_suffix_only': b'OBJC_CLASS_$_PSViewController',
                'bare_and_metaclass_only': BARE + b'\0' + METACLASS,
            }
            for label, replacement in cases.items():
                data = replace_import(original, index, replacement)
                try:
                    deb.fatcheck(data, 'PengSwitchPrefs', scheme)
                except AssertionError as error:
                    assert error.args[0] == ('PengSwitchPrefs', index,
                        'Missing exact per-slice feature/class/selector (not a suffix of another marker)', IMPORTED.decode()), error
                    rows.append({'name': f'{scheme}_{arch}_{label}', 'rejected': True})
                else:
                    raise AssertionError(('Focused negative accepted', scheme, arch, label))
    assert len(rows) == 2 * 2 * 9 and len(positives) == 2 * 2, '2 schemes x 2 slices x 9 independently-invalid import encodings; 2 positive forms per scheme'
    return positives, rows


def main():
    suite.run_source(SOURCE025) # fresh final-source positive before import subset
    historical = historical_evidence()
    if '--historical-only' in sys.argv:
        print(json.dumps({'result': 'PASS', 'historical_022_only': True, 'historical': historical}, indent=2))
        return
    positives, rows = synthetic_tests()
    print(json.dumps({'result': 'PASS', 'verifier_sha256': sha((SOURCE025 / 'verify_deb.py').read_bytes()),
                      'historical': historical, 'historical_slice_count': 4,
                      'synthetic_positive_count': len(positives), 'synthetic_positives': positives,
                      'negative_count': len(rows), 'negative_cases': rows,
                      'production_check': 'Exact NUL-delimited bytes, NOT nlist verification',
                      'compiled_023_tested': False, 'device_tested': False}, indent=2))


if __name__ == '__main__':
    main()
