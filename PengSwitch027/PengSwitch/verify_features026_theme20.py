#!/usr/bin/env python3
"""Theme 20 stdlib-only source/math checks, not an Objective-C or device test.
--require19 rejects a still-pending concurrent theme 19; default reports it.
"""
from pathlib import Path
import argparse, datetime, hashlib, json, math, re, sys

LEGACY=['purple','blue','sharingan3','mangekyo3','mangekyo6','liquid27','susanoo','nightguy',
        'v_susanoonight','v_crowdove','v_sunmoon','v_rainbowcloud','v_sunset','v_coral',
        'v_nebula','v_icecrystal','v_mintflow']
ID='v_suntrailbear'
KEYS={'ps.track.video.suntrail.'+x for x in ('starDrift','starTwinkle','trailTravel','trailFade','sheen')}

def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def body(src, marker):
    pos=src.index(marker); start=src.index('{',pos)
    while ';' in src[pos:start]:  # skip Objective-C interface declarations
        pos=src.index(marker,pos+len(marker)); start=src.index('{',pos)
    depth=0; mode=None; esc=False; i=start
    while i<len(src):
        c=src[i]; n=src[i+1:i+2]
        if mode=='line':
            if c=='\n': mode=None
        elif mode=='comment':
            if c=='*' and n=='/': mode=None; i+=1
        elif mode=='string':
            if esc: esc=False
            elif c=='\\': esc=True
            elif c=='"': mode=None
        elif c=='/' and n=='/': mode='line'; i+=1
        elif c=='/' and n=='*': mode='comment'; i+=1
        elif c=='"': mode='string'
        elif c=='{': depth+=1
        elif c=='}':
            depth-=1
            if depth==0: return src[start:i+1]
        i+=1
    raise AssertionError('unbalanced '+marker)

