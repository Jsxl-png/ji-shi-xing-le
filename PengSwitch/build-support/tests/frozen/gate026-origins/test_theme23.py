#!/usr/bin/env python3
"""Theme23 NON-NATIVE source/spec/analytic checks, never an iOS build or render.
Usage: python3 evidence/test_theme23.py [candidate-directory]
Negative controls run against in-memory mutations, not files or old validators.
"""
import pathlib,re,sys,json,math,subprocess
from geometry_model import path,sample,master,window
from v2_checks import geometry_check,handoff_check
ROOT=pathlib.Path(__file__).resolve().parents[1]
C=pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else ROOT/'candidate'
B=ROOT/'before'
def read(p): return p.read_text()
def body(text,marker):
 start=text.index(marker); a=text.index('{',start); depth=1; i=a+1
 # Source here has no brace characters in string/comment literals in these bodies.
 while depth:
  depth+=(text[i]=='{')-(text[i]=='}'); i+=1
 return text[a:i]
def strings(text): return re.findall(r'@"([^"\n]*)"',text)
def registry(d):
 t=read(d/'PSTheme.h'); v=read(d/'PSVideoThemes.h'); s=read(d/'PSSimpleThemes.h')
 b=body(t,'PSThemeNames(void)'); names=strings(b)
 oldvideo=strings(body(v,'PSVideoThemeNames(void)')); simple=strings(body(s,'PSSimpleThemeNames(void)'))
 return names[:-1]+oldvideo+simple+names[-1:] if 'arrayByAddingObject:' in b else names+oldvideo+simple
T=read(C/'PSTheme.h'); R=read(C/'PSRenderer.h'); H=read(C/'PSRingMorphTheme.h')
assert len(registry(B))==23
assert registry(C)==registry(B)
assert registry(C)[21:]==['m_dualring','v_ringmorph']
assert len(set(registry(C)))==23
assert '@"双环流转"' in T and '@"video.ringmorph"' in T
# All old files except these TWO existing headers are byte-for-byte protected.
def files(d): return [pathlib.Path(p) for p in subprocess.check_output(['rg','--files','--hidden','--no-ignore',str(d)],text=True).splitlines()]
changed=[p.relative_to(B).as_posix() for p in files(B) if p.read_bytes()!=(C/p.relative_to(B)).read_bytes()]
assert sorted(changed)==['PSRenderer.h'],changed
extra=sorted(p.relative_to(C).as_posix() for p in files(C) if not (B/p.relative_to(C)).exists())
assert extra==[],extra
BR=read(B/'PSRenderer.h')
for marker in ['PSAnimateFlowTrackOnce(', '- (void)cancelFlowShot {','- (void)startFlowShotForState:(NSUInteger)index {','PSAnimateVideoTrackEffects(']:
 assert body(R,marker)==body(BR,marker),marker
# Source contracts are tested as functions so negative controls must fail the SAME checks.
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
 handoff_check(r,BR)
 geometry_check(h)
 return True
assert gate(T,R,H)
mutations=[('wrong registry position',T.replace('PSSimpleThemeNames()]] arrayByAddingObject:@"v_ringmorph"]','[PSSimpleThemeNames() arrayByAddingObject:@"v_ringmorph"]]'),R,H),
 ('ungated toggle',T,R.replace('BOOL ringToggle=canAnimate &&','BOOL ringToggle=YES &&'),H),
 ('late serial invalidation',T,R.replace('self.ringSerial++; self.ringRunning=NO;','self.ringRunning=NO;'),H),
 ('stale callback accepted',T,R.replace('ringSerial.unsignedIntegerValue!=self.ringSerial','ringSerial.unsignedIntegerValue==self.ringSerial'),H),
 ('custom thumb overwritten',T,R.replace('self.ringLarge.hidden=!builtThumb','self.ringLarge.hidden=NO'),H),
 ('custom track overwritten',T,R.replace('self.ringSmall[i].hidden=!builtTrack','self.ringSmall[i].hidden=NO'),H),
 ('generic rotation revived',T,R.replace('rotate && !simple && !ringMorph','rotate && !simple'),H),
 ('infinite morph',T,R,H.replace('path.repeatCount=0','path.repeatCount=HUGE_VALF')),
 ('wrong delay',T,R,H.replace('@(.53/.85)','@(.25/.85)')),
 ('topology changed',T,R,H.replace('i<16','i<4'))]
