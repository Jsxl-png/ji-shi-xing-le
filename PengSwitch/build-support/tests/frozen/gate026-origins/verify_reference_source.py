#!/usr/bin/env python3
"""Source contracts + in-memory mutation controls. No Objective-C execution."""
from pathlib import Path
import re,json,hashlib,difflib
R=Path(__file__).resolve().parent
B=(R/'before/PSRenderer.h').read_text(); V0=(R/'before/PSVideoThemes.h').read_text()
S=(R/'candidate/PSRenderer.h').read_text(); V=(R/'candidate/PSVideoThemes.h').read_text()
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
 for name in ('canAnimate','mustSettle'):
  p=r'BOOL '+name+r'=[\s\S]*?;'
  ck(re.search(p,apply)[0]==re.search(p,method(B,'applyPreferences:'))[0],'preserved-gate-'+name)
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
 for name in ('loadState:','setFramesForLayer:','clearTrackEffectsForState:','cancelFlowShot','updateTrackEffectsForState:','clearSimpleThumbForState:','updateSimpleThumbForState:','updateLoops','discardHiddenState','stop','invalidateImages'):
  ck(method(s,name)==method(B,name),'unchanged-method-'+name)
 for marker in ('PSBuildVideoTrackScene(','PSCreateTrackEffects(','PSAnimateVideoTrackEffects(','PSAnimateTrackEffects(','PSVLoop(','- (instancetype)init'):
  ck(block(s,marker)==block(B,marker),'unchanged-'+marker)
 ck(s[s.index('@implementation PS_TRACK_ROOT_CLASS'):]==B[B.index('@implementation PS_TRACK_ROOT_CLASS'):],'unchanged-hidden-detach-lifecycle')
 expected=V0.replace('        if (thumb) PSVideoFlowThumb(c,on);\n        else if (neutral) PSVideoFlowBase(c,on);','        if (thumb && neutral)\n            PSVideoOval(CGRectMake(1,1,25,25),PSVideoColor(on?0xC3D8C8:0xA5A1A5,1),nil,0);\n        else if (thumb) PSVideoFlowThumb(c,on);\n        else if (neutral) PSVideoFlowBase(c,on);')
 ck(v==expected,'artwork-only-adds-halo-base-no-geometry-or-palette-drift')
 added='\n'.join(x for x in difflib.unified_diff(B.splitlines(),s.splitlines()) if x.startswith('+') and not x.startswith('+++'))
 ck(not re.search(r'NSTimer|CADisplayLink|dispatch_after|dispatch_source|contentsOfFile|writeToFile|NSURL|fopen',added),'no-timer-new-IO')
 keys=lambda x:set(re.findall(r'@"(ps\.[a-zA-Z0-9_.]+)"',x))
 ck(keys(s)==keys(B),'animation-key-set-preserved')
 return checks
checks=check_source(S,V)
controls=[
 ('loop',S.replace('travel.repeatCount=0;','travel.repeatCount=HUGE_VALF;',1),V),
 ('end-fade-zero',S.replace('@[@0,@0,@1,@1]','@[@0,@0,@1,@0]',1),V),
 ('idle-trigger',S.replace('BOOL flowToggle=canAnimate && !imagesChanged && !self.root.hidden &&','BOOL flowToggle=!imagesChanged && !self.root.hidden &&',1),V),
 ('custom-track-overwrite',S.replace('[self.trackCustomOrigins[index] boolValue] || self.trackImages[index]==NSNull.null','self.trackImages[index]==NSNull.null',1),V),
 ('stale-token',S.replace('flowSerial.unsignedIntegerValue!=self.flowSerial','NO',1),V),
 ('coupled-thumb-track',S.replace('BOOL flowThumb=!self.root.hidden &&','BOOL flowThumb=![self.trackCustomOrigins[on ? 1 : 0] boolValue] && !self.root.hidden &&',1),V),
 ('wrong-duration',S.replace('reference.duration=.90;','reference.duration=2.4;',1),V),
 ('art-geometry',S,V.replace('length=8.0+index*4.0','length=9.0+index*4.0',1)),
]
results=[]
for label,s,v in controls:
 assert s!=S or v!=V,label+' mutation had no effect'
 try:check_source(s,v)
 except AssertionError as e:results.append({'control':label,'rejected':True,'by':str(e)})
 else:raise AssertionError('mutation escaped: '+label)
# A harmless positive control must still pass; rejects trivial fail-everything checkers.
check_source(S.replace('const CGFloat duration=.84;','const CGFloat duration=.84; // harmless positive control',1),V)
def manifest(root):return {str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(root.rglob('*')) if p.is_file()}
before=manifest(R/'before');after=manifest(R/'candidate')
assert before.keys()==after.keys(),'candidate file list drift'
changed=[p for p in before if before[p]!=after[p]]
assert changed==['PSRenderer.h','PSVideoThemes.h'],changed
frozen=json.loads((R/'evidence/before-initial-files.json').read_text());assert before==frozen,'before snapshot drift'
main=manifest(R.parent/'PengSwitch');assert main==before,'main modified/drifted during this task'
theme=(R/'candidate/PSTheme.h').read_text(); assert theme==(R/'before/PSTheme.h').read_text()
# Registry is byte-identical, including its simple/video registries in protected headers.
simple=(R/'candidate/PSSimpleThemes.h').read_text()
registered=re.findall(r'@"([^"\n]+)"',block(theme,'PSThemeNames(').split('arrayByAddingObjectsFromArray:')[0])+re.findall(r'@"([^"\n]+)"',block(V,'PSVideoThemeNames('))+re.findall(r'@"([^"\n]+)"',block(simple,'PSSimpleThemeNames('))
assert len(registered)==22 and len(set(registered))==22 and registered[16]=='v_mintflow',registered
(R/'evidence/registered-themes.json').write_text(json.dumps(registered,indent=2)+'\n')
result={'classification':'SOURCE CONTRACTS ONLY, no Objective-C execution','contracts':len(checks),'positive_controls':2,'negative_controls':results,'changed_files':changed,'before_file_count':len(before),'protected_unchanged':len(before)-len(changed),'main_unchanged':True,'before_sha256':before,'candidate_sha256':after,'checks':checks}
(R/'evidence/source-results.json').write_text(json.dumps(result,indent=2)+'\n')
print('PASS',len(checks),'source assertions; 2 positive +',len(results),'negative controls;',len(before)-2,'protected files identical; main unchanged')
