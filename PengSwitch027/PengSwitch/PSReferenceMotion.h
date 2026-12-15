#pragma once

// Each moving group is rasterized once, not a layer per blade, pixel or orbit segment.
static inline CALayer *PSReferenceCreateEffects(NSString *theme, BOOL on, BOOL thumb, BOOL rtl) {
    const PSRefScene *sc=PSRefSceneFor(theme,on,thumb); if(!sc)return nil;
    CGFloat side=PSRefDiameter(theme); CALayer *root=[CALayer layer];
    root.frame=thumb?CGRectMake(0,0,side,side):CGRectMake(0,0,51,31);
    root.name=[@"PengSwitch.Reference." stringByAppendingString:theme];
    for(int i=0;i<sc->count;i++){
        const PSRefGroup *g=&PSRefGroups[sc->first+i];
        if(i==0 && !strcmp(g->key,"base"))continue;
        CALayer *layer=[CALayer layer]; layer.frame=root.bounds;
        layer.name=[NSString stringWithUTF8String:g->key];
        UIImage *art=PSRefRaster(theme,on,thumb,i,rtl&&!thumb);if(!art.CGImage)return nil;
        layer.contents=(__bridge id)art.CGImage;layer.contentsScale=art.scale;
        if(PSRefTransient(g->key))layer.opacity=0;
        // Pivot around the actual small mark, without changing the rendered rectangle.
        if(!thumb || !strcmp(g->key,"eyes")){
            CGRect b=CGRectNull;
            for(int j=0;j<g->count;j++){
                const PSRefOp *op=&PSRefOps[g->first+j];
                CGRect rect=op->op=='t'?CGRectMake(op->x-op->u/2,op->y-op->v/2,op->u,op->v):PSRefPath(op).bounds;
                b=CGRectUnion(b,rect);
            }
            if(!CGRectIsNull(b)){
                CGPoint mid=CGPointMake(CGRectGetMidX(b),CGRectGetMidY(b));
                layer.anchorPoint=CGPointMake(mid.x/root.bounds.size.width,mid.y/root.bounds.size.height);layer.position=mid;
            }
        }
        [root addSublayer:layer];
    }
    return root;
}
static inline void PSRefMotion(CALayer *l, NSString *path, NSArray *values, double duration, BOOL loop) {
    CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:path];
    a.duration=duration;
    NSString *key=[(loop?@"ps.ref.loop.":@"ps.ref.shot.") stringByAppendingString:path];
    if(!loop && [l animationForKey:key]) {
        CALayer *p=(CALayer *)l.presentationLayer;
        CAKeyframeAnimation *old=(CAKeyframeAnimation *)[l animationForKey:key];
        id held=p ? [p valueForKeyPath:path] : old.values.firstObject;
        if(held && values.count){NSMutableArray *v=[values mutableCopy];v[0]=held;values=v;}
    }
    a.values=values;a.calculationMode=kCAAnimationLinear;
    a.repeatCount=loop?HUGE_VALF:0; a.removedOnCompletion=YES;
    [l addAnimation:a forKey:key];
}
static inline void PSRefIdle(CALayer *group,NSString *theme,BOOL on,CGFloat speed,BOOL rotate){
    if(!on)return;
    for(CALayer *l in group.sublayers){
        NSString *k=l.name;
        if(rotate && ([k isEqualToString:@"rotor"] || [k isEqualToString:@"disc"] ||
           ([k isEqualToString:@"grip"] && [theme isEqualToString:@"ref_teeth"]) || [k isEqualToString:@"facet"]))
            PSRefMotion(l,@"transform.rotation.z",@[@0,@(2*M_PI)],speed*([k isEqualToString:@"rotor"]?.62:1.1),YES);
        else if([k isEqualToString:@"eyes"] || [k isEqualToString:@"iris"])
            PSRefMotion(l,@"transform.scale.y",@[@1,@1,@1,@.08,@1,@1,@1],speed*1.8,YES);
        else if([k isEqualToString:@"band"] && rotate)
            PSRefMotion(l,@"transform.rotation.z",@[@0,@(2*M_PI)],speed*1.5,YES);
        else if([k hasPrefix:@"bar"])
            PSRefMotion(l,@"transform.scale.y",@[@1,@.42,@1.12,@.58,@1],speed*(.32+.048*[[k substringFromIndex:3] intValue]),YES);
        else if([k isEqualToString:@"wave"] || [k isEqualToString:@"ray"])
            PSRefMotion(l,@"transform.translation.y",@[@0,@1.35,@0,@(-1.35),@0],speed,YES);
        else if([k hasPrefix:@"frame"]){
            int i=[[k substringFromIndex:5] intValue];
            PSRefMotion(l,@"transform.scale",@[@1,@1.14,@1],speed*.62,YES);
            CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            a.values=@[@.28,@1,@.28];a.duration=speed*.62;a.repeatCount=HUGE_VALF;a.timeOffset=a.duration*i/6;
            [l addAnimation:a forKey:@"ps.ref.loop.light"];
        } else if([k isEqualToString:@"rays"] || [k isEqualToString:@"pulse"] || [k isEqualToString:@"pearl"])
            PSRefMotion(l,@"opacity",@[@1,@.4,@1],speed*.74,YES);
    }
}
static inline double PSRefTime(NSString *theme,CGFloat speed){
    double base=[theme isEqualToString:@"ref_iris"]?.56:([theme isEqualToString:@"ref_onoff"]?.50:([theme isEqualToString:@"ref_orbit"]?.55:.31));
    return base*MIN(1.85,MAX(.64,speed/2.4));
}
// Only a genuine state transition owns these animations. Every last value equals
// the model value; removal, reduced motion and interruption all settle cleanly.
static inline void PSRefShot(CALayer *group, NSString *theme, BOOL target, BOOL rtl, BOOL thumb, BOOL incoming, BOOL rotate, double d){
    if(![group isKindOfClass:CALayer.class])return;
    CGFloat dir=PSRefRight(theme,target,rtl)?1:-1;
    NSString *scale=@"transform.scale", *spin=@"transform.rotation.z", *ty=@"transform.translation.y";
    if(thumb){
        CALayer *whole=group.superlayer ?: group;
        if([theme isEqualToString:@"ref_pixel"] && rotate) PSRefMotion(whole,spin,@[@0,@(dir*2*M_PI)],d,NO);
        if([theme isEqualToString:@"ref_cat"] || [theme isEqualToString:@"ref_bunny"])
            PSRefMotion(whole,ty,@[@0,@(-1.9),@.35,@0],d,NO);
        if([theme isEqualToString:@"ref_orbit"])PSRefMotion(whole,ty,@[@0,@(-7*dir),@0,@(7*dir),@0],d,NO);
        if([theme isEqualToString:@"ref_yesno"])PSRefMotion(whole,scale,@[@1,@.9,@1.06,@1],d,NO);
    }
    for(CALayer *l in group.sublayers){
        NSString *k=l.name;
        if([k isEqualToString:@"eyes"] || [k isEqualToString:@"iris"])
            PSRefMotion(l,@"transform.scale.y",@[@1,@.06,@1],d,NO);
        else if([k isEqualToString:@"scan"]){
            PSRefMotion(l,ty,@[@(-2),@9,@11],d,NO);PSRefMotion(l,@"opacity",@[@0,@.62,@0],d,NO);
        }else if(rotate && [k isEqualToString:@"band"]) PSRefMotion(l,spin,@[@0,@(dir*M_PI*2)],d,NO);
        else if([k isEqualToString:@"core"]) PSRefMotion(l,scale,@[@1,@1.92,@1],d,NO);
        else if([k isEqualToString:@"bolt"]){
            PSRefMotion(l,@"opacity",@[@1,@.18,@1,@.55,@1],d,NO);
            PSRefMotion(l,@"transform.translation.x",incoming?@[@(target?21:-21),@0]:@[@0,@(target?-21:21),@0],d,NO);
        }else if([k isEqualToString:@"drop"]){
            PSRefMotion(l,@"transform.scale.x",@[@1,@1.27,@.94,@1],d,NO);
            PSRefMotion(l,@"transform.scale.y",@[@1,@.8,@1.04,@1],d,NO);
        }else if([k hasPrefix:@"splash"]){
            NSInteger i=[[k substringFromIndex:6] integerValue];
            PSRefMotion(l,ty,@[@0,@(-10+6*i)],d,NO);
            PSRefMotion(l,@"transform.translation.x",@[@0,@(-dir*10)],d,NO);
            PSRefMotion(l,@"opacity",@[@0,@1,@0],d,NO);
        }else if([k hasPrefix:@"tooth"])
            PSRefMotion(l,ty,@[@0,@([k hasSuffix:@"0"]?-3.8:3.8),@0],d,NO);
        else if([k isEqualToString:@"knob"] && rotate)PSRefMotion(l,spin,@[@(-dir*2.1),@(dir*.31),@0],d,NO);
        else if([k isEqualToString:@"needle"])PSRefMotion(l,spin,@[@(-.7),@0],d,NO);
        else if([k isEqualToString:@"grip"] && rotate && ![l animationForKey:@"ps.ref.loop.transform.rotation.z"])
            PSRefMotion(l,spin,@[@(-dir*2.09),@0],d,NO);
        else if(rotate && [k isEqualToString:@"mark"] && [theme isEqualToString:@"ref_square"])
            PSRefMotion(l,spin,@[@(-dir*1.4),@0],d,NO);
        else if([k isEqualToString:@"wave"] || [k isEqualToString:@"ray"])PSRefMotion(l,scale,@[@1,@1.16,@1],d,NO);
        else if([k isEqualToString:@"rotor"] || [k isEqualToString:@"disc"] || [k isEqualToString:@"facet"]){
            if(rotate && ![l animationForKey:@"ps.ref.loop.transform.rotation.z"])PSRefMotion(l,spin,@[@(-dir*2*M_PI),@0],d,NO);
        }else if([k hasPrefix:@"bar"])PSRefMotion(l,@"opacity",@[@.2,@1,@.45,@1],d,NO);
        else if([k isEqualToString:@"mark"] || [k isEqualToString:@"trace"] || [k isEqualToString:@"paw"] ||
                [k isEqualToString:@"fruit"] || [k isEqualToString:@"lamp"] || [k isEqualToString:@"gate"] || [k isEqualToString:@"pearl"])
            PSRefMotion(l,scale,incoming?@[@.28,@1.14,@1]:@[@1,@.45,@1],d,NO);
    }
}

// Invalidate only owned finite shots, including the nested white-ring path.
static inline void PSRefCancelShots(CALayer *layer){
    for(NSString *key in layer.animationKeys)
        if([key hasPrefix:@"ps.ref.shot."]) [layer removeAnimationForKey:key];
    for(CALayer *child in layer.sublayers) PSRefCancelShots(child);
}
