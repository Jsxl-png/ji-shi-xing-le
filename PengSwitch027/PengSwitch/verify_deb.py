#!/usr/bin/env python3
"""Strict static validation of native rootless/RootHide 0.2.6 debs; no packaged code is run.

Optional --store-icon verifies the separately published 512px release PNG.
The package alone cannot prove that its HTTPS release asset exists remotely.
"""
if not __debug__:
    raise RuntimeError('Validation refuses Python optimization; assertions are mandatory')

import argparse
import hashlib
import io
import json
import pathlib
import plistlib
import re
import struct
import subprocess
import tarfile
import tempfile
from verify_features026 import (DESCRIPTION23 as DESCRIPTION, KEYS23 as KEYS, PREF_SELECTORS, PREF_DECORATION_MARKERS, STORE_ICON_RE, SCHEMES, TRACK_BINARY_MARKERS, VALIDATION_SCOPE,
                                variant_contract, verify_profile, verify_entry, icon_module, verify_png)

# FINAL23 additions are separate from the frozen released TRACK_BINARY_MARKERS.
# Both binaries compile PSRenderer.h; ObjC selectors/NSString literals survive
# optimization, unlike static inline C helper names (never required here).
FLOW_BINARY_MARKERS026 = ['flowSnapshot', 'cancelFlowShot', 'startFlowShotForState:from:to:move:snapshot:',
                          'ps.flow.serial', 'ps.flow.state']
VIDEO_ANIMATION_KEYS026 = [
    'ps.track.video.voidvortex.arc', 'ps.track.video.voidvortex.outline',
    'ps.track.video.voidvortex.energy', 'ps.track.video.voidvortex.core',
    'ps.track.video.suntrail.starDrift', 'ps.track.video.suntrail.starTwinkle',
    'ps.track.video.suntrail.trailTravel', 'ps.track.video.suntrail.trailFade',
    'ps.track.video.suntrail.sheen']
SIMPLE_BINARY_MARKERS026 = [
    'simple.dotline', 'simple.softsquare', 'simple.dualring',
    'clearSimpleThumbForState:', 'updateSimpleThumbForState:run:speed:',
    'ps.simple.dotline.thumb.on.write', 'ps.simple.dotline.thumb.off.ink',
    'ps.simple.dotline.track.on.sweep', 'ps.simple.dotline.track.off.dashes',
    'ps.simple.softsquare.thumb.on.scale', 'ps.simple.softsquare.thumb.off.yaw',
    'ps.simple.softsquare.track.on.jade', 'ps.simple.softsquare.track.off.dash',
    'ps.simple.dualring.thumb.on.nod', 'ps.simple.dualring.thumb.off.orbit',
    'ps.simple.dualring.track.on.rail', 'ps.simple.dualring.track.off.pinch']
RING_BINARY_MARKERS026 = [
    'cancelRingShot', 'syncRingScene', 'finishRingHandoffs',
    'finishInterruptedRingHandoff',  # C1 mixed-part interruption completion.
    'startRingShotForState:morphLarge:fromPath:width:small:',
    'ps.ring.scene', 'ps.ring.large', 'ps.ring.small.left', 'ps.ring.small.right',
    'ps.ring.path', 'ps.ring.width', 'ps.ring.small',
    'ps.ring.serial', 'ps.ring.state', 'ps.ring.done']
TRACK_BINARY_MARKERS026 = (FLOW_BINARY_MARKERS026 + ['video.voidvortex', 'video.suntrailblue'] +
                           VIDEO_ANIMATION_KEYS026 + SIMPLE_BINARY_MARKERS026 + RING_BINARY_MARKERS026)
assert len(KEYS) == 23 and len(set(KEYS)) == 23, 'FINAL23 gate registry required'
assert DESCRIPTION == '可自定义全局开关的动态效果，支持23款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'

