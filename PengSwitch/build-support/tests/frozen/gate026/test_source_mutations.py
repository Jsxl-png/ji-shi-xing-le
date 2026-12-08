#!/usr/bin/env python3
"""Local-only pure Python regression runner. Never old1126, native or .deb."""
from pathlib import Path
import ast,contextlib,hashlib,io,json,shutil,subprocess,sys,tempfile
E=Path(__file__).resolve().parent; C=E.parent/'gate-candidate'; W=E.parent.parent
sys.path.insert(0,str(C))
import verify_features026 as gate
from verify026_semantics import check_actual, simple_guards
from verify_simple3 import body, IDS, KEYS as SIMPLE_KEYS
S={n:(C/n).read_text() for n in gate._data()['files']}
results=[]
def reject(label,mutated,semantic=True):
 changed=[n for n in S if S[n]!=mutated[n]]
 assert len(changed)==1,('not one-at-a-time',label,changed)
 try: check_actual(mutated,gate.KEYS,gate.DISPLAY_NAMES)
 except (AssertionError,ValueError,IndexError) as exc: semantic_reason=type(exc).__name__+': '+str(exc)
 else:
  if semantic: raise AssertionError('SEMANTIC SURVIVOR '+label)
  semantic_reason='not a semantic change; exact pin must reject'
 name=changed[0]
 try: gate._inverse(name,mutated[name].encode(),gate._data()['files'][name])
 except (AssertionError,ValueError) as exc: pin_reason=type(exc).__name__+': '+str(exc)
 else: raise AssertionError('PIN SURVIVOR '+label)
 item={'name':label,'file':name,'semantic_rejected':semantic_reason!='not a semantic change; exact pin must reject','semantic_reason':semantic_reason,'outer_pin_rejected':True,'pin_reason':pin_reason}
 results.append(item); print(json.dumps(item,ensure_ascii=False),flush=True)
def mutation(label,name,old,new,semantic=True):
 assert old in S[name],('mutation target missing',label,old)
 m=dict(S); m[name]=m[name].replace(old,new,1); reject(label,m,semantic)
# All 20 inherited final23 controls, selected original AST; no scripts with old
# file-count/absolute-directory or media assumptions are executed.
p=W/'theme23-ringmorph-v3/evidence/test_theme23.py'; source=p.read_text(); ns={'T':S['PSTheme.h'],'R':S['PSRenderer.h'],'H':S['PSRingMorphTheme.h']}
nodes=[]
for node in ast.parse(source).body:
 if isinstance(node,(ast.Assign,ast.AugAssign)):
  targets=node.targets if isinstance(node,ast.Assign) else [node.target]
  if any(isinstance(t,ast.Name) and t.id=='mutations' for t in targets): nodes.append(node)
exec(compile(ast.Module(body=nodes,type_ignores=[]),str(p),'exec'),ns)
assert len(ns['mutations'])==20
for label,t,r,h in ns['mutations']:
 m=dict(S); m.update({'PSTheme.h':t,'PSRenderer.h':r,'PSRingMorphTheme.h':h}); reject('inherited20/'+label,m)
# All original eight final17 reference source controls.
p=W/'theme17-reference-v3/verify_reference_source.py'; source=p.read_text(); ns={'S':S['PSRenderer.h'],'V':S['PSVideoThemes.h']}
node=next(n for n in ast.parse(source).body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='controls' for t in n.targets))
exec(compile(ast.Module(body=[node],type_ignores=[]),str(p),'exec'),ns)
assert len(ns['controls'])==8
for label,r,v in ns['controls']:
 m=dict(S);m.update({'PSRenderer.h':r,'PSVideoThemes.h':v});reject('reference17-eight/'+label,m)
# Original simple3 integration/key/dispatch/hidden/static/registry controls;
# only three obsolete spin/breathe shape literals map to exact combined forms.
mutations=list(simple_guards())
mutations += [('PSSimpleThemes.h','@"'+key+'"') for key in sorted(SIMPLE_KEYS)]
for marker in ['PSSimpleMotionKind(', 'PSSimpleAnimate(', 'PSSimpleTrackColor(', 'PSSimpleInk(', 'PSSimpleTrackPath(', 'PSSimpleThumbPath(']:
 b=body(S['PSSimpleThemes.h'],marker)
 for theme in IDS:
  target='[theme isEqualToString:@"'+theme+'"]'
  if target in b: mutations.append(('PSSimpleThemes.h',(b,b.replace(target,'NO',1))))
for marker,target in [('updateTrackEffectsForState:(NSUInteger)index run:','self.root.hidden ||'),('updateSimpleThumbForState:(NSUInteger)index run:','self.root.hidden ||'),('clearSimpleThumbForState:(NSUInteger)index {','contents=first.CGImage'),('clearTrackEffectsForState:(NSUInteger)index {','contents=first.CGImage')]:
 b=body(S['PSRenderer.h'],marker); mutations.append(('PSRenderer.h',(b,b.replace(target,'',1))))
for theme in IDS:
 mutations.append(('PSSimpleThemes.h','@"'+theme+'",' if theme!=IDS[-1] else ', @"'+theme+'"'))
for i,(name,target) in enumerate(mutations,1):
 search,replace=target if isinstance(target,tuple) else (target,'')
 mutation('simple3-all/'+str(i),name,search,replace)
