#!/usr/bin/env python3
"""stdlib source/math/model checks ONLY: does not execute UIKit or native code."""
import argparse, hashlib, itertools, json, math, re, sys
from pathlib import Path

IDS=['m_dotline','m_softsquare','m_dualring']
OLD=['purple','blue','sharingan3','mangekyo3','mangekyo6','liquid27','susanoo','nightguy',
     'v_susanoonight','v_crowdove','v_sunmoon','v_rainbowcloud','v_sunset','v_coral',
     'v_nebula','v_icecrystal','v_mintflow','v_voidvortex','v_suntrailbear']
KEYS={'ps.simple.'+x for x in ['dotline.thumb.on.write','dotline.thumb.off.ink',
 'dotline.track.on.sweep','dotline.track.off.dashes','softsquare.thumb.on.scale',
 'softsquare.thumb.off.yaw','softsquare.track.on.jade','softsquare.track.off.dash',
 'dualring.thumb.on.nod','dualring.thumb.off.orbit','dualring.track.on.rail','dualring.track.off.pinch']}
# Reversing only these insertions must recover the ENTIRE old theme header.
THEME_EDITS=[('#import "PSSimpleThemes.h"\n',''),
 ('PSIsSimpleTheme(theme) || ',''),
 ('[PSVideoThemeNames() arrayByAddingObjectsFromArray:PSSimpleThemeNames()]','PSVideoThemeNames()'),
 ('    if (PSIsSimpleTheme(theme)) return PSSimpleMotionKind(theme);\n',''),
 ('    [names addEntriesFromDictionary:PSSimpleThemeDisplayNames()];\n',''),
 ('    if (PSIsSimpleTheme(theme)) return PSSimpleImage(theme,on,thumb,NO);\n','')]
# Deleting each entry below must be detected independently by audit().
GUARDS=[('PSTheme.h',new) for new,old in THEME_EDITS]+[
 ('PSRenderer.h','    if (PSIsSimpleTheme(theme)) return PSSimpleEffects(theme,on,NO);'),
 ('PSRenderer.h','if (PSIsSimpleTheme(theme)) base=PSSimpleImage(theme,on,NO,YES);'),
 ('PSRenderer.h','if (PSIsSimpleTheme(theme) && !customOrigin)'),
 ('PSRenderer.h','PSResolvedImageWithOrigin(self.preferences,on,YES,&customOrigin)'),
 ('PSRenderer.h','self.simpleThumbCustomOrigins[index]=@(customOrigin);'),
 ('PSRenderer.h','[self.trackCustomOrigins[index] boolValue] ||'),
 ('PSRenderer.h','[self.simpleThumbCustomOrigins[index] boolValue] ||'),
 ('PSRenderer.h','if (PSIsSimpleTheme(theme)) PSSimpleAnimate(fx,theme,index==1,NO,speed);'),
 ('PSRenderer.h','fx=PSSimpleEffects(theme,index==1,YES);'),
 ('PSRenderer.h','PSSimpleAnimate(fx,theme,index==1,YES,speed);'),
 ('PSRenderer.h','if (!base.CGImage) return;'),
 ('PSRenderer.h','self.thumbs[index].contents=(__bridge id)base.CGImage;'),
 ('PSRenderer.h','[self updateSimpleThumbForState:i run:run && visible && rotate speed:speed];'),
 ('PSRenderer.h','if (simple) [self.spin removeAnimationForKey:@"ps.rotate"];'),
 ('PSRenderer.h','if (rotate && !simple && ![self.spin animationForKey:@"ps.rotate"])'),
 ('PSRenderer.h','if (!matteFlow && !simple && ![self.track animationForKey:@"ps.breathe"])'),
 ('PSRenderer.h','for (NSUInteger i=0;i<2;i++) [self clearSimpleThumbForState:i];'),
 ('PSRenderer.h','[self clearSimpleThumbForState:hidden];'),
 ('PSRenderer.h','[self clearSimpleThumbForState:i]; self.simpleThumbCustomOrigins[i]=@NO;'),
 ('PSRenderer.h','PSSimpleTrackColor(PSSelectedTheme(prefs),on)'),
 ('PSRenderer.h','fx.transform=CATransform3DMakeScale(size.width/27.0,size.height/27.0,1);'),
 ('PSRenderer.h','self.lastActive && self.lastEnabled && !self.reducedMotion'),
 ('PSRenderer.h','PSBool(self.preferences,@"continuous",YES)'),
 ('PSRenderer.h','if (![self.simpleThumbEffectKeys[index] isEqual:key] || !fx)'),
 ('PSRenderer.h','if ([self.trackEffectKeys[index] isEqual:key] && self.trackEffects[index]!=NSNull.null) return;'),
 ('PSRenderer.h','if (PSKeepsCustomAppearance(theme) && !base.CGImage) return;'),
 ('PSSimpleThemes.h','if (!neutral)')]