ROOT = pathlib.Path(__file__).resolve().parent
import verify_final026 as final026
# Final reviewed art keys are additive, never a replacement for old/new026 sets.
FINAL_AMENDMENT_BINARY_MARKERS026 = ([] if final026.FINAL026_BINDING_SHA256 is None
                                     else final026.binding()['binary_markers'])
PROFILE = 'var/jb/Library/libSandy/PengSwitch_ReadOnly.plist'
COMMON = ['thumbScale', 'thumbScaleOn', 'thumbScaleOff', 'thumbOn', 'thumbOff', 'trackOn', 'trackOff',
          'ps.position', 'ps.fade', 'PengSwitch.Decoration', '_libSandy_applyProfile',
          'presentationLayer', 'setDisableActions:', 'setTimingFunction:', 'animationWithKeyPath:',
          'applyPreferences:on:bounds:rtl:enabled:active:animated:'] + KEYS + TRACK_BINARY_MARKERS + TRACK_BINARY_MARKERS026 + FINAL_AMENDMENT_BINARY_MARKERS026


def parse_control(text):
    fields = {}
    current = None
    for line in text.splitlines():
        if line.startswith((' ', '\t')):
            assert current is not None, 'Orphan control continuation'
            fields[current] += '\n' + line
        elif line:
            key, sep, value = line.partition(':')
            assert sep and key not in fields, ('Invalid/duplicate control field', key)
            fields[key] = value.strip()
            current = key
    return fields


def verify_control(fields, expected_tag=None, scheme='rootless'):
    contract = variant_contract(scheme)
    assert fields['Package'] == 'com.penggg.dynamicswitch'
    assert fields['Version'] == '0.2.6'
    assert fields['Architecture'] == contract['architecture'], ('Native package architecture', scheme)
    assert fields['Author'] == '鹏gg'
    assert fields['Description'] == DESCRIPTION, 'Exact Chinese final23 package description'
    for dependency in ['firmware (>= 15.0)', 'com.opa334.libsandy (>= 1.1.6-4)']:
        assert dependency in fields['Depends'], ('runtime dependency', dependency)
    assert re.fullmatch(STORE_ICON_RE, fields['Icon']), 'Built deb must use versioned HTTPS release-asset Icon'
    if expected_tag is not None:
        assert re.fullmatch(r'peng-switch-build-[1-9][0-9]*', expected_tag), 'Invalid expected release tag'
        assert fields['Icon'].split('/')[-2] == expected_tag, 'Store Icon release tag mismatch'