# Explicit vortex18 / suntrail19 controls + critical new C1/GIF/scale/RTL guards.
extra=[
 ('18-image-dispatch','PSVideoThemes.h','PSVideoVoidVortexImage(on,thumb,NO)','PSVideoVoidVortexImage(on,thumb,YES)'),
 ('18-thumb-custom-shape','PSVideoThemes.h','if (thumb) PSVideoVoidVortexThumb(c,on);','if (thumb) PSVideoVoidVortexTrack(c,on,NO);'),
 ('18-runtime-base','PSRenderer.h','base=PSVideoVoidVortexBaseImage(on);','base=PSVideoFlowBaseImage(on);'),
 ('18-layer-budget','PSRenderer.h','for (NSUInteger i=0;i<3;i++) {\n            CAShapeLayer *arc=PSFXShape','for (NSUInteger i=0;i<4;i++) {\n            CAShapeLayer *arc=PSFXShape'),
 ('18-motion-key','PSRenderer.h','@"ps.track.video.voidvortex.energy"','@"ps.track.video.voidvortex.energyBAD"'),
 ('19-image-dispatch','PSVideoThemes.h','PSVideoSunTrailImage(on,thumb,NO)','PSVideoSunTrailImage(on,thumb,YES)'),
 ('19-static-neutral','PSTheme20.h','if (neutral) return;','if (NO) return;'),
 ('19-moon-off-only','PSTheme20.h','if (on) return p;','if (!on) return p;'),
 ('19-rays-on-only','PSTheme20.h','if (!on) return p;','if (on) return p;'),
 ('19-short-tail-budget','PSTheme20.h','if (!on || index>=3) return p;','if (!on || index>=8) return p;'),
 ('19-runtime-base','PSRenderer.h','base=PSVideoSunTrailBaseImage(on);','base=PSVideoFlowBaseImage(on);'),
 ('19-distinct-key','PSRenderer.h','@"ps.track.video.suntrail.sheen"','@"ps.track.video.suntrail.sheenBAD"'),
 ('C1-broad-settle','PSRenderer.h','[self finishInterruptedRingHandoff];','[self settle]; [self updateLoops];'),
 ('C1-transition-token-before-removal','PSRenderer.h','self.transitionSerial++; self.transitioning=NO;\n    [self.thumb removeAnimationForKey:@"ps.position"];','self.transitioning=NO;\n    [self.thumb removeAnimationForKey:@"ps.position"];'),
 ('C1-transitive-discard-cancel','PSRenderer.h','- (void)discardHiddenState {','- (void)discardHiddenState { [self cancelRingShot];'),
 ('C1-transitive-clear-cancel','PSRenderer.h','- (void)clearSimpleThumbForState:(NSUInteger)index {','- (void)clearSimpleThumbForState:(NSUInteger)index { [self cancelRingShot];'),
 ('GIF-frames-key','PSRenderer.h','forKey:@"ps.frames"','forKey:@"ps.BADframes"'),
 ('scale-finite','PSTheme.h','isfinite(scale)','isfinite(1.0)'),
 ('scale-absence-only','PSTheme.h','if (!n) return PSThumbScale(prefs);','if (!n || ![n isKindOfClass:NSNumber.class]) return PSThumbScale(prefs);'),
 ('RTL-ordinary-position','PSRenderer.h','CGPoint to=CGPointMake((on!=rtl)','CGPoint to=CGPointMake((on==rtl)'),
]
for label,n,a,b in extra: mutation('extension/'+label,n,a,b)
# Pin-only meaningful unknown/deleted/duplicate/additive changes are not silently
# normalized away even where the semantic subset intentionally permits comments.
mutation('closed-world/unknown-comment','PSRenderer.h','// Themes','// UNKNOWN CHANGE\n// Themes',False) if '// Themes' in S['PSRenderer.h'] else mutation('closed-world/unknown-comment','PSRenderer.h','#pragma once','#pragma once\n// UNKNOWN CHANGE',False)
entry=gate._data()['files']['PSRenderer.h']; h=entry['hunks'][0]['current']
mutation('closed-world/deleted-hunk','PSRenderer.h',h,'',False)
mutation('closed-world/duplicate-hunk','PSRenderer.h',h,h+h,False)
# Semantic checker accepts harmless whitespace/comment; outer approved-source
# admission intentionally rejects it. This distinguishes semantic evidence/pins.
harmless=dict(S);harmless['PSRenderer.h']=harmless['PSRenderer.h'].replace('const CGFloat duration=.84;','const CGFloat duration=.84; // harmless positive semantic control',1)
check_actual(harmless,gate.KEYS,gate.DISPLAY_NAMES)
print('PASS harmless semantic positive; exact closed-world admission remains strict')
summary={'status':'PASS','scope':'actual-source semantic and outer exact-pin mutants; no old1126, native, artifact or synthetic .deb','inherited20':20,'reference17':8,'simple3':len(mutations),'extensions':len(extra),'pin_only':3,'negative_results':results,'all_targets_changed':True,'skipped':[]}
(E/'source-mutations.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
print('PASS_SOURCE_MUTATIONS',len(results),'controls; zero skipped')
