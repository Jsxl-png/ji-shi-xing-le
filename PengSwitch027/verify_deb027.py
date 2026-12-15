#!/usr/bin/env python3
"""Offline validation for PengSwitch 0.2.8 / 11 build-only artifacts. No package code runs."""
import argparse
import hashlib
import io
import json
import lzma
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile

if not __debug__:
    raise RuntimeError('Validation requires assertions; do not use -O or -OO')
sys.dont_write_bytecode = True
BASE = Path(__file__).resolve().parent
SRC = BASE / 'PengSwitch'
sys.path.insert(0, str(SRC))
# Reuse ONLY the frozen per-slice checks, constants and general resource helpers.
# Neither the old source admission nor old release policy is used here.
import verify_deb as legacy

SCHEMES = ('rootless', 'roothide')
LOCK = '6ed9e5ea127753484d73c64ccb6d3963520aa2f841de29b1c6993f1b9eeb7c12'
REF = ['ref_' + x for x in 'pixel circuit orbit vinyl cat ion lens iris bunny dots onoff yesno square liquid teeth crystal tunnel'.split()]
ARCH = {0: 'arm64', 0x80000002: 'arm64e'}
TW = 'MobileSubstrate/DynamicLibraries/PengSwitchCore'
BUNDLE = 'PreferenceBundles/PengSwitchPrefs.bundle/'
PREFS = BUNDLE + 'PengSwitchPrefs'
BINS = (TW + '.dylib', PREFS)
ENTRY = 'PreferenceLoader/Preferences/PengSwitchPrefs.plist'
PROFILE = 'libSandy/PengSwitch_ReadOnly.plist'
PLISTS = {TW + '.plist': 'PengSwitchCore.plist', BUNDLE + 'Info.plist': 'prefs/Info.plist',
          ENTRY: 'layout/Library/' + ENTRY, PROFILE: 'layout/Library/' + PROFILE}
ICONS = {'icon.png': 29, 'icon@2x.png': 58, 'icon@3x.png': 87}
LIMIT = 24 * 1024 * 1024


def sha(data):
    return hashlib.sha256(data).hexdigest()


def expected_files(scheme):
    prefix = legacy.variant_contract(scheme)['prefix'] + 'Library/'
    files = {prefix + name: 0o755 for name in BINS}
    files.update({prefix + name: 0o644 for name in PLISTS})
    files.update({prefix + BUNDLE + name: 0o644 for name in ICONS})
    return prefix, files


def read_tar(xz, files, limit):
    dec = lzma.LZMADecompressor(format=lzma.FORMAT_XZ, memlimit=128 << 20)
    data = dec.decompress(xz, max_length=limit + 1)
    assert len(data) <= limit and dec.eof and not dec.unused_data, 'XZ size or trailing data'
    expected = dict(files)
    for name in files:
        for p in PurePosixPath(name).parents:
            expected[str(p)] = 0o755
    result = {}
    cursor = 0
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:') as t:
        for m in t:
            key = m.name.removeprefix('./')
            assert key in expected and m.name == ('.' if key == '.' else './' + key), ('unexpected/duplicate path', m.name)
            assert m.offset == cursor and m.offset_data == cursor + 512 and not m.pax_headers, 'extra tar header'
            assert (m.uid, m.gid, m.mode) == (0, 0, expected.pop(key)), ('ownership/mode', key)
            assert not m.linkname and not m.sparse and 0 <= m.size <= limit, 'unexpected tar metadata'
            if key in files:
                assert m.type == tarfile.REGTYPE and m.size > 0, ('regular file required', key)
                result[key] = t.extractfile(m).read()
                assert len(result[key]) == m.size
            else:
                assert m.type == tarfile.DIRTYPE and m.size == 0, ('directory required', key)
            end = m.offset_data + m.size
            cursor = (end + 511) & ~511
            assert not data[end:cursor].strip(b'\0'), 'tar padding'
    assert not expected, ('missing members', sorted(expected))
    assert len(data) % 512 == 0 and len(data) >= cursor + 1024 and not data[cursor:].strip(b'\0'), 'tar end'
    return result