def fatcheck(data, name, scheme='rootless'):
    """Validate both complete native slices; never infer scheme from strings/arch."""
    contract = variant_contract(scheme)
    assert len(data) >= 8
    magic, count = struct.unpack_from('>II', data)
    assert magic in (0xcafebabe, 0xcafebabf), ('Universal Mach-O required', name)
    assert count == 2, ('Exactly arm64 plus arm64e required', name, count)
    stride = 20 if magic == 0xcafebabe else 32
    assert 8 + count * stride <= len(data)
    slices = []
    arches = []
    load_reports = []
    for i in range(count):
        entry = 8 + i * stride
        cpu, subtype = struct.unpack_from('>II', data, entry)
        off, size = struct.unpack_from('>II' if stride == 20 else '>QQ', data, entry + 8)
        assert off >= 8 + count * stride and size >= 32 and off + size <= len(data), 'Fat slice bounds'
        assert all(off + size <= a or off >= b for a, b in slices), 'Overlapping fat slices'
        slices.append((off, off + size))
        arch = (cpu, subtype & 0xffffff)
        arches.append(arch)
        thin = data[off:off + size]
        header = struct.unpack_from('<8I', thin)
        assert header[0] == 0xfeedfacf, '64-bit little-endian Mach-O required'
        assert (header[1], header[2] & 0xffffff) == arch, 'Fat/thin CPU mismatch'
        assert header[3] in (6, 8), 'Expected dylib or bundle'
        ncmds, sizeofcmds = header[4:6]
        assert ncmds and 32 + sizeofcmds <= size, 'Load command bounds'
        pos = 32
        targets = []
        dependencies = []
        all_dependencies = []
        dependency_versions = []
        rpaths = []
        for _ in range(ncmds):
            assert pos + 8 <= 32 + sizeofcmds
            cmd, cmdsize = struct.unpack_from('<II', thin, pos)
            assert cmdsize >= 8 and cmdsize % 4 == 0 and pos + cmdsize <= 32 + sizeofcmds, 'Malformed load command'
            if cmd == 0x32:
                assert cmdsize >= 24
                platform, minos = struct.unpack_from('<II', thin, pos + 8)
                assert platform == 2, 'Not device iPhoneOS'
                targets.append(minos)
            elif cmd == 0x25:
                assert cmdsize >= 16
                targets.append(struct.unpack_from('<I', thin, pos + 8)[0])
            if cmd in (0xc, 0x80000018, 0x8000001f, 0x20, 0x80000023, 0x8000001c):
                is_rpath = cmd == 0x8000001c
                assert cmdsize >= (12 if is_rpath else 24)
                start = struct.unpack_from('<I', thin, pos + 8)[0]
                assert (12 if is_rpath else 24) <= start < cmdsize
                value = thin[pos + start:pos + cmdsize]
                assert b'\0' in value, 'Unterminated load command string'
                value = value.split(b'\0', 1)[0].decode()
                if is_rpath:
                    rpaths.append(value)
                else:
                    timestamp, current_version, compatibility_version = struct.unpack_from('<III', thin, pos + 12)
                    dependency_versions.append({'name': value, 'timestamp': timestamp,
                                                'current_version': current_version,
                                                'compatibility_version': compatibility_version,
                                                'command': cmd})
                    all_dependencies.append(value)
                    if cmd == 0xc:
                        dependencies.append(value)
            pos += cmdsize
        assert pos == 32 + sizeofcmds, 'Load command size mismatch'
        assert targets and all(x == 15 << 16 for x in targets), (name, i, 'iOS15.0 deployment target', targets)
        assert contract['sandy_load'] in dependencies, (name, i, scheme, 'Exact native libSandy LC_LOAD_DYLIB required', dependencies)
        sandy_commands = [x for x in dependency_versions if x['name'] == contract['sandy_load']]
        assert sandy_commands and all(x['compatibility_version'] == 0 and x['current_version'] == 0 for x in sandy_commands), 'Official libSandy runtime has zero link versions; never invent a 1.0 requirement'
        load_reports.append({'slice': i, 'cpu_subtype': arch[1], 'dependencies': dependency_versions, 'rpaths': rpaths})
        assert all(x == contract['sandy_load'] for x in all_dependencies if x.endswith('/libsandy.dylib')), 'No cross-scheme libSandy load commands'
        if scheme == 'rootless':
            assert '/var/jb/usr/lib' in rpaths, (name, i, 'rootless libSandy rpath')
        else:
            assert not any('/var/jb' in x for x in all_dependencies + rpaths), 'RootHide must not use hardcoded ordinary-rootless load paths/rpaths'
            assert all(x == '@loader_path/.jbroot/usr/lib/libroothide.dylib' for x in all_dependencies if x.endswith('/libroothide.dylib')), 'Native libroothide dependency required when present'
            assert not any(x.endswith('/libroot.dylib') for x in all_dependencies), 'RootHide must not substitute ordinary libroot'
        # Preferences owns this superclass: require its linker symbol, not a local
        # ObjC class-name string. This is byte presence, not nlist import validation.
        markers = COMMON + (PREF_SELECTORS + PREF_DECORATION_MARKERS + ['PSPrefsController', 'PSPreviewSwitch', 'PSPreviewRenderer', '_OBJC_CLASS_$_PSViewController',
                    'beginTrackingWithTouch:withEvent:', 'endTrackingWithTouch:withEvent:', 'cancelTrackingWithEvent:']
                    if name == 'PengSwitchPrefs' else [('PengSwitchCoreRenderer' if name == 'PengSwitchCore.dylib' else 'PSRuntimeRenderer'), 'nativeValueChanged:', 'scheduleRefresh'])
        for marker in markers:
            assert b'\0' + marker.encode() + b'\0' in b'\0' + thin, (name, i, 'Missing exact per-slice feature/class/selector (not a suffix of another marker)', marker)
        assert b'PSCardController\0' not in thin, 'Obsolete secondary controller'
    assert set(arches) == {(0x100000c, 0), (0x100000c, 2)}, (name, arches)
    return {'architectures': ['arm64', 'arm64e'], 'minimum_ios': '15.0', 'per_slice_markers': True, 'scheme': scheme, 'load_commands': load_reports}


