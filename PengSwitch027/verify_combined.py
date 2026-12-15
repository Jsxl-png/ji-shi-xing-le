#!/usr/bin/env python3
"""Candidate-aware cross-component contracts for 0.2.10 / Build 15."""
from pathlib import Path
import sys
root=Path(sys.argv[1]).resolve()
p=root/'PengSwitch' if (root/'PengSwitch').is_dir() else root
read=lambda n:(p/n).read_text()
tweak=read('Tweak.xm'); renderer=read('PSRenderer.h'); theme=read('PSTheme.h'); prefs=read('prefs/PSPrefs.m')
checks=[]
def ck(ok,msg):
    assert ok,msg; checks.append(msg)
ck('PSIntent' not in tweak and 'PSTransitionIntent' not in tweak,'no speculative intent tokens')
ck('PSUpdate(owner);' in tweak and 'layoutSubviews { %orig; PSUpdate(self); }' in tweak,'common global refresh path')
ck('owner.isTracking' in tweak and 'NSEC_PER_MSEC*10' in tweak,'wait only while native touch tracking continues')
ck('if (live && changed) {' in tweak and 'if (!decoration.committing)' in tweak and 'current.committing=YES;' in tweak,'preserve old renderer state until final coalesced read')
ck('dispatch_async(dispatch_get_main_queue(), ^{' in tweak and 'PSUpdate(switchControl);' in tweak,'coalesce native final state on main queue')
ck('PSShouldAnimateCommittedSwitchChange(animated,self.configured,onChanged,' in renderer and 'animated:!attaching];' in tweak,'animate committed states despite host nonanimated setters')
ck('usableBounds' in tweak and 'BOOL standard=' not in tweak,'adapt valid UIKit switch geometry across apps')
ck('0.2.10 (15)' in tweak,'runtime build status updated')
ck('ordinary.duration=.25;' in renderer and 'bounce.duration=.30;' in renderer,'026 travel and bounce')
ck('if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));' in renderer and 'fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;' in renderer and 'double duration=PSRefTime(theme,PSSpeed(self.preferences));' in read('PSReferenceRenderer.inc'),'028 per-theme travel, fade and shots')
ck('if (rotate && !simple && !ringMorph && !flowWholeThumb' in renderer,'026 rotation')
ck('CGAffineTransformMakeScale(3.456, 3.456)' in prefs and 'CGFloat scale = wide ? 2.4192 : 3.456;' in prefs,'native preview scale remains 180 percent with wide-track cap')
ck('[self addToggle:@"enabled"' in prefs and '@"开关控制台"' in prefs and '@"让每次切换，都合你心意。"' in prefs,'homepage text navigation and real master remain integrated')
print(f'PASS: {len(checks)} combined candidate contracts')
for x in checks: print(' - '+x)
