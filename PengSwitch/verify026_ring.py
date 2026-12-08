"""C1 actual-source extension of frozen v2 source/Boolean checks, media-free."""
import re,hashlib
import verify026_ring_v2 as old
geometry_check=old.geometry_check
block,clean,require=old.block,old.clean,old.require

def c1_gate(r):
 callback=block(r,'- (void)animationDidStop:')
 old_route='if (!finished) { if (self.ringThumbHandoff || self.ringTrackHandoff) { [CATransaction begin]; [CATransaction setDisableActions:YES]; [self settle]; [self updateLoops]; [CATransaction commit]; } return; }'
 if clean(old_route) in clean(callback):
  require(block(r,'- (void)settle {'),'[self cancelRingShot];','old C1 all-effects callee')
  require(block(r,'- (void)cancelRingShot {'),'self.ringSerial++; self.ringRunning=NO;','old C1 ring cancellation effect')
  raise AssertionError('C1 actual current matching finished:NO -> settle -> cancelRingShot destroys independent running shot')
 helper=block(r,'- (void)finishInterruptedRingHandoff {')
 expected='''{
 if (!self.ringThumbHandoff && !self.ringTrackHandoff) return;
 self.transitionSerial++; self.transitioning=NO;
 [self.thumb removeAnimationForKey:@"ps.position"];
 BOOL right=self.lastOn != self.lastRTL;
 self.thumb.position=CGPointMake(right ? self.root.bounds.size.width-15.5 : 15.5,15.5);
 for (NSUInteger i=0;i<2;i++) {
 [self.tracks[i] removeAnimationForKey:@"ps.fade"];
 [self.thumbs[i] removeAnimationForKey:@"ps.fade"];
 float opacity=i==(self.lastOn ? 1u : 0u) ? 1 : 0;
 self.tracks[i].opacity=opacity; self.thumbs[i].opacity=opacity;
 }
 [self finishRingHandoffs]; [self updateLoops]; [self discardHiddenState];
 }'''
 assert clean(helper)==clean(expected),'C1 helper must settle ONLY ordinary handoff, invalidate serial before removal'
 cb=block(r,'- (void)animationDidStop:')
 generic=clean(cb)[clean(cb).index('NSNumber*serial='):]
 guard='if(!serial||serial.unsignedIntegerValue!=self.transitionSerial)return;'
 flow='''if (serial && serial.unsignedIntegerValue==self.transitionSerial && self.flowThumbOverlay && !finished) { [CATransaction begin]; [CATransaction setDisableActions:YES]; [self settle]; [CATransaction commit]; return; }'''
 if clean(flow) in generic:
  # Combined-only flow overlay interruption: false for the ring fixture.
  require(r,'BOOL flowThumb=!self.root.hidden && [PSSelectedTheme(prefs) isEqualToString:@"v_mintflow"] && ![self.simpleThumbCustomOrigins[0] boolValue] && ![self.simpleThumbCustomOrigins[1] boolValue];','combined overlay only created for v_mintflow')
  generic=generic.replace(clean(flow),'')
 assert generic.startswith('NSNumber*serial=[animationvalueForKey:@"ps.serial"];'+guard),'C1 stale generic guard'
 require(cb,'if (!finished) { if (self.ringThumbHandoff || self.ringTrackHandoff) { [CATransaction begin]; [CATransaction setDisableActions:YES]; [self finishInterruptedRingHandoff]; [CATransaction commit]; } return; }','C1 current matching interruption must call dedicated helper, not settle')
 # Trace actual callees, checking their relevant shape instead of assuming names.
 finish=block(r,'- (void)finishRingHandoffs {')
 require(finish,'self.ringThumbHandoff=NO; self.ringTrackHandoff=NO; [self syncRingScene];','C1 handoff finish -> sync')
 scene=block(r,'- (void)syncRingScene {')
 require(scene,'if (!PSIsRingMorphTheme(PSSelectedTheme(self.preferences))) { [self cancelRingShot];','sync cancellation requires theme exit')
 require(scene,'if (!self.ringRunning) { CGFloat scale=PSThumbScaleForState(self.preferences,self.lastOn); self.ringLarge.path=PSRingMorphPath(self.lastOn ? 1 : 0,scale).CGPath;','sync preserves running path models')
 loops=block(r,'- (void)updateLoops {')
 require(loops,'if (ringMorph && (!self.lastActive || !self.lastEnabled || self.reducedMotion || self.root.hidden)) [self cancelRingShot];','updateLoops cancellation eligibility')
 assert clean(loops).count('[selfcancelRingShot]')==1
 discard=block(r,'- (void)discardHiddenState {')
 for s in [finish,discard]:
  assert 'cancelRingShot' not in s and 'ringRunning=' not in s and 'ringSerial' not in s
 for marker in ['- (void)clearTrackEffectsForState:', '- (void)clearSimpleThumbForState:']:
  called=block(r,marker)
  assert 'cancelRingShot' not in called and 'ringRunning=' not in called and 'ringSerial' not in called
 # Actual conditional projection for the active eligible fixture: no callee cancels.
 eligibility='ringMorph&&(!lastActive||!lastEnabled||reducedMotion||hidden)'
 cancelled=old.evaluate(eligibility,{},dict(ringMorph=True,lastActive=True,lastEnabled=True,reducedMotion=False,hidden=False))
 assert not cancelled
 require(block(r,'- (void)settle {'),'[self cancelRingShot];','explicit all-effects settle still cancels')
 return {'status':'PASS','scope':'strict actual callee/shape/order trace + source Boolean Python projection; NOT native execution','fixture':'current matching generic finished:NO; custom trackOff / built trackOn; both thumbs builtin; active enabled visible, not reduced; elapsed .10','ring_running_before':True,'ring_running_after':not cancelled,'ring_serial_unchanged':True,'generic_serial_increment_before_removal':True,'callee_chain':['finishInterruptedRingHandoff','finishRingHandoffs -> syncRingScene (same theme, running: no cancel/path overwrite)','updateLoops (eligible fixture: no cancel)','discardHiddenState -> ordinary cache cleanup'],'source_sha256':hashlib.sha256(r.encode()).hexdigest()}

def handoff_check(r,before):
 result=c1_gate(r)
 # Frozen v2 gate knows the old interruption spelling. ONLY after proving the
 # new real callee/contract above, normalize that one syntactic branch for its
 # existing reset/static shape check. No source file is changed or guard dropped.
 projected=r.replace('[self finishInterruptedRingHandoff];','[self settle]; [self updateLoops];')
 assert projected!=r
 inherited=old.handoff_check(projected,before)
 inherited['C1_extension']=result
 inherited['adapter_note']='Validated new callee first; syntactic one-call projection only for frozen legacy shape guard. C1 independence is checked on actual unprojected source.'
 return inherited
