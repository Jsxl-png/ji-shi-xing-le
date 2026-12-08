#!/usr/bin/env python3
"""0.2.3 verifier self-tests: copied-source mutations and synthetic deb fixtures.

No compilation, release build, network, credentials, uploads or UIKit execution.
Synthetic Mach-O fixtures test validator logic, NOT a working compiled tweak.
"""
import contextlib
import gzip
import importlib.util
import io
import json
import pathlib
import random
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile

SOURCE = pathlib.Path(__file__).resolve().parent.parent / 'PengSwitch'
sys.path.insert(0, str(SOURCE))
import verify_deb as deb
import verify_features023 as features


def install_reference_png_cache():
    """Cache only pure reference PNG bytes AFTER every original AST/metadata check.

    Keys bind the exact owned generator source SHA256 and requested dimensions.
    Candidate package bytes, PNG decoding and byte comparisons are never cached
    or bypassed; no mutation/negative fixture is dropped.
    """
    import hashlib
    original = features.icon_module
    cache = {}
    def loader(root):
        module = original(root)
        digest = hashlib.sha256((pathlib.Path(root) / 'prefs/generate_icon.py').read_bytes()).hexdigest()
        raster = module.icon_png
        def png(size):
            key = (digest, size)
            if key not in cache:
                cache[key] = raster(size)
            return cache[key]
        module.icon_png = png
        return module
    features.icon_module = loader
    deb.icon_module = loader


install_reference_png_cache()


def expect_reject(name, callback, rows):
    try:
        callback()
    except (AssertionError, ValueError, KeyError, IndexError, struct.error, subprocess.CalledProcessError):
        rows.append({'name': name, 'rejected': True})
        return
    raise AssertionError(('Missed negative regression', name))


def command_string(command, text):
    start = 24 if command == 0xc else 12
    length = (start + len(text) + 1 + 7) // 8 * 8
    return struct.pack('<III', command, length, start) + bytes(start - 12) + text.encode() + bytes(length - start - len(text))


def macho(name, second_missing=None, second_minos=15 << 16, second_rpath=None, second_dependency=None, scheme='rootless'):
    contract = features.variant_contract(scheme)
    dependency = contract['sandy_load']
    default_rpath = '/var/jb/usr/lib' if scheme == 'rootless' else None
    if second_dependency is None:
        second_dependency = dependency
    if second_rpath is None:
        second_rpath = default_rpath
    # Independent linker-name literal: PSViewController is an external superclass,
    # unlike the three locally implemented classes; do not mirror deb's marker list.
    markers = deb.COMMON + (features.PREF_SELECTORS + features.PREF_DECORATION_MARKERS + ['PSPrefsController', 'PSPreviewSwitch', 'PSPreviewRenderer', '_OBJC_CLASS_$_PSViewController',
                'beginTrackingWithTouch:withEvent:', 'endTrackingWithTouch:withEvent:', 'cancelTrackingWithEvent:']
                if name == 'PengSwitchPrefs' else ['PSRuntimeRenderer', 'nativeValueChanged:', 'scheduleRefresh'])
    slices = []
    for i, subtype in enumerate((0, 2)):
        commands = struct.pack('<6I', 0x32, 24, 2, second_minos if i else 15 << 16, 16 << 16, 0)
        commands += command_string(0xc, second_dependency if i else dependency)
        rpath = second_rpath if i else default_rpath
        if rpath is not None:
            commands += command_string(0x8000001c, rpath)
        strings = b''.join(x.encode() + b'\0' for x in markers if not (i and x == second_missing))
        header = struct.pack('<8I', 0xfeedfacf, 0x100000c, subtype, 6, 3 if rpath is not None else 2, len(commands), 0, 0)
        slices.append(header + commands + strings + random.Random(220 + i).randbytes(4096))
    first_offset = 48
    second_offset = first_offset + len(slices[0])
    header = struct.pack('>II', 0xcafebabe, 2)
    header += struct.pack('>5I', 0x100000c, 0, first_offset, len(slices[0]), 0)
    header += struct.pack('>5I', 0x100000c, 2, second_offset, len(slices[1]), 0)
    return header + b''.join(slices)


