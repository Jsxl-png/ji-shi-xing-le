#!/usr/bin/env python3
"""Source contract regression checks; NOT a substitute for real-device tests."""
if not __debug__:
    raise RuntimeError('Validation refuses Python optimization; assertions are mandatory')

import argparse, pathlib, plistlib, re, sys, json, hashlib
sys.dont_write_bytecode=True
here=pathlib.Path(__file__).resolve().parent
# Import from the local checker tree, never from the prepared tree under test.
sys.path.insert(0,str(here/'PengSwitch'))
from verify_features026 import KEYS23, LEGACY
from verify_features026 import (SCHEMES, SOURCE_ICON, REAL_USER_PATHS, variant_contract,
                                verify_entry, verify_profile)
import verify_final026 as final026
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--scheme', choices=SCHEMES, default='rootless')
parser.add_argument('source', nargs='?', type=pathlib.Path)
parser.add_argument('--root', type=pathlib.Path)
DESCRIPTION='可自定义全局开关的动态效果，支持40款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'
args = parser.parse_args()
scheme = args.scheme
contract = variant_contract(scheme)
root = args.root or args.source or here/'PengSwitch'
root = final026.clean_root(root)

def plist(name):
    return plistlib.loads((root / name).read_bytes())

info = plist('prefs/Info.plist')
entry = plist('layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist')['entry']
assert entry['isController'] is True and entry['cell'] == 'PSLinkCell'
assert entry['bundle'] == info['CFBundleExecutable'] == 'PengSwitchPrefs'
assert entry['detail'] == info['NSPrincipalClass'] == 'PSPrefsController'
assert info['CFBundleShortVersionString'] == '0.2.10'
assert info['CFBundleVersion'] == '15'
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
assert '@interface PengSwitchCoreDecoration : NSObject' in runtime
assert 'forControlEvents:UIControlEventValueChanged' in runtime
assert 'nativeValueChanged:' in runtime and 'scheduleRefresh' in runtime
assert 'decoration.queued=NO;' in runtime and 'if (!owner) { decoration.queued=NO; return; }' in runtime, 'queued event refresh'
assert 'owner.isTracking' in runtime and 'NSEC_PER_MSEC*10' in runtime, 'defer until touch ends'
update=runtime.split('static void PSUpdate(UISwitch *control) {',1)[1].split('\nstatic void PSRefreshAll(',1)[0]
assert 'if (tracking) {' in update and update.index('if (tracking) {') < update.index('applyPreferences:PSPrefs on:nativeOn'), 'do not consume provisional state'
assert 'if (live && changed) {' in update and 'if (!decoration.committing)' in update and update.index('[decoration scheduleRefresh];') < update.index('applyPreferences:PSPrefs on:nativeOn'), 'defer live state consumption'
assert 'animated:!attaching];' in update and 'animated:animated' not in runtime and 'PSUpdate(self,' not in runtime, 'host setter must not disable theme motion'
assert 'BOOL usableBounds=isfinite(bounds.origin.x)' in update and 'bounds.size.width>0 && bounds.size.height>0' in update and 'BOOL standard=' not in update, 'all valid UISwitch geometries'
assert 'PSUserCommitPendingKey' not in runtime and 'CACurrentMediaTime()+.08' not in runtime, 'no fixed commit deadline'
begin=runtime.split('- (BOOL)beginTrackingWithTouch:',1)[1].split('- (BOOL)continueTrackingWithTouch:',1)[0]
assert 'PSUserTrackingKey,@YES' in begin and begin.index('PSUserTrackingKey,@YES') < begin.index('%orig;'), 'mark touch before native mutation'
for sig,nextsig in [('- (void)endTrackingWithTouch:','- (void)cancelTrackingWithEvent:'),('- (void)cancelTrackingWithEvent:','- (void)setEnabled:')]:
    part=runtime.split(sig,1)[1].split(nextsig,1)[0]
    assert part.index('%orig;') < part.index('PSUserTrackingKey,nil') < part.index('scheduleRefresh'), 'finish touch before refresh'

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
policy=(root/'PSCommittedTransition.h').read_text()
assert 'int animationAllowed, int configured, int onChanged' in policy, 'committed animation helper signature'
assert 'return configured && onChanged && animationAllowed' in policy, 'committed animation helper policy'
assert 'PSShouldAnimateCommittedSwitchChange(animated,self.configured,onChanged,' in renderer, 'renderer uses tested transition gate'
assert 'invalidateImages' in renderer
assert 'setDisableActions:YES' in runtime
assert '%hook UISwitch' in runtime and 'setOn:(BOOL)on animated:(BOOL)animated' in runtime
control = (root / 'control').read_text().splitlines()
assert 'Version: 0.2.10' in control and ('Architecture: ' + contract['architecture']) in control
assert len([x for x in control if x.startswith('Architecture:')]) == 1, 'One native scheme-specific package architecture'
assert 'Author: 鹏gg' in control
assert any(x == 'Description: ' + DESCRIPTION for x in control), 'Exact Chinese candidate40 package description'
filt = plist('PengSwitchCore.plist')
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
        frameworks = {'PengSwitchCore_FRAMEWORKS': 'UIKit Foundation QuartzCore ImageIO'}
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

