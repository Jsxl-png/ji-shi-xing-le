"""Actual mutable SOURCE semantics for final23, BEFORE any legacy projection.

Ports scoped final17 and ring B1/F2/C1 predicates; adapts only obsolete helper
shapes (ordinary variable and flow cleanup), never an old registry-count gate.
Hashes separately close the exact approved delta surface in the outer adapter.
"""
if not __debug__:
    raise SystemExit('FAIL: source semantics requires assertions; -O/-OO forbidden')
import re
from verify_simple3 import body, GUARDS as SIMPLE_GUARDS, IDS as SIMPLE_IDS, KEYS as SIMPLE_KEYS, math_model
from verify026_flow import check_source as check_flow
from verify026_ring_gate import gate as check_ring
from verify026_ring import geometry_check, handoff_check


def need(text, *fragments):
    for fragment in fragments:
        assert fragment in text, ('actual026 source semantic',fragment)


def registry(s):
    strings=lambda x:re.findall(r'@"([a-z0-9_]+)"',x)
    t,v,h=(s[n] for n in ('PSTheme.h','PSVideoThemes.h','PSSimpleThemes.h'))
    b=body(t,'PSThemeNames(void)')
    need(b,'arrayByAddingObjectsFromArray:[PSVideoThemeNames() arrayByAddingObjectsFromArray:PSSimpleThemeNames()]] arrayByAddingObject:@"v_ringmorph"')
    return strings(b)[:-1]+strings(body(v,'PSVideoThemeNames(void)'))+strings(body(h,'PSSimpleThemeNames(void)'))+strings(b)[-1:]


def simple_guards():
    # Ring23 suppresses generic spin/breathe in addition to the simple themes.
    replacements={
      'if (simple) [self.spin removeAnimationForKey:@"ps.rotate"];':'if (simple || ringMorph) [self.spin removeAnimationForKey:@"ps.rotate"];',
      'if (rotate && !simple && ![self.spin animationForKey:@"ps.rotate"])':'if (rotate && !simple && !ringMorph && ![self.spin animationForKey:@"ps.rotate"])',
      'if (!matteFlow && !simple && ![self.track animationForKey:@"ps.breathe"])':'if (!matteFlow && !simple && !ringMorph && ![self.track animationForKey:@"ps.breathe"])'}
    return [(name,replacements.get(fragment,fragment)) for name,fragment in SIMPLE_GUARDS]


def check_simple(s):
    t,r,h=(s[n] for n in ('PSTheme.h','PSRenderer.h','PSSimpleThemes.h'))
    for name,fragment in simple_guards(): need(s[name],fragment)
    for theme,name in zip(SIMPLE_IDS,['点线·极简','方圆·留白','双环·素色']):
        need(h,'@"'+theme+'":@"'+name+'"')
        for marker in ['PSSimpleMotionKind(', 'PSSimpleAnimate(']:
            need(body(h,marker),'[theme isEqualToString:@"'+theme+'"]')
    for marker in ['PSSimpleTrackColor(', 'PSSimpleInk(', 'PSSimpleTrackPath(', 'PSSimpleThumbPath(']:
        for theme in SIMPLE_IDS[:2]: need(body(h,marker),'[theme isEqualToString:@"'+theme+'"]')
    found=set(re.findall(r'@"(ps\.[A-Za-z0-9.]+)"',h))
    assert found==SIMPLE_KEYS and len(found)==12, '12 distinct simple animation keys'
    assert all(h.count('@"'+key+'"')==1 for key in found), 'simple duplicate keys'
    for marker in ['updateTrackEffectsForState:(NSUInteger)index run:', 'updateSimpleThumbForState:(NSUInteger)index run:']:
        need(body(r,marker),'!run || self.root.hidden')
    for marker,part in [('clearTrackEffectsForState:(NSUInteger)index {','trackImages'),('clearSimpleThumbForState:(NSUInteger)index {','thumbImages')]:
        b=body(r,marker); need(b,part,'contents=first.CGImage','removeAllAnimations','removeFromSuperlayer')
        assert b.index('contents=first.CGImage')<b.index('removeAllAnimations'), 'restore full image before removal'
    need(body(h,'PSSimpleImage('),'if (!neutral)')
    assert body(h,'PSSimpleEffects(').count('[CAShapeLayer layer]')==1
    need(h,'[fx addSublayer:shape]','fx.masksToBounds=YES','format.scale=2; format.opaque=NO;','PSSimpleTrackPath(theme,on)','PSSimpleThumbPath(theme,on)')
    assert not re.search(r'NSTimer|CADisplayLink|dispatch_after|dispatch_source|NSFileManager|NSURL|UIScreen|NSDate|CACurrentMediaTime|arc4random|\b(open|read|write|socket|system)\s*\(',h), 'simple no new IO/timer'
    return len(simple_guards())