def archive_members(data, scheme='rootless'):
    """Reject unsafe/extra payloads BEFORE asking dpkg-deb to extract anything."""
    contract = variant_contract(scheme)
    profile_path = contract['prefix'] + 'Library/libSandy/PengSwitch_ReadOnly.plist'
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        members = archive.getmembers()
    names = set()
    for member in members:
        name = member.name
        # tarfile strips directory slashes; an absolute '/' becomes an empty
        # name. Real dpkg roots are '.', never an empty parsed member name.
        assert name, ('Empty/absolute-root payload path', member.name)
        while name.startswith('./'):
            name = name[2:]
        assert not name.startswith('/'), ('Absolute payload path', member.name)
        name = name.rstrip('/')
        # dpkg-deb emits a normal directory entry named '.' for the archive root.
        # Accept its canonical empty-root spelling ONLY as a directory; files,
        # links/devices and duplicate root aliases must still fail below.
        if name in ('', '.'):
            assert member.isdir(), ('Archive root must be a directory', member.name)
            name = ''
        assert not name.startswith('/') and '..' not in pathlib.PurePosixPath(name).parts, ('Unsafe payload path', member.name)
        assert name not in names, ('Duplicate payload path', name)
        names.add(name)
        assert member.isdir() or member.isfile(), ('No symlink/hardlink/device payload', name)
        assert '.jbroot' not in pathlib.PurePosixPath(name).parts, 'Never package dynamic .jbroot links/files/directories'
        if scheme == 'rootless':
            assert name in ('', 'var', 'var/jb') or name.startswith('var/jb/'), ('Non-rootless payload', name)
            assert member.isdir() or name.startswith('var/jb/'), ('Non-rootless file', name)
        else:
            assert name in ('', 'Library') or name.startswith('Library/'), ('RootHide uses logical Library payload only; no var/jb/rootfs/rootful extras', name)
            assert member.isdir() or name.startswith('Library/'), ('Invalid RootHide file root', name)
        assert not name.endswith(('.tbd', '/libsandy.dylib')), 'Never bundle replacement libSandy runtime/interface'
        assert pathlib.PurePosixPath(name).name not in {'sandyd', 'sandyd_global.plist', 'SandyProxy.dylib', 'SandyProxy.plist'}, 'Never bundle libSandy services/proxy'
        assert pathlib.PurePosixPath(name).name != 'PengSwitch-icon.png', 'Store PNG belongs outside deb'
    profile = [m for m in members if m.name.removeprefix('./').rstrip('/') == profile_path]
    assert len(profile) == 1 and profile[0].isfile(), 'Regular read-only libSandy profile required'
    member = profile[0]
    assert (member.uid, member.gid, member.mode & 0o7777) == (0, 0, 0o644), ('Profile requires 0:0 0644', member.uid, member.gid, oct(member.mode))
    return len(members)