# 0.2.10-only contracts. This is a candidate preflight, not a FINAL026 call.
read=lambda name:(root/name).read_text(encoding='utf-8')
sha=lambda path:hashlib.sha256(path.read_bytes()).hexdigest()
assert [x for x in control if x.startswith('Version:')]==['Version: 0.2.10'], 'version field'
assert [x for x in control if x.startswith('Description:')]==['Description: '+DESCRIPTION]
assert control.count('Package: com.penggg.dynamicswitch')==1
assert 'Package: com.penggg.dynamicswitch'==control[0]
theme=read('PSTheme.h'); refs=read('PSReferenceThemes.h')
LEGACY.verify025_media_contracts(theme,prefs)
# Check ordered *actual* catalogue against both frozen IDs and new scope.
new=['ref_'+x for x in 'pixel circuit orbit vinyl cat ion lens iris bunny dots onoff yesno square liquid teeth crystal tunnel'.split()]
manifest=json.loads((here/'manifest.json').read_text())
assert manifest['ids']==new and manifest['themes']==17 and manifest['scenes']==68

def quoted(body): return re.findall(r'@"([^"\\]+)"',body)
def get(text,start,end):
    assert start in text, start
    tail=text.split(start,1)[1]; assert end in tail,end
    return tail.split(end,1)[0]
cat=get(theme,'PSThemeNames(void) {','\n}')
assert 'return [retained arrayByAddingObjectsFromArray:PSReferenceThemeNames()];' in cat, 'reference array appended'
assert '[PSVideoThemeNames() arrayByAddingObjectsFromArray:PSSimpleThemeNames()]] arrayByAddingObject:@"v_ringmorph"]' in cat
old=quoted(cat.split('arrayByAddingObjectsFromArray:',1)[0])
for h,func in [('PSVideoThemes.h','PSVideoThemeNames'),('PSSimpleThemes.h','PSSimpleThemeNames')]:
    old+=quoted(get(read(h),func+'(void) {','\n}'))
old.append('v_ringmorph')
assert old==list(KEYS23), 'legacy order'
assert quoted(get(refs,'ids=@[','];'))==new and len(set(old+new))==40, 'new theme order'
for fn in ('PSReferenceThemeDisplayNames','PSReferenceThemeDescriptions'):
    pairs=quoted(get(refs,fn+'(void) {','\n}'))
    assert pairs[::2]==new and len(set(pairs[1::2]))==17,fn
assert 'addEntriesFromDictionary:PSReferenceThemeDisplayNames()' in theme
assert 'PSReferenceRenderer.inc' in renderer and 'PSIsReferenceTheme(theme)' in theme
scene=read('PSReferenceData.h')
assert manifest['source_sha256'] in scene.splitlines()[1]
rows=re.findall(r'\{\d+,\d+\},\s*//\s*(\w+)\s+([01])\s+(track|thumb)',scene)
assert rows==[(k[4:],state,part) for k in new for state in '01' for part in ('track','thumb')],'scene order'
for src in (refs,theme,runtime,prefs,renderer,read('PSReferenceMotion.h'),read('PSReferenceRaster.h'),read('PSReferenceRenderer.inc')):
    assert not re.search(r'\bref_(ring|bulb|ivory|lightning)\b',src),'retired ID'

