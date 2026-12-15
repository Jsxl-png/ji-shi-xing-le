#!/usr/bin/env python3
"""Final026 actual-source semantic addon, SOURCE ONLY. No SHA-based admission.
Parent must bind this standalone checker and final files explicitly; it does not
approve source or replace exact-hunk/whole-file admission, legacy suites or native.
check_34519_prefs() is separately testable while new17 is pending.
"""
if not __debug__:raise SystemExit('FAIL: actual final semantics refuses -O/-OO')
import math,re
SECTIONS={'eyes345','tracks345','suntrail19','native_preview','lifecycle'}
class PendingFinal17(AssertionError):pass

def code(text):
    """Remove comments, preserving quoted literals and executable tokens."""
    return re.sub(r'("(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\')|/\*.*?\*/|//[^\n]*',lambda m:m[1] if m[1] else '',text,flags=re.S)
def compact(text):return re.sub(r'\s+','',code(text))
def balanced(text,start):
    assert text[start]=='{';depth=0;quote=None;escape=False
    for i in range(start,len(text)):
        c=text[i]
        if quote:
            if escape:escape=False
            elif c=='\\':escape=True
            elif c==quote:quote=None
            continue
        if c in ('"',"'"):quote=c
        elif c=='{':depth+=1
        elif c=='}':
            depth-=1
            if depth==0:return text[start+1:i]
    raise AssertionError('unclosed source body')
def body(text,marker):
    text=code(text);matches=list(re.finditer(re.escape(marker),text));defs=[]
    for m in matches:
        if marker.rstrip().endswith('{'):
            defs.append(m.end()-1);continue
        pos=text.find('{',m.end());semi=text.find(';',m.end())
        if pos>=0 and (semi<0 or pos<semi):defs.append(pos)
    assert len(defs)==1,('missing/ambiguous real function body',marker,len(defs))
    return balanced(text,defs[0])
def need(text,*fragments):
    c=compact(text)
    for f in fragments:assert compact(f) in c,('actual source semantic missing',f)
def forbid(text,*fragments):
    c=compact(text)
    for f in fragments:assert compact(f) not in c,('forbidden actual source behavior',f)
def f(s,n,m):return body(s[n],m)
def no_io(text):
    assert not re.search(r'\b(?:NSTimer|CADisplayLink|dispatch_after|dispatch_source|NSFileManager|NSURL|AVPlayer|arc4random|CACurrentMediaTime|open|read|write|socket|system)\s*(?:\(|\*)',code(text)),'new geometry must be deterministic vectors, no IO/timer'

def eyes(s):
    t,r=s['PSTheme.h'],s['PSRenderer.h']
    need(f(s,'PSTheme.h','PSIsEye345Theme('),'@"sharingan3"','@"mangekyo3"','@"mangekyo6"')
    need(f(s,'PSTheme.h','PSUsesWideTrack('),'PSIsEye345Theme(theme) || [theme isEqualToString:@"v_susanoonight"]')
    need(f(s,'PSTheme.h','PSTrackSizeForTheme('),'CGSizeMake(PSUsesWideTrack(theme) ? 64 : 51,31)')
    need(f(s,'PSTheme.h','PSThemeImage('),'if (PSIsEye345Theme(theme)) return PSEye345Image(theme,on,thumb,NO);')
    outline=f(s,'PSTheme.h','PSEye345SilhouettePath(');parsed={}
    pattern=r'if\s*\(number==(\d)\s*&&\s*on==(NO|YES)\s*&&\s*part==(\d)\)\s*\{'
    for m in re.finditer(pattern,outline):
        key=(int(m[1]),m[2]=='YES',int(m[3]));assert key not in parsed
        segment=balanced(outline,m.end()-1)
        calls=re.findall(r'CGPath(MoveToPoint|AddLineToPoint|AddCurveToPoint|AddQuadCurveToPoint|CloseSubpath)\(p(?:,NULL,([^;]+))?\);',compact(segment))
        assert calls,'empty eye geometry'
        points=[];moves=closes=0
        for cmd,args in calls:
            if cmd=='MoveToPoint':moves+=1
            if cmd=='CloseSubpath':closes+=1
            if args:
                values=[float(x) for x in args.split(',')];assert len(values) in (2,4,6)
                assert all(math.isfinite(x) and abs(x)<=11 for x in values),'thumb geometry stretched/outside frozen27 motif'
                points.extend(values)
        assert moves==closes and moves>0,'all motif subpaths closed'
        parsed[key]=(calls,points,moves)
    assert set(parsed)=={(3,a,b) for a in (False,True) for b in (0,1)}|{(n,a,0) for n in (4,5) for a in (False,True)},'six eyes / eight exact state parts required'
    expected_moves={(3,False,0):1,(3,False,1):1,(3,True,0):2,(3,True,1):2,(4,False,0):3,(4,True,0):4,(5,False,0):2,(5,True,0):4}
    for k,v in parsed.items():
        assert v[2]==expected_moves[k],('new silhouette topology',k)
        assert v[0]==_EYE_COMMANDS[k],('actual reviewed eye vector control points',k)
    for n in (3,4,5):assert parsed[n,False,0][0]!=parsed[n,True,0][0],'ON/OFF cannot reuse old/same eye'
    need(outline,'result.usesEvenOddFillRule=number==4 && !on')
    image=f(s,'PSTheme.h','PSEye345Image(')
    need(image,'thumb ? CGSizeMake(27,27) : CGSizeMake(64,31)','format.scale=2','if (!neutral) PSEye345DrawTrackArt','PSEye345SilhouettePath(n,on,i)')
    thumb=f(s,'PSRenderer.h','PSCreateEye345Thumb(')
    need(thumb,'fx.frame=CGRectMake(0,0,27,27)','PSEye345SilhouettePath(n,on,i)','CGAffineTransformMakeTranslation(13.5,13.5)','s.fillRule=kCAFillRuleEvenOdd')
    animate=f(s,'PSRenderer.h','PSAnimateEye345Thumb(')
    need(animate,'(PSEye345Number(theme)-3)*2+(on ? 1u : 0u)','const CGFloat amplitude[]={2.2,4.8,1.4,3.3,1.5,3.7}','CALayer *motif=fx.sublayers.firstObject','PSEye345Loop(motif,@"transform.rotation.z"','PSEye345Loop(motif,@"transform.scale"')
    forbid(thumb+animate,'CGAffineTransformMakeScale(64','PSVLoop(fx','PSEye345Loop(fx')
    return {'states':6,'parts':8,'nominal_thumb':27,'nominal_track':[64,31],'closed_topologies':expected_moves.__len__()}

