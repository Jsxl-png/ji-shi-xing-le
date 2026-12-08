#!/usr/bin/env python3
"""Source contract regression checks; NOT a substitute for real-device tests."""
if not __debug__:
    raise RuntimeError('Validation refuses Python optimization; assertions are mandatory')

import argparse, pathlib, plistlib, re
from verify_features026 import (SCHEMES, SOURCE_ICON, REAL_USER_PATHS, DESCRIPTION23 as DESCRIPTION, VALIDATION_SCOPE, variant_contract,
                                verify_entry, verify_profile)
import verify_final026 as final026
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--scheme', choices=SCHEMES, default='rootless')
parser.add_argument('source', nargs='?', type=pathlib.Path)
parser.add_argument('--root', type=pathlib.Path)
parser.add_argument('--baseline-preflight', action='store_true', help='reviewed23 offline preflight ONLY, never final026 PASS')
args = parser.parse_args()
scheme = args.scheme
contract = variant_contract(scheme)
root = args.root or args.source or pathlib.Path(__file__).resolve().parent
root = final026.clean_root(root)

def plist(name):
    return plistlib.loads((root / name).read_bytes())

info = plist('prefs/Info.plist')
entry = plist('layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist')['entry']
assert entry['isController'] is True and entry['cell'] == 'PSLinkCell'
assert entry['bundle'] == info['CFBundleExecutable'] == 'PengSwitchPrefs'
assert entry['detail'] == info['NSPrincipalClass'] == 'PSPrefsController'
assert info['CFBundleShortVersionString'] == '0.2.6'
assert info['CFBundleVersion'] == '9'
assert info['MinimumOSVersion'] == '15.0'
assert info['CFBundleIconFile'] == 'icon.png'
verify_entry(entry, scheme)
assert (root/'prefs/generate_icon.py').is_file(), 'Original Settings icon source generator'
video_header = root / 'PSVideoThemes.h'
assert video_header.is_file() and not video_header.is_symlink(), 'Required new artwork source header'
video_header.read_text(encoding='utf-8', errors='strict')
items = plist('prefs/Root.plist')['items']
assert not any(x.get('cell') == 'PSLinkCell' for x in items), 'No secondary menu'
prefs = (root / 'prefs/PSPrefs.m').read_text()
assert '@interface PSPrefsController : PSViewController' in prefs
assert '@interface PSPreviewSwitch : UISwitch' in prefs
assert 'PSCardController' not in prefs
assert 'loadSpecifiersFromPlistName:' not in prefs
assert '#define PS_RENDERER_CLASS PSPreviewRenderer' in prefs
assert '#import "../PSRenderer.h"' in prefs
assert 'previewPreferences' in prefs and 'previewStateDidChange' in prefs
assert '@"开关预览"' in prefs and 'previewSwitch' in prefs
preview = prefs.split('@implementation PSPreviewSwitch', 1)[1].split('@end', 1)[0]
assert 'PSWritePrefs(' not in preview, 'Preview must not persist master enabled state'
assert 'dispatch_async(dispatch_get_main_queue()' in preview
# UIControl uses the WithTouch: selectors; shortened Swift-style names do not compile.
for marker in ['beginTrackingWithTouch:(UITouch *)touch withEvent:',
               '[super beginTrackingWithTouch:touch withEvent:event]',
               'endTrackingWithTouch:(UITouch *)touch withEvent:',
               '[super endTrackingWithTouch:touch withEvent:event]',
               'cancelTrackingWithEvent:(UIEvent *)event',
               '[super cancelTrackingWithEvent:event]']:
    assert marker in preview, marker
for invalid in ['beginTracking:', 'endTracking:', 'continueTracking:']:
    assert invalid not in preview, invalid
assert '[NSNotificationCenter.defaultCenter removeObserver:self]' in preview
assert 'applyPreferences:snapshot on:on' in preview and 'BOOL on = strongSelf.isOn;' in preview
assert 'PSWritePrefs(next)' in prefs and 'PSReadPrefs()' in prefs
assert '@"enabled":@NO' in prefs
inspector = (root / 'PSTheme.h').read_text() + prefs.split('static BOOL PSInspectImage(', 1)[1].split('// Preview deliberately', 1)[0]
for fmt in ['public.png', 'public.jpeg', 'com.compuserve.gif']:
    assert fmt in inspector
assert 'PSAssetByteLimit(type,allowHEIF)' in inspector
resources = (root / 'prefs/Makefile').read_text()
assert 'PengSwitchPrefs_RESOURCE_FILES = Info.plist' in resources
assert 'Root.plist' not in resources
for icon in ['icon.png','icon@2x.png','icon@3x.png']:
    assert 'generated/'+icon in resources, ('Settings icon resource',icon)
runtime = (root / 'Tweak.xm').read_text()
assert 'PSBool(PSPrefs,@"enabled",NO)' in runtime
assert '@interface PSDecoration : NSObject' in runtime
assert 'forControlEvents:UIControlEventValueChanged' in runtime
assert 'nativeValueChanged:' in runtime and 'scheduleRefresh' in runtime
assert 'PSUpdate(owner,YES)' in runtime
assert 'decoration.owner' in runtime
assert 'PSPreviewSwitch' in runtime and 'PSIsPreview' in runtime
assert '%group PSAppSwitch' in runtime and '%init(PSAppSwitch)' in runtime
assert 'bundlePath.pathExtension.lowercaseString' in runtime
assert 'dispatch_async(dispatch_get_main_queue()' in runtime
for marker in ['addSubview:', 'insertSubview:', 'bringSubviewToFront:', 'sendActionsForControlEvents:', 'hitTest:', 'userInteractionEnabled=', 'control.on=', 'setOn:!']:
    assert marker not in runtime, marker
