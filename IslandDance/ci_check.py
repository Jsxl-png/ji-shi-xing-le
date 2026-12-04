#!/usr/bin/env python3
"""Metadata and basic safety regression checks; not a substitute for a device test."""
import pathlib,plistlib,re
base=pathlib.Path(__file__).resolve().parent
control=(base/'control').read_text()
assert 'Package: com.penggg.islanddance\n' in control
assert 'Version: 0.1.0\n' in control
info=plistlib.loads((base/'prefs/Info.plist').read_bytes())
assert info['NSPrincipalClass']=='PengIslandDancePrefsController'
root=plistlib.loads((base/'prefs/Resources/Root.plist').read_bytes()); assert isinstance(root,dict) and isinstance(root['items'],list)
items=root['items']; assert len(items)>=8
entry=plistlib.loads((base/'layout/Library/PreferenceLoader/Preferences/PengIslandDance.plist').read_bytes())
assert entry['entry']['detail']==info['NSPrincipalClass']
assert 'RESOURCE_FILES = Info.plist' in (base/'prefs/Makefile').read_text()
s=(base/'Tweak.xm').read_text(); prefs=(base/'prefs/IslandDancePrefs.m').read_text()
assert 'UIScreen mainScreen' not in s, 'Avoid early screen access'
for marker in ('com.penggg.islanddance','AssetPath','ImageIO','CGImageSource'):
 assert marker in s,marker
for marker in ('PHPicker','AssetPath','com.penggg.islanddance/Reload'):
 assert marker in prefs,marker
for action in [i['action'].rstrip(':') for i in items if 'action' in i]:
 assert re.search(r'\b'+re.escape(action)+r'\s*[:{]',prefs),action
for file in base.rglob('*.plist'):plistlib.loads(file.read_bytes())
print('PASS metadata, settings actions, import and animation markers, no direct mainScreen call')
print('Settings items:',len(items),'actions:',len([i for i in items if 'action' in i]))