def unpack(raw, scheme):
    assert 4000 < len(raw) <= LIMIT and raw[:8] == b'!<arch>\n', 'DEB size/magic'
    parts = []
    pos = 8
    for key in (b'debian-binary', b'control.tar.xz', b'data.tar.xz'):
        h = raw[pos:pos+60]
        assert len(h) == 60 and h[:16].rstrip() == key and h[-2:] == b'`\n', 'ar header/order'
        assert h[48:58].rstrip().isdigit(), 'ar length'
        n = int(h[48:58])
        pos += 60
        assert pos + n <= len(raw), 'ar bounds'
        parts.append(raw[pos:pos+n])
        pos += n
        if n % 2:
            assert raw[pos:pos+1] == b'\n'
            pos += 1
    assert pos == len(raw) and parts[0] == b'2.0\n', 'ar trailer or version'
    control = read_tar(parts[1], {'control': 0o644}, 128 * 1024)['control']
    prefix, expected = expected_files(scheme)
    payload = read_tar(parts[2], expected, LIMIT)
    return control, {name.removeprefix(prefix): data for name, data in payload.items()}


def fields(data):
    values = {}
    for line in data.decode('utf-8').rstrip('\n').split('\n'):
        key, sep, val = line.partition(':')
        assert sep and re.fullmatch('[a-zA-Z][a-zA-Z0-9-]*', key) and val.strip(), 'control field'
        assert key.lower() not in {k.lower() for k in values}, 'duplicate control field'
        values[key] = val.strip()
    return values


def control_check(control, source, scheme):
    actual = fields(control)
    assert actual.get('Version') == '0.2.8', 'requires package version 0.2.8'
    assert actual.get('Architecture') == legacy.variant_contract(scheme)['architecture'], 'wrong architecture'
    assert re.fullmatch('[1-9][0-9]*', actual.pop('Installed-Size', '')), 'installed size'
    assert actual == fields((source / 'control').read_bytes()), 'control differs from prepared source'
    return actual


def signature_pages(thin, start, length):
    """Validate ldid page digests, not a signer identity, trust chain or device policy."""
    assert start + length == len(thin) and length >= 20, 'signature range'
    sig = thin[start:]
    magic, used, count = struct.unpack_from('>3I', sig)
    assert magic == 0xfade0cc0 and 0 < count <= 32 and 12+8*count <= used <= length, 'signature header'
    assert not sig[used:].strip(b'\0'), 'signature padding'
    entries = {}
    spans = []
    for j in range(count):
        slot, p = struct.unpack_from('>2I', sig, 12+j*8)
        assert slot not in entries and 12+8*count <= p <= used-8, 'signature slot'
        tag, n = struct.unpack_from('>2I', sig, p)
        assert n >= 8 and p+n <= used and all(b <= p or p+n <= a for a,b in spans), 'signature blob'
        spans.append((p,p+n))
        entries[slot] = (tag, sig[p:p+n])
    assert 0 in entries, 'primary CodeDirectory'
    hashes = []
    for slot, (tag, cd) in entries.items():
        if slot != 0 and not 0x1000 <= slot <= 0x1005:
            continue
        assert tag == 0xfade0c02 and len(cd) >= 44, 'CodeDirectory'
        table, ident, special, pages, limit, width, kind, _, shift = struct.unpack_from('>5I4B', cd, 16)
        assert kind in (1, 2) and width == {1:20, 2:32}[kind] and shift in (12, 14), 'hash format'
        stride = 1 << shift
        assert limit == start and pages == (limit + stride-1)//stride, 'code coverage'
        assert 44 <= ident < table-special*width and table+pages*width == len(cd), 'hash table'
        assert b'\0' in cd[ident:table-special*width], 'identifier'
        algorithm = {1:'sha1', 2:'sha256'}[kind]
        for page in range(pages):
            a = page*stride
            digest = hashlib.new(algorithm, thin[a:min(a+stride, limit)]).digest()
            b = table+page*width
            assert cd[b:b+width] == digest, ('code page mismatch', algorithm, page)
        hashes.append(algorithm)
    assert 'sha256' in hashes, 'SHA256 CodeDirectory required'
    return hashes


