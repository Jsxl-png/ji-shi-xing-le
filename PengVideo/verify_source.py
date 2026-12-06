#!/usr/bin/env python3
"""Static regression gates only. Does not establish compilation or device support."""
import argparse, json, pathlib, plistlib, re
SCENES = ('lock', 'home', 'control', 'notification', 'notificationOptions', 'notificationClear', 'settings')
NEW = SCENES[3:]
VERSION = '0.3.0'
SUPPORT = {'lock':'retained', 'home':'retained', 'control':'retained',
           'notification':'optional-card-host', 'notificationOptions':'optional-non-default-action-buttons',
           'notificationClear':'not-implemented-keys-and-library-retained',
           'settings':'PSListController-standard-table-only'}
DISABLED_KEYS = { 'notificationClear'+suffix for suffix in ('Enabled','SoundEnabled','Volume') }
def require(ok, message):
    if not ok: raise ValueError(message)
def check_disabled_controls(items):
    disabled = [i for i in items if 'enabled' in i and not i['enabled']]
    require(len(disabled) == 3 and {i.get('key') for i in disabled} == DISABLED_KEYS
            and all(i.get('enabled') is False for i in disabled),
            'only notificationClear Enabled/SoundEnabled/Volume must be disabled; retain all library actions')
def check(repo, scheme='rootless'):
    require(scheme in ('rootless','roothide'), 'only rootless and native roothide')
    repo = pathlib.Path(repo).resolve(); p = repo / 'PengVideo'
    control = dict(line.split(': ', 1) for line in (p/'control').read_text().splitlines() if ': ' in line)
    require(control['Package'] == 'com.penggg.lockvideo' and control['Version'] == VERSION, 'control identity/version')
    require(control['Architecture'] == {'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[scheme], 'native package architecture')
    require('preferenceloader' in control['Depends'] and 'mobilesubstrate' in control['Depends'] and 'firmware (>= 15.0)' in control['Depends'], 'package dependencies')
    require('libsandy' not in control['Depends'].lower(), 'video does not use libSandy')
    info = plistlib.loads((p/'prefs/Info.plist').read_bytes())
    require(info['CFBundleShortVersionString'] == VERSION and info['CFBundleVersion'] == '6', 'prefs version/build must be 0.3.0/6')
    require(info['MinimumOSVersion'] == '15.0', 'prefs Info minimum OS must be 15.0')
    for file in (p/'Makefile', p/'prefs/Makefile'):
        text = file.read_text()
        require(re.search(r'iphone:clang:16\.5:15\.0\b', text), 'SDK/deployment target: '+str(file))
        require('arm64 arm64e' in text and 'rootless' in text, 'architecture/rootless: '+str(file))
    injection = plistlib.loads((p/'PengLockVideo.plist').read_bytes())['Filter']['Bundles']
    require(set(injection) == {'com.apple.springboard', 'com.apple.Preferences'} and len(injection) == 2, 'injection scope must be SpringBoard and Settings only')
    makefile = (p/'Makefile').read_text()
    require(re.search(r'INSTALL_TARGET_PROCESSES\s*[:?+]?=\s*SpringBoard\s+Preferences\b', makefile), 'restart targets must include SpringBoard and Preferences')
    runtime = (p/'Tweak.xm').read_text(); prefs = (p/'prefs/PVRootListController.m').read_text()
    require('mainScreen' not in runtime, 'known early UIKit startup regression')
    ctor = runtime.split('%ctor {', 1)
    require(len(ctor) == 2, 'missing runtime constructor')
    for forbidden in ('PVApplyConfiguration(', 'PVInstallAudioObservers(', 'PVRefreshSystemState(', 'PVReconcile(', 'dispatch_async('):
        require(forbidden not in ctor[1], 'constructor must not eagerly initialize: '+forbidden)
    for marker in ('PVLaunchObserved', 'PVRuntimeInitializing', 'PVRuntimeReady', 'PVBeginControlDismissal', '_playbackRequested == play', 'AVLayerVideoGravityResizeAspect;'):
        require(marker in runtime, 'legacy regression marker absent: '+marker)
    require('[player seekToTime:kCMTimeZero' not in runtime, 'legacy playback-position regression')
    items = plistlib.loads((p/'prefs/Resources/Root.plist').read_bytes())['items']
    check_disabled_controls(items)
    keys = {i.get('key') for i in items}; actions = {i['action'] for i in items if 'action' in i}
    def has_runtime_key(scene, suffix):
        # Runtime intentionally constructs card keys from a scene prefix. This
        # gate checks that source shape, not execution or effective mute logic.
        return ('@"'+scene+suffix+'"' in runtime or
                ('@"'+scene+'"' in runtime and 'stringByAppendingString:@"'+suffix+'"' in runtime))
    for scene in SCENES:
        for suffix in ('Enabled', 'SoundEnabled', 'Volume'):
            require(scene+suffix in keys, 'missing settings key '+scene+suffix)
            require(has_runtime_key(scene, suffix), 'runtime missing scene key '+scene+suffix)
        suffix = 'Path' if scene in SCENES[:3] else 'VideoPath'
        require(has_runtime_key(scene, suffix), 'runtime missing path '+scene+suffix)
        cap = scene[0].upper()+scene[1:]
        for op in ('import', 'preview', 'clear'):
            action = op+cap+'Video'
            require(action in actions and re.search(r'-\s*\(void\)\s*'+action+r'\b', prefs), 'missing action implementation '+action)
        library = 'show'+cap+'Library'
        require(library in actions and re.search(r'-\s*\(void\)\s*'+library+r'\b', prefs), 'missing independent library action '+library)
        require(re.search(r'@"'+scene+r'"', prefs), 'scene missing in prefs '+scene)
        indexed = {i.get('key'): i for i in items if 'key' in i}
        slider = indexed[scene+'Volume']
        require(slider.get('min') == 0 and slider.get('max') == 1, 'volume slider range '+scene)
        if scene in NEW:
            require(indexed[scene+'Enabled'].get('default') is False and indexed[scene+'SoundEnabled'].get('default') is False and slider.get('default') == 0, 'new scenes must default off/muted '+scene)
    require('PVVideoLibraryController' in prefs, 'old library UI removed')
    require(not any(re.match(r'(widget|media)(Enabled|VideoPath|SoundEnabled|Volume)$', str(k)) for k in keys), 'unapproved media/widget controls')
    require('AVLayerVideoGravityResizeAspect' in runtime and 'UIViewContentModeScaleAspectFit' in runtime, 'aspect fit regression')
    return {'passed':True, 'version':VERSION, 'scenes':SCENES, 'scene_contract':'configuration slots, not seven implemented renderers', 'support':SUPPORT, 'kind':'static-source-regression-only', 'compiled':False, 'device_tested':False,
            'limits':['Key/marker checks do not prove private hooks execute, lifecycle safety, audio behavior, or visual match.', 'Only a real CI build plus packaged Mach-O verification establishes a build.']}
def main():
    a = argparse.ArgumentParser(description=__doc__); a.add_argument('--repo', default=str(pathlib.Path(__file__).resolve().parent.parent)); a.add_argument('--scheme',choices=('rootless','roothide'),default='rootless'); args=a.parse_args()
    try: print(json.dumps(check(args.repo,args.scheme),ensure_ascii=False,indent=2))
    except Exception as e: a.exit(1, 'SOURCE CHECK FAILED: '+str(e)+'\n')
if __name__ == '__main__': main()