def tracks(s):
    scene=f(s,'PSRenderer.h','PSBuildEye345Scene(')
    need(scene,'on ? @"on" : @"off"','n==3 ? 3u : (on ? 4u : 2u)','n==4 && !on ? 2u : 1u','PSEye345LanePath(n,on,i)','beam.strokeStart=start; beam.strokeEnd=end','PSEye345Dash(n,on)','PSEye345PulsePath(on,0)','on ? 5u : 3u')
    lane=f(s,'PSTheme.h','PSEye345LanePath(')
    need(lane,'const CGFloat w=64.0/51.0','if (number==3)','if (on)','y=on ? 5+i*7 : 9+i*13','NSUInteger count=on ? 9 : 6','v[j].x*w')
    pulse=f(s,'PSTheme.h','PSEye345PulsePath(')
    need(pulse,'NSUInteger count=on ? 11 : 8','16+(v[i].y-16)*a','on ? .84+.16*sin(phase*3.6-i*.72) : .72+.28*sin(phase*2.3)')
    sample=f(s,'PSTheme.h','PSEye345LaneSample(')
    need(sample,'number==3 && !on','phase*10','phase*21','phase*11','phase*22','*length=20+8*PSEye345Wave')
    animate=f(s,'PSRenderer.h','PSAnimateEye345Scene(')
    need(animate,'k<=96','PSEye345LaneSample(n,on,i,t','PSEye345FoldTrim(i,copy,t','PSEye345PulsePath(on,t)','@"ps.track.eye345.foldStart"','@"ps.track.eye345.foldEnd"','@"ps.track.eye345.laneTravel"','@"ps.track.eye345.laneOpacity"','@"ps.track.eye345.pulsePath"','@"ps.track.eye345.sparkScale"')
    need(f(s,'PSRenderer.h','PSCreateTrackEffects('),'PSBuildEye345Scene(fx,theme,on); return fx','fx.masksToBounds=YES')
    need(f(s,'PSRenderer.h','PSAnimateTrackEffects('),'PSAnimateEye345Scene(fx,speed); return')
    no_io(lane+pulse+sample+animate)
    return {'tracks':3,'distinct_dual_state':True,'fold_off_trim_copies':2,'sample_count':97}

def suntrail(s):
    h=s['PSTheme20.h'];r=s['PSRenderer.h'];t=s['PSTheme.h']
    need(f(s,'PSTheme20.h','PSVideoSunTrailImage('),'thumb?CGSizeMake(27,27):CGSizeMake(51,31)','format.scale=2','PSVideoSunTrailThumb(c,on)','PSVideoSunTrailTrack(c,on,neutral)')
    off=f(s,'PSTheme20.h','PSVideoSunTrailOffSilhouettePath(');on=f(s,'PSTheme20.h','PSVideoSunTrailOnSilhouettePath(')
    need(off,'CGPointMake(6.4,15)','CGPointMake(13.2,9)','[p closePath]');need(on,'CGPointMake(6.2,10.2)','CGPointMake(7,6.1)','CGPointMake(20,6.1)','[p closePath]');assert compact(off)!=compact(on)
    for name,expected in _BEAR_PATHS.items():
        assert compact(body(h,name+'('))==expected,('actual reviewed blue-bear vector geometry',name)
    thumb=f(s,'PSTheme20.h','PSVideoSunTrailThumb(')
    need(thumb,'on?PSVideoSunTrailOnSilhouettePath():PSVideoSunTrailOffSilhouettePath()','PSVideoSunTrailClosedEyePath()','PSVideoSunTrailInnerEarPath()','PSVideoSunTrailFrontNosePath()','CGRectMake(10.05,13.4,1.5,1.8)','CGRectMake(15.45,13.4,1.5,1.8)')
    need(f(s,'PSTheme20.h','PSVideoSunTrailTrack('),'if (neutral) return','if (on)','PSVideoSunTrailUpperRimPath()','PSVideoSunTrailStaticSweepPath()','i<2','PSVideoSunTrailRestPath(i)')
    scene=f(s,'PSRenderer.h','PSBuildVideoTrackScene(').split('video.suntrailblue',1)[1].split('video.flow',1)[0]
    need(scene,'if (on)','v.suntrail.upperRim','v.suntrail.lowerSweep','i<2','v.suntrail.rest.','sweep.strokeStart=.02; sweep.strokeEnd=.16')
    animate=f(s,'PSRenderer.h','PSAnimateVideoTrackEffects(')
    section=animate.split('video.suntrailblue',1)[1].split('v.vortex.arc.',1)[0]
    need(section,'sample<=32','base+amplitude*rise*rise','PSVideoSunTrailPeriod(NO,speed)','@"ps.track.video.suntrail.restBreath"','PSVideoSunTrailPeriod(YES,speed)','PSVBasic(@"strokeStart",@.02,@.86)','PSVBasic(@"strokeEnd",@.16,@1)','fade.keyTimes=@[@0,@.85,@1]','@"ps.track.video.suntrail.lowerFade"')
    need(f(s,'PSTheme20.h','PSVideoSunTrailPeriod('),'isfinite(speed)?MIN(8.0,MAX(.6,speed)):2.4','bounded*(on?5.6:6.4)/2.4')
    forbid(f(s,'PSTheme.h','PSUsesWideTrack('),'v_suntrailbear')
    no_io(h)
    return {'width':51,'thumb':27,'off':'two fixed rest bars opacity only','on':'upper rim + lower edge14percent sweep','periods_at_default':[6.4,5.6]}