def check_vortex(s):
    t,v,r=(s[n] for n in ('PSTheme.h','PSVideoThemes.h','PSRenderer.h'))
    need(body(t,'PSTrackMotionKind('),'@"v_voidvortex"','return @"video.voidvortex";')
    need(v,'PSVideoVoidVortexImage(on,thumb,NO)','PSVideoVoidVortexTrack(c,on,neutral)','if (thumb) PSVideoVoidVortexThumb(c,on);','PSVideoThemePalette(@"v_voidvortex",on)','on?0x120727:0x090611','on?0x4A1768:0x26103F')
    need(r,'PSVideoVoidVortexBaseImage(on)','PSVideoVoidVortexArcPath(i,on)','PSVideoVoidVortexEnergyPath(on)')
    scene=body(r,'PSBuildVideoTrackScene('); branch=scene[scene.index('video.voidvortex'):scene.index('video.ice')]
    assert branch.count('PSFXShape(fx,')==4 and 'i<3' in branch, 'vortex 3 arcs + outline/energy/core budget6'
    for key in ('arc','outline','energy','core'):
        need(r,'@"ps.track.video.voidvortex.'+key+'"')
    need(body(r,'PSCreateTrackEffects('),'fx.cornerRadius=15.5','masksToBounds=YES')
    assert 'v_voidvortex' not in body(t,'PSUsesWideTrack('), 'vortex ordinary51x31'
    return 6


def check_suntrail(s):
    t,v,r,h=(s[n] for n in ('PSTheme.h','PSVideoThemes.h','PSRenderer.h','PSTheme20.h'))
    need(v,'#import "PSTheme20.h"','return PSVideoSunTrailImage(on,thumb,NO);','@"v_suntrailbear":@"星月拖尾·蓝"')
    need(body(t,'PSTrackMotionKind('),'@"v_suntrailbear"','return @"video.suntrailblue";')
    assert 'v_suntrailbear' not in body(t,'PSUsesWideTrack('), 'suntrail ordinary51x31'
    need(h,'thumb?CGSizeMake(27,27):CGSizeMake(51,31)','format.scale=2; format.opaque=NO;','if (thumb) PSVideoSunTrailThumb(c,on); else PSVideoSunTrailTrack(c,on,neutral);')
    need(body(h,'PSVideoSunTrailMoonPath('),'if (on) return p;')
    need(body(h,'PSVideoSunTrailSunPath('),'return on ?')
    need(body(h,'PSVideoSunTrailRaysPath('),'if (!on) return p;')
    need(body(h,'PSVideoSunTrailTailPath('),'if (!on || index>=3) return p;')
    need(body(h,'PSVideoSunTrailTrack('),'if (neutral) return;','if (on) {','else PSVideoPaint(PSVideoSunTrailMoonPath(on)')
    need(r,'base=PSVideoSunTrailBaseImage(on);','PSVideoSunTrailStarPath(i,on)','PSVideoSunTrailTailPath(i,on)')
    for suffix in ('starDrift','starTwinkle','trailTravel','trailFade','sheen'):
        key='@"ps.track.video.suntrail.'+suffix+'"'; assert r.count(key)==1, ('suntrail unique key',key)
    scene=body(r,'PSBuildVideoTrackScene(').split('video.suntrailblue',1)[1].split('video.flow',1)[0]
    assert scene.count('PSFXShape(fx,')==6 and 'i<2' in scene and 'i<3' in scene, 'suntrail layer budget8/4'
    assert not re.search(r'NSTimer|CADisplayLink|dispatch_after|dispatch_source|NSFileManager|NSURL|arc4random|UIScreen|NSDate|CACurrentMediaTime|\b(open|read|write|socket|system)\s*\(',h), 'suntrail deterministic vectors no IO/timer'
    return {'on':8,'off':4}


