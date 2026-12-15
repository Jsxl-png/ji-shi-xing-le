"""Actual-final26 flow source checks ported from theme17-reference-v3. No old renderer/count equality gate."""
import re
def block(src,marker):
 st=src.index('{',src.index(marker));depth=0
 mask=re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"',lambda m:' '*len(m[0]),src)
 for i in range(st,len(src)):
  depth+=(mask[i]=='{')-(mask[i]=='}')
  if depth==0:return src[st:i+1]
 raise AssertionError('unbalanced '+marker)

def method(src,name):
 m=re.search(r'- \(void\)'+re.escape(name)+r'[^;{]*\{',src)
 assert m,'method '+name
 return block(src,m[0])

def check_source(s,v):
 checks=[]
 def ck(ok,name):
  assert ok,name
  checks.append(name)
 finite=block(s,'PSAnimateFlowTrackOnce(');apply=method(s,'applyPreferences:');loops=method(s,'updateLoops')
 ck('HUGE_VALF' not in finite and 'PSVLoop' not in finite,'finite-no-loop')
 ck('const CGFloat duration=.84;' in finite and 'PSSpeed' not in finite,'reference-fixed-track-duration')
 ck('@[outside,outside,overshoot,@0,@0]' in finite,'inward-only-endpoint-zero-translation')
 ck('@[@0,@0,@1,@1]' in finite,'persistent-endpoint-opacity-one')
 ck('leave=' not in finite and '@.96' not in finite,'no-idle-exit')
 ck(finite.count('repeatCount=0')==4 and finite.count('removedOnCompletion=YES')==4,'three-finite-travel-path-groups-plus-fades')
 ck('entry.animations=@[travel,length]' in finite and 'CGAffineTransformMake(1.65,0,0,1,anchor*(1-1.65),0)' in finite,'transient-stretch-preserves-width-y-and-final-path')
 ck('if (i==2)' in finite and finite.count('.delegate=')==1,'one-track-completion-owner')
 ck('BOOL on=state==1;' in finite and 'on ? -24.0 : 24.0' in finite,'on-off-inward-directions')
 ck('(on ? .38 : .40)+i*(on ? .12 : .085)' in finite,'staggered-absolute-seconds')
 ck('BOOL flowToggle=canAnimate && !imagesChanged && !self.root.hidden &&' in apply,'real-change-gated-trigger')
 ck(s.count('if (flowToggle) [self startFlowShotForState:')==1,'single-track-start-callsite')
 ck('startFlowShot' not in loops and 'PSAnimateFlowTrackOnce' not in loops,'no-idle-resume-start')
 ck('BOOL onChanged=self.configured && self.lastOn!=on;' in apply,'first-load-not-change')
 ck(apply.index('[self cancelFlowShot]')<apply.index('if (reconfigured) self.preferences='),'track-cancel-before-config')
 ck(apply.index('self.lastOn=on;')<apply.index('if (flowToggle) [self startFlowShot'),'consume-no-replay')
 start=method(s,'startFlowShotForState:')
 for g in ('self.flowRunning','index>1','self.root.hidden','!self.lastActive','!self.lastEnabled','self.reducedMotion','trackCustomOrigins[index]','trackImages[index]==NSNull.null','!base.CGImage'):
  ck(g in start,'track-start-guard-'+g)
 ck('simpleThumbCustomOrigins' not in start,'track-independent-of-thumb-origin')
 ck('continuous' not in start and 'rotate' not in start,'track-independent-of-user-loop-rotation')
 ck('PSAnimateFlowTrackOnce(fx,self,self.flowSerial,index);' in start,'fixed-duration-call')
 ck('if (![self.trackCustomOrigins[outgoing] boolValue] && base.CGImage)' in apply,'outgoing-custom-priority')
 thumb=apply[apply.index('BOOL flowThumb='):apply.index('NSMutableArray *haloImages=')]
 ck('v_mintflow' in thumb and 'simpleThumbCustomOrigins[0]' in thumb and 'simpleThumbCustomOrigins[1]' in thumb,'built-in-only-split-thumb')
 ck('trackCustomOrigins' not in thumb,'thumb-independent-of-track-origin')
 ck('reference.duration=.90;' in apply and 'ordinary.duration=.25;' in apply,'theme17-settle-only-exception')
 ck('fade.duration=.25;' in apply and 'fade.timingFunction=crossTiming;' in apply,'ordinary-color-crossfade')
 ck('[self.thumb addSublayer:overlay]' in apply and '[self.spin addSublayer:overlay]' not in apply,'core-lead-outside-spin')
 ck('corePresent.transform.m41' in apply and '+coreOffset*(1-h)' in apply,'rapid-core-presentation-continuity')
 ck(apply.index('self.transitionSerial++; self.transitioning=YES;')<apply.index('[self clearFlowThumb]'),'invalidate-thumb-before-removing-overlay')
 clear=method(s,'clearFlowThumb')
 ck('trackEffects' not in clear and 'flowSerial' not in clear,'thumb-cleanup-independent-of-track')
 ck(clear.index('contents=first.CGImage')<clear.index('[child removeAllAnimations]'),'restore-complete-thumb-before-removal')
 cancel=method(s,'cancelFlowShot')
 ck(cancel.index('self.flowSerial++')<cancel.index('[self clearTrackEffectsForState:'),'invalidate-track-before-removal')
 ck('[self clearFlowThumb];' in method(s,'settle'),'settle-clears-core')
 callback=method(s,'animationDidStop:')
 for g in ('!state','!self.flowRunning','flowSerial.unsignedIntegerValue!=self.flowSerial','state.unsignedIntegerValue!=self.flowState','self.flowState!=(self.lastOn ? 1u : 0u)'):
  ck(g in callback,'track-callback-'+g)
 ck(callback.index('@"ps.flow.serial"')<callback.index('@"ps.serial"'),'separate-delegate-dispatch')
 ck('serial.unsignedIntegerValue==self.transitionSerial && self.flowThumbOverlay && !finished' in callback,'current-thumb-interruption-fail-closed')
 ck('length=8.0+index*4.0' in v,'artwork-flow-path-geometry')
 return checks