def slices(data):
    assert struct.unpack_from('>2I', data) == (0xcafebabe, 2), 'two FAT32 slices required'
    result = {}
    end = 48
    for idx in (8, 28):
        cpu, sub, off, size, align = struct.unpack_from('>5I', data, idx)
        assert cpu == 0x100000c and sub in ARCH and ARCH[sub] not in result, 'unexpected CPU subtype'
        assert 12 <= align <= 16 and off % (1 << align) == 0 and end <= off, 'fat alignment'
        assert not data[end:off].strip(b'\0') and size >= 32 and off+size <= len(data), 'fat bounds or padding'
        end = off+size
        thin = data[off:end]
        magic, t_cpu, t_sub, kind, ncmd, total = struct.unpack_from('<6I', thin)
        assert (magic,t_cpu,t_sub,kind) == (0xfeedfacf,cpu,sub,6), 'thin identity or filetype'
        assert 0 < ncmd <= 256 and total <= size-32, 'command table'
        pos = 32
        builds, signatures = [], []
        for _ in range(ncmd):
            cmd, n = struct.unpack_from('<2I', thin, pos)
            assert n >= 8 and not n % 8 and pos+n <= 32+total, 'command size'
            if cmd == 0x32:
                assert n >= 24
                platform, minimum, sdk, tools = struct.unpack_from('<4I', thin, pos+8)
                assert n == 24+8*tools, 'build tools'
                builds.append((platform, minimum, sdk))
            if cmd == 0x1d:
                assert n == 16
                signatures.append(struct.unpack_from('<2I', thin, pos+8))
            pos += n
        assert pos == 32+total and builds == [(2, 15 << 16, 0x100400)], 'device iOS 15.0 / SDK 16.4 required'
        assert len(signatures) == 1 and signatures[0][0] >= pos, 'unique signature required'
        start, length = signatures[0]
        hashes = signature_pages(thin, start, length)
        result[ARCH[sub]] = (thin[:start], {'sdk':'16.4', 'page_hashes':hashes, 'sha256':sha(thin)})
    assert end == len(data), 'fat trailer'
    return result


def features(data, prefs):
    wanted = REF + ['ps.rotate', 'ps.ref.shot.', 'ps.ref.custom-spin', 'ps.ref.loop.',
                    'startReferenceShot', 'cancelReferenceShots', 'updateReferenceLoops',
                    'updateReferenceState:live:idle:rotate:speed:', 'stopReferenceMotion',
                    'beginTrackingWithTouch:withEvent:', 'continueTrackingWithTouch:withEvent:',
                    'endTrackingWithTouch:withEvent:', 'cancelTrackingWithEvent:']
    if prefs:
        wanted += ['PengSwitchLivePreview', 'updatePreviewLayout', 'previewStageHeightConstraint',
                   'queuePreviewRefreshAnimated:', 'previewPreferences']
    wanted += ['PengSwitchCoreDidApply', 'PengSwitchCoreCommit', 'PengSwitchCoreStatus', 'appliedToSwitch:', 'runtimeBuild']
    wanted += ['PengSwitchRuntimeStatus'] if prefs else ['PengSwitchCoreRenderer','PengSwitchCoreDecoration','0.2.8 (11)']
    body = b'\0' + data
    for marker in wanted:
        assert b'\0'+marker.encode()+b'\0' in body, ('missing 027 marker', marker)
    for retired in ('ref_ring', 'ref_bulb', 'ref_ivory', 'ref_lightning'):
        assert b'\0'+retired.encode()+b'\0' not in body, ('retired theme', retired)
    if prefs:
        for label in ('开关控制台', '让每次切换，都合你心意。', '让每一次切换，都有自己的光。'):
            assert label.encode('utf-16-le') + b'\0\0' in data, ('home label', label)
    return len(wanted)


