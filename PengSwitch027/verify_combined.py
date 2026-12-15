#!/usr/bin/env python3
"""Candidate-aware cross-component contracts for a 0.2.9 staging tree."""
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
ck('PSUpdate(owner,YES);' in tweak and 'layoutSubviews { %orig; PSUpdate(self,YES); }' in tweak,'legacy layout refresh retained')
ck('owner.isTracking || [objc_getAssociatedObject(owner,&PSUserTrackingKey) boolValue]' in tweak and 'NSEC_PER_MSEC*10' in tweak,'wait until native touch completion')
ck('if (tracking || commitPending) {' in tweak and 'applyPreferences:PSPrefs on:control.isOn' in tweak,'freeze visuals through touch and app write-back')
ck('PSUserTrackingKey,@YES' in tweak and 'endTrackingWithTouch:' in tweak and '[decoration scheduleRefresh];' in tweak,'refresh after end/cancel tracking')
ck('ordinary.duration=.25;' in renderer and 'bounce.duration=.30;' in renderer,'026 travel and bounce')
ck('if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));' in renderer and 'fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;' in renderer and 'double duration=PSRefTime(theme,PSSpeed(self.preferences));' in read('PSReferenceRenderer.inc'),'028 per-theme travel, fade and shots')
ck('if (rotate && !simple && !ringMorph && !flowWholeThumb' in renderer,'026 rotation')
ck('CGAffineTransformMakeScale(3.456, 3.456)' in prefs and 'CGFloat scale = wide ? 2.4192 : 3.456;' in prefs,'native preview scale remains 180 percent with wide-track cap')
ck('[self addToggle:@"enabled"' in prefs and '@"开关控制台"' in prefs and '@"让每次切换，都合你心意。"' in prefs,'homepage text navigation and real master remain integrated')
print(f'PASS: {len(checks)} combined candidate contracts')
for x in checks: print(' - '+x)
