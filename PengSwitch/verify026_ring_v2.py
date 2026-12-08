"""EXTERNAL v2 SOURCE/Python MODEL checks; NOT Objective-C/CA/UIKit execution."""
import re, math, ast
from verify026_geometry import master
import hashlib

def clean(s):
 s=re.sub(r'/\*.*?\*/|//[^\n]*','',s,flags=re.S)
 return re.sub(r'\s+','',s)
def block(s,marker):
 s=s[s.index('@implementation PS_RENDERER_CLASS'):] if '@implementation PS_RENDERER_CLASS' in s else s
 a=s.index('{',s.index(marker)); i=a+1; depth=1
 while depth:
  depth+=(s[i]=='{')-(s[i]=='}'); i+=1
 return s[a:i]
def require(s,fragment,label):
 assert clean(fragment) in clean(s),label

def geometry_check(h):
 # These shape constraints bind the independent analytic port to production.
 for fragment in [
  'if (u<=1) { angle=2*M_PI*u-.30; omega=2*M_PI; center=15.5; }',
  'else if (u>=1.08) { angle=M_PI-.30-2*M_PI*(u-1.08); omega=-2*M_PI; center=35.5; }',
  'CGFloat p=PSRingMorphClamp(progress), r=8.5*scale;',
  'CGFloat first=PSRingMorphWindow(p,NO), last=PSRingMorphWindow(p,YES);',
  'CGFloat step=(last-first)/16.0;',
  'CGFloat t=(p-knots[i-1])/(knots[i]-knots[i-1]);',
  'CGFloat value=values[i-1]+(values[i]-values[i-1])*t;',
  'return leading ? 1+(value-1)*1.08 : value*1.08;',
  'CGFloat t=time.doubleValue, travel=PSRingMorphClamp(t*.85/.50);',
  'CGFloat p=on ? travel : 1-travel;',
  '[paths addObject:(__bridge id)PSRingMorphPath(p,scale).CGPath];',
  'path.values=paths; path.keyTimes=times; path.duration=duration;',
  'path.calculationMode=kCAAnimationLinear; path.repeatCount=0;']:
  require(h,fragment,'geometry source shape: '+fragment)
 def array(name):
  m=re.search(r'const CGFloat '+name+r'\[\]=\{([^}]+)\}',h); assert m,name
  return [float(x) for x in m[1].split(',')]
 knots,ends=array('knots'),array('ends')
 assert len(knots)==len(ends)==10 and all(a<b for a,b in zip(knots,knots[1:]))
 times=re.search(r'NSArray<NSNumber \*> \*times=@\[([^;]+)\];',h)[1]
 actual_times=[0 if x=='@0' else .85 if x=='@1' else float(re.fullmatch(r'@\(([^/]+)/\.85\)',x)[1]) for x in times.split(',')]
 def leading(p):
  for i in range(1,len(knots)):
   if p<=knots[i]:
    v=ends[i-1]+(ends[i]-ends[i-1])*(p-knots[i-1])/(knots[i]-knots[i-1])
    return master(1+(v-1)*1.08,8.5)
  return master(2.08,8.5)
 rows=[]
 for elapsed,observed,reverse_elapsed in [(.100,(30.18,22.40),.400),(.167,(36.40,23.73),.333)]:
  assert elapsed in actual_times and reverse_elapsed in actual_times,'must be actual production keyframes'
  # Production time is normalized by .85; p=travel or 1-travel.
  t=elapsed/.85; p=min(1,max(0,t*.85/.50))
  tr=reverse_elapsed/.85; pr=1-min(1,max(0,tr*.85/.50))
  assert abs(p-pr)<1e-12
  forward,reverse=leading(p),leading(pr)
  delta=math.dist(forward,observed)
  assert delta<.9,('B1 measured early leading endpoint',elapsed,forward,delta)
  assert math.dist(reverse,observed)<.9,('B1 reverse counterpart',reverse_elapsed,reverse)
  rows.append({'forward_elapsed':elapsed,'reverse_elapsed':reverse_elapsed,'progress':p,'measured':observed,'authored':forward,'reverse_authored':reverse,'delta_nominal':delta,'tolerance_nominal':.9})
 return {'production_times_seconds':actual_times,'early_endpoint_checks':rows,'scope':'source-derived analytic values at explicit keyframes; not native interpolation'}