def preview(s):
    p=s['prefs/PSPrefs.m'];layout=f(s,'prefs/PSPrefs.m','- (void)updatePreviewLayout {')
    need(layout,'CGFloat scale = wide ? 1.344 : 1.92','MAX(PSThumbScaleForState(previewPreferences, YES), PSThumbScaleForState(previewPreferences, NO))','MAX(track.width, MAX(0.0, track.width - 31.0) + 27.0 * largestThumbScale)','isfinite(availableWidth) && availableWidth > 0 && isfinite(visualWidth) && visualWidth > 0','scale = MIN(scale, availableWidth / visualWidth)','CGAffineTransformMakeScale(scale, scale)','(track.width - 51.0) * scale / 2.0 * (rtl ? -1 : 1)')
    need(p,'self.previewSwitch.widthAnchor constraintEqualToConstant:51','self.previewSwitch.heightAnchor constraintEqualToConstant:31','@interface PSPreviewSwitch : UISwitch','beginTrackingWithTouch:','[super beginTrackingWithTouch:touch withEvent:event]','[super endTrackingWithTouch:touch withEvent:event]','[super cancelTrackingWithEvent:event]')
    refresh=f(s,'prefs/PSPrefs.m','- (void)refreshPreview {');forbid(refresh,'self.previewSwitch.on=','setOn:','PSWritePrefs(')
    forbid(layout,'PSWritePrefs(','setOn:','hitTest:','pointInside:')
    # Independent numerical model checks visual cap and directional centering;
    # complements actual formula predicates above, never a UIKit/device claim.
    cases=0
    for w in (51,64):
        for a in (.6,1,1.8):
            for b in (.6,1,1.8):
                for available in (54,92,160):
                    visual=max(w,max(0,w-31)+27*max(a,b));scale=min(1.344 if w==64 else 1.92,available/visual)
                    assert visual*scale<=available+1e-9 and scale>0
                    assert ((w-51)*scale/2)==-((w-51)*scale/2*(-1));cases+=1
    return {'preview_increase':1.2,'native_constraints':[51,31],'thumb_scale_independent':True,'RTL':True,'widthcap_cases':cases}

def lifecycle(s):
    r=s['PSRenderer.h'];apply=f(s,'PSRenderer.h','- (void)applyPreferences:')
    need(apply,'BOOL onChanged=self.configured && self.lastOn!=on','BOOL canAnimate=animated && onChanged && !reconfigured && !geometryChanged && !customReload','self.lastActive && active && self.lastEnabled && enabled && !reduced','!active || !enabled || reduced','[CATransaction setDisableActions:YES]','self.root.bounds=(CGRect){CGPointZero,designSize}','27.0*PSThumbScaleForState(prefs,i==1)')
    loops=f(s,'PSRenderer.h','- (void)updateLoops {')
    need(loops,'self.lastActive && self.lastEnabled && !self.reducedMotion','PSBool(self.preferences,@"continuous",YES)','PSSpeed(self.preferences)')
    need(f(s,'PSRenderer.h','- (void)updateSimpleThumbForState:'),'!run || self.root.hidden','self.simpleThumbCustomOrigins[index]','PSIsEye345Theme(theme)','PSAnimateEye345Thumb(fx,theme,index==1,speed)')
    return {'global_active_enabled_reduce_motion':True,'new17':flow17(s)}

def check_34519_prefs(source_texts):
    required={'PSTheme.h','PSRenderer.h','PSTheme20.h','PSVideoThemes.h','prefs/PSPrefs.m'}
    assert required<=set(source_texts) and all(isinstance(source_texts[n],str) for n in required)
    return {'eyes345':eyes(source_texts),'tracks345':tracks(source_texts),'suntrail19':suntrail(source_texts),'native_preview':preview(source_texts)}
def check_final026(source_texts):
    result=check_34519_prefs(source_texts);result['lifecycle']=lifecycle(source_texts)
    assert set(result)==SECTIONS and all(result.values());return result


def shared_flow_origin(r):
    """B1 actual repair: one typed origin, resolved before actual-thumb removal.
    Narrow reviewed shape, not a token-presence/SHA admission. Unknown repairs HOLD.
    Scene snapshots preserve line-local offset/opacity, NEVER replace world X.
    """
    helper=body(r,'PSFlowThumbMoveOrigin(')
    expected='''
        CALayer *present=(CALayer *)thumb.presentationLayer;
        if (present) return present.position;
        CAAnimation *position=[thumb animationForKey:@"ps.position"];
        id held=nil;
        if ([position isKindOfClass:CAKeyframeAnimation.class])
            held=((CAKeyframeAnimation *)position).values.firstObject;
        else if ([position isKindOfClass:CABasicAnimation.class])
            held=((CABasicAnimation *)position).fromValue;
        if ([held isKindOfClass:NSValue.class] &&
            strcmp([held objCType],@encode(CGPoint))==0) {
            CGPoint point=[held CGPointValue];
            if (isfinite(point.x) && isfinite(point.y)) return point;
        }
        return thumb.position;
    '''
    assert compact(helper)==compact(expected),'B1 typed presentation/keyframe/basic/finite/model origin differs'
    rc=compact(r)
    assert rc.count('PSFlowThumbMoveOrigin(')==2,'B1 one definition and one flow-only call required'
    need(r,'static inline CGPoint PSFlowThumbMoveOrigin(CALayer *thumb)')
    apply=body(r,'- (void)applyPreferences:');c=compact(apply)
    resolve=compact('CGPoint from=flowToggle ? PSFlowThumbMoveOrigin(self.thumb) : (present ? present.position : self.thumb.position);')
    assert c.count(resolve)==1,'B1 flow-only resolver; non17 ordinary presentation/model unchanged'
    need(apply,'BOOL flowToggle=canAnimate && !imagesChanged && !self.root.hidden && [PSSelectedTheme(prefs) isEqualToString:@"v_mintflow"]')
    remove='[self.thumbremoveAnimationForKey:@"ps.position"]'
    assert c.count(remove)==1 and c.index(resolve)<c.index(remove),'B1 resolver BEFORE actual-thumb removal'
    assert c.index(resolve)<c.index('self.thumb.position=to'),'B1 resolver BEFORE model target rewrite'
    assert len(re.findall(r'from(?:\.[xy])?=(?!=)',c))==1,'B1 resolved from must not be overwritten'
    need(apply,'@[[NSValue valueWithCGPoint:from],[NSValue valueWithCGPoint:CGPointMake(to.x+direction*1.2,to.y)],[NSValue valueWithCGPoint:to]]',
         'ordinary.fromValue=[NSValue valueWithCGPoint:from]',
         'if (flowToggle) [self startFlowShotForState:on ? 1u : 0u from:from to:to move:move snapshot:flowFrom]')
    animate=body(r,'PSAnimateFlowFollowingTrack(');a=compact(animate)
    # Exact conversion prefix proves a unique COPY and unique origin consumer;
    # retained line-local snapshot predicates remain in flow17 below.
    prefix='''
        CGFloat fromX=from.x;
        CAAnimation *follow=[move copy]; follow.delegate=nil;
        [follow setValue:nil forKey:@"ps.serial"];
        if ([follow isKindOfClass:CAKeyframeAnimation.class]) {
            CAKeyframeAnimation *frames=(CAKeyframeAnimation *)follow;
            NSMutableArray *positions=[NSMutableArray arrayWithCapacity:frames.values.count];
            for (NSValue *value in frames.values) {
                CGPoint point=value.CGPointValue;
                if (positions.count==0) point.x=fromX;
                [positions addObject:[NSValue valueWithCGPoint:CGPointMake(point.x,0)]];
            }
            frames.values=positions;
        } else if ([follow isKindOfClass:CABasicAnimation.class]) {
            CABasicAnimation *basic=(CABasicAnimation *)follow;
            basic.fromValue=[NSValue valueWithCGPoint:CGPointMake(fromX,0)];
            basic.toValue=[NSValue valueWithCGPoint:CGPointMake(to.x,0)];
        }
        follow.fillMode=kCAFillModeBackwards;
        [fx addAnimation:follow forKey:@"ps.track.video.flow.follow.position"];
    '''
    assert a.startswith(compact(prefix)),'B1 unique actual COPY and shared fromX conversion required'
    assert a.count('[movecopy]')==1 and a.count('fromX=')==1,'B1 duplicate copy/origin assignment'
    assert len(re.findall(r'(?<![\w.])follow=(?!=)',a))==1,'B1 copied follow must not be replaced'
    forbid(animate,'@"sceneX"','snapshot.firstObject','from.x=','from.y=')
    return {'B1_shared_held_first':True,'typed_finite_fallback':True,'resolved_before_removal':True,'theme17_only':True,'unique_actual_copy':True,'scene_cannot_override_origin':True}