def ordered(body,*tokens):
    i=0
    for t in tokens:
        j=body.find(t,i); assert j>=0,'ordering: '+t
        i=j+len(t)
# Restrict each assertion to the implementation that actually owns it.
def method(text,sig):return get(text,sig,'\n}')
queue=method(runtime,'- (void)scheduleRefresh {')
ordered(queue,'if (self.queued) return;','self.queued=YES;','UISwitch *owner=decoration.owner;', 'if (!owner) { decoration.queued=NO; return; }', 'if (owner.isTracking) {', 'dispatch_after(', '[retry scheduleRefresh];','PSUserTrackingKey,nil','PengSwitchCoreDecoration *current=weakSelf;', 'current.committing=YES;', '@try { PSUpdate(switchControl); }', '@finally { current.committing=NO; }')
assert queue.count('dispatch_async(dispatch_get_main_queue()')==2, 'two-turn final read'
update=method(runtime,'static void PSUpdate(UISwitch *control) {')
ordered(update,'if (!control.window) {','[decoration.renderer stop]','BOOL tracking=control.isTracking ||', 'root.hidden=(tracking && !keepCustom)', 'if (tracking) {','return;','BOOL active=!root.hidden && appActive;', 'BOOL nativeOn=control.isOn;', 'if (live && changed) {','if (!decoration.committing)', '[decoration scheduleRefresh];', 'return;', 'applyPreferences:PSPrefs on:nativeOn', 'animated:!attaching', '[CATransaction commit]')
assert 'PSIntent' not in runtime and 'PSTransitionIntent' not in runtime, 'no speculative intent tokens'
assert 'layoutSubviews { %orig; PSUpdate(self); }' in runtime, 'layout refresh retained'
event=method(runtime,'- (void)nativeValueChanged:(UISwitch *)sender {')
assert '[self scheduleRefresh];' in event, 'value changed refresh'
assert 'BOOL canAnimate=PSShouldAnimateCommittedSwitchChange(animated,self.configured,onChanged,' in renderer, 'committed animation gate'
assert 'ordinary.duration=.25;' in renderer and 'bounce.duration=.30;' in renderer,'026 clock'
assert 'if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));' in renderer,'reference position clock'
assert 'fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;' in renderer,'reference fade clock'
assert 'return base*MIN(1.85,MAX(.64,speed/2.4));' in read('PSReferenceMotion.h'),'reference speed'
assert 'if(reference17 && canAnimate)[self startReferenceShot];' in renderer,'reference shot gate'
assert '_root.zPosition=1001;' in renderer and 'if (themeChanged && decoration.renderer.root.superlayer)' in runtime,'reload real theme'
assert 'if (!PSPrefs || ![PSPrefs isEqualToDictionary:snapshot])' in runtime and '[decoration scheduleRefresh];' in runtime.split('// A duplicate signal')[-1].split('postNotificationName:')[0], 'duplicate signal'
assert 'BOOL simple=PSIsSimpleTheme(PSSelectedTheme(self.preferences)) || PSIsEye345Theme(PSSelectedTheme(self.preferences));' in renderer,'eye rotation'
assert 'if (rotate && !simple && !ringMorph && !flowWholeThumb' in renderer,'eye rotation'
assert 'double duration=PSRefTime(theme,PSSpeed(self.preferences));' in read('PSReferenceRenderer.inc'), 'reference shot clock'
ordered(renderer,'if (PSIsReferenceTheme(PSSelectedTheme(prefs))) [keys addObject:@(rtl)];','BOOL imagesChanged=', 'self.lastOn=on; self.lastRTL=rtl;', '[self loadState:on];','BOOL mirror=keepCustom && rtl && ![self.trackCustomOrigins[i] boolValue];')
assert 'PSRefRaster(reference,on,NO,-1,self.lastRTL)' in renderer