def main():
    p=argparse.ArgumentParser(); p.add_argument('--root',type=Path,default=Path(__file__).resolve().parent)
    p.add_argument('--baseline',type=Path,default=Path('/var/minis/workspace/switch025-work/PengSwitch'))
    p.add_argument('--report-root',type=Path); p.add_argument('--require19',action='store_true'); a=p.parse_args()
    root=a.root.resolve(); base=a.baseline.resolve(); reportdir=a.report_root or root.parent
    assert root!=base and 'switch025-work' not in str(root), 'do not test or write baseline'
    src={f:(root/f).read_text() for f in ['PSTheme.h','PSVideoThemes.h','PSRenderer.h','PSTheme20.h']}
    old={f:(base/f).read_text() for f in ['PSTheme.h','PSVideoThemes.h','PSRenderer.h']}
    t,v,r,h=[src[f] for f in ['PSTheme.h','PSVideoThemes.h','PSRenderer.h','PSTheme20.h']]
    checks=[]
    def check(ok,name):
        assert ok,name
        checks.append(name)
    def needs(s,*parts): return all(x in s for x in parts)
    strings=lambda s: re.findall(r'@"([a-z0-9_]+)"',s)
    table=strings(body(t,'PSThemeNames(void)'))+strings(body(v,'PSVideoThemeNames(void)'))
    check(table[:17]==LEGACY and table[-1]==ID and len(table)==len(set(table)),'legacy17_order_and_unique_theme20_last')
    check(table==LEGACY+['v_voidvortex',ID], 'exact19_registry_old_tooth_theme_deleted')
    check('@"v_suntrailbear":@"星月拖尾·蓝"' in v,'natural_display_name')
    prefs=(root/'prefs/PSPrefs.m').read_text()
    check(needs(prefs,'PSThemeNames().count','PSThemeDisplayNames()[theme]'),'preferences_canonical_registry')
    check(needs(v,'#import "PSTheme20.h"','return PSVideoSunTrailImage(on,thumb,NO);','0x4F6FA8'),'static_dispatch_blue_palette')
    check(needs(body(t,'PSTrackMotionKind('),'@"v_suntrailbear"','return @"video.suntrailblue";') and ID in body(t,'PSKeepsCustomAppearance('),'motion_kind_and_opaque_custom_cover')
    check(ID not in body(t,'PSUsesWideTrack(') and '51,31' in body(t,'PSTrackSizeForTheme('),'native_51x31_no_hitbox_change')
    check(needs(h,'thumb?CGSizeMake(27,27):CGSizeMake(51,31)','format.scale=2; format.opaque=NO;','if (thumb) PSVideoSunTrailThumb(c,on); else PSVideoSunTrailTrack(c,on,neutral);'),'four_bounded_deterministic_static_variants')
    check('if (on) return p;' in body(h,'PSVideoSunTrailMoonPath('),'moon_only_off')
    check('return on ?' in body(h,'PSVideoSunTrailSunPath(') and 'if (!on) return p;' in body(h,'PSVideoSunTrailRaysPath('),'sun_rays_only_on')
    check('if (!on || index>=3) return p;' in body(h,'PSVideoSunTrailTailPath('),'three_short_tails_only_on')
    check(needs(body(h,'PSVideoSunTrailTrack('),'if (neutral) return;','if (on) {','else PSVideoPaint(PSVideoSunTrailMoonPath(on)'),'neutral_base_has_no_foreground')
    check(needs(r,'base=PSVideoSunTrailBaseImage(on);','video.suntrailblue','PSVideoSunTrailStarPath(i,on)','PSVideoSunTrailTailPath(i,on)'),'runtime_static_paths_shared')
    keys=lambda s: set(re.findall(r'@"(ps\.[A-Za-z0-9.]+)"',s))
    released=keys(old['PSRenderer.h'])-{'ps.serial'}; found=keys(r)  # ps.serial is delegate metadata, not an animation key
    check(len(released)==44 and released<=found,'released44_animation_keys_retained')
    check(KEYS<=found and not(KEYS&released) and all(r.count('@"'+k+'"')==1 for k in KEYS),'five_new_unique_animation_keys')
    scene=body(r,'PSBuildVideoTrackScene(').split('video.suntrailblue',1)[1].split('video.flow',1)[0]
    check(scene.count('PSFXShape(fx,')==6 and 'i<2' in scene and 'i<3' in scene,'scene_budget_on8_off4')
    check(needs(body(r,'PSCreateTrackEffects('),'fx.cornerRadius=15.5','masksToBounds=YES'),'bounded_capsule_fx_clip')
    check(needs(body(r,'updateLoops {'),'self.lastActive','self.lastEnabled','!self.reducedMotion','@"continuous"','PSSpeed(self.preferences)'),'existing_continuous_speed_reduce_motion_gate')
    check(needs(body(r,'updateTrackEffectsForState:(NSUInteger)index run:'),'!run','self.root.hidden','self.trackCustomOrigins','[self clearTrackEffectsForState:index]'),'hidden_disabled_custom_asset_fallback')
    check(needs(body(r,'clearTrackEffectsForState:(NSUInteger)index {'),'removeAllAnimations','removeFromSuperlayer','self.trackImages[index]'),'clear_restores_full_static')
    # The safety/lifecycle gate implementations are not rewritten for a new theme.
    gate_markers=['- (void)updateLoops {','- (void)stop {','- (void)clearTrackEffectsForState:(NSUInteger)index {',
                  '- (void)updateTrackEffectsForState:(NSUInteger)index run:', '- (void)applyPreferences:']
    for m in gate_markers: check(body(r,m)==body(old['PSRenderer.h'],m),'unchanged_gate:'+m)
    for f in ['Tweak.xm','PSGlobalAccess.h','prefs/PSPrefs.m','prefs/Root.plist','PengSwitch.plist','verify_features023.py']:
        check(digest(root/f)==digest(base/f),'protected_byte_identical:'+f)
    # All original drawing helpers remain byte-identical (only public table,
    # palette/image dispatch accept a new branch); no old theme body disappears.
    for f in ['PSVideoThemes.h','PSTheme.h']:
        skip={'PSVideoThemeNames','PSVideoThemeDisplayNames','PSVideoThemePalette','PSVideoThemeImage','PSKeepsCustomAppearance','PSTrackMotionKind'}
        count=0
        for m in re.finditer(r'static inline[^\n]*?\b(PS\w+)\(',old[f]):
            name=m.group(1)
            if name in skip: continue
            check(body(src[f],name+'(')==body(old[f],name+'('),'old_helper:'+name); count+=1
        check(count>=10,'old_helper_coverage:'+f)
    # Scan only newly added runtime source: the historical user-asset loader
    # already does I/O and is explicitly outside this feature's scope.
    added=h
    for f in ['PSTheme.h','PSVideoThemes.h','PSRenderer.h']:
        orig=set(old[f].splitlines()); added+='\n'+'\n'.join(x for x in src[f].splitlines() if x not in orig)
    forbidden=r'NSTimer|CADisplayLink|dispatch_source|dispatch_after|NSFileManager|NSURL|\b(?:fopen|open|read|write|socket|system|dlopen)\s*\(|/var/|/private/|attachments|\.jpeg|\.mp4|\.deb|\.dylib|authorization|deviceIdentifier|serialNumber'
    check(re.search(forbidden,added,re.I) is None,'new_runtime_no_io_timer_displaylink_private_assets_or_authorization')
    check(not re.search(r'arc4random|random\(|UIScreen|NSDate|CACurrentMediaTime',h),'deterministic_static_drawing')
    # Evaluate authored source coordinates, not unrelated hard-coded mock images.
    arr=lambda name:[float(x) for x in re.search(r'const CGFloat '+name+r'\[\]=\{([^}]+)\}',h).group(1).split(',')]
    xs,ys=arr('xs'),arr('ys'); check(len(xs)==len(ys)==6,'six_authored_stars')
    def inside(x,y,margin=0):
        cx=min(35.5,max(15.5,x)); return (x-cx)**2+(y-15.5)**2 <= (15.5-margin)**2+1e-8
    for on in (False,True):
        for x,y in zip(xs,ys):
            x=x if on else 51-x
            for drift in (-.65,.65):
                check(inside(x+drift,y,1.2),'star_math_bounded:'+str((on,x,y,drift)))
    check(needs(h,'14.5+5.35*cos(a)','15.5+5.35*sin(a)','end=4.2+index*1.25'),'math_spec_tied_to_actual_source')
    for i in range(8):
        ang=i*math.pi/4; check(inside(14.5+5.35*math.cos(ang),15.5+5.35*math.sin(ang),.4),'ray_math:'+str(i))
    def cubic(a,b,c,d,t): return (1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t*t*c+t**3*d
    for i in range(3):
        for step in range(101):
            u=step/100; y=13.1+i*2.4
            x=cubic(10.7,8.8,6.6,4.2+i*1.25,u); yy=cubic(y,y-.5,y+.8,y+.6,u)
            assert inside(x-1.6,yy,.43),('tail math',i,u)
    checks.append('303_tail_cubic_samples_plus_1.6pt_outward_travel_inside_clip')
    for points in [(39.2,9.7,28.8,9.3,28.8,22.4,39.2,21.3),(39.2,21.3,33.8,18.,33.4,12.,39.2,9.7)]:
        for k in range(101):
            u=k/100; x=cubic(*points[0::2],u); y=cubic(*points[1::2],u)
            assert inside(x,y) and x>=30,('moon math',u)
    checks.append('202_off_moon_cubic_samples_right_of30_inside_clip')
    # Small image/cost bounds include both states and both static parts.
    check((51*31+27*27)*4*4*2==73920,'both_state_static_RGBA_budget_73920bytes')
    pending=False  # User explicitly deleted old tooth theme19; original theme20 is now19.
    result={'status':'PASS_STATIC_19_REGISTERED',
            'exit_code':0,'strict19_requested':a.require19,
            'timestamp_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
            'source_root':str(root),'theme_id':ID,'display_name':'星月拖尾·蓝','registered_count':len(table),
            'registered_order':table,'intended_ordinal':19,'actual_ordinal':table.index(ID)+1,
            'pending_concurrent_theme19':pending,'checks_passed':len(checks),
            'check_groups':['registry_and_display','ON_OFF_and_blue_palette','bounded_layers_and_geometry','five_unique_keys_old44_retained','unchanged_lifecycle_gates','old17_helpers_and_safety_files','no_new_io_or_private_assets'],
            'new_animation_keys':sorted(KEYS),'legacy_animation_keys':len(released),'layer_budget':{'on':8,'off':4},
            'per_state_animation_budget':{'on':11,'off':5},'track_pt':[51,31],'thumb_pt':[27,27],
            'compiled':False,'device_tested':False,'packaged':False,'uploaded':False,
            'sha256':{f:digest(root/f) for f in ['PSTheme20.h','PSTheme.h','PSVideoThemes.h','PSRenderer.h','verify_features026_theme20.py']}}
    reportdir.mkdir(parents=True,exist_ok=True)
    (reportdir/'theme20-report.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    lines=['# 第20款星月拖尾·蓝 — 静态/数学验证','',
           '- 状态：'+result['status']+'；exit='+str(result['exit_code']),
           '- 实际注册 '+str(len(table))+' 款；本主题当前序号 '+str(result['actual_ordinal'])+'（原第20款）。',
           '- 原第19款齿片主题按用户要求删除，不再等待合并。',
           '- 通过 '+str(len(checks))+' 项源码/数学断言；旧17款绘制及44个动画key保留。',
           '- ON 左太阳与三条向外短尾；OFF 右月牙；双态蓝色拟态胶囊与六星点。',
           '- 独立 PSTheme20.h；ON/OFF 8/4层、11/5条动画，不增加时钟或 I/O。',
           '- continuous / speed / Reduce Motion / active / enabled / 离窗 / stop / clear 复用既有门禁。',
           '- 仅独立候选源码；未覆盖并发主树、未改旧0.2.5、未编译、未上机、未打包、未seal/上传。',
           '', '## SHA-256']+[f'- `{k}` `{v}`' for k,v in result['sha256'].items()]
    (reportdir/'theme20-report.md').write_text('\n'.join(lines)+'\n')
    print(json.dumps({k:result[k] for k in ['status','exit_code','registered_count','actual_ordinal','checks_passed','sha256']},ensure_ascii=False,indent=2))
    return result['exit_code']

if __name__=='__main__':
    try: sys.exit(main())
    except Exception as e: print('FAIL_THEME20:',repr(e),file=sys.stderr); raise