def check_actual(s, expected_keys, expected_names):
    t,v,r,p=(s[n] for n in ('PSTheme.h','PSVideoThemes.h','PSRenderer.h','prefs/PSPrefs.m'))
    assert registry(s)==expected_keys and len(set(registry(s)))==23, 'actual final23 exact ordered unique IDs'
    pairs=[]
    for name,marker in [('PSTheme.h','PSThemeDisplayNames(void)'),('PSVideoThemes.h','PSVideoThemeDisplayNames(void)'),('PSSimpleThemes.h','PSSimpleThemeDisplayNames(void)')]:
        pairs+=re.findall(r'@"([a-z0-9_]+)"\s*:\s*@"([^"\n]+)"',body(s[name],marker))
    pairs+=re.findall(r'names\[@"([a-z0-9_]+)"\]\s*=\s*@"([^"\n]+)"',body(t,'PSThemeDisplayNames(void)'))
    assert len(pairs)==23 and dict(pairs)==expected_names, 'actual final23 exact readable names'
    need(p,'PSThemeNames().count','PSThemeDisplayNames()[theme]')
    flow=check_flow(r,v)
    simple=check_simple(s); vortex=check_vortex(s); suntrail=check_suntrail(s)
    check_ring(t,r,s['PSRingMorphTheme.h'])
    # All old GIF and independent 60–180% state size gates still consume actual sources.
    for marker in ['PSThumbScale(NSDictionary','PSThumbScaleForState(NSDictionary']:
        need(body(t,marker),'NSNumber.class','isfinite(scale)','MIN(1.8, MAX(0.6, scale))')
    state=body(t,'PSThumbScaleForState(NSDictionary')
    need(state,'prefs[on ? @"thumbScaleOn" : @"thumbScaleOff"]','if (!n) return PSThumbScale(prefs);')
    assert state.index('if (!n)')<state.index('NSNumber.class'), 'absence-only fallback'
    apply=body(r,'- (void)applyPreferences:')
    need(apply,'BOOL onChanged=self.configured && self.lastOn!=on;','27.0*PSThumbScaleForState(prefs,i==1)','CGPoint to=CGPointMake((on!=rtl) ? self.root.bounds.size.width-15.5 : 15.5,15.5);')
    loops=body(r,'- (void)updateLoops {')
    need(loops,'self.lastActive && self.lastEnabled && !self.reducedMotion','PSBool(self.preferences,@"continuous",YES)','PSSpeed(self.preferences)')
    frames=body(r,'- (void)setFramesForLayer:')
    need(frames,'@"ps.frames"','run','UIImage.class')
    # Newly introduced headers contain vectors/code only: never private media/pixel data.
    for name in ('PSSimpleThemes.h','PSTheme20.h','PSRingMorphTheme.h'):
        assert not re.search(r'/var/|/private/|attachments|\.mp4|\.png|base64|data:image|AVPlayer|CGDataProviderCreateWithData',s[name],re.I), ('private media/pixel embed',name)
    return {'registry':expected_keys,'flow_source_predicates':len(flow),'simple_integration_guards':simple,'vortex_layers':vortex,'suntrail_layers':suntrail,'ring_B1':geometry_check(s['PSRingMorphTheme.h']),'ring_F2_C1':handoff_check(r,None)}