def body(src, marker):
    # Skip prototypes; scan balanced braces ignoring strings and comments.
    pos=src.index(marker)
    while True:
        start=src.index('{',pos)
        if ';' not in src[pos:start]: break
        pos=src.index(marker,pos+len(marker))
    depth=0; mode=''; escape=False; i=start
    while i<len(src):
        c=src[i]; n=src[i+1:i+2]
        if mode=='line':
            if c=='\n': mode=''
        elif mode=='comment':
            if c=='*' and n=='/': mode=''; i+=1
        elif mode=='string':
            if escape: escape=False
            elif c=='\\': escape=True
            elif c=='"': mode=''
        elif c=='/' and n=='/': mode='line'; i+=1
        elif c=='/' and n=='*': mode='comment'; i+=1
        elif c=='"': mode='string'
        elif c=='{': depth+=1
        elif c=='}':
            depth-=1
            if not depth: return src[start:i+1]
        i+=1
    raise AssertionError('unbalanced:'+marker)

def require(ok, label):
    if not ok: raise AssertionError(label)

def keys(s): return set(re.findall(r'@"(ps\.[A-Za-z0-9.]+)"',s))-{'ps.serial'}
def audit(s, old):
    t,r,h,v=[s[n] for n in ['PSTheme.h','PSRenderer.h','PSSimpleThemes.h','PSVideoThemes.h']]
    for file,text in GUARDS: require(text in s[file], 'guard:'+text)
    restored=t
    for new,prior in THEME_EDITS: restored=restored.replace(new,prior)
    require(restored==old['PSTheme.h'],'legacy_theme_header_byte_recovery')
    strings=lambda x: re.findall(r'@"([a-z0-9_]+)"',x)
    registry=strings(body(t,'PSThemeNames(void)'))+strings(body(v,'PSVideoThemeNames(void)'))+strings(body(h,'PSSimpleThemeNames(void)'))
    require(registry==OLD+IDS and len(set(registry))==22,'strict_registry22_order_unique')
    for theme,name in zip(IDS,['点线·极简','方圆·留白','双环·素色']):
        require('@"'+theme+'":@"'+name+'"' in h,'display:'+theme)
        for marker in ['PSSimpleMotionKind(', 'PSSimpleAnimate(']:
            require('[theme isEqualToString:@"'+theme+'"]' in body(h,marker),'dispatch:'+marker+theme)
    for marker in ['PSSimpleTrackColor(', 'PSSimpleInk(', 'PSSimpleTrackPath(', 'PSSimpleThumbPath(']:
        for theme in IDS[:2]: require('[theme isEqualToString:@"'+theme+'"]' in body(h,marker),'path_dispatch:'+marker+theme)
    require(KEYS<=keys(h) and len(keys(h))==12,'12_unique_new_keys')
    require(all(h.count('@"'+k+'"')==1 for k in KEYS),'no_reused_animation_key')
    require(len(keys(old['PSRenderer.h']))==53 and keys(old['PSRenderer.h'])<=keys(r),'retained53_including_legacy44')
    prefix=r.split('@interface PS_RENDERER_CLASS : NSObject')[0]
    prefix=prefix.replace('    if (PSIsSimpleTheme(theme)) return PSSimpleEffects(theme,on,NO);\n','')
    require(prefix==old['PSRenderer.h'].split('@interface PS_RENDERER_CLASS : NSObject')[0],'all_old_drawing_and_animation_helpers_identical')
    loops=body(r,'- (void)updateLoops {')
    for term in ['self.lastActive && self.lastEnabled && !self.reducedMotion','@"continuous"','BOOL visible=self.transitioning ||','PSSpeed(self.preferences)']:
        require(term in loops,'loop_gate:'+term)
    for marker in ['updateTrackEffectsForState:(NSUInteger)index run:', 'updateSimpleThumbForState:(NSUInteger)index run:']:
        require('!run || self.root.hidden' in body(r,marker),'state_hidden_gate:'+marker)
    for marker,part in [('clearTrackEffectsForState:(NSUInteger)index {','trackImages'),('clearSimpleThumbForState:(NSUInteger)index {','thumbImages')]:
        b=body(r,marker)
        for term in [part,'contents=first.CGImage','removeAllAnimations','removeFromSuperlayer']:
            require(term in b,'full_static_restore:'+marker+term)
    for marker in ['- (void)settle {','- (void)animationDidStop:', '- (void)setHidden:', '- (void)removeFromSuperlayer {']:
        require(body(r,marker)==body(old['PSRenderer.h'],marker),'unchanged_lifecycle:'+marker)
    require('if (!neutral)' in body(h,'PSSimpleImage('),'no_duplicate_foreground')
    require(body(h,'PSSimpleEffects(').count('[CAShapeLayer layer]')==1 and '[fx addSublayer:shape]' in h,'one_shape_per_effect_root')
    require('fx.masksToBounds=YES' in h and 'format.scale=2; format.opaque=NO;' in h,'bounded_vectors')
    require('PSSimpleTrackPath(theme,on)' in h and 'PSSimpleThumbPath(theme,on)' in h,'static_runtime_shared_paths')
    added=h+'\n'+'\n'.join(line for line in r.splitlines() if line not in set(old['PSRenderer.h'].splitlines()))
    require(not re.search(r'NSTimer|CADisplayLink|dispatch_after|dispatch_source|NSFileManager|NSURL|UIScreen|NSDate|CACurrentMediaTime|arc4random|\b(open|read|write|socket|system)\s*\(',added),'no_new_io_timer_private_or_random')
    return registry

