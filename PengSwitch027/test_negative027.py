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
        assert not res.returncode and 'PASS: 0.2.8' in res.stdout,res.stderr
        return
    assert res.returncode and expected in res.stderr.splitlines()[-1], (expected,res.stdout,res.stderr[-600:])
    print('REJECT:',expected)

cases=[
 ('prefs/PSPrefs.m','PSNotifyCommit(); // reselect','// reselect','refresh on reselect'),
 ('PSTheme.h','for (NSString *scene in PSReferenceThemeNames())','for (NSString *scene in @[])','direct theme lookup'),
 ('prefs/PSPrefs.m','appliedToSwitch:self.toggles[@"enabled"]','appliedToSwitch:self.previewSwitch','use real switch'),
 ('Tweak.xm','PSUpdate(owner,animate);','PSUpdate(owner,YES);','conditional settle'),
 ('Tweak.xm','if (decoration->psIntent.trackingDepth) return;','','ordering: if (decoration->psIntent.trackingDepth)'),
 ('Tweak.xm','if (wasHidden && !root.hidden && renderActive) [decoration.renderer updateLoops];','','ordering: if (wasHidden'),
 ('Tweak.xm','if (!result && decoration) PSIntentCancelTracking(&decoration->psIntent);\n    PSUpdate(self,NO);','PSUpdate(self,NO);','ordering: if (!result && decoration) PSIntentCancelTracking'),
 ('Tweak.xm','if (decoration) PSIntentCancelTracking(&decoration->psIntent);\n    PSUpdate(self,NO);','PSUpdate(self,NO);','ordering: PSIntentCancelTracking'),
 ('PSTransitionIntent.h','s->trackingDepth=0; PSIntentClear(s);','PSIntentClear(s);','cancel depth'),
 ('PSRenderer.h','[keys addObject:@(rtl)];','[keys addObject:@NO];','ordering: if (PSIsReferenceTheme'),
 ('PSRenderer.h','(simple && !eye345) || ringMorph','simple || ringMorph','eye rotation'),
 ('prefs/PSPrefs.m','PSIsReferenceTheme(theme) ? PSRefDiameter(theme) : 27.0;','27.0;','ordering: PSIsReferenceTheme(theme) ? PSRefDiameter'),
 ('prefs/PSPrefs.m','self.previewStageHeightConstraint.constant = fit.height;','self.previewStageHeightConstraint.constant = 136;','ordering: self.previewStageHeightConstraint.constant'),
 ('prefs/PSPrefs.m','snapshot[@"enabled"] = @YES;','snapshot[@"enabled"] = @YES; PSWritePrefs(snapshot);','Preview must not persist'),
 ('PSTheme.h','@"purple", @"blue",','@"blue", @"purple",','legacy order'),
 ('PSReferenceThemes.h','ids=@[@"ref_pixel",','ids=@[@"ref_ring",','new theme order'),
 ('PSReferenceData.h','// pixel 0 track','// cat 0 track','scene order'),
 ('control','Version: 0.2.8','Version: 0.2.8\nVersion: 0.2.6','version field'),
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
