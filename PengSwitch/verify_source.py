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
assert info['CFBundleShortVersionString'] == '0.1.1'
assert info['CFBundleVersion'] == '2'
items = plist('prefs/Root.plist')['items']
master = next(x for x in items if x.get('id') == 'PengSwitchEnabled')
assert master['default'] is False and master['cell'] == 'PSSwitchCell'
assert master['defaults'] == 'com.penggg.dynamicswitch' and master['key'] == 'enabled'
assert master['PostNotification'] == 'com.penggg.dynamicswitch/changed'
assert any(x.get('cell') == 'PSLinkCell' and x.get('detail') == 'PSCardController' for x in items)
prefs = (root / 'prefs/PSPrefs.m').read_text()
assert '@interface PSPrefsController : PSListController' in prefs
assert '@interface PSCardController : PSViewController' in prefs
principal = prefs.split('@implementation PSPrefsController', 1)[1].split('@end', 1)[0]
assert 'self.view =' not in principal and 'loadView' not in principal
assert 'loadSpecifiersFromPlistName:@"Root"' in principal
assert 'PSWritePrefs(next)' in principal and 'PSReadPrefs()' in principal
assert '@"enabled":@NO' in prefs
inspector = prefs.split('static BOOL PSInspectImage(', 1)[1].split('// Preview deliberately', 1)[0]
for fmt in ['public.png', 'public.jpeg', 'com.compuserve.gif']:
    assert fmt in inspector
assert 'if (!supported)' in inspector
resources = (root / 'prefs/Makefile').read_text()
assert 'PengSwitchPrefs_RESOURCE_FILES = Info.plist Root.plist' in resources
runtime = (root / 'Tweak.xm').read_text()
assert 'PSBool(PSPrefs,@"enabled",NO)' in runtime
assert '@interface PSDecoration : NSObject' in runtime
assert 'forControlEvents:UIControlEventValueChanged' in runtime
assert 'nativeValueChanged:' in runtime and 'scheduleRefresh' in runtime
assert 'strongSelf.owner' in runtime and 'PSUpdate(owner)' in runtime
assert 'dispatch_async(dispatch_get_main_queue()' in runtime
for marker in ['addSubview:', 'insertSubview:', 'bringSubviewToFront:', 'sendActionsForControlEvents:', 'hitTest:', 'userInteractionEnabled=', 'control.on=', 'setOn:!']:
    assert marker not in runtime, marker
assert 'PengSwitch.Decoration' in runtime and 'setDisableActions:YES' in runtime
assert '%hook UISwitch' in runtime and 'setOn:(BOOL)on animated:(BOOL)animated' in runtime
control = (root / 'control').read_text().splitlines()
assert 'Version: 0.1.1' in control and 'Architecture: iphoneos-arm64' in control
assert 'Author: 鹏gg' in control
filt = plist('PengSwitch.plist')
assert sorted(filt['Filter']['Bundles']) == ['com.apple.Preferences', 'com.apple.springboard']
print('PASS: 0.1.1 source contracts, opt-in default, controller chain, resources, native event path, CALayer-only decoration. Device interaction NOT tested.')
