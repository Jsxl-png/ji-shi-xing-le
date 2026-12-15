#!/usr/bin/env python3
"""Candidate-aware cross-component contracts for a 0.2.8 staging tree."""
from pathlib import Path
import sys
root=Path(sys.argv[1]).resolve()
p=root/'PengSwitch' if (root/'PengSwitch').is_dir() else root
read=lambda n:(p/n).read_text()
tweak=read('Tweak.xm'); intent=read('PSTransitionIntent.h'); renderer=read('PSRenderer.h'); theme=read('PSTheme.h'); prefs=read('prefs/PSPrefs.m')
checks=[]
def ck(ok,msg):
    assert ok,msg; checks.append(msg)
ck('PSIntentStaticRefreshState' in tweak and 'applyPreferences:PSPrefs on:renderOn' in tweak,'tracking refresh applies static configuration using preserved render state')
ck('PSIntentHideRootForTracking(&decoration->psIntent,keepCustom)' in tweak and 'root.hidden=shouldHide || trackingHide;' in tweak and 'active:renderActive' in tweak,'non-custom drag hides overlay while custom-preserving themes may retain it')
ck('PSIntentHideRootForTracking(const PSTransitionIntent *s' in intent and 's->trackingDepth && !keepsCustomAppearance' in intent,'visibility follows production tracking depth')
ck('if (owner) PSUpdate(owner,animate);' in tweak and 'PSUpdate(owner,YES)' not in tweak,'queued final refresh always applies without unconditional animation')
ck('PSIntentCancelTracking(&decoration->psIntent);' in tweak and 'PSUpdate(self,NO);' in tweak and '[decoration scheduleRefresh];' in tweak[tweak.index('- (void)cancelTrackingWithEvent:'):],'cancel clears intent then synchronously and asynchronously settles')
ck('BOOL eye345=PSIsEye345Theme(PSSelectedTheme(self.preferences));' in renderer and 'BOOL suppressWholeThumbSpin=(simple && !eye345) || ringMorph || flowWholeThumb;' in renderer,'eye themes retain motif and receive shared thumb rotation')
ck('if (rotate && !suppressWholeThumbSpin && ![self.spin animationForKey:@"ps.rotate"])' in renderer,'global rotation toggle gates shared spin')
ck('CGAffineTransformMakeScale(3.456, 3.456)' in prefs and 'CGFloat scale = wide ? 2.4192 : 3.456;' in prefs,'native preview scale remains 180 percent with wide-track cap')
ck('[self addToggle:@"enabled"' in prefs and '@"开关控制台"' in prefs and '@"让每次切换，都合你心意。"' in prefs,'homepage text navigation and real master remain integrated')
print(f'PASS: {len(checks)} combined candidate contracts')
for x in checks: print(' - '+x)
