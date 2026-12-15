#!/usr/bin/env python3
"""Mutation self-test. Check the reason, not just failure or a snapshot mismatch."""
from pathlib import Path
import subprocess,sys,shutil,tempfile,os
if not __debug__: raise RuntimeError('Requires assertions')
base=Path(__file__).resolve().parent
os.chdir(base)

def run(root,expected='',option=''):
    args=[sys.executable,'-B']+([option] if option else [])+['verify_source027.py',str(root)]
    res=subprocess.run(args,text=True,capture_output=True)
    if not expected:
        assert not res.returncode and 'PASS: 0.2.9' in res.stdout,res.stderr
        return
    assert res.returncode and expected in res.stderr.splitlines()[-1], (expected,res.stdout,res.stderr[-600:])
    print('REJECT:',expected)

cases=[
 ('Tweak.xm','if (tracking || commitPending) {','if (tracking) {','do not consume provisional state'),
 ('Tweak.xm','if (remaining>0) {','if (NO) {','ordering: remaining>0'),
 ('Tweak.xm','BOOL commitPending=objc_getAssociatedObject(control,&PSUserCommitPendingKey)!=nil;','BOOL commitPending=NO;','ordering: BOOL commitPending=objc_getAssociatedObject(control,&PSUserCommitPendingKey)!=nil;'),
 ('Tweak.xm','PSUserCommitPendingKey) doubleValue','0','ordering: PSUserCommitPendingKey) doubleValue'),
 ('Tweak.xm','- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {\n    // Set this BEFORE UIKit dispatches ValueChanged / target-action from %orig.\n    objc_setAssociatedObject(self,&PSUserCommitPendingKey,@(CACurrentMediaTime()+.08),OBJC_ASSOCIATION_RETAIN_NONATOMIC);\n    %orig;','- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {\n    %orig;\n    objc_setAssociatedObject(self,&PSUserCommitPendingKey,@(CACurrentMediaTime()+.08),OBJC_ASSOCIATION_RETAIN_NONATOMIC);','barrier must precede UIKit action dispatch'),

 ('Tweak.xm','PSUserTrackingKey,@YES','PSOtherTrackingKey,@YES','mark touch before native mutation'),
 ('Tweak.xm','if (!PSPrefs) PSRequestPreferences(YES);\n    [self scheduleRefresh];','if (!PSPrefs) PSRequestPreferences(YES);\n    [self nativeValueChanged:sender];','value changed refresh'),
 ('Tweak.xm','NSEC_PER_MSEC*10','NSEC_PER_MSEC*0','defer until touch ends'),
 ('PSRenderer.h','ordinary.duration=.25;','ordinary.duration=0;','026 clock'),
 ('PSRenderer.h','if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));','','reference position clock'),
 ('PSRenderer.h','fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;','fade.duration=.25;','reference fade clock'),
 ('PSReferenceRenderer.inc','double duration=PSRefTime(theme,PSSpeed(self.preferences));','double duration=.25;','reference shot clock'),
 ('PSReferenceMotion.h','return base*MIN(1.85,MAX(.64,speed/2.4));','return .25;','reference speed'),
 ('PSRenderer.h','if(reference17 && canAnimate)[self startReferenceShot];','','reference shot gate'),
 ('Tweak.xm','if (themeChanged && decoration.renderer.root.superlayer)','if (NO)','reload real theme'),
 ('Tweak.xm','if (!PSPrefs || ![PSPrefs isEqualToDictionary:snapshot])','if (YES)','duplicate signal'),
 ('prefs/PSPrefs.m','PSNotifyCommit(); // reselect','// reselect','refresh on reselect'),
 ('PSTheme.h','for (NSString *scene in PSReferenceThemeNames())','for (NSString *scene in @[])','direct theme lookup'),
 ('prefs/PSPrefs.m','appliedToSwitch:self.toggles[@"enabled"]','appliedToSwitch:self.previewSwitch','use real switch'),
 ('PSRenderer.h','[keys addObject:@(rtl)];','[keys addObject:@NO];','ordering: if (PSIsReferenceTheme'),
 ('PSRenderer.h','if (rotate && !simple && !ringMorph','if (rotate && !ringMorph','eye rotation'),
 ('prefs/PSPrefs.m','PSIsReferenceTheme(theme) ? PSRefDiameter(theme) : 27.0;','27.0;','ordering: PSIsReferenceTheme(theme) ? PSRefDiameter'),
 ('prefs/PSPrefs.m','self.previewStageHeightConstraint.constant = fit.height;','self.previewStageHeightConstraint.constant = 136;','ordering: self.previewStageHeightConstraint.constant'),
 ('prefs/PSPrefs.m','snapshot[@"enabled"] = @YES;','snapshot[@"enabled"] = @YES; PSWritePrefs(snapshot);','Preview must not persist'),
 ('PSTheme.h','@"purple", @"blue",','@"blue", @"purple",','legacy order'),
 ('PSReferenceThemes.h','ids=@[@"ref_pixel",','ids=@[@"ref_ring",','new theme order'),
 ('PSReferenceData.h','// pixel 0 track','// cat 0 track','scene order'),
 ('control','Version: 0.2.9','Version: 0.2.9\nVersion: 0.2.6','version field'),
 ('PSReferenceRenderer.inc','// Reference artwork','// Other artwork','source hash'),
]
with tempfile.TemporaryDirectory() as td:
    p=Path(td)/'probe';shutil.copytree(base/'PengSwitch',p);run(p)
    for name,old,new,why in cases:
        path=p/name; s=path.read_text(); assert s.count(old)==1,(name,old,s.count(old))
        try:
            path.write_text(s.replace(old,new));run(p,why)
        finally: path.write_text(s)
    q=p/'Unexpected.inc';q.write_text('// unexpected')
    run(p,'file inventory');q.unlink()
    run(p,'Validation refuses Python optimization','-O');run(p)
    print('PASS:',len(cases)+2,'negative checks and clean recheck')