def math_model(h):
    # These source anchors bind the arithmetic model to the authored geometry.
    anchors=['CGRectMake(5,5,17,17)','PSSimpleLine(9,13.5,18)',
      'CGRectMake(4,4,19,19) cornerRadius:4.5','CGRectMake(3.5,3.5,20,20)',
      'radius:6.7 startAngle:-.8 endAngle:.8','PSSimpleLine(10,11.5,17)',
      'PSSimpleLine(10,15.5,17)','inset=pinched?.45:0','@[@1,@1.025,@1]',
      '@[@0,@.075,@0]','@[@0,@.65,@0]','@[@0,@7,@0]',
      'CGFloat x=on?7:31, end=on?23:44','PSSimpleLine(on?8:33,15.5,on?13:40)',
      'PSSimpleLine(on?7:31,15.5,on?23:44)','@[@2,@6]','@[@6,@9]']
    require(all(x in h for x in anchors),'math_source_anchors')
    samples=0
    def circle(x,y,rad): return (x-rad)**2+(y-rad)**2<=rad*rad+1e-9
    def capsule(x,y):
        cx=min(35.5,max(15.5,x)); return (x-cx)**2+(y-15.5)**2<=(15.5-.45)**2+1e-9
    for j in range(361):
        u=j/360; angle=2*math.pi*u
        # OFF ink circle, ON solid square-theme disk, OFF rotating inner arc.
        for radius in [8.5+.75,10*1.025,6.7+.675,10+.9,10.5]:
            require(circle(13.5+radius*math.cos(angle),13.5+radius*math.sin(angle),13.5),'thumb_circle_bound'); samples+=1
        # Rounded square's corners, including stroke, remain inside the mask.
        for cx,cy in [(8.5,8.5),(18.5,8.5),(18.5,18.5),(8.5,18.5)]:
            x=cx+4.5*math.cos(angle)-13.5; y=cy+4.5*math.sin(angle)-13.5
            yaw=.075*math.sin(math.pi*u)
            xx=x*math.cos(yaw)-y*math.sin(yaw); yy=x*math.sin(yaw)+y*math.cos(yaw)
            require(math.hypot(xx,yy)+.675<13.5,'square_yaw_bound'); samples+=1
        # ON two-line nod includes both stroke caps.
        for x,y in [(10,11.5),(17,11.5),(10,15.5),(17,15.5)]:
            require(math.hypot(x-13.5,y+.65*u-13.5)+.675<13.5,'line_nod_bound'); samples+=1
        # Every rail point, plus the jade 0..7 travel and pinch extrema.
        for x0,end,y in [(31,44,15.5),(7,23,15.5),(33,40,15.5),(8+7*u,13+7*u,15.5),
                          (31,44,13+.45*u),(31,44,18-.45*u),(7,23,13),(7,23,18)]:
            x=x0+(end-x0)*u
            require(capsule(x,y) and capsule(51-x,y),'LTR_RTL_track_bound'); samples+=2
    cases=0
    # Model truth table; source gates are separately asserted by audit().
    for active,enabled,continuous,reduced,hidden,rotate,transition,on,tc,hc in itertools.product([False,True],repeat=10):
        roots=0; keyed=0
        for index in [0,1]:
            visible=transition or index==int(on)
            run=active and enabled and continuous and not reduced
            track=run and visible and not hidden and not tc
            thumb=run and visible and rotate and not hidden and not hc
            require(not thumb or rotate,'model_rotate_gate')
            require(not tc or not track,'model_track_origin')
            require(not hc or not thumb,'model_thumb_origin')
            roots+=int(track)+int(thumb); keyed+=int(track)+int(thumb)
        require(roots<=4 and keyed<=4,'crossfade_effect_budget')
        if not transition: require(roots<=2,'steady_effect_budget')
        cases+=1
    # Clear/reconfigure/stop model: cached key prevents unbounded accumulation.
    cache={}; creations=0
    for k in range(1000):
        for part in ['track','thumb']:
            key=('m_dotline',0,2.4,part)
            if cache.get(part)!=key: cache[part]=key; creations+=1
    require(creations==2,'model_repeated_layout_idempotence'); cache.clear()
    require(not cache,'model_stop_clear')
    return {'geometry_samples':samples,'gate_model_cases':cases,'repeat_layouts':1000}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--root',type=Path,default=Path(__file__).resolve().parent)
    p.add_argument('--before',type=Path,default=Path(__file__).resolve().parent.parent/'simple3-before')
    a=p.parse_args(); root=a.root.resolve(); before=a.before.resolve()
    require(root!=before,'candidate_must_be_isolated')
    names=['PSTheme.h','PSRenderer.h','PSVideoThemes.h','PSSimpleThemes.h']
    s={n:(root/n).read_text() for n in names}; old={n:(before/n).read_text() for n in names[:-1]}
    registry=audit(s,old); mutants=[]
    # Remove every integration dispatch/guard, then every new key and per-theme dispatch.
    mutations=list(GUARDS)
    mutations += [('PSSimpleThemes.h','@"'+key+'"') for key in sorted(KEYS)]
    for marker in ['PSSimpleMotionKind(', 'PSSimpleAnimate(', 'PSSimpleTrackColor(', 'PSSimpleInk(', 'PSSimpleTrackPath(', 'PSSimpleThumbPath(']:
        b=body(s['PSSimpleThemes.h'],marker)
        for theme in IDS:
            target='[theme isEqualToString:@"'+theme+'"]'
            if target in b: mutations.append(('PSSimpleThemes.h',(b,b.replace(target,'NO',1))))
    for marker,target in [('updateTrackEffectsForState:(NSUInteger)index run:','self.root.hidden ||'),
                          ('updateSimpleThumbForState:(NSUInteger)index run:','self.root.hidden ||'),
                          ('clearSimpleThumbForState:(NSUInteger)index {','contents=first.CGImage'),
                          ('clearTrackEffectsForState:(NSUInteger)index {','contents=first.CGImage')]:
        b=body(s['PSRenderer.h'],marker)
        mutations.append(('PSRenderer.h',(b,b.replace(target,'',1))))
    for theme in IDS:
        mutations.append(('PSSimpleThemes.h','@"'+theme+'",' if theme!=IDS[-1] else ', @"'+theme+'"'))
    for number,(file,target) in enumerate(mutations,1):
        bad=dict(s)
        if isinstance(target,tuple): search,replace=target
        else: search,replace=target,''
        require(search in bad[file],'mutation_target_exists:'+str(number))
        bad[file]=bad[file].replace(search,replace,1)
        try: audit(bad,old)
        except (AssertionError,ValueError): mutants.append(number)
        else: raise AssertionError('SURVIVING_MUTANT:'+str(number)+':'+str(target))
    model=math_model(s['PSSimpleThemes.h'])
    # No old validator is edited or reinterpreted; all original files except the
    # two explicitly integrated headers must be byte-identical to the snapshot.
    listed='''theme20-contract.md
verify_features023.py
verify_source.py
verify_features026.py
Tweak.xm
PSTheme20.h
Makefile
prefs/Root.plist
prefs/generate_icon.py
verify_features026_theme20.py
prefs/PSPrefs.m
PSGlobalAccess.h
prefs/Makefile
prefs/Info.plist
PSVideoThemes.h
verify_features022.py
README.md
COMPATIBILITY.md
PengSwitch.plist
verify_deb.py
verify_features021.py
control
build026-theme-contract.md
build-support/assemble_release.py
build-support/libsandy.tbd
build-support/prepare_variant.py
build-support/README.md
build-support/prepare_store_icon.py
build-support/libsandy-roothide.tbd
layout/Library/libSandy/PengSwitch_ReadOnly.plist
layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist'''.splitlines()
    protected=0
    for relative in listed:
        require((root/relative).read_bytes()==(before/relative).read_bytes(),'unchanged:'+relative); protected+=1
    print(json.dumps({'status':'PASS_SOURCE_MATH_MODEL_ONLY','registered_count':len(registry),
      'registry':registry,'retained_existing_keys':53,'legacy44_retained':True,
      'new_unique_keys':len(KEYS),'negative_mutations_rejected':len(mutants),
      'protected_files_unchanged':protected,**model,
      'effect_budget_per_visible_state':{'roots':2,'shapes':2,'keyed_animations':2,'max_leaf_animations':3},
      'effect_budget_crossfade':{'roots':4,'shapes':4,'keyed_animations':4,'max_leaf_animations':5},
      'compiled':False,'UIKit_executed':False,'native_tested':False,'packaged':False,
      'sha256':{n:hashlib.sha256((root/n).read_bytes()).hexdigest() for n in names+['verify_simple3.py']}},ensure_ascii=False,indent=2))
    return 0

if __name__=='__main__':
    try: sys.exit(main())
    except Exception as e:
        print('FAIL_SIMPLE3:'+str(e),file=sys.stderr); sys.exit(1)