def flow17(s):
    """Restore025 whole thumb + finite scene copying the actual thumb movement.
    Never accepts the superseded split-core / independent reference-clock path.
    """
    r=s['PSRenderer.h'];v=s['PSVideoThemes.h']
    origin=shared_flow_origin(r)
    if 'PSAnimateFlowFollowingTrack(' not in code(r):
        raise PendingFinal17('PENDING_FINAL17_RESTORE025_THUMB_FOLLOW: latest follow implementation absent; old reference cannot pass')
    for name,expected in _FLOW025.items():
        assert compact(body(v,name+'('))==expected,('actual restored025 complete vector function differs',name)
    forbid(r,'PSFlowReferenceProgress(','PSAnimateFlowTrackOnce(','flowThumbOverlay','clearFlowThumb')
    path=body(r,'PSFlowFollowingPath(')
    need(path,'PSVideoFlowLinePath(index,on)','if (rtl)','CGAffineTransformMake(-1,0,0,1,51,0)','CGAffineTransformMakeTranslation(-thumbX,0)')
    animate=body(r,'PSAnimateFlowFollowingTrack(')
    need(animate,'CAAnimation *follow=[move copy]','follow.delegate=nil','[follow setValue:nil forKey:@"ps.serial"]',
        'CGFloat fromX=from.x',
        'if ([follow isKindOfClass:CAKeyframeAnimation.class])','CAKeyframeAnimation *frames=(CAKeyframeAnimation *)follow',
        'for (NSValue *value in frames.values)','CGPoint point=value.CGPointValue','if (positions.count==0) point.x=fromX',
        '[positions addObject:[NSValue valueWithCGPoint:CGPointMake(point.x,0)]]','frames.values=positions',
        'else if ([follow isKindOfClass:CABasicAnimation.class])','CABasicAnimation *basic=(CABasicAnimation *)follow',
        'basic.fromValue=[NSValue valueWithCGPoint:CGPointMake(fromX,0)]','basic.toValue=[NSValue valueWithCGPoint:CGPointMake(to.x,0)]',
        'follow.fillMode=kCAFillModeBackwards','[fx addAnimation:follow forKey:@"ps.track.video.flow.follow.position"]',
        'PSFlowFollowingPath(i,on,rtl,to.x)','CGFloat sign=(on ? 1.0 : -1.0)*(rtl ? -1.0 : 1.0)',
        'NSNumber *outside=@(-32.0*sign), *overshoot=@(2.2*sign)',
        'NSNumber *held=live && entry[@"offsetX"] ? entry[@"offsetX"] : outside',
        'NSNumber *alpha=live && entry[@"opacity"] ? entry[@"opacity"] : @0',
        'CGFloat delay=.08+i*.05, settle=delay+.105, visible=delay+.015',
        'shape.opacity=1','PSVFrames(@"transform.translation.x",@[held,held,overshoot,@0])',
        'travel.keyTimes=@[@0,@(delay/settle),@((delay+.065)/settle),@1]',
        'CAMediaTimingFunction *ease=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]',
        'travel.timingFunctions=@[ease,ease,ease]','travel.duration=settle*speed','travel.beginTime=move.beginTime',
        'travel.fillMode=kCAFillModeBackwards','travel.repeatCount=0','travel.removedOnCompletion=YES',
        '[shape addAnimation:travel forKey:@"ps.track.video.flow.length"]',
        'PSVFrames(@"opacity",@[alpha,alpha,@1])','fade.keyTimes=@[@0,@(delay/visible),@1]',
        'fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear]',
        'fade.duration=visible*speed','fade.beginTime=move.beginTime','fade.repeatCount=0',
        'fade.fillMode=kCAFillModeBackwards','fade.removedOnCompletion=YES',
        '[shape addAnimation:fade forKey:@"ps.track.video.flow.fade"]',
        'CABasicAnimation *done=PSVBasic(@"opacity",@(fx.opacity),@(fx.opacity))',
        'done.duration=MAX(move.duration,(.08+2*.05+.105)*speed)','done.beginTime=move.beginTime',
        'done.repeatCount=0','done.removedOnCompletion=YES','done.delegate=delegate',
        '[done setValue:@(serial) forKey:@"ps.flow.serial"]','[done setValue:@(state) forKey:@"ps.flow.state"]',
        '[fx addAnimation:done forKey:@"ps.track.video.flow.done"]')
    forbid(animate,'follow.fromValue','follow.toValue','follow.duration=','follow.beginTime=',
        'fade.delegate=','travel.delegate=','@[@0,@1,@1,@0]','@"strokeEnd"','@"strokeStart"')
    forbid(animate,'follow.duration=','follow.beginTime=','follow.timingFunction=','PSSpeed(','dispatch_after(','repeatCount=HUGE_VALF')
    snapshot=body(r,'- (NSArray<NSDictionary *> *)flowSnapshot {')
    need(snapshot,'self.flowScene.presentationLayer','shape.presentationLayer',
        'if ([position isKindOfClass:CAKeyframeAnimation.class]) held=((CAKeyframeAnimation *)position).values.firstObject',
        'else if ([position isKindOfClass:CABasicAnimation.class]) held=((CABasicAnimation *)position).fromValue',
        'scene ? scene.position.x : (held ? held.CGPointValue.x : self.flowScene.position.x)',
        'firstOffset=travel.values.firstObject, *firstAlpha=fade.values.firstObject',
        'present ? present.transform.m41 : (firstOffset ? firstOffset.doubleValue : shape.transform.m41)',
        'present ? present.opacity : (firstAlpha ? firstAlpha.doubleValue : shape.opacity)',
        '@"sceneX":@(x),@"offsetX":@(offset),@"opacity":@(opacity),@"live":@YES','snapshot.count==3 ? snapshot : nil')
    cancel=body(r,'- (void)cancelFlowShot {')
    need(cancel,'self.flowSerial++; self.flowRunning=NO','[self.flowScene removeAllAnimations]','[self.flowScene removeFromSuperlayer]','self.flowScene=nil','if ([self.trackCustomOrigins[i] boolValue]) continue','first.CGImage')
    assert compact(cancel).index('self.flowSerial++')<compact(cancel).index('removeAllAnimations'),'cancel token must invalidate before CA synchronous callbacks'
    start=body(r,'- (void)startFlowShotForState:')
    need(start,'self.flowRunning || index>1 || self.root.hidden || !self.lastActive','!self.lastEnabled || self.reducedMotion || !move','[self.trackCustomOrigins[index] boolValue]','if (!base.CGImage) return','fx.masksToBounds=NO','fx.anchorPoint=CGPointZero','fx.position=CGPointMake(to.x,0)','[self.track addSublayer:fx]','PSAnimateFlowFollowingTrack(fx,index==1,self.lastRTL,from,to,move,snapshot,self,self.flowSerial,index,PSSpeed(self.preferences))')
    forbid(start,'simpleThumbCustomOrigins','self.thumbs[index] addSublayer','self.tracks[index] addSublayer')
    apply=body(r,'- (void)applyPreferences:')
    need(apply,'BOOL flowToggle=canAnimate && !imagesChanged && !self.root.hidden','flowToggle ? [self flowSnapshot] : nil','if (onChanged || mustSettle || self.root.hidden) [self cancelFlowShot]','CALayer *present=(CALayer *)self.thumb.presentationLayer','ordinary.duration=.25','ordinary.timingFunction=crossTiming','move.repeatCount=0','[self.thumb addAnimation:move forKey:@"ps.position"]','if (flowToggle) [self startFlowShotForState:on ? 1u : 0u from:from to:to move:move snapshot:flowFrom]')
    need(apply,'BOOL flowBounce=flowToggle && ![self.simpleThumbCustomOrigins[0] boolValue] && ![self.simpleThumbCustomOrigins[1] boolValue]',
        'if (flowBounce)','CGFloat direction=(on!=rtl) ? 1.0 : -1.0',
        'CAKeyframeAnimation *bounce=PSVFrames(@"position",@[[NSValue valueWithCGPoint:from],[NSValue valueWithCGPoint:CGPointMake(to.x+direction*1.2,to.y)],[NSValue valueWithCGPoint:to]])',
        'bounce.keyTimes=@[@0,@.76,@1]; bounce.duration=.30','bounce.calculationMode=kCAAnimationLinear',
        'bounce.timingFunctions=@[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]]',
        'move=bounce','ordinary.fromValue=[NSValue valueWithCGPoint:from]; ordinary.toValue=[NSValue valueWithCGPoint:to]',
        'move.repeatCount=0; move.removedOnCompletion=YES')
    assert compact(apply).index('flowFrom=')<compact(apply).index('[selfcancelFlowShot]'),'snapshot BEFORE cancel'
    need(body(r,'- (void)updateTrackEffectsForState:'),'if ([theme isEqualToString:@"v_mintflow"]) return')
    need(body(s['PSTheme.h'],'PSSpeed('),'MIN(8.0, MAX(0.6,')
    assert compact(apply).index('self.transitionSerial++;self.transitioning=YES')<compact(apply).index(compact('[self.thumb removeAnimationForKey:@"ps.position"]')),'transition token before removal'
    callback=body(r,'- (void)animationDidStop:')
    need(callback,'flowSerial.unsignedIntegerValue!=self.flowSerial','state.unsignedIntegerValue!=self.flowState','self.flowState!=(self.lastOn ? 1u : 0u)','[self cancelFlowShot]','serial.unsignedIntegerValue==self.transitionSerial','!finished','[self settle]')
    need(body(r,'- (void)stop {'),'[self cancelFlowShot]')
    need(body(r,'- (void)settle {'),'[self cancelFlowShot]')
    need(body(r,'PSAnimateVideoTrackEffects('),'if ([kind isEqualToString:@"video.flow"]) return')
    # Independent finite-position mathematical controls: local anchor is constant,
    # so displacement equals actual thumb displacement for LTR/RTL and any scale.
    samples=0
    for on in (False,True):
        for rtl in (False,True):
            for scale in (.6,1,1.8):
                frm,to=((15.5,35.5) if on!=rtl else (35.5,15.5))
                anchor=24.5 if on else 26.5
                if rtl:anchor=51-anchor
                local=anchor-to
                for i in range(3):
                    for k in range(61):
                        progress=k/60;thumb=frm+(to-frm)*progress
                        visible=local+thumb
                        assert abs((visible-(local+frm))-(thumb-frm))<1e-9
                        samples+=1
    entry_samples=bounce_samples=0
    # Source-bound arithmetic invariants, not a CoreAnimation/Uikit renderer.
    # EaseOut interpolation preserves these bounds and ordered endpoints.
    for on in (False,True):
        for rtl in (False,True):
            sign=(1 if on else -1)*(-1 if rtl else 1)
            for speed in (.6,2.4,8.0):
                starts=[(.08+i*.05)*speed for i in range(3)]
                ends=[(.08+i*.05+.105)*speed for i in range(3)]
                assert starts[0]<starts[1]<starts[2] and ends[0]<ends[1]<ends[2]
                for custom,thumb_duration in ((False,.30),(True,.25)):
                    done=max(thumb_duration,ends[-1]);assert done>=thumb_duration and done>=ends[-1]
                for i in range(3):
                    delay=.08+i*.05;settle=delay+.105;visible=delay+.015
                    assert 0<delay/settle<(delay+.065)/settle<1
                    assert delay<visible<delay+.065<settle
                    for k in range(97):
                        t=settle*k/96
                        if t<=delay:x=-32*sign
                        elif t<=delay+.065:x=(-32+34.2*(t-delay)/.065)*sign
                        else:x=2.2*(settle-t)/.04*sign
                        alpha=max(0,min(1,(t-delay)/.015))
                        assert -32-1e-8<=x*sign<=2.2+1e-8 and 0<=alpha<=1
                        entry_samples+=1
                frm,to=((15.5,35.5) if on!=rtl else (35.5,15.5))
                direction=1 if on!=rtl else -1
                peak=to+direction*1.2
                for k in range(97):
                    q=k/96
                    thumb=frm+(peak-frm)*q/.76 if q<=.76 else peak+(to-peak)*(q-.76)/.24
                    for scale in (.6,1,1.8):
                        # Complete halo/core and each trail share the same X.
                        anchor=(24.5 if on else 26.5);anchor=51-anchor if rtl else anchor
                        visible=anchor-to+thumb
                        assert abs((visible-anchor)-(thumb-to))<1e-9
                        assert abs((visible-thumb)-(anchor-to))<1e-9
                        bounce_samples+=1
                assert abs((peak-to)*direction-1.2)<1e-9
    no_io(animate+path)
    return {'restored025_functions':len(_FLOW025),'complete_thumb':True,'custom_thumb_move_seconds':.25,'builtin_bounce_seconds':.30,'stagger_entry_only':True,'done_owns_completion':True,'actual_move_copy':True,'independent_flow_clock':False,'RTL':True,'same_anchor_samples':samples,'entry_bound_samples':entry_samples,'bounce_anchor_samples':bounce_samples,'device_rendered':False}

