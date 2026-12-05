#!/usr/bin/env python3
"""Source contract regression checks; NOT a substitute for real-device tests."""
import pathlib, plistlib, re
root = pathlib.Path(__file__).resolve().parent

def plist(name):
    return plistlib.loads((root / name).read_bytes())

info = plist('prefs/Info.plist')
entry = plist('layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist')['entry']
assert entry['isController'] is True and entry['cell'] == 'PSLinkCell'
assert entry['bundle'] == info['CFBundleExecutable'] == 'PengSwitchPrefs'
assert entry['detail'] == info['NSPrincipalClass'] == 'PSPrefsController'
assert info['CFBundleShortVersionString'] == '0.2.1'
assert info['CFBundleVersion'] == '4'
assert info['MinimumOSVersion'] == '15.0'
assert info['CFBundleIconFile'] == 'icon.png'
assert entry['icon'] == '/var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png'
assert (root/'prefs/generate_icon.py').is_file(), 'Original Settings icon source generator'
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
assert 'applyPreferences:' in preview and 'on:strongSelf.isOn' in preview
assert 'PSWritePrefs(next)' in prefs and 'PSReadPrefs()' in prefs
assert '@"enabled":@NO' in prefs
inspector = prefs.split('static BOOL PSInspectImage(', 1)[1].split('// Preview deliberately', 1)[0]
for fmt in ['public.png', 'public.jpeg', 'com.compuserve.gif']:
    assert fmt in inspector
assert 'if (!supported)' in inspector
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
assert 'Version: 0.2.1' in control and 'Architecture: iphoneos-arm64' in control
assert 'Author: 鹏gg' in control
assert any(x.startswith('Description: 可自定义全局开关的动态效果，支持15款内置主题、图片/GIF和拇指大小调节。') for x in control), 'Chinese package description'
filt = plist('PengSwitch.plist')
assert filt['Filter']['Bundles'] == ['com.apple.UIKit']
for name in ['Makefile', 'prefs/Makefile']:
    makefile = (root / name).read_text()
    for marker in ['iphone:clang:16.5:15.0', 'ARCHS = arm64 arm64e', 'sandy']:
        assert marker in makefile, (name, marker)
assert 'firmware (>= 15.0)' in '\n'.join(control)
assert 'com.opa334.libsandy (>= 1.1.6-4)' in '\n'.join(control)
profile = plist('layout/Library/libSandy/PengSwitch_ReadOnly.plist')
assert profile['AllowedProcesses'] == ['*']
assert len(profile['Extensions']) == 2
assert {x['path'] for x in profile['Extensions']} == {
    '/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist',
    '/var/mobile/Library/Application Support/PengSwitch'}
assert all(x['type'] == 'file' and x['extension_class'] == 'com.apple.app-sandbox.read' for x in profile['Extensions'])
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
interface = (root / 'build-support/libsandy.tbd').read_text()
for marker in ['!tapi-tbd', 'tbd-version: 4', 'arm64-ios', 'arm64e-ios',
               '@rpath/libsandy.dylib', '_libSandy_applyProfile', '_libSandy_works']:
    assert marker in interface, marker
assert 'macos' not in interface and 'simulator' not in interface
from verify_features021 import verify as verify_features021
verify_features021(root)
print('PASS: 0.2.1 direct all-settings page, isolated preview, global app filter, read-only sandbox profile, async configuration, native events, smooth CALayer renderer, iOS15 dual-architecture targets. Device interaction NOT tested.')