def tar_bytes(files, profile_uid=0, profile_mode=0o644):
    stream = io.BytesIO()
    with tarfile.open(fileobj=stream, mode='w') as archive:
        # Match real dpkg payloads: even a safe archive has a '.' root directory.
        root = tarfile.TarInfo('.')
        root.type = tarfile.DIRTYPE
        root.mode = 0o755
        archive.addfile(root)
        for name, data in files.items():
            member = tarfile.TarInfo('./' + name)
            member.size = len(data)
            member.mode = profile_mode if name.removeprefix('var/jb/') == 'Library/libSandy/PengSwitch_ReadOnly.plist' else 0o644
            member.uid = profile_uid if name.removeprefix('var/jb/') == 'Library/libSandy/PengSwitch_ReadOnly.plist' else 0
            member.gid = 0
            archive.addfile(member, io.BytesIO(data))
    return stream.getvalue()


def ar_member(name, data):
    header = f'{name + "/":<16}{0:<12}{0:<6}{0:<6}{0o100644:<8o}{len(data):<10}`\n'.encode()
    assert len(header) == 60
    return header + data + (b'\n' if len(data) % 2 else b'')


def make_deb(path, files, control, profile_uid=0, profile_mode=0o644):
    control_tar = tar_bytes({'control': control.encode()})
    data_tar = tar_bytes(files, profile_uid, profile_mode)
    path.write_bytes(b'!<arch>\n' + ar_member('debian-binary', b'2.0\n') + ar_member('control.tar.gz', gzip.compress(control_tar, mtime=0)) + ar_member('data.tar.gz', gzip.compress(data_tar, mtime=0)))


def run_source(root, scheme='rootless'):
    """Execute actual 023 source verifier with SHA-keyed pure PNG memoization.

    runpy preserves every assertion and every candidate read. No source/safety
    mutation or PNG decode/pixel-byte comparison is cached or skipped.
    """
    import runpy
    argv = sys.argv
    out, err = io.StringIO(), io.StringIO()
    try:
        sys.argv = [str(root / 'verify_source.py'), '--scheme', scheme]
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            runpy.run_path(str(root / 'verify_source.py'), run_name='__main__')
    finally:
        sys.argv = argv
    assert not err.getvalue(), ('Unexpected source verifier stderr', err.getvalue())
    assert 'PASS (FINAL17-source-contracts)' in out.getvalue()