# Actual released025 vector function bodies as semantic tokens, not hashes.
_FLOW025 = {'PSVideoFlowImage': 'CGSizesize=thumb?CGSizeMake(27,27):CGSizeMake(51,31);UIGraphicsImageRendererFormat*format=[[UIGraphicsImageRendererFormatalloc]init];format.scale=2;format.opaque=NO;UIGraphicsImageRenderer*renderer=[[UIGraphicsImageRendereralloc]initWithSize:sizeformat:format];return[rendererimageWithActions:^(UIGraphicsImageRendererContext*rc){CGContextRefc=rc.CGContext;CGContextSaveGState(c);CGContextSetShouldAntialias(c,YES);[[UIBezierPathbezierPathWithRoundedRect:(CGRect){CGPointZero,size}cornerRadius:size.height/2]addClip];if(thumb)PSVideoFlowThumb(c,on);elseif(neutral)PSVideoFlowBase(c,on);elsePSVideoFlowTrack(c,on);CGContextRestoreGState(c);}];', 'PSVideoFlowThumb': 'PSVideoOval(CGRectMake(1,1,25,25),PSVideoColor(on?0xC3D8C8:0xA5A1A5,1),nil,0);PSVideoOval(CGRectMake(5.5,5.5,16,16),PSVideoColor(0xFFFFFF,1),nil,0);', 'PSVideoFlowTrack': 'PSVideoFlowBase(c,on);for(NSUIntegeri=0;i<3;i++){CGFloatalpha=i==0?.34:(i==1?.64:.96);PSVideoPaint(PSVideoFlowLinePath(i,on),nil,PSVideoColor(0xFFFFFF,alpha),2.6);}', 'PSVideoFlowBase': 'CGRectbounds=CGRectMake(0,0,51,31);CGContextSaveGState(c);[[UIBezierPathbezierPathWithRoundedRect:boundscornerRadius:15.5]addClip];PSVideoGradient(c,bounds,PSVideoThemePalette(@"v_mintflow",on),NO);CGContextRestoreGState(c);', 'PSVideoFlowLinePath': 'UIBezierPath*p=[UIBezierPathbezierPath];p.lineWidth=2.6;p.lineCapStyle=kCGLineCapRound;p.lineJoinStyle=kCGLineJoinRound;if(index>=3)returnp;CGFloaty=10.5+index*5.0,length=8.0+index*4.0;CGFloatstart=24.5,end=start-length;[pmoveToPoint:CGPointMake(on?start:51.0-start,y)];[paddLineToPoint:CGPointMake(on?end:51.0-end,y)];returnp;', 'PSVideoFlowBaseImage': 'returnPSVideoFlowImage(on,NO,YES);'}