def evaluate(expression, replacements, values):
 # Strictly whitelisted Boolean-expression projection, never eval raw ObjC.
 text=expression
 for source,dest in sorted(replacements.items(),key=lambda x:-len(x[0])):
  text=text.replace(source,dest)
 text=text.replace('&&',' and ').replace('||',' or ')
 text=re.sub(r'!([A-Za-z_]\w*)',r'(not \1)',text)
 tree=ast.parse(text.strip(),mode='eval')
 allowed=(ast.Expression,ast.BoolOp,ast.UnaryOp,ast.Compare,ast.Name,ast.Load,ast.And,ast.Or,ast.Not,ast.NotEq,ast.Eq,ast.Lt,ast.Constant)
 assert all(isinstance(n,allowed) for n in ast.walk(tree)),text
 assert all(n.id in values for n in ast.walk(tree) if isinstance(n,ast.Name)),text
 return bool(eval(compile(tree,'<validated production Boolean projection>','eval'),{'__builtins__':{}},values))

def handoff_check(r,before):
 apply=block(r,'- (void)applyPreferences:'); scene=block(r,'- (void)syncRingScene {')
 finish=block(r,'- (void)finishRingHandoffs {'); settle=block(r,'- (void)settle {')
 cb=block(r,'- (void)animationDidStop:'); start=block(r,'- (void)startRingShotForState:')
 compact=clean(apply); expressions={}
 expected={
 'ringThumbHandoff':'ringSourceBuiltin!=![self.simpleThumbCustomOrigins[destination]boolValue]',
 'ringTrackHandoff':'ringSourceTrackBuiltin!=![self.trackCustomOrigins[destination]boolValue]'}
 for field,want in expected.items():
  exp=re.search(r'self\.'+field+r'=([^;]+);',compact[compact.index('if(ringToggle){'):])[1]
  assert exp==want,('handoff provenance source shape',field,exp)
  expressions[field]=exp
 for key,field,want in [('largeHidden','ringLarge.hidden','!builtThumb||self.ringThumbHandoff'),('smallHidden','ringSmall[i].hidden','!builtTrack||self.ringTrackHandoff')]:
  exp=re.search(re.escape('self.'+field)+r'=([^;]+);',clean(scene))[1]
  assert exp==want,('handoff mask',key,exp); expressions[key]=exp
 for key,field,want in [('animateLarge','animateLarge','morphLarge&&!self.ringLarge.hidden'),('animateSmall','animateSmall','!self.ringSmall.firstObject.hidden')]:
  exp=re.search(r'BOOL'+field+r'=([^;]+);',clean(start))[1]; assert exp==want,key; expressions[key]=exp
 for fragment in [
  'if (!self.ringThumbHandoff && !self.ringTrackHandoff) return;',
  'self.ringThumbHandoff=NO; self.ringTrackHandoff=NO; [self syncRingScene];']:
  require(finish,fragment,'finish resets both and syncs')
 for fragment in [
  'if (![self.simpleThumbCustomOrigins[i] boolValue] && self.thumbImages[i]!=NSNull.null)',
  'self.thumbs[i].contents=self.ringThumbHandoff && first.CGImage ? (__bridge id)first.CGImage : nil;',
  'if (![self.trackCustomOrigins[i] boolValue] && self.neutralBaseImages[i]!=NSNull.null)',
  'UIImage *image=self.ringTrackHandoff ? self.trackImages[i] : self.neutralBaseImages[i];',
  'self.tracks[i].contents=first.CGImage ? (__bridge id)first.CGImage : nil;',
  'if (!self.ringRunning)',
  'self.ringLarge.path=PSRingMorphPath(self.lastOn ? 1 : 0,scale).CGPath;']:
  require(scene,fragment,'full bitmap/static source shape: '+fragment)
 # Stable layouts may NOT clear flags: only mustSettle/theme exit or real toggle.
 for field in ['ringThumbHandoff','ringTrackHandoff']:
  assert len(re.findall(r'self\.'+field+r'=',compact))==2,('unconditional handoff reset',field)
 require(apply,'if (mustSettle || !ringTheme) { self.ringThumbHandoff=NO; self.ringTrackHandoff=NO; }','stable layout reset gating')
 assert compact.index('[selfloadState:on]')<compact.index('if(ringToggle){')<compact.index('[selfsyncRingScene]')<compact.index('if(canAnimate){')
 for fragment in [
  'BOOL ringSourceBuiltin=![self.simpleThumbCustomOrigins[ringSource] boolValue];',
  'BOOL ringSourceTrackBuiltin=![self.trackCustomOrigins[ringSource] boolValue];',
  'CALayer *present=(CALayer *)self.thumb.presentationLayer;',
  'CGPoint from=present ? present.position : self.thumb.position;',
  '[weights addObject:@(p ? p.opacity : layer.opacity)];',
  'self.transitionSerial++; self.transitioning=YES;',
  'ordinary.duration=.25;',
  'fade.fromValue=weights[i++]; fade.toValue=@(target); fade.duration=.25;',
  'float target=(i%2)==(on ? 1u : 0u) ? 1 : 0;',
  'if (ringTheme && i<2 && ![self.trackCustomOrigins[0] boolValue] && ![self.trackCustomOrigins[1] boolValue]) { i++; continue; }',
  'morphLarge:ringSourceBuiltin && ![self.simpleThumbCustomOrigins[on ? 1u : 0u] boolValue]',
  'CGFloat thumbSide=27.0*PSThumbScaleForState(prefs,i==1);']:
  require(apply,fragment,'ordinary transition source shape: '+fragment)
 weights=compact.index('[weightsaddObject:'); invalidate=compact.index('self.transitionSerial++'); remove=compact.index('[self.thumbremoveAnimationForKey:@"ps.position"]')
 assert weights<invalidate<remove,'rapid reverse: capture bitmap weights and invalidate serial before CA removal'
 cancel=clean(block(r,'- (void)cancelRingShot {'))
 assert cancel.index('self.ringSerial++')<cancel.index('removeAllAnimations')
 assert clean(cb).index('if(ringSerial)')<clean(cb).index('NSNumber*serial=')
 generic=clean(cb)[clean(cb).index('NSNumber*serial='):]
 expected_reject='!serial||serial.unsignedIntegerValue!=self.transitionSerial'
 reject=re.search(r'if\(([^)]+)\)return;',generic)[1]
 assert reject==expected_reject,'stale generic serial guard before any handoff restoration'
 expressions['genericReject']=reject
 assert generic.index('if('+reject+')return;')<generic.index('[selffinishRingHandoffs]')
 require(cb,'if (!finished) { if (self.ringThumbHandoff || self.ringTrackHandoff) { [CATransaction begin]; [CATransaction setDisableActions:YES]; [self settle]; [self updateLoops]; [CATransaction commit]; } return; }','matching interruption settles only valid handoff')
 require(cb,'self.transitioning=NO; [self clearFlowThumb]; [self finishRingHandoffs]; [self updateLoops]; [self discardHiddenState];','matching completion restores before hidden discard')
 require(settle,'self.transitionSerial++; self.transitioning=NO;','settle invalidation')
 assert clean(settle).index('self.transitionSerial++')<clean(settle).index('removeAnimationForKey')
 require(settle,'[self discardHiddenState]; [self finishRingHandoffs];','settle current static face')
 require(block(r,'- (void)stop {'),'[self settle];','stop settles')
 require(block(r,'- (void)invalidateImages {'),'[self stop]; self.imageKeys=nil;','reload settles')
 require(apply,'else if (mustSettle) { [self settle]; }','nonanimated/inactive/etc settles')
 require(apply,'(onChanged && !canAnimate)','nonanimated toggle must settle')
 # Old GIF loader/frame logic and scale API are byte-identical, not a fake port.
 for marker in ['- (void)setFramesForLayer:', '- (void)loadState:']:
  # loadState is unmodified from the 23-theme original candidate.
  assert hashlib.sha256(block(r,marker).encode()).hexdigest()==EXPECTED_BODIES[marker],('custom frame semantics changed',marker)
 for fragment in ['[self setFramesForLayer:self.tracks[i] image:self.trackImages[i] run:run && visible];','[self setFramesForLayer:self.thumbs[i] image:self.thumbImages[i] run:run && visible];','BOOL run=self.lastActive && self.lastEnabled && !self.reducedMotion && PSBool(self.preferences,@"continuous",YES);']:
  require(block(r,'- (void)updateLoops {'),fragment,'custom GIF gating unchanged')
 # Project actual eligibility/reset conditions, not a separately invented FSM.
 expected_gates={
  'canAnimate':'animated&&onChanged&&!reconfigured&&!geometryChanged&&!customReload&&self.lastActive&&active&&self.lastEnabled&&enabled&&!reduced',
  'mustSettle':'!self.configured||reconfigured||geometryChanged||customReload||!active||!enabled||reduced||!self.lastActive||!self.lastEnabled||(onChanged&&!canAnimate)',
  'ringToggle':'canAnimate&&!imagesChanged&&!self.root.hidden&&ringTheme'}
 for key,want in expected_gates.items():
  exp=re.search(r'BOOL'+key+r'=([^;]+);',compact)[1]
  assert exp==want,('eligibility source shape',key,exp)
  expressions[key]=exp
 expressions['resetHandoffs']='mustSettle||!ringTheme'
 # Project the actual validated source Boolean expressions for every provenance pair.
 replacements={'self.lastActive':'lastActive','self.lastEnabled':'lastEnabled','self.configured':'configured','self.root.hidden':'hidden','[self.simpleThumbCustomOrigins[destination]boolValue]':'destCustom','[self.trackCustomOrigins[destination]boolValue]':'destCustom','self.ringThumbHandoff':'thumbHandoff','self.ringTrackHandoff':'trackHandoff','self.ringLarge.hidden':'largeHidden','self.ringSmall.firstObject.hidden':'smallHidden','serial.unsignedIntegerValue':'serialValue','self.transitionSerial':'transitionSerial'}
 def eligibility(**changes):
  values=dict(animated=True,onChanged=False,reconfigured=False,geometryChanged=False,customReload=False,lastActive=True,active=True,lastEnabled=True,enabled=True,reduced=False,configured=True,imagesChanged=False,hidden=False,ringTheme=True)
  values.update(changes)
  for key in ['canAnimate','mustSettle','ringToggle','resetHandoffs']:
   values[key]=evaluate(expressions[key],replacements,values)
  return {k:values[k] for k in ['canAnimate','mustSettle','ringToggle','resetHandoffs']}
 stable_gates=eligibility()
 assert stable_gates==dict(canAnimate=False,mustSettle=False,ringToggle=False,resetHandoffs=False)
 lifecycle=[]
 for label,changes in [('nonanimated',dict(onChanged=True,animated=False)),('reload',dict(customReload=True)),('inactive',dict(active=False)),('disabled',dict(enabled=False)),('reduce-motion',dict(reduced=True)),('geometry',dict(geometryChanged=True)),('reconfigure',dict(reconfigured=True))]:
  gates=eligibility(**changes); assert gates['mustSettle'] and gates['resetHandoffs'] and not gates['ringToggle'],(label,gates)
  lifecycle.append({'case':label,'derived_gates':gates,'settle_route':'source validated apply -> settle -> finishRingHandoffs -> syncRingScene'})
 cases=[]
 for srcThumb in [False,True]:
  for dstThumb in [False,True]:
   for srcTrack in [False,True]:
    for dstTrack in [False,True]:
     def project(key,**values): return evaluate(expressions[key],replacements,values)
     th=project('ringThumbHandoff',ringSourceBuiltin=not srcThumb,destCustom=dstThumb)
     tr=project('ringTrackHandoff',ringSourceTrackBuiltin=not srcTrack,destCustom=dstTrack)
     lh=project('largeHidden',builtThumb=not dstThumb,thumbHandoff=th)
     sh=project('smallHidden',builtTrack=not dstTrack,trackHandoff=tr)
     al=project('animateLarge',morphLarge=not srcThumb and not dstThumb,largeHidden=lh)
     ass=project('animateSmall',smallHidden=sh)
     assert th==(srcThumb!=dstThumb) and tr==(srcTrack!=dstTrack)
     assert lh==(dstThumb or th) and sh==(dstTrack or tr)
     assert al==(not srcThumb and not dstThumb) and ass==(not srcTrack and not dstTrack)
     # Execute the two validated source assignment gates for a stable layout.
     stable=(False,False) if stable_gates['resetHandoffs'] else (th,tr)
     if stable_gates['ringToggle']:
      raise AssertionError('stable layout incorrectly recomputes handoff')
     assert stable==(th,tr)
     # Fully decoded source/destination art assumptions; custom layers untouched.
     thumb_bitmap=['custom' if custom else ('full-builtin' if th else None) for custom in [srcThumb,dstThumb]]
     track_bitmap=['custom' if custom else ('full-builtin' if tr else 'neutral') for custom in [srcTrack,dstTrack]]
     if th: assert lh and 'full-builtin' in thumb_bitmap
     if tr: assert sh and 'full-builtin' in track_bitmap
     for finished in [False,True]:
      for serialValue in [10,11]:
       reject=project('genericReject',serial=True,serialValue=serialValue,transitionSerial=11)
       after=stable if reject else (False,False) # validated finish/settle bodies
       assert after==(stable if serialValue!=11 else (False,False))
     cases.append({'source_custom_thumb_track':[srcThumb,srcTrack],'destination_custom_thumb_track':[dstThumb,dstTrack],'thumb_handoff':th,'track_handoff':tr,'large_hidden':lh,'small_hidden':sh,'animate_large':al,'animate_small':ass})
 weight_expression=re.search(r'\[weightsaddObject:@\(([^;]+)\)\];',compact)[1]
 assert weight_expression=='p?p.opacity:layer.opacity'
 # A deterministic input fixture projected from this strictly validated ternary.
 presentation=[.64,.36,None,.39]; model=[0,1,.61,0]
 captured_weights=[m if p is None else p for p,m in zip(presentation,model)]
 assert captured_weights==[.64,.36,.61,.39]
 return {'scope':'strict source-shape/ordering checks and projected Boolean Python MODEL; NOT actual ObjC execution','expressions':expressions,'stable_layout_derived_gates':stable_gates,'lifecycle_cases':lifecycle,'rapid_reverse':{'source_expression':weight_expression,'fixture_presentation_weights':presentation,'fixture_model_weights':model,'fade_from_values':captured_weights,'order':['capture presentation weights','increment transitionSerial','remove ps.position / ps.fade','install from captured weights'],'scope':'validated source expression/order projection; no native sampling'},'provenance_cases':cases,'checks':['both mixed directions for thumb and track','both builtin: no handoff','custom track independent from large ring','full cached bitmap plus hidden corresponding vectors','stable layout retains flags','presentation weights captured before serial invalidation before removal','stale generic callback cannot restore','matching completion/interruption/stop/reload/nonanimated settle static','custom GIF frame loader and per-state scale; ordinary .25 timing preserved']}

EXPECTED_BODIES = {'- (void)setFramesForLayer:': 'e5b10157d0d8f9ca7ff6ebc7818c8a08a9c913ae74af75220410b4d95c9f65df', '- (void)loadState:': '336073893fd8b34a0552375bfdb2c0c7dbd005092870acc61e2369b690fc845f'}