def source_tests(work):
    root = work / 'source'
    shutil.copytree(SOURCE, root, ignore=shutil.ignore_patterns('__pycache__', '.theos', 'packages', 'generated'))
    rows = []
    def run():
        run_source(root)
    run()
    mutations = [
        ('wrong_version', 'control', 'Version: 0.2.5', 'Version: 0.2.1'),
        ('old_description', 'control', f'支持{len(features.KEYS)}款', f'支持{len(features.KEYS) + 1}款'),
        ('source_https_icon', 'control', features.SOURCE_ICON, 'https://example.com/icon.png'),
        ('wrong_build', 'prefs/Info.plist', '<string>8</string>', '<string>7</string>'),
        ('wrong_minimum_os', 'prefs/Info.plist', '<string>15.0</string>', '<string>14.0</string>'),
        ('wrong_target', 'Makefile', 'iphone:clang:16.5:15.0', 'iphone:clang:16.5:14.0'),
        ('wrong_prefs_target', 'prefs/Makefile', 'iphone:clang:16.5:15.0', 'iphone:clang:16.5:14.0'),
        ('wrong_firmware_dependency', 'control', 'firmware (>= 15.0)', 'firmware (>= 14.0)'),
        ('retina_resource_missing', 'prefs/Makefile', ' generated/icon@3x.png', ''),
        ('missing_liquid27', 'PSTheme.h', '@"liquid27"', '@"missingtheme"'),
        ('wrong_liquid_name', 'PSTheme.h', 'iOS 27 · 液态玻璃', '系统实测液态玻璃'),
        ('wrong_maximum', 'PSTheme.h', 'MIN(1.8, MAX(0.6, scale))', 'MIN(1.4, MAX(0.6, scale))'),
        ('lost_absence_fallback', 'PSTheme.h', 'if (!n) return PSThumbScale(prefs);', 'if (!n) return 1.0;'),
        ('merged_default_masks_legacy', 'prefs/PSPrefs.m', '@"thumbScale":@1.0', '@"thumbScale":@1.0, @"thumbScaleOn":@1.0'),
        ('off_uses_on_scale', 'PSRenderer.h', 'PSThumbScaleForState(prefs,i==1)', 'PSThumbScaleForState(prefs,YES)'),
        ('nominal_thumb_changed', 'PSRenderer.h', '_thumb.bounds=CGRectMake(0,0,27,27)', '_thumb.bounds=CGRectMake(0,0,48,48)'),
        ('lost_corner_scaling', 'PSRenderer.h', 'layer.cornerRadius=thumbSide/2.0', 'layer.cornerRadius=13.5'),
        ('shifted_thumb_center', 'PSRenderer.h', 'layer.position=CGPointMake(13.5,13.5)', 'layer.position=CGPointMake(14,14)'),
        ('reintroduce_spin_frame', 'PSRenderer.h', '_spin.bounds=_thumb.bounds', '_spin.frame=_thumb.bounds'),
        ('lost_native_menu', 'prefs/PSPrefs.m', 'showsMenuAsPrimaryAction = YES', 'showsMenuAsPrimaryAction = NO'),
        ('unequal_preview_row', 'prefs/PSPrefs.m', 'previewThemeRow.distribution = UIStackViewDistributionFillEqually', 'previewThemeRow.distribution = UIStackViewDistributionFill'),
        ('slider_max_140', 'prefs/PSPrefs.m', 'slider.maximumValue = 180', 'slider.maximumValue = 140'),
        ('reset_writes_legacy', 'prefs/PSPrefs.m', '[self saveValue:@1.0 key:key]', '[self saveValue:@1.0 key:@"thumbScale"]'),
        ('preview_persists', 'prefs/PSPrefs.m', '- (void)refreshPreview {', '- (void)refreshPreview { [self saveValue:@YES key:@"enabled"];'),
        ('selection_resets_preview', 'prefs/PSPrefs.m', '- (void)applyThemeSelection:(NSString *)theme {', '- (void)applyThemeSelection:(NSString *)theme { [self.previewSwitch setOn:YES animated:NO];'),
        ('material_offbyone', 'prefs/PSPrefs.m', 'j < MIN(i + 2, PSAssetKeys().count)', 'j <= MIN(i + 2, PSAssetKeys().count)'),
        ('unsafe_image_budget', 'PSTheme.h', 'count>120', 'count>12000'),
        ('mutated_frozen_runtime', 'Tweak.xm', '%ctor', '// changed frozen 021 runtime\n%ctor'),
        ('mutated_frozen_access', 'PSGlobalAccess.h', '#pragma once', '#pragma once\n// changed frozen 021 access'),
        ('invalid_native_tracking', 'prefs/PSPrefs.m', 'beginTrackingWithTouch:', 'beginTracking:'),
        ('private_liquid_api', 'PSTheme.h', 'BOOL liquidTheme=', 'UIGlassEffect *privateAPI; BOOL liquidTheme='),
    ]
    for name, filename, old, new in mutations:
        path = root / filename
        original = path.read_text()
        assert old in original, ('Mutation fixture no longer matches actual source', name, old)
        try:
            path.write_text(original.replace(old, new))
            expect_reject(name, run, rows)
        finally:
            path.write_text(original)
    run()
    return rows


