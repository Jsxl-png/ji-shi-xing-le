// Reference artwork uses its own part-level motion, never the legacy whole-thumb spin.
- (void)cancelReferenceShots {
    PSRefCancelShots(self.track); PSRefCancelShots(self.thumb);
}
- (void)stopReferenceMotion {
    [self cancelReferenceShots];
    for(NSUInteger i=0;i<2;i++){
        [self.thumbs[i] removeAnimationForKey:@"ps.ref.custom-spin"];
        [self clearTrackEffectsForState:i]; [self clearSimpleThumbForState:i];
    }
}
- (void)startReferenceShot {
    if(!self.transitioning || !self.lastActive || !self.lastEnabled || self.reducedMotion || self.root.hidden)return;
    NSString *theme=PSSelectedTheme(self.preferences);
    BOOL rotate=PSBool(self.preferences,@"rotate",YES);
    double duration=PSRefTime(theme,PSSpeed(self.preferences));
    for(NSUInteger i=0;i<2;i++){
        BOOL incoming=i==(self.lastOn?1u:0u);
        if(self.trackEffects[i]!=NSNull.null && ![self.trackCustomOrigins[i] boolValue])
            PSRefShot(self.trackEffects[i],theme,self.lastOn,self.lastRTL,NO,incoming,rotate,duration);
        if(self.simpleThumbEffects[i]!=NSNull.null && ![self.simpleThumbCustomOrigins[i] boolValue])
            PSRefShot(self.simpleThumbEffects[i],theme,self.lastOn,self.lastRTL,YES,incoming,rotate,duration);
    }
}
- (void)updateReferenceState:(NSUInteger)i live:(BOOL)live idle:(BOOL)idle rotate:(BOOL)rotate speed:(CGFloat)speed {
    NSString *theme=PSSelectedTheme(self.preferences);
    NSString *key=[NSString stringWithFormat:@"%@:%lu:%d:%d:%d:%.6f",theme,(unsigned long)i,self.lastRTL,idle,rotate,(double)speed];
    if (!live || [self.trackCustomOrigins[i] boolValue] || self.trackImages[i]==NSNull.null) {
        if(self.trackEffects[i]!=NSNull.null)[self clearTrackEffectsForState:i];
    } else if (![self.trackEffectKeys[i] isEqual:key] || self.trackEffects[i]==NSNull.null) {
        [self clearTrackEffectsForState:i];
        UIImage *base=[self.neutralBaseImages[i] isKindOfClass:UIImage.class]?self.neutralBaseImages[i]:nil;
        CALayer *fx=base.CGImage ? PSReferenceCreateEffects(theme,i==1,NO,self.lastRTL) : nil;
        if(fx){
            self.tracks[i].contents=(__bridge id)base.CGImage;
            [self.tracks[i] addSublayer:fx];self.trackEffects[i]=fx;self.trackEffectKeys[i]=key;
            if(idle)PSRefIdle(fx,theme,i==1,speed,rotate);
        }
    }
    if (!live || [self.simpleThumbCustomOrigins[i] boolValue] || self.thumbImages[i]==NSNull.null) {
        if(self.simpleThumbEffects[i]!=NSNull.null)[self clearSimpleThumbForState:i];
    } else {
        CALayer *fx=self.simpleThumbEffects[i]==NSNull.null?nil:self.simpleThumbEffects[i];
        if(![self.simpleThumbEffectKeys[i] isEqual:key] || !fx){
            [self clearSimpleThumbForState:i];
            UIImage *base=[self.simpleThumbBases[i] isKindOfClass:UIImage.class]?self.simpleThumbBases[i]:nil;
            fx=base.CGImage?PSReferenceCreateEffects(theme,i==1,YES,NO):nil;
            if(fx){
                self.thumbs[i].contents=(__bridge id)base.CGImage;
                [self.thumbs[i] addSublayer:fx];self.simpleThumbEffects[i]=fx;self.simpleThumbEffectKeys[i]=key;
                if(idle)PSRefIdle(fx,theme,i==1,speed,rotate);
            }
        }
        CGSize size=self.thumbs[i].bounds.size;
        fx.position=CGPointMake(size.width/2,size.height/2);
        fx.transform=CATransform3DMakeScale(size.width/PSRefDiameter(theme),size.height/PSRefDiameter(theme),1);
    }
    // Imported images stay untouched; an imported GIF obeys continuous playback.
    BOOL customSpin=live && idle && rotate && [self.simpleThumbCustomOrigins[i] boolValue];
    if(!customSpin)[self.thumbs[i] removeAnimationForKey:@"ps.ref.custom-spin"];
    else if(![self.thumbs[i] animationForKey:@"ps.ref.custom-spin"]){
        CABasicAnimation *a=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        a.fromValue=@0;a.toValue=@(2*M_PI);a.duration=speed;a.repeatCount=HUGE_VALF;
        [self.thumbs[i] addAnimation:a forKey:@"ps.ref.custom-spin"];
    }
}
- (void)updateReferenceLoops {
    BOOL allowed=self.lastActive && self.lastEnabled && !self.reducedMotion && !self.root.hidden;
    BOOL idle=allowed && PSBool(self.preferences,@"continuous",YES);
    BOOL rotate=PSBool(self.preferences,@"rotate",YES);CGFloat speed=PSSpeed(self.preferences);
    [self.track removeAnimationForKey:@"ps.breathe"];
    [self.spin removeAnimationForKey:@"ps.rotate"];
    for(NSUInteger i=0;i<2;i++){
        BOOL visible=self.transitioning || i==(self.lastOn?1u:0u);
        [self updateReferenceState:i live:allowed && visible && (idle || self.transitioning) idle:idle rotate:rotate speed:speed];
        [self setFramesForLayer:self.tracks[i] image:self.trackImages[i] run:idle && visible];
        [self setFramesForLayer:self.thumbs[i] image:self.thumbImages[i] run:idle && visible];
    }
}
