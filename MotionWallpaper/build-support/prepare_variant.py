#!/usr/bin/env python3
"""Prepare an isolated PengMotionWallpaper source copy for a native Theos package build.

This changes metadata/profile paths only, never binaries or runtime user paths.
Run verify_source.py AFTER this helper, then build with the reported scheme.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import tempfile
from xml.parsers.expat import ExpatError

PACKAGE = 'com.penggg.motionwallpaper'
PROFILE = 'build-support/resources/Library/libSandy/PengMotionWallpaper_ReadOnly.plist'
ENTRY = 'build-support/resources/Library/PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist'
REAL_PATHS = (
    '/var/mobile/Library/Preferences/com.penggg.motionwallpaper.plist',
    '/var/mobile/Library/PengMotionWallpaper',
)
ROOTFS_PATHS = tuple('/rootfs' + path for path in REAL_PATHS)
ENTRY_ICON = 'icon.png'
CONTROL_ICON = 'file:///var/jb/Library/PreferenceBundles/PengMotionWallpaperPrefs.bundle/icon.png'
ARCHITECTURES = {'rootless': 'iphoneos-arm64', 'roothide': 'iphoneos-arm64e'}
INTERFACES = {'rootless': 'build-support/libsandy.tbd',
              'roothide': 'build-support/libsandy-roothide.tbd'}
INSTALL_NAMES = {'rootless': '@rpath/libsandy.dylib',
                 'roothide': '@loader_path/.jbroot/usr/lib/libsandy.dylib'}


def checked_file(root, relative):
    path = root
    for component in Path(relative).parts:
        path = path / component
        if path.is_symlink():
            raise ValueError(f'Symlink not permitted in preparation input: {relative}')
    if not stat.S_ISREG(path.stat().st_mode):
        raise ValueError(f'Expected a regular source file: {relative}')
    return path


def read_control(text):
    lines, fields = text.splitlines(), {}
    ended = False
    previous = None
    for index, line in enumerate(lines):
        if not line:
            ended = True
            continue
        if ended:
            raise ValueError('Expected exactly one control paragraph')
        if line[0].isspace():
            if previous is None:
                raise ValueError('Unexpected control continuation')
            if previous in ('package', 'architecture', 'icon'):
                raise ValueError('Unexpected multiline control identity/icon')
            continue
        match = re.fullmatch(r'([A-Za-z0-9][A-Za-z0-9-]*):[ \t]*(.*)', line)
        if not match:
            raise ValueError('Malformed control field')
        key, value = match.group(1).lower(), match.group(2)
        if key in fields:
            raise ValueError(f'Duplicate control field: {key}')
        fields[key] = (index, value)
        previous = key
    if fields.get('package', (None, None))[1] != PACKAGE:
        raise ValueError('Unexpected package identity')
    return lines, fields


def profile_paths(profile):
    if not isinstance(profile, dict) or set(profile) != {'AllowedProcesses', 'Extensions'}:
        raise ValueError('Unexpected libSandy profile keys')
    if profile['AllowedProcesses'] != ['SpringBoard']:
        raise ValueError('Expected only AllowedProcesses=[SpringBoard]')
    extensions = profile['Extensions']
    if not isinstance(extensions, list) or len(extensions) != 2:
        raise ValueError('Expected exactly two file extensions')
    paths = []
    for item in extensions:
        if not isinstance(item, dict) or set(item) != {'type', 'extension_class', 'path'}:
            raise ValueError('Unexpected extension fields')
        if item['type'] != 'file' or item['extension_class'] != 'com.apple.app-sandbox.read':
            raise ValueError('Only file/read extensions are permitted')
        paths.append(item['path'])
    paths = tuple(paths)
    if paths not in (REAL_PATHS, ROOTFS_PATHS):
        raise ValueError('Unexpected/mixed/duplicate profile paths or order')
    return paths


def validate_interface(text, scheme):
    # Verified official rootless SHA 568c986... and RootHide SHA 81a1eeb...
    # BOTH runtimes have LC_ID_DYLIB current/compatibility=0 in BOTH slices.
    # This is binary evidence from each variant, not inference across schemes.
    version = '0.0'
    expected = (
        '--- !tapi-tbd\ntbd-version: 4\n'
        'targets: [ arm64-ios, arm64e-ios ]\n'
        f"install-name: '{INSTALL_NAMES[scheme]}'\n"
        f'current-version: {version}\ncompatibility-version: {version}\nexports:\n'
        '  - targets: [ arm64-ios, arm64e-ios ]\n'
        '    symbols: [ _libSandy_applyProfile, _libSandy_works ]\n...\n'
    )
    if text != expected:
        raise ValueError(f'Unexpected {scheme} link-only libSandy interface')


def atomic_write(path, content):
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(prefix='.' + path.name + '-',
                                         dir=path.parent, delete=False) as stream:
            temporary = Path(stream.name)
            os.fchmod(stream.fileno(), stat.S_IMODE(path.stat().st_mode))
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if temporary is not None and temporary.exists():
            temporary.unlink()


def prepare(source, scheme):
    if scheme not in ARCHITECTURES:
        raise ValueError('Only rootless and roothide are supported')
    root = Path(source).resolve(strict=True)
    if not root.is_dir():
        raise ValueError('SOURCE must be an isolated source directory')
    paths = {name: checked_file(root, name)
             for name in ('control', PROFILE, ENTRY, *INTERFACES.values())}
    originals = {name: path.read_bytes() for name, path in paths.items()}
    for variant, relative in INTERFACES.items():
        validate_interface(originals[relative].decode('utf-8'), variant)
    lines, fields = read_control(originals['control'].decode('utf-8'))
    profile = plistlib.loads(originals[PROFILE])
    current_paths = profile_paths(profile)
    entry_plist = plistlib.loads(originals[ENTRY])
    if not isinstance(entry_plist, dict) or set(entry_plist) != {'entry'}:
        raise ValueError('Unexpected PreferenceLoader root dictionary')
    entry = entry_plist['entry']
    if (not isinstance(entry, dict) or entry.get('bundle') != 'PengMotionWallpaperPrefs'
            or entry.get('cell') != 'PSLinkCell' or entry.get('detail') != 'PMPrefsController'
            or entry.get('isController') is not True or 'bundlePath' in entry):
        raise ValueError('Unexpected PreferenceLoader bundle/controller contract')
    architecture = fields.get('architecture', (None, None))[1]
    icon = fields.get('icon', (None, None))[1]
    if architecture == ARCHITECTURES['rootless']:
        state = 'rootless'
        if current_paths != REAL_PATHS or entry.get('icon') != ENTRY_ICON or icon != CONTROL_ICON:
            raise ValueError('Source is not the complete ordinary-rootless baseline')
    elif architecture == ARCHITECTURES['roothide']:
        state = 'roothide'
        if current_paths != ROOTFS_PATHS or entry.get('icon') != 'icon.png' or 'icon' in fields:
            raise ValueError('Source is not a complete previously prepared RootHide copy')
    else:
        raise ValueError('Unexpected package architecture')
    if scheme == 'rootless' and state != 'rootless':
        raise ValueError('Use a fresh ordinary-rootless source copy, not a RootHide copy')

    # All structure/interface validation above completes before the first write.
    updates = {}
    if scheme == 'roothide' and state == 'rootless':
        lines[fields['architecture'][0]] = 'Architecture: ' + ARCHITECTURES[scheme]
        del lines[fields['icon'][0]]
        updates['control'] = ('\n'.join(lines).rstrip('\n') + '\n').encode('utf-8')
        entry['icon'] = 'icon.png'
        updates[ENTRY] = plistlib.dumps(entry_plist, fmt=plistlib.FMT_XML, sort_keys=False)
        for item, target in zip(profile['Extensions'], ROOTFS_PATHS):
            item['path'] = target
        updates[PROFILE] = plistlib.dumps(profile, fmt=plistlib.FMT_XML, sort_keys=False)
    changed = []
    for relative, content in updates.items():
        if content != originals[relative]:
            atomic_write(paths[relative], content)
            changed.append(relative)
    interface = INTERFACES[scheme]
    return {
        'scheme': scheme, 'source': str(root), 'modified': changed,
        'architecture': ARCHITECTURES[scheme], 'sdk': '16.5', 'minimum_ios': '15.0',
        'link_interface': interface,
        'link_interface_sha256': hashlib.sha256(originals[interface]).hexdigest(),
        'theos_interface_destination': f'$THEOS/lib/iphone/{scheme}/libsandy.tbd',
        'expected_install_name': INSTALL_NAMES[scheme],
        'native_build_required': True,
        'required_make_argument': 'THEOS_PACKAGE_SCHEME=' + scheme,
        'verify_source_after_prepare': True,
        'profile_package_owner_group': '0:0',
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', metavar='SOURCE', type=Path)
    parser.add_argument('--scheme', choices=tuple(ARCHITECTURES), required=True)
    args = parser.parse_args()
    try:
        result = prepare(args.source, args.scheme)
    except (OSError, ValueError, TypeError, ExpatError) as error:
        parser.exit(2, f'prepare_variant: {error}\n')
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))


if __name__ == '__main__':
    main()