def package_tests(work):
    rows = []
    generator = features.icon_module(SOURCE)
    bundle = 'var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/'
    tweak = 'var/jb/Library/MobileSubstrate/DynamicLibraries/'
    files = {
        tweak + 'PengSwitch.dylib': macho('PengSwitch.dylib'),
        tweak + 'PengSwitch.plist': (SOURCE / 'PengSwitch.plist').read_bytes(),
        bundle + 'PengSwitchPrefs': macho('PengSwitchPrefs'),
        bundle + 'Info.plist': (SOURCE / 'prefs/Info.plist').read_bytes(),
        'var/jb/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist': (SOURCE / 'layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist').read_bytes(),
        deb.PROFILE: (SOURCE / 'layout/Library/libSandy/PengSwitch_ReadOnly.plist').read_bytes(),
    }
    files.update({bundle + name: generator.icon_png(size) for name, size in generator.SETTINGS_ICONS})
    url = 'https://github.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-switch-build-123/PengSwitch-icon.png'
    control = (SOURCE / 'control').read_text().replace(features.SOURCE_ICON, url)
    package = work / 'synthetic-fixture.deb'
    make_deb(package, files, control)
    positive = deb.verify_package(package, expected_tag='peng-switch-build-123')
    assert positive['theme_count'] == len(features.KEYS)
    for name in ('PengSwitch.dylib', 'PengSwitchPrefs'):
        deb.fatcheck(macho(name), name)
        for marker in ['thumbScaleOn', 'thumbScaleOff', 'sharingan3', 'mangekyo3', 'mangekyo6', 'liquid27', 'ps.position', 'ps.fade']:
            expect_reject(f'{name}_arm64e_missing_{marker}', lambda n=name, m=marker: deb.fatcheck(macho(n, second_missing=m), n), rows)
        for case, options in [('wrong_minos', {'second_minos': 13 << 16}),
                              ('wrong_rpath', {'second_rpath': '/usr/lib'}),
                              ('missing_sandy_dependency', {'second_dependency': '@rpath/wrong.dylib'})]:
            expect_reject(name + '_arm64e_' + case, lambda n=name, o=options: deb.fatcheck(macho(n, **o), n), rows)
    for selector in features.PREF_SELECTORS:
        expect_reject('prefs_arm64e_selector_' + selector, lambda s=selector: deb.fatcheck(macho('PengSwitchPrefs', second_missing=s), 'PengSwitchPrefs'), rows)
    ordinary_versioned = bytearray(macho('PengSwitchPrefs'))
    for fat_entry in (8, 28):
        offset = struct.unpack_from('>I', ordinary_versioned, fat_entry + 8)[0]
        struct.pack_into('<I', ordinary_versioned, offset + 32 + 24 + 20, 1 << 16)
    expect_reject('rootless_invented_compatibility_1', lambda: deb.fatcheck(ordinary_versioned, 'PengSwitchPrefs'), rows)
    wrong_arch = bytearray(macho('PengSwitchPrefs'))
    struct.pack_into('>I', wrong_arch, 32, 0)
    expect_reject('fat_thin_cpu_mismatch', lambda: deb.fatcheck(wrong_arch, 'PengSwitchPrefs'), rows)
    truncated = macho('PengSwitchPrefs')[:-50]
    expect_reject('truncated_fat_slice', lambda: deb.fatcheck(truncated, 'PengSwitchPrefs'), rows)
    fields = deb.parse_control(control)
    for value in [features.SOURCE_ICON, url.replace('https:', 'http:'), url.replace('build-123', 'build-0'),
                  url.replace('build-123', 'build-01'), url.replace('Jsxl-png', 'attacker'), url + '?token=x']:
        expect_reject('invalid_store_icon_' + value.split('/')[-2], lambda v=value: deb.verify_control(dict(fields, Icon=v)), rows)
    expect_reject('store_icon_wrong_release_tag', lambda: deb.verify_control(fields, 'peng-switch-build-124'), rows)
    expect_reject('duplicate_control_icon', lambda: deb.parse_control(control + '\nIcon: ' + url + '\n'), rows)
    for case, changes, owner, mode in [
        ('nonroot_profile_owner', {}, 501, 0o644),
        ('writable_profile', {}, 0, 0o666),
        ('setuid_profile', {}, 0, 0o4644),
        ('bundled_store_asset', {'var/jb/PengSwitch-icon.png': b'asset'}, 0, 0o644),
        ('bundled_sandy_runtime', {'var/jb/usr/lib/libsandy.dylib': b'not allowed'}, 0, 0o644),
        ('bundled_tbd', {'var/jb/usr/lib/libsandy.tbd': b'not allowed'}, 0, 0o644),
        ('nonrootless_payload', {'Library/illegal': b'not allowed'}, 0, 0o644),
        ('path_traversal', {'var/jb/../../escape': b'not allowed'}, 0, 0o644),
    ]:
        expect_reject(case, lambda c=changes, o=owner, m=mode: deb.archive_members(tar_bytes(dict(files, **c), o, m)), rows)
    # Same dimensions and valid PNG CRC/decode, but wrong artwork: byte comparison must reject.
    original = files[bundle + 'icon.png']
    pixels = bytearray(__import__('zlib').decompress(original[41:-16]))
    pixels[1 + (29 * 4 + 1) * 14 + 14 * 4] ^= 0x55
    different = original[:33] + generator._chunk(b'IDAT', __import__('zlib').compress(pixels, 9)) + generator._chunk(b'IEND', b'')
    features.verify_png(different, 29)
    changed = dict(files)
    changed[bundle + 'icon.png'] = different
    make_deb(package, changed, control)
    expect_reject('same_dimension_unrelated_icon_bytes', lambda: deb.verify_package(package), rows)
    changed[bundle + 'icon.png'] = original[:-1]
    make_deb(package, changed, control)
    expect_reject('truncated_settings_png', lambda: deb.verify_package(package), rows)
    changed[bundle + 'icon.png'] = files[bundle + 'icon@2x.png']
    make_deb(package, changed, control)
    expect_reject('wrong_settings_png_dimensions', lambda: deb.verify_package(package), rows)
    # Store URL transformer is exercised only on a temporary extracted-control fixture.
    spec = importlib.util.spec_from_file_location('_store_prepare_fixture023', SOURCE / 'build-support/prepare_store_icon.py')
    prepare = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(prepare)
    temporary_control = work / 'DEBIAN' / 'control'
    temporary_control.parent.mkdir()
    temporary_control.write_text((SOURCE / 'control').read_text())
    assert prepare.prepare(temporary_control, prepare.REPOSITORY, 'peng-switch-build-123') == url
    transformed = deb.parse_control(temporary_control.read_text())
    deb.verify_control(transformed, 'peng-switch-build-123')
    assert {k: v for k, v in fields.items() if k != 'Icon'} == {k: v for k, v in transformed.items() if k != 'Icon'}
    for repository, tag in [(prepare.REPOSITORY, 'peng-switch-build-0'), (prepare.REPOSITORY, 'peng-switch-build-01'),
                            ('attacker/repo', 'peng-switch-build-123'), (prepare.REPOSITORY, '../other')]:
        before = temporary_control.read_bytes()
        expect_reject('store_transform_reject_' + tag, lambda r=repository, t=tag: prepare.prepare(temporary_control, r, t), rows)
        assert temporary_control.read_bytes() == before
    # Optional full 512px test avoids pretending that an absent remote asset was tested.
    store = work / 'PengSwitch-icon.png'
    store.write_bytes(generator.icon_png(512))
    make_deb(package, files, control)
    assert deb.verify_package(package, store_icon=store, expected_tag='peng-switch-build-123')['store_icon']['verified']
    return rows