# Old ten controls remain verbatim with their original meaning; add independent
# B1 target reversions and F2 source mutations, all rejected by the same gate.
assert len(mutations)==10
mutations += [
 ('B1 independently revert early .100 target 1.17 to 1.25',T,R,H.replace('1.17','1.25')),
 ('B1 independently revert early .167 target 1.28 to 1.48',T,R,H.replace('1.28','1.48')),
 ('F2 missing large handoff mask',T,R.replace('self.ringLarge.hidden=!builtThumb || self.ringThumbHandoff','self.ringLarge.hidden=!builtThumb'),H),
 ('F2 missing small handoff mask',T,R.replace('self.ringSmall[i].hidden=!builtTrack || self.ringTrackHandoff','self.ringSmall[i].hidden=!builtTrack'),H),
 ('F2 stale generic serial check removed',T,R.replace('!serial || serial.unsignedIntegerValue!=self.transitionSerial','!serial'),H),
 ('F2 built thumb bitmap omitted during handoff',T,R.replace('self.ringThumbHandoff && first.CGImage ? (__bridge id)first.CGImage : nil','nil'),H),
 ('F2 full track bitmap omitted during handoff',T,R.replace('self.ringTrackHandoff ? self.trackImages[i] : self.neutralBaseImages[i]','self.neutralBaseImages[i]'),H),
 ('F2 thumb handoff provenance inverted',T,R.replace('ringSourceBuiltin != ![self.simpleThumbCustomOrigins[destination] boolValue]','ringSourceBuiltin == ![self.simpleThumbCustomOrigins[destination] boolValue]'),H),
 ('F2 transition serial invalidation removed',T,R.replace('self.transitionSerial++; self.transitioning=YES;','self.transitioning=YES;'),H),
 ('F2 finish fails reset',T,R.replace('self.ringThumbHandoff=NO; self.ringTrackHandoff=NO;\n    // Caller','self.ringThumbHandoff=YES; self.ringTrackHandoff=NO;\n    // Caller'),H)]
negative_results=[]
for name,t,r,h in mutations:
 assert (t,r,h)!=(T,R,H),('mutation did not alter source',name)
 try: gate(t,r,h)
 except (AssertionError,ValueError) as exc:
  negative_results.append({'name':name,'status':'REJECTED','reason':str(exc),'exception':type(exc).__name__})
 else: raise AssertionError('negative control survived: '+name)
# Analytic path checks. This is a Python port, NOT native CA interpolation.
for scale in [.6,1,1.8]:
 for p,center in [(0,15.5),(1,35.5)]:
  pts=path(p,scale); assert len(pts)==49 # M + 16*3 control/end points
  assert math.dist(pts[0],pts[-1])<1e-10
  for x,y in sample(pts): assert abs(math.hypot(x-center,y-15.5)-8.5*scale)<.02
for u in [1,1.08]:
 assert math.dist(master(u-1e-8,8.5),master(u+1e-8,8.5))<2e-6
 assert math.dist(master(u-1e-8,8.5,True),master(u+1e-8,8.5,True))<2e-4
for p in [i/100 for i in range(101)]:
 assert len(path(p))==49
 assert all(math.isfinite(c) for point in path(p) for c in point)
# Measured open endpoints from independent report; tolerance 1.5 nominal units.
for t,ends in [(.233,[(7.1,15.7),(42.2,10)]),(.267,[(12.4,7.3),(32.4,7.7)])]:
 pts=path(t/.50)
 assert math.dist(pts[0],ends[0])<1.5,(t,pts[0])
 assert math.dist(pts[-1],ends[1])<1.5,(t,pts[-1])
 assert math.dist(pts[0],pts[-1])>10 # Must be open, not a translating oval.
# Main bridge slopes down in both directions. Reverse is p -> 1-p, no mirror.
a,b=master(1,8.5),master(1.08,8.5)
assert b[0]>a[0] and b[1]>a[1]
assert math.dist(path(.466)[0],path(.466)[-1])>20
for speed in [.6,2.4,8]:
 factor=speed/2.4
 assert abs(.85*factor-(.50*factor+.35*factor))<1e-12
 assert .15*factor<.50*factor<.53*factor<.85*factor
# Explicit state-machine SPEC checks: not execution of the Objective-C runtime.
class Shot:
 def __init__(self): self.serial=0; self.running=False; self.state=0
 def cancel(self):
  if self.running: self.serial+=1; self.running=False
 def toggle(self,state,real=True,active=True,enabled=True,reduced=False,visible=True,can=True,continuous=True):
  self.cancel(); self.state=state
  if real and active and enabled and not reduced and visible and can:
   self.serial+=1; self.running=True
  return self.serial
 def callback(self,serial,state):
  if self.running and serial==self.serial and state==self.state: self.cancel()
s=Shot(); s.toggle(0,real=False); assert not s.running
old=s.toggle(1,continuous=False); assert s.running
new=s.toggle(0,continuous=False); s.callback(old,1); assert s.running and s.serial==new
s.callback(new,1); assert s.running
s.callback(new,0); assert not s.running
for kw in [dict(active=False),dict(enabled=False),dict(reduced=True),dict(visible=False),dict(can=False),dict(real=False)]:
 s.toggle(1,**kw); assert not s.running
result={'status':'PASS','scope':'NON-NATIVE source/spec/analytic only; no compile, UIKit, CA, Logos or pixel-perfect claim',
 'registry':registry(C),'protected_existing_files':len(files(B))-1,
 'changed_existing':changed,'new_source':extra,'source_negative_controls':[m[0] for m in mutations],
 'source_negative_control_results':negative_results,
 'B1':geometry_check(H),'F2':handoff_check(R,BR),
 'geometry':'16 cubics at 101 phases; .6/1/1.8 scales; closed endpoints; C1 bridge; measured open-end constraints',
 'timing_default_seconds':{'large':.50,'old_small_out':.15,'new_small_start':.53,'new_small_full':.85}}
print(json.dumps(result,ensure_ascii=False,indent=2))
