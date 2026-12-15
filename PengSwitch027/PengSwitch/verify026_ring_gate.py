"""Final23 scoped gate port, actual source only; no old tree/count assumptions."""
import re
from verify026_ring import geometry_check,handoff_check
from verify_simple3 import body
def gate(t,r,h):
 assert 'PSSimpleThemeNames()]] arrayByAddingObject:@"v_ringmorph"]' in t
 assert 'PSIsRingMorphTheme(theme)) return @"video.ringmorph"' in t
 toggle=re.search(r'BOOL ringToggle=([^;]+);',r)[1]
 for token in ['canAnimate','!imagesChanged','!self.root.hidden','ringTheme']: assert token in toggle
 can=re.search(r'BOOL canAnimate=([^;]+);',r)[1]
 for token in ['animated','onChanged','!reconfigured','!geometryChanged','self.lastActive','active','self.lastEnabled','enabled','!reduced']: assert token in can
 start=body(r[r.index('@implementation PS_RENDERER_CLASS'):],'- (void)startRingShotForState:')
 for token in ['self.root.hidden','!self.lastActive','!self.lastEnabled','self.reducedMotion']: assert token in start
 assert 'continuous' not in start
 cancel=body(r,'- (void)cancelRingShot {')
 assert cancel.index('self.ringSerial++')<cancel.index('removeAllAnimations')
 cb=body(r,'- (void)animationDidStop:')
 for token in ['!self.ringRunning','!=self.ringSerial','!=self.ringState','self.ringState!=(self.lastOn ? 1u : 0u)']: assert token in cb
 loops=body(r,'- (void)updateLoops {')
 assert '!matteFlow && !simple && !ringMorph' in loops
 assert 'rotate && !simple && !ringMorph' in loops
 assert '[self cancelRingShot]' in body(r,'- (void)settle {')
 scene=body(r,'- (void)syncRingScene {')
 for token in ['simpleThumbCustomOrigins[state]','trackCustomOrigins[state]','self.ringLarge.hidden=!builtThumb','self.ringSmall[i].hidden=!builtTrack','self.thumbs[i].contents=self.ringThumbHandoff && first.CGImage ? (__bridge id)first.CGImage : nil','self.neutralBaseImages[i]','if (!self.ringRunning)']: assert token in scene
 morph=body(h,'PSRingMorphPath(')
 assert 'i<16' in morph and 'addCurveToPoint:' in morph and 'PSRingMorphWindow' in morph
 assert 'bezierPathWithOvalInRect' not in morph and '[path closePath]' not in morph
 assert 'fillColor=UIColor.clearColor.CGColor' in h
 for token in ['r=8.5*scale','center=15.5','center=35.5','CGRectMake(5,5,17,17)','-3.5,12,7,7','2.5*scale','238/255.0','return .85*s/2.4']:
  assert token in h
 assert 'self.ringLarge.lineWidth=2.5*scale' in r
 assert 'self.ringSmall[i].lineWidth=2' in r
 assert 'travel=PSRingMorphClamp(t*.85/.50)' in h
 assert 'fade.keyTimes=@[@0,@(.15/.85),@(.53/.85),@1]' in h
 assert 'return .85*s/2.4' in h and h.count('repeatCount=0')==3
 assert 'done.repeatCount=0' in r
 for forbidden in ['CADisplayLink','NSTimer','dispatch_after','HUGE_VAL','AVPlayer','NSData','contentsOfFile','http://','https://']:
  assert forbidden not in h
 handoff_check(r,None)
 geometry_check(h)
 return True