def roothide_tests(work):
    """Prepared clean-source and SYNTHETIC native-RootHide package fixtures only."""
    rows = []
    root = work / 'roothide-source'
    shutil.copytree(SOURCE, root, ignore=shutil.ignore_patterns('__pycache__', '.theos', 'packages', 'generated'))
    def source_run(scheme='roothide'):
        run_source(root, scheme)
    source_run('rootless')
    command = [sys.executable, '-B', str(root / 'build-support/prepare_variant.py'), str(root), '--scheme', 'roothide']
    prepared = json.loads(subprocess.check_output(command, text=True))
    assert prepared['expected_install_name'] == '@loader_path/.jbroot/usr/lib/libsandy.dylib'
    assert prepared['architecture'] == 'iphoneos-arm64e'
    source_run()
    assert json.loads(subprocess.check_output(command, text=True))['modified'] == [], 'Preparation must be idempotent'
    expect_reject('hidden_source_checked_as_rootless', lambda: source_run('rootless'), rows)
    source_mutations = [
        ('hidden_architecture_only_flip', 'control', 'Architecture: iphoneos-arm64e', 'Architecture: iphoneos-arm64'),
        ('hidden_source_file_icon', 'control', 'Package: com.penggg.dynamicswitch', 'Package: com.penggg.dynamicswitch\nIcon: ' + features.SOURCE_ICON),
        ('hidden_entry_rootless_icon', 'layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist', '<string>icon.png</string>', '<string>/var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png</string>'),
        ('hidden_profile_real_path', 'layout/Library/libSandy/PengSwitch_ReadOnly.plist', '/rootfs/var/mobile/', '/var/mobile/'),
        ('hidden_profile_write_scope', 'layout/Library/libSandy/PengSwitch_ReadOnly.plist', 'com.apple.app-sandbox.read', 'com.apple.app-sandbox.read-write'),
        ('hidden_interface_rootless_install', 'build-support/libsandy-roothide.tbd', '@loader_path/.jbroot/usr/lib/libsandy.dylib', '@rpath/libsandy.dylib'),
        ('hidden_interface_wrong_version', 'build-support/libsandy-roothide.tbd', 'compatibility-version: 0.0', 'compatibility-version: 1.0'),
        ('hidden_runtime_path_encoded', 'PSGlobalAccess.h', '/var/mobile/Library/Preferences/', '/rootfs/var/mobile/Library/Preferences/'),
        ('hidden_prefs_path_encoded', 'prefs/PSPrefs.m', '/var/mobile/Library/Preferences/', '/rootfs/var/mobile/Library/Preferences/'),
        ('scheme_forced_in_subproject', 'prefs/Makefile', 'THEOS_PACKAGE_SCHEME ?= rootless', 'THEOS_PACKAGE_SCHEME = rootless'),
        ('scheme_not_exported', 'Makefile', 'export THEOS_PACKAGE_SCHEME', '# no scheme export'),
        ('rootful_allowed_by_make', 'Makefile', '$(filter rootless roothide,$(THEOS_PACKAGE_SCHEME))', '$(filter rootless roothide rootful,$(THEOS_PACKAGE_SCHEME))'),
    ]
    for name, filename, old, new in source_mutations:
        path = root / filename
        original = path.read_text()
        assert old in original, (name, 'Mutation no longer matches final prepared source')
        try:
            path.write_text(original.replace(old, new))
            expect_reject(name, source_run, rows)
        finally:
            path.write_text(original)
    source_run()
    generator = features.icon_module(SOURCE)
    bundle = 'Library/PreferenceBundles/PengSwitchPrefs.bundle/'
    tweak = 'Library/MobileSubstrate/DynamicLibraries/'
    profile = 'Library/libSandy/PengSwitch_ReadOnly.plist'
    entry = 'Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist'
    files = {tweak + 'PengSwitch.dylib': macho('PengSwitch.dylib', scheme='roothide'),
             tweak + 'PengSwitch.plist': (root / 'PengSwitch.plist').read_bytes(),
             bundle + 'PengSwitchPrefs': macho('PengSwitchPrefs', scheme='roothide'),
             bundle + 'Info.plist': (root / 'prefs/Info.plist').read_bytes(),
             entry: (root / 'layout' / entry).read_bytes(),
             profile: (root / 'layout' / profile).read_bytes()}
    files.update({bundle + name: generator.icon_png(size) for name, size in generator.SETTINGS_ICONS})
    control_path = work / 'roothide-extracted-control'
    control_path.write_text((root / 'control').read_text())
    subprocess.check_output([sys.executable, '-B', str(root / 'build-support/prepare_store_icon.py'), str(control_path), '--repository', 'Jsxl-png/ji-shi-xing-le', '--tag', 'peng-switch-build-123'], text=True)
    control = control_path.read_text()
    fields = deb.parse_control(control)
    package = work / 'SYNTHETIC-roothide.deb'
    def verify_files(changed=None, changed_control=control, **metadata):
        make_deb(package, files if changed is None else changed, changed_control, **metadata)
        return deb.verify_package(package, scheme='roothide', expected_tag='peng-switch-build-123')
    positive = verify_files()
    assert positive['scheme'] == 'roothide' and positive['theme_count'] == len(features.KEYS)
    expect_reject('hidden_package_checked_as_rootless', lambda: deb.verify_package(package, scheme='rootless'), rows)
    expect_reject('hidden_control_architecture_flip', lambda: deb.verify_control(dict(fields, Architecture='iphoneos-arm64'), scheme='roothide'), rows)
    for name in ('PengSwitch.dylib', 'PengSwitchPrefs'):
        hidden = macho(name, scheme='roothide')
        deb.fatcheck(hidden, name, 'roothide')
        versioned = bytearray(hidden)
        for fat_entry in (8, 28):
            offset = struct.unpack_from('>I', versioned, fat_entry + 8)[0]
            # Header(32), LC_BUILD_VERSION(24), LC_LOAD_DYLIB compatibility(20).
            struct.pack_into('<I', versioned, offset + 32 + 24 + 20, 1 << 16)
        expect_reject(name + '_invented_compatibility_1', lambda n=name, b=versioned: deb.fatcheck(b, n, 'roothide'), rows)
        expect_reject(name + '_hidden_binary_as_rootless', lambda n=name, b=hidden: deb.fatcheck(b, n, 'rootless'), rows)
        expect_reject(name + '_ordinary_binary_as_hidden', lambda n=name: deb.fatcheck(macho(n), n, 'roothide'), rows)
        for label, options in [('ordinary_load_arm64e', {'second_dependency': '@rpath/libsandy.dylib'}),
                               ('fixed_varjb_load', {'second_dependency': '/var/jb/usr/lib/libsandy.dylib'}),
                               ('ordinary_rpath', {'second_rpath': '/var/jb/usr/lib'}),
                               ('missing_liquid27', {'second_missing': 'liquid27'}),
                               ('missing_off_size', {'second_missing': 'thumbScaleOff'}),
                               ('wrong_minos', {'second_minos': 14 << 16})]:
            expect_reject(name + '_hidden_' + label, lambda n=name, o=options: deb.fatcheck(macho(n, scheme='roothide', **o), n, 'roothide'), rows)
    expect_reject('hidden_payload_prefixed_varjb', lambda: deb.archive_members(tar_bytes({'var/jb/' + k: v for k, v in files.items()}), 'roothide'), rows)
    expect_reject('logical_hidden_payload_as_rootless', lambda: deb.archive_members(tar_bytes(files), 'rootless'), rows)
    for label, additions in [('packed_jbroot', {bundle + '.jbroot': b'not permitted'}),
                              ('rootfs_payload', {'rootfs/Library/illegal': b'bad'}),
                              ('rootful_bin_extra', {'usr/bin/illegal': b'bad'}),
                              ('sandy_proxy', {'Library/MobileSubstrate/DynamicLibraries/SandyProxy.dylib': b'bad'})]:
        expect_reject('hidden_' + label, lambda a=additions: deb.archive_members(tar_bytes(dict(files, **a)), 'roothide'), rows)
    expect_reject('hidden_profile_mobile_owned', lambda: verify_files(profile_uid=501), rows)
    expect_reject('hidden_profile_writable', lambda: verify_files(profile_mode=0o666), rows)
    import plistlib
    changed = dict(files)
    data = plistlib.loads(files[profile])
    for item in data['Extensions']:
        item['path'] = item['path'].removeprefix('/rootfs')
    changed[profile] = plistlib.dumps(data)
    expect_reject('hidden_package_unencoded_profile', lambda: verify_files(changed), rows)
    changed = dict(files)
    data = plistlib.loads(files[entry])
    data['entry']['icon'] = '/var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png'
    changed[entry] = plistlib.dumps(data)
    expect_reject('hidden_package_absolute_entry_icon', lambda: verify_files(changed), rows)
    changed = dict(files)
    changed[tweak + 'PengSwitch.dylib'] = macho('PengSwitch.dylib')
    expect_reject('hidden_package_arch_flip_not_native_compile', lambda: verify_files(changed), rows)
    verify_files()
    return rows