def prepare(scheme, destination):
    def run(script, *args):
        subprocess.run([sys.executable, '-B', str(BASE/script), *args], stdout=sys.stderr, check=True)
    assert sha((BASE/'source-lock027.json').read_bytes()) == LOCK, 'source lock'
    run('verify_source027.py')
    tree = destination.resolve() / scheme
    shutil.copytree(SRC, tree)
    run('PengSwitch/build-support/prepare_variant.py', tree, '--scheme', scheme)
    run('verify_source027.py', '--scheme', scheme, tree)
    run('verify_combined.py', tree)
    return tree


def info_check(payload, source):
    info = plistlib.loads(payload[BUNDLE + 'Info.plist'])
    assert (info['CFBundleShortVersionString'], info['CFBundleVersion']) == ('0.2.8', '11'), 'Info version/build'
    for path, original in PLISTS.items():
        actual = plistlib.loads(payload[path])
        expected = plistlib.loads((source / original).read_bytes())
        assert plistlib.dumps(actual) == plistlib.dumps(expected), ('plist differs from source', path)
    return info


def icon_check(data, size, generator):
    legacy.verify_png(data, size)
    assert data == generator.icon_png(size), ('artwork differs', size)
    return sha(data)


def check_binary(data, name, scheme):
    report = legacy.fatcheck(data, name, scheme)
    detail = {}
    for arch, (code, meta) in slices(data).items():
        meta['027_markers'] = features(code, name == 'PengSwitchPrefs')
        detail[arch] = meta
    report.update(slices=detail, sha256=sha(data))
    return report


def validate(path, scheme, store_icon=None):
    assert scheme in SCHEMES and path.is_file() and not path.is_symlink() and path.stat().st_size <= LIMIT
    raw = path.read_bytes()
    control, payload = unpack(raw, scheme)
    with tempfile.TemporaryDirectory(prefix='verify-027-') as dest:
        source = prepare(scheme, Path(dest))
        actual = control_check(control, source, scheme)
        info = info_check(payload, source)
        legacy.verify_profile(plistlib.loads(payload[PROFILE]), scheme)
        legacy.verify_entry(plistlib.loads(payload[ENTRY])['entry'], scheme)
        generator = legacy.icon_module(source)
        icons = {name: icon_check(payload[BUNDLE+name], size, generator) for name,size in ICONS.items()}
        if store_icon is not None:
            assert store_icon.is_file() and not store_icon.is_symlink() and store_icon.stat().st_size <= 2 << 20
            icons['external_512'] = icon_check(store_icon.read_bytes(), 512, generator)
    binaries = {name:check_binary(payload[name], Path(name).name, scheme) for name in BINS}
    return dict(result='PASS_STATIC_027', scheme=scheme, sha256=sha(raw), size=len(raw),
                version='0.2.8', build=11, control=actual, info=info, icons=icons, theme_count=40,
                payload_files=len(payload), binaries=binaries, source_lock_sha256=LOCK,
                scope='Build-only. Structural, feature and page digest checks; not signer or runtime trust.',
                device_tested=False, released=False)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('deb', type=Path)
    parser.add_argument('--scheme', choices=SCHEMES, required=True)
    parser.add_argument('--store-icon', type=Path, help='external 512 px PNG, not shipped in DEB')
    args = parser.parse_args()
    print(json.dumps(validate(args.deb, args.scheme, args.store_icon), indent=2, ensure_ascii=False))
