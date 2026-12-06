#!/usr/bin/env python3
"""Prepare metadata in an isolated native build copy; never convert binaries."""
import argparse, pathlib, re, plistlib, json
p=argparse.ArgumentParser(); p.add_argument('source'); p.add_argument('--scheme',choices=('rootless','roothide'),required=True); a=p.parse_args()
r=pathlib.Path(a.source).resolve(); control=r/'control'
text=control.read_text(); expected={'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[a.scheme]
if not re.search(r'^Package: com.penggg.lockvideo$',text,re.M): raise SystemExit('wrong source')
if not re.search(r'^Architecture: iphoneos-arm64$',text,re.M): raise SystemExit('requires fresh ordinary rootless source')
if 'libsandy' in text.lower(): raise SystemExit('unexpected libSandy dependency')
entry=plistlib.loads((r/'layout/Library/PreferenceLoader/Preferences/PengLockVideo.plist').read_bytes())['entry']
if entry.get('bundle')!='PengVideoPrefs' or entry.get('detail')!='PVRootListController': raise SystemExit('wrong settings entry')
# Current entry is bundle-relative and has no icon/bundlePath: no variant rewrite needed.
if any(k in entry for k in ('icon','bundlePath')): raise SystemExit('new icon/path needs explicit scheme review')
control.write_text(re.sub(r'^Architecture: iphoneos-arm64$', 'Architecture: '+expected,text,flags=re.M))
print(json.dumps({'scheme':a.scheme,'architecture':expected,'native_build_required':True,'entry':'bundle-relative','binaries_converted':False}))