def verify_package(path, source_root=ROOT, store_icon=None, expected_tag=None, scheme='rootless'):
    final026.verify(source_root, scheme)
    contract = variant_contract(scheme)
    path = pathlib.Path(path).resolve()
    assert path.is_file() and path.stat().st_size > 4000, 'Missing/truncated deb'
    control = subprocess.check_output(['dpkg-deb', '-f', str(path)], text=True)
    fields = parse_control(control)
    verify_control(fields, expected_tag, scheme)
    payload = subprocess.check_output(['dpkg-deb', '--fsys-tarfile', str(path)])
    member_count = archive_members(payload, scheme)
    # Generate reference bytes from trusted SOURCE, never extracted package Python.
    generator = icon_module(source_root)
    expected_icons = {name: generator.icon_png(size) for name, size in generator.SETTINGS_ICONS}
    with tempfile.TemporaryDirectory() as temporary:
        subprocess.run(['dpkg-deb', '-x', str(path), temporary], check=True)
        root = pathlib.Path(temporary)
        jb = root / contract['prefix']
        tweak = jb / 'Library/MobileSubstrate/DynamicLibraries/PengSwitch.dylib'
        bundle = jb / 'Library/PreferenceBundles/PengSwitchPrefs.bundle'
        binaries = {tweak.name: fatcheck(tweak.read_bytes(), tweak.name, scheme),
                    'PengSwitchPrefs': fatcheck((bundle / 'PengSwitchPrefs').read_bytes(), 'PengSwitchPrefs', scheme)}
        info = plistlib.loads((bundle / 'Info.plist').read_bytes())
        for key, value in {'NSPrincipalClass': 'PSPrefsController', 'CFBundleExecutable': 'PengSwitchPrefs',
                           'CFBundleShortVersionString': '0.2.6', 'CFBundleVersion': '9',
                           'MinimumOSVersion': '15.0', 'CFBundleIconFile': 'icon.png'}.items():
            assert info[key] == value, (key, info.get(key))
        icons = {}
        for name, size in generator.SETTINGS_ICONS:
            data = (bundle / name).read_bytes()
            verify_png(data, size)
            assert data == expected_icons[name], ('Settings icon must match original purple-toggle-v1 bytes', name)
            icons[name] = hashlib.sha256(data).hexdigest()
        assert not (bundle / 'Root.plist').exists(), 'Unused secondary menu must not ship'
        filt = plistlib.loads((tweak.parent / 'PengSwitch.plist').read_bytes())
        assert filt['Filter']['Bundles'] == ['com.apple.UIKit']
        entry = plistlib.loads((jb / 'Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist').read_bytes())['entry']
        verify_entry(entry, scheme)
        resolved_icon = bundle / entry['icon'] if scheme == 'roothide' else root / entry['icon'].lstrip('/')
        assert resolved_icon.is_file(), 'Scheme-specific Settings icon must resolve within deb'
        profile = plistlib.loads((jb / 'Library/libSandy/PengSwitch_ReadOnly.plist').read_bytes())
        verify_profile(profile, scheme)
    store_result = {'verified': False, 'reason': 'External release PNG not supplied; URL syntax only, no network request'}
    if store_icon is not None:
        image = pathlib.Path(store_icon).read_bytes()
        verify_png(image, 512)
        assert image == generator.icon_png(512), 'Store asset must use same original purple-toggle-v1 artwork'
        store_result = {'verified': True, 'size': 512, 'sha256': hashlib.sha256(image).hexdigest()}
    return {'result': 'PASS', 'scheme': scheme, 'version': '0.2.6', 'scope': VALIDATION_SCOPE, 'theme_count': len(KEYS), 'bytes': path.stat().st_size,
            'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'binaries': binaries,
            'icons': icons, 'store_icon': store_result, 'payload_members': member_count,
            'info': info, 'control': control, 'static_only': True, 'device_tested': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('deb')
    parser.add_argument('--scheme', choices=SCHEMES, default='rootless', help='Native package scheme; never auto-inferred')
    parser.add_argument('--store-icon', help='Separate downloaded/generated 512px release PNG')
    parser.add_argument('--expected-tag', help='Exact peng-switch-build-<positive integer> release tag')
    args = parser.parse_args()
    print(json.dumps(verify_package(args.deb, store_icon=args.store_icon, expected_tag=args.expected_tag, scheme=args.scheme), ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