def main():
    with tempfile.TemporaryDirectory(prefix='pengswitch023-regressions-') as tmp:
        work = pathlib.Path(tmp)
        # Fresh unmodified-source positive control immediately before each subset.
        run_source(SOURCE)
        source_rows = source_tests(work)
        run_source(SOURCE)
        package_rows = package_tests(work)
        run_source(SOURCE)
        roothide_rows = roothide_tests(work)
        assert (len(source_rows), len(package_rows), len(roothide_rows)) == (31, 58, 44), '31 source + 58 package + 44 RootHide original negatives retained'
        import test_switch025_tracks as tracks
        run_source(SOURCE)
        track_rows = tracks.track_tests(work, expect_reject)
        run_source(SOURCE)
        track_binary_rows = tracks.binary_and_archive_tests(work, sys.modules[__name__])
        assert len(track_rows) == 71 + 13, '71 explicit source cases + 13 removed-theme cases'
        # Independent 024 matrix: 2 schemes x 2 binaries x 2 slices;
        # 2 theme IDs + prefix + 14 kinds + 9 old animation + 30 video
        # animation keys + 3 selectors + 4 CA properties; 11 archive cases per
        # scheme and 3 independently-invalid package versions. Not output-sized.
        assert len(track_binary_rows) == 2*2*2*(2+1+14+9+30+3+4) + 2*11 + 3, 'Complete 024 marker/archive matrix'
        import test_switch025_final16 as final16
        run_source(SOURCE)
        final16_rows = final16.final16_source_tests(work, expect_reject)
        run_source(SOURCE)
        final16_binary_rows = final16.final16_binary_tests(work, sys.modules[__name__])
        assert len(final16_rows) == 17 + 8 + 14 + 26 + 2, '17 inventory + 8 old scenes + 14 kinds + 26 explicit cases + invalid UTF8/missing header'
        assert len(final16_binary_rows) == 2*2*2*9 + 2*2*8, '9 video IDs in both binaries/slices/schemes + 8 prefs markers in both slices/schemes'
    print(json.dumps({'result': 'PASS', 'version': '0.2.5', 'scope': features.VALIDATION_SCOPE, 'theme_count': len(features.KEYS),
                      'source_baseline': 'PASS', 'synthetic_package_baseline': 'PASS',
                      'roothide_prepared_source': 'PASS', 'synthetic_roothide_package': 'PASS',
                      'source_mutations': source_rows, 'package_mutations': package_rows,
                      'roothide_mutations': roothide_rows,
                      'legacy_negative_count': len(source_rows) + len(package_rows) + len(roothide_rows),
                      'track_source_mutations': track_rows, 'track_binary_and_archive_mutations': track_binary_rows,
                      'track_source_count': len(track_rows), 'track_binary_and_archive_count': len(track_binary_rows),
                      'final16_source_mutations': final16_rows, 'final16_binary_mutations': final16_binary_rows,
                      'final16_source_count': len(final16_rows), 'final16_binary_count': len(final16_binary_rows),
                      'prior_extra_source_count': 84, 'prior_extra_binary_archive_count': 217,
                      'negative_count': len(source_rows) + len(package_rows) + len(roothide_rows) + len(track_rows) + len(track_binary_rows) + len(final16_rows) + len(final16_binary_rows),
                      'compiled_release_tested': False, 'device_tested': False,
                      'network_used': False}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