assert prefs.count('[self addToggle:@"enabled"')==1,'one master'
hero=method(prefs,'- (void)addNavigationHero {')
for t in ('开关控制台','让每次切换，都合你心意。','外观设置','addToggle:@"enabled"','to:content'): assert t in hero,t
for t in ('0xEDF1F8','0xFEFEFE','0x6965D9','UIUserInterfaceStyleLight','minimumValue = .6','maximumValue = 8',
          'minimumValue = 60','maximumValue = 180','CFBundleShortVersionString','showsMenuAsPrimaryAction = YES',
          '@"◒"','鹏的动态开关 · 鹏gg','让每一次切换，都有自己的光。','@[footerMark, footerMotto, footerVersion]',
          'self.previewSwitch.widthAnchor constraintEqualToConstant:51','self.previewSwitch.heightAnchor constraintEqualToConstant:31'):
    assert t in prefs,t
assert '使用说明' not in prefs and 'PSNavigationEmblem()' not in hero and '鹏gg' not in hero
assert 'PSWritePrefs(' not in method(prefs,'- (void)refreshPreview {')
layout=method(prefs,'- (void)updatePreviewLayout {')
ordered(layout,'CGFloat scale = wide ? 2.4192 : 3.456;', 'PSIsReferenceTheme(theme) ? PSRefDiameter(theme) : 27.0;',
        'PSPreviewFitForTrack(track.width, scale, diameter,', 'PSThumbScaleForState(previewPreferences, YES)',
        'PSThumbScaleForState(previewPreferences, NO)', 'CGRectGetWidth(self.previewStage.bounds)',
        'scale = fit.scale;', 'self.previewStageHeightConstraint.constant = fit.height;', 'CGAffineTransformMakeScale(scale, scale)')
assert 'self.previewStageHeightConstraint.active = YES;' in prefs
assert 'PSRefRaster(theme, on, NO, -1, YES)' in prefs and 'UIImageOrientationUpMirrored' in prefs
assert 'fmax(onScale,offScale)' in read('prefs/PSPreviewFit.h')
# Validate the unchanged 026 protected portions independently. Two packaging
# plists are checked above per scheme and pinned to exact bytes below.
changed={'PSTheme.h','PSRenderer.h','Tweak.xm','prefs/PSPrefs.m'}
for n,h in final026.binding()['protected_sha256'].items():
    if scheme=='roothide' and n.startswith('layout/'): continue
    assert (sha(root/('PengSwitchCore.plist' if n=='PengSwitch.plist' else n))!=h)==(n in changed),('unexpected delta vs 026',n)
assert 'TWEAK_NAME = PengSwitchCore\n' in read('Makefile') and not (root/'PengSwitch.plist').exists()
assert 'PengSwitchCoreRenderer' in renderer and 'PengSwitchCoreDecoration' in runtime
assert 'PSRefreshAll();' in runtime and 'postNotificationName:@"PengSwitchCoreDidApply"' in runtime
assert 'for (NSString *scene in PSReferenceThemeNames())' in theme, 'direct theme lookup'
assert 'r.imageKeys.firstObject' in runtime and 'r.root.superlayer!=control.layer' in runtime
assert 'PengSwitchCoreCommit' in prefs and 'PengSwitchCoreCommit' in runtime
assert 'PSNotifyCommit(); // reselect' in prefs, 'refresh on reselect'
assert 'CFBundleVersion' in prefs and 'Build %@' in prefs and '0.2.10 (15)' in runtime
assert 'appliedToSwitch:self.toggles[@"enabled"]' in prefs, 'use real switch'
# This is a local snapshot lock, NOT an independent release approval.
LOCK_SHA256='2fa32add8529343d2d8c3f016e306018fb69592515319b6371ad70d2332c2a2e'
lockfile=here/'source-lock027.json'
assert sha(lockfile)==LOCK_SHA256,'unexpected source lock'
lock=json.loads(lockfile.read_bytes())
expected={**lock['common'],**lock[scheme]}
actual={f.relative_to(root).as_posix():sha(f) for f in root.rglob('*') if f.is_file() and not (f.parent.name=='__pycache__' and f.suffix=='.pyc')}
assert set(actual)==set(expected),('file inventory',sorted(set(actual)^set(expected)))
assert actual==expected,('source hash',sorted(k for k in actual if actual[k]!=expected[k]))
print(f'PASS: 0.2.10 build 15 {scheme} source preflight; 23+17 IDs, 68 scenes, media/UI, motion and {len(actual)} locked files; not package or device validation')