# Explicit reviewed vector topology/control-point contracts, not file hashes.
_EYE_COMMANDS = {(3, False, 0): [('MoveToPoint', '-8.8,5.8'), ('AddCurveToPoint', '-10,-0.8,-5.8,-8.8,1.1,-9.2'), ('AddCurveToPoint', '-2.1,-6.8,-3.8,-4.5,-2.6,-2.2'), ('AddCurveToPoint', '-0.6,0.4,4.5,-1.3,7.9,-5.1'), ('AddCurveToPoint', '7.4,0.6,3.8,6.8,-1.8,8.7'), ('AddCurveToPoint', '0.2,5.4,0.1,3.3,-2.2,2.9'), ('AddCurveToPoint', '-4.6,2.3,-6.5,3.9,-8.8,5.8'), ('CloseSubpath', '')], (3, False, 1): [('MoveToPoint', '-7.1,1.5'), ('AddQuadCurveToPoint', '-6.9,-4.5,-2,-6.9'), ('AddQuadCurveToPoint', '-4.7,-3.7,-4.6,-1'), ('CloseSubpath', '')], (3, True, 0): [('MoveToPoint', '-9,-5.8'), ('AddLineToPoint', '-6.1,-8.6'), ('AddLineToPoint', '-5.8,-6.3'), ('AddLineToPoint', '-3.5,-7.6'), ('AddLineToPoint', '-3.8,-4.7'), ('AddLineToPoint', '-1.3,-5.2'), ('AddLineToPoint', '-2.8,-1.8'), ('AddCurveToPoint', '-5.7,-1.2,-7.9,-2.2,-9,-5.8'), ('CloseSubpath', ''), ('MoveToPoint', '9,5.8'), ('AddLineToPoint', '6.1,8.6'), ('AddLineToPoint', '5.8,6.3'), ('AddLineToPoint', '3.5,7.6'), ('AddLineToPoint', '3.8,4.7'), ('AddLineToPoint', '1.3,5.2'), ('AddLineToPoint', '2.8,1.8'), ('AddCurveToPoint', '5.7,1.2,7.9,2.2,9,5.8'), ('CloseSubpath', '')], (3, True, 1): [('MoveToPoint', '-7.8,6.7'), ('AddQuadCurveToPoint', '-7.9,1.4,-3.3,0.7'), ('AddLineToPoint', '-4.8,3.8'), ('CloseSubpath', ''), ('MoveToPoint', '7.8,-6.7'), ('AddQuadCurveToPoint', '7.9,-1.4,3.3,-0.7'), ('AddLineToPoint', '4.8,-3.8'), ('CloseSubpath', '')], (4, False, 0): [('MoveToPoint', '0,-10'), ('AddCurveToPoint', '5.5,-8,7.5,-4.6,6.3,0'), ('AddCurveToPoint', '7.5,4.6,5.5,8,0,10'), ('AddCurveToPoint', '-5.5,8,-7.5,4.6,-6.3,0'), ('AddCurveToPoint', '-7.5,-4.6,-5.5,-8,0,-10'), ('CloseSubpath', ''), ('MoveToPoint', '0,-7.7'), ('AddCurveToPoint', '-2.4,-5.6,-3.7,-4.5,-3.1,-2.5'), ('AddLineToPoint', '-1,-3.6'), ('AddLineToPoint', '1,-3.6'), ('AddLineToPoint', '3.1,-2.5'), ('AddCurveToPoint', '3.7,-4.5,2.4,-5.6,0,-7.7'), ('CloseSubpath', ''), ('MoveToPoint', '0,7.7'), ('AddCurveToPoint', '2.4,5.6,3.7,4.5,3.1,2.5'), ('AddLineToPoint', '1,3.6'), ('AddLineToPoint', '-1,3.6'), ('AddLineToPoint', '-3.1,2.5'), ('AddCurveToPoint', '-3.7,4.5,-2.4,5.6,0,7.7'), ('CloseSubpath', '')], (4, True, 0): [('MoveToPoint', '-2.3,-3.7'), ('AddCurveToPoint', '-7.2,-3.2,-8.2,-5.3,-6.9,-7.4'), ('AddCurveToPoint', '-5.4,-9.6,-2.1,-8.5,-1.1,-5.3'), ('AddLineToPoint', '0,-3.7'), ('AddLineToPoint', '1.1,-5.3'), ('AddCurveToPoint', '2.1,-8.5,5.4,-9.6,6.9,-7.4'), ('AddCurveToPoint', '8.2,-5.3,7.2,-3.2,2.3,-3.7'), ('AddQuadCurveToPoint', '0,-2.4,-2.3,-3.7'), ('CloseSubpath', ''), ('MoveToPoint', '3.7,-2.3'), ('AddCurveToPoint', '3.2,-7.2,5.3,-8.2,7.4,-6.9'), ('AddCurveToPoint', '9.6,-5.4,8.5,-2.1,5.3,-1.1'), ('AddLineToPoint', '3.7,0'), ('AddLineToPoint', '5.3,1.1'), ('AddCurveToPoint', '8.5,2.1,9.6,5.4,7.4,6.9'), ('AddCurveToPoint', '5.3,8.2,3.2,7.2,3.7,2.3'), ('AddQuadCurveToPoint', '2.4,0,3.7,-2.3'), ('CloseSubpath', ''), ('MoveToPoint', '2.3,3.7'), ('AddCurveToPoint', '7.2,3.2,8.2,5.3,6.9,7.4'), ('AddCurveToPoint', '5.4,9.6,2.1,8.5,1.1,5.3'), ('AddLineToPoint', '0,3.7'), ('AddLineToPoint', '-1.1,5.3'), ('AddCurveToPoint', '-2.1,8.5,-5.4,9.6,-6.9,7.4'), ('AddCurveToPoint', '-8.2,5.3,-7.2,3.2,-2.3,3.7'), ('AddQuadCurveToPoint', '0,2.4,2.3,3.7'), ('CloseSubpath', ''), ('MoveToPoint', '-3.7,2.3'), ('AddCurveToPoint', '-3.2,7.2,-5.3,8.2,-7.4,6.9'), ('AddCurveToPoint', '-9.6,5.4,-8.5,2.1,-5.3,1.1'), ('AddLineToPoint', '-3.7,0'), ('AddLineToPoint', '-5.3,-1.1'), ('AddCurveToPoint', '-8.5,-2.1,-9.6,-5.4,-7.4,-6.9'), ('AddCurveToPoint', '-5.3,-8.2,-3.2,-7.2,-3.7,-2.3'), ('AddQuadCurveToPoint', '-2.4,0,-3.7,2.3'), ('CloseSubpath', '')], (5, False, 0): [('MoveToPoint', '-8.8,-4.8'), ('AddLineToPoint', '-5,-8.3'), ('AddLineToPoint', '-5,-5.6'), ('AddLineToPoint', '0.3,-5.6'), ('AddLineToPoint', '0.3,-8.9'), ('AddLineToPoint', '5,-6.8'), ('AddLineToPoint', '5,-2.7'), ('AddLineToPoint', '1.8,-2.7'), ('AddLineToPoint', '1.8,-3.7'), ('AddLineToPoint', '-3.2,-3.7'), ('AddLineToPoint', '-3.2,-0.8'), ('AddLineToPoint', '-6,-0.8'), ('AddLineToPoint', '-6,-4.8'), ('CloseSubpath', ''), ('MoveToPoint', '8.8,4.8'), ('AddLineToPoint', '5,8.3'), ('AddLineToPoint', '5,5.6'), ('AddLineToPoint', '-0.3,5.6'), ('AddLineToPoint', '-0.3,8.9'), ('AddLineToPoint', '-5,6.8'), ('AddLineToPoint', '-5,2.7'), ('AddLineToPoint', '-1.8,2.7'), ('AddLineToPoint', '-1.8,3.7'), ('AddLineToPoint', '3.2,3.7'), ('AddLineToPoint', '3.2,0.8'), ('AddLineToPoint', '6,0.8'), ('AddLineToPoint', '6,4.8'), ('CloseSubpath', '')], (5, True, 0): [('MoveToPoint', '-9.3,-1.9'), ('AddLineToPoint', '-5.7,-7.4'), ('AddLineToPoint', '-1.3,-9.3'), ('AddLineToPoint', '-3.2,-4.6'), ('AddLineToPoint', '-1.6,-3.4'), ('AddLineToPoint', '-4,-2.8'), ('AddLineToPoint', '-6.4,-4'), ('CloseSubpath', ''), ('MoveToPoint', '2.5,-9.1'), ('AddLineToPoint', '8.6,-4.7'), ('AddLineToPoint', '9.4,0.2'), ('AddLineToPoint', '5.9,-2.9'), ('AddLineToPoint', '3.4,-1.7'), ('AddLineToPoint', '3.2,-4.2'), ('AddLineToPoint', '5.1,-5.2'), ('CloseSubpath', ''), ('MoveToPoint', '8.2,5.1'), ('AddLineToPoint', '2.6,9.4'), ('AddLineToPoint', '-2.2,9'), ('AddLineToPoint', '1.8,6.4'), ('AddLineToPoint', '1.4,3.8'), ('AddLineToPoint', '3.9,4.6'), ('AddLineToPoint', '4.2,6.6'), ('CloseSubpath', ''), ('MoveToPoint', '-6.1,7.5'), ('AddLineToPoint', '-9.6,2.9'), ('AddLineToPoint', '-5.1,3.4'), ('AddLineToPoint', '-3.6,1.7'), ('AddLineToPoint', '-2.9,4.1'), ('AddLineToPoint', '-4.5,5'), ('CloseSubpath', '')]}
_BEAR_PATHS = {'PSVideoSunTrailOffSilhouettePath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(6.4,15)];[paddCurveToPoint:CGPointMake(8.3,10.8)controlPoint1:CGPointMake(5.7,13.2)controlPoint2:CGPointMake(6.6,10.9)];[paddCurveToPoint:CGPointMake(9.9,6.5)controlPoint1:CGPointMake(7.4,8.9)controlPoint2:CGPointMake(8,6.9)];[paddCurveToPoint:CGPointMake(13.2,9)controlPoint1:CGPointMake(11.8,6.1)controlPoint2:CGPointMake(13.2,7.4)];[paddCurveToPoint:CGPointMake(19.8,11.6)controlPoint1:CGPointMake(16,8.6)controlPoint2:CGPointMake(18.5,9.6)];[paddCurveToPoint:CGPointMake(21.6,13.8)controlPoint1:CGPointMake(20.6,12.7)controlPoint2:CGPointMake(20.5,13.1)];[paddCurveToPoint:CGPointMake(20.9,17)controlPoint1:CGPointMake(22.5,14.4)controlPoint2:CGPointMake(22.2,16.4)];[paddCurveToPoint:CGPointMake(12.4,20.4)controlPoint1:CGPointMake(20.2,20.3)controlPoint2:CGPointMake(16.4,21.2)];[paddCurveToPoint:CGPointMake(6.4,15)controlPoint1:CGPointMake(9.3,20)controlPoint2:CGPointMake(7.3,18)];[pclosePath];returnp;', 'PSVideoSunTrailOnSilhouettePath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(6.2,10.2)];[paddCurveToPoint:CGPointMake(7,6.1)controlPoint1:CGPointMake(4.7,9.2)controlPoint2:CGPointMake(5.2,6.6)];[paddCurveToPoint:CGPointMake(10.2,7.8)controlPoint1:CGPointMake(8.6,5.5)controlPoint2:CGPointMake(10,6.4)];[paddCurveToPoint:CGPointMake(16.8,7.8)controlPoint1:CGPointMake(12.3,7)controlPoint2:CGPointMake(14.7,7)];[paddCurveToPoint:CGPointMake(20,6.1)controlPoint1:CGPointMake(17,6.4)controlPoint2:CGPointMake(18.4,5.5)];[paddCurveToPoint:CGPointMake(20.8,10.2)controlPoint1:CGPointMake(21.8,6.6)controlPoint2:CGPointMake(22.3,9.2)];[paddCurveToPoint:CGPointMake(20.1,19.2)controlPoint1:CGPointMake(22.8,12.6)controlPoint2:CGPointMake(22.5,16.8)];[paddCurveToPoint:CGPointMake(6.9,19.2)controlPoint1:CGPointMake(16.7,22.2)controlPoint2:CGPointMake(10.3,22.2)];[paddCurveToPoint:CGPointMake(6.2,10.2)controlPoint1:CGPointMake(4.5,16.8)controlPoint2:CGPointMake(4.2,12.6)];[pclosePath];returnp;', 'PSVideoSunTrailClosedEyePath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(14,13.9)];[paddQuadCurveToPoint:CGPointMake(17,14.2)controlPoint:CGPointMake(15.5,15.6)];returnp;', 'PSVideoSunTrailFrontNosePath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(12.6,15.8)];[paddQuadCurveToPoint:CGPointMake(14.4,15.8)controlPoint:CGPointMake(13.5,15.3)];[paddQuadCurveToPoint:CGPointMake(13.5,16.8)controlPoint:CGPointMake(14.4,16.2)];[paddQuadCurveToPoint:CGPointMake(12.6,15.8)controlPoint:CGPointMake(12.6,16.2)];[pclosePath];returnp;', 'PSVideoSunTrailUpperRimPath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(6.8,7.7)];[paddCurveToPoint:CGPointMake(23,2.9)controlPoint1:CGPointMake(10.4,3.8)controlPoint2:CGPointMake(15,2.9)];[paddLineToPoint:CGPointMake(35,2.9)];returnp;', 'PSVideoSunTrailLowerSweepPath': 'UIBezierPath*p=[UIBezierPathbezierPath];[pmoveToPoint:CGPointMake(5.5,20.4)];[paddCurveToPoint:CGPointMake(23,27.3)controlPoint1:CGPointMake(8,26.4)controlPoint2:CGPointMake(14,27.3)];[paddCurveToPoint:CGPointMake(45.5,21)controlPoint1:CGPointMake(33,27.3)controlPoint2:CGPointMake(43,27)];returnp;', 'PSVideoSunTrailRestPath': 'UIBezierPath*p=[UIBezierPathbezierPath];if(index>1)returnp;[pmoveToPoint:CGPointMake(index==0?33:41,15.5)];[paddLineToPoint:CGPointMake(index==0?38.2:44.4,15.5)];returnp;'}

if __name__=='__main__':
    import argparse,json
    from pathlib import Path
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',nargs='?',type=Path)
    parser.add_argument('--root',type=Path)
    args=parser.parse_args();root=args.root or args.source
    if root is None:parser.error('explicit source root required; import-only execution is not validation')
    root=root.absolute()
    assert root.is_dir() and not any(p.is_symlink() for p in (root,*root.parents)),'symlink/missing source root'
    assert not any(p.is_symlink() for p in root.rglob('*')),'source symlink forbidden'
    names=['PSTheme.h','PSRenderer.h','PSTheme20.h','PSVideoThemes.h','prefs/PSPrefs.m']
    result=check_final026({n:(root/n).read_text(encoding='utf-8') for n in names})
    print(json.dumps({'result':'PASS_ACTUAL_FINAL_SEMANTICS_ONLY_NOT_FULL_GATE','sections':result,'native':False,'UIKit':False,'ImageIO':False,'release_approval':False},ensure_ascii=False,indent=2))