renderer = (root / 'PSRenderer.h').read_text()
assert 'PengSwitch.Decoration' in renderer and 'setDisableActions:YES' in renderer
assert 'presentationLayer' in renderer and 'ps.position' in renderer and 'ps.fade' in renderer
assert 'kCAMediaTimingFunctionEaseInEaseOut' in renderer
assert 'UIAccessibilityIsReduceMotionEnabled()' in renderer
assert 'applyPreferences:' in renderer and 'transitionSerial' in renderer
assert 'invalidateImages' in renderer
assert 'setDisableActions:YES' in runtime
assert '%hook UISwitch' in runtime and 'setOn:(BOOL)on animated:(BOOL)animated' in runtime
control = (root / 'control').read_text().splitlines()
assert 'Version: 0.2.6' in control and ('Architecture: ' + contract['architecture']) in control
assert len([x for x in control if x.startswith('Architecture:')]) == 1, 'One native scheme-specific package architecture'
assert 'Author: 鹏gg' in control
assert any(x == 'Description: ' + DESCRIPTION for x in control), 'Exact Chinese final23 package description'
filt = plist('PengSwitch.plist')
assert filt['Filter']['Bundles'] == ['com.apple.UIKit']
for name in ['Makefile', 'prefs/Makefile']:
    makefile = (root / name).read_text()
    for marker in ['iphone:clang:16.5:15.0', 'ARCHS = arm64 arm64e', 'sandy',
                   'THEOS_PACKAGE_SCHEME ?= rootless', 'export THEOS_PACKAGE_SCHEME',
                   '$(words $(THEOS_PACKAGE_SCHEME))', '$(filter rootless roothide,$(THEOS_PACKAGE_SCHEME))',
                   '$(error THEOS_PACKAGE_SCHEME must be exactly rootless or roothide)']:
        assert marker in makefile, (name, marker)
    assert not re.search(r'^\s*THEOS_PACKAGE_SCHEME\s*:?=\s*\S', makefile, re.M), (name, 'Do not override inherited scheme')
    if name == 'Makefile':
        frameworks = {'PengSwitch_FRAMEWORKS': 'UIKit Foundation QuartzCore ImageIO'}
    else:
        frameworks = {'PengSwitchPrefs_FRAMEWORKS': 'UIKit Foundation Photos PhotosUI UniformTypeIdentifiers ImageIO QuartzCore',
                      'PengSwitchPrefs_PRIVATE_FRAMEWORKS': 'Preferences'}
    for key, value in frameworks.items():
        assert re.findall(r'^' + re.escape(key) + r'\s*=\s*([^\n]+)', makefile, re.M) == [value], 'No new frameworks/private APIs'
assert 'firmware (>= 15.0)' in '\n'.join(control)
assert 'com.opa334.libsandy (>= 1.1.6-4)' in '\n'.join(control)
profile = plist('layout/Library/libSandy/PengSwitch_ReadOnly.plist')
verify_profile(profile, scheme)
access = (root / 'PSGlobalAccess.h').read_text()
assert 'if (NSThread.isMainThread) return;' in access
assert 'libSandy_applyProfile("PengSwitch_ReadOnly")' in access
assert 'O_NOFOLLOW' in access and 'O_RDONLY' in access
for marker in ['dispatch_async(PSLoadQueue', 'PSOpenGlobalReadOnly(PSPreferencesPath,NO)',
               'PSOpenGlobalReadOnly(PSResourceDirectory,YES)', 'PSLoadAgain',
               '[decoration.renderer invalidateImages]', 'PSPrefs=snapshot']:
    assert marker in runtime, marker
ctor = runtime.split('%ctor', 1)[1]
assert 'PSReadPreferences(' not in ctor and 'PSResolvedImage(' not in ctor
for source in (access, prefs):
    for path in REAL_USER_PATHS:
        assert '@"' + path + '"' in source, 'Runtime/prefs keep real user-data paths under both schemes'
    assert '/rootfs/var/mobile/' not in source, 'Rootfs encoding belongs ONLY to libSandy profile'
for variant, filename in [('rootless', 'libsandy.tbd'), ('roothide', 'libsandy-roothide.tbd')]:
    interface = (root / 'build-support' / filename).read_text()
    version = '0.0'
    expected = ('--- !tapi-tbd\ntbd-version: 4\n'
                'targets: [ arm64-ios, arm64e-ios ]\n'
                f"install-name: '{variant_contract(variant)['sandy_load']}'\n"
                f'current-version: {version}\ncompatibility-version: {version}\nexports:\n'
                '  - targets: [ arm64-ios, arm64e-ios ]\n'
                '    symbols: [ _libSandy_applyProfile, _libSandy_works ]\n...\n')
    assert interface == expected, ('Exact scheme-specific link-only interface', filename)
icons = [x for x in control if x.startswith('Icon:')]
assert icons == ([] if scheme == 'roothide' else ['Icon: ' + SOURCE_ICON]), 'Source Icon: rootless file fallback, RootHide absent'
final026.verify(root, scheme, args.baseline_preflight)
print(f'PASS ({"UNBOUND_REVIEWED23_PREFLIGHT_NOT_FINAL026" if args.baseline_preflight else "FINAL026_BOUND_SOURCE"}): 0.2.6 {scheme} prepared source, native dual-architecture target iOS15/SDK16.5, exact profile/interface/entry contracts; static only, no UIKit/device or native-build claim.')
