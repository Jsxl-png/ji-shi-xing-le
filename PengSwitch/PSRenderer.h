#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "PSTheme.h"

// A separate Objective-C class in each binary avoids runtime/Preferences collisions.
#ifndef PS_RENDERER_CLASS
#define PS_RENDERER_CLASS PSRuntimeRenderer
#endif

@interface PS_RENDERER_CLASS : NSObject <CAAnimationDelegate>
@property(nonatomic,readonly) CALayer *root;
- (void)applyPreferences:(NSDictionary *)prefs on:(BOOL)on bounds:(CGRect)bounds
                     rtl:(BOOL)rtl enabled:(BOOL)enabled active:(BOOL)active
                animated:(BOOL)animated;
- (void)stop;
- (void)invalidateImages;
@end

@interface PS_RENDERER_CLASS ()
@property(nonatomic,strong,readwrite) CALayer *root;
@property(nonatomic,strong) CALayer *track;
@property(nonatomic,strong) CALayer *thumb;
@property(nonatomic,strong) CALayer *spin;
@property(nonatomic,strong) NSArray<CALayer *> *tracks;
@property(nonatomic,strong) NSArray<CALayer *> *thumbs;
@property(nonatomic,strong) NSMutableArray *trackImages;
@property(nonatomic,strong) NSMutableArray *thumbImages;
@property(nonatomic,copy) NSDictionary *preferences;
@property(nonatomic,copy) NSArray *imageKeys;
@property(nonatomic,copy) NSString *motionKey;
@property(nonatomic) BOOL configured;
@property(nonatomic) BOOL lastOn;
@property(nonatomic) BOOL lastRTL;
@property(nonatomic) BOOL lastEnabled;
@property(nonatomic) BOOL lastActive;
@property(nonatomic) BOOL reducedMotion;
@property(nonatomic) BOOL transitioning;
@property(nonatomic) NSUInteger transitionSerial;
@property(nonatomic) CGRect lastBounds;
- (void)updateLoops;
- (void)settle;
@end

@implementation PS_RENDERER_CLASS
- (instancetype)init {
    if ((self=[super init])) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        _root=[CALayer layer]; _root.name=@"PengSwitch.Decoration";
        _root.zPosition=1000; _root.bounds=CGRectMake(0,0,51,31);
        _root.masksToBounds=NO;
        _track=[CALayer layer]; _track.frame=_root.bounds;
        _track.cornerRadius=15.5; _track.masksToBounds=YES;
        _thumb=[CALayer layer]; _thumb.bounds=CGRectMake(0,0,27,27);
        _thumb.position=CGPointMake(15.5,15.5); _thumb.masksToBounds=NO;
        _spin=[CALayer layer]; _spin.bounds=_thumb.bounds;
        _spin.position=CGPointMake(13.5,13.5); _spin.masksToBounds=NO;
        [_root addSublayer:_track]; [_root addSublayer:_thumb];
        [_thumb addSublayer:_spin];
        NSMutableArray *tracks=[NSMutableArray arrayWithCapacity:2];
        NSMutableArray *thumbs=[NSMutableArray arrayWithCapacity:2];
        for (NSUInteger i=0;i<2;i++) {
            CALayer *t=[CALayer layer], *h=[CALayer layer];
            t.frame=_track.bounds; h.frame=_spin.bounds;
            h.cornerRadius=13.5; h.masksToBounds=YES;
            for (CALayer *layer in @[t,h]) {
                layer.contentsGravity=kCAGravityResize; layer.contentsScale=2;
                layer.opacity=i==0 ? 1 : 0;
            }
            [_track addSublayer:t]; [_spin addSublayer:h];
            [tracks addObject:t]; [thumbs addObject:h];
        }
        _tracks=[tracks copy]; _thumbs=[thumbs copy];
        _trackImages=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _thumbImages=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        [CATransaction commit];
    }
    return self;
}

- (void)loadState:(BOOL)on {
    NSUInteger index=on ? 1 : 0;
    if (self.trackImages[index]==NSNull.null) {
        UIImage *image=PSResolvedImage(self.preferences,on,NO);
        self.trackImages[index]=image ?: (id)NSNull.null;
        UIImage *first=image.images.firstObject ?: image;
        self.tracks[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
    }
    if (self.thumbImages[index]==NSNull.null) {
        UIImage *image=PSResolvedImage(self.preferences,on,YES);
        self.thumbImages[index]=image ?: (id)NSNull.null;
        UIImage *first=image.images.firstObject ?: image;
        self.thumbs[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
    }
}

- (void)setFramesForLayer:(CALayer *)layer image:(id)value run:(BOOL)run {
    UIImage *image=[value isKindOfClass:UIImage.class] ? value : nil;
    if (!run || image.images.count<2) {
        [layer removeAnimationForKey:@"ps.frames"];
        return;
    }
    // Existing loops keep their phase through layouts and interrupted toggles.
    if ([layer animationForKey:@"ps.frames"]) return;
    NSMutableArray *frames=[NSMutableArray arrayWithCapacity:image.images.count];
    for (UIImage *frame in image.images)
        if (frame.CGImage) [frames addObject:(__bridge id)frame.CGImage];
    if (frames.count<2) return;
    CAKeyframeAnimation *animation=[CAKeyframeAnimation animationWithKeyPath:@"contents"];
    animation.values=frames; animation.calculationMode=kCAAnimationDiscrete;
    animation.duration=MAX(.1,image.duration); animation.repeatCount=HUGE_VALF;
    [layer addAnimation:animation forKey:@"ps.frames"];
}

- (void)updateLoops {
    BOOL run=self.lastActive && self.lastEnabled && !self.reducedMotion &&
        PSBool(self.preferences,@"continuous",YES);
    BOOL rotate=PSBool(self.preferences,@"rotate",YES);
    CGFloat speed=PSSpeed(self.preferences);
    NSString *key=[NSString stringWithFormat:@"%d:%d:%.6f",run,rotate,(double)speed];
    if (![self.motionKey isEqualToString:key]) {
        [self.track removeAnimationForKey:@"ps.breathe"];
        [self.spin removeAnimationForKey:@"ps.rotate"];
        self.motionKey=key;
    }
    for (NSUInteger i=0;i<2;i++) {
        BOOL visible=self.transitioning || i==(self.lastOn ? 1u : 0u);
        [self setFramesForLayer:self.tracks[i] image:self.trackImages[i] run:run && visible];
        [self setFramesForLayer:self.thumbs[i] image:self.thumbImages[i] run:run && visible];
    }
    if (!run) return;
    if (![self.track animationForKey:@"ps.breathe"]) {
        CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue=@1; pulse.toValue=@.72; pulse.duration=speed;
        pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
        [self.track addAnimation:pulse forKey:@"ps.breathe"];
    }
    if (rotate && ![self.spin animationForKey:@"ps.rotate"]) {
        CABasicAnimation *spin=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue=@0; spin.toValue=@(M_PI*2); spin.duration=speed;
        spin.repeatCount=HUGE_VALF;
        [self.spin addAnimation:spin forKey:@"ps.rotate"];
    }
}

- (void)discardHiddenState {
    // Retain only the current track/thumb at rest. A crossfade temporarily needs
    // both states, but must not permanently double PSTheme's decoded-image cost.
    NSUInteger hidden=self.lastOn ? 0 : 1;
    [self.tracks[hidden] removeAnimationForKey:@"ps.frames"];
    [self.thumbs[hidden] removeAnimationForKey:@"ps.frames"];
    self.tracks[hidden].contents=nil; self.thumbs[hidden].contents=nil;
    self.trackImages[hidden]=NSNull.null; self.thumbImages[hidden]=NSNull.null;
}

- (void)settle {
    // Invalidate delegates before removing animations (removal can call them).
    self.transitionSerial++; self.transitioning=NO;
    [self.thumb removeAnimationForKey:@"ps.position"];
    BOOL right=self.lastOn != self.lastRTL;
    self.thumb.position=CGPointMake(right ? 35.5 : 15.5,15.5);
    for (NSUInteger i=0;i<2;i++) {
        [self.tracks[i] removeAnimationForKey:@"ps.fade"];
        [self.thumbs[i] removeAnimationForKey:@"ps.fade"];
        float opacity=i==(self.lastOn ? 1u : 0u) ? 1 : 0;
        self.tracks[i].opacity=opacity; self.thumbs[i].opacity=opacity;
    }
    [self discardHiddenState];
}

- (void)stop {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    [self settle]; self.lastActive=NO; self.motionKey=nil;
    [self.track removeAnimationForKey:@"ps.breathe"];
    [self.spin removeAnimationForKey:@"ps.rotate"];
    for (CALayer *layer in self.tracks) [layer removeAnimationForKey:@"ps.frames"];
    for (CALayer *layer in self.thumbs) [layer removeAnimationForKey:@"ps.frames"];
    [CATransaction commit];
}

- (void)invalidateImages {
    // Explicit configuration/foreground recovery only; never called by layout.
    [self stop];
    self.imageKeys=nil;
}

- (void)applyPreferences:(NSDictionary *)prefs on:(BOOL)on bounds:(CGRect)bounds
                     rtl:(BOOL)rtl enabled:(BOOL)enabled active:(BOOL)active
                animated:(BOOL)animated {
    NSAssert(NSThread.isMainThread,@"PengSwitch renderer requires the main thread");
    if (![prefs isKindOfClass:NSDictionary.class]) prefs=@{};
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
        bounds.size.width<=0 || bounds.size.height<=0) { [self stop]; return; }
    // Compare effective asset selections, not dictionary identity or layout count.
    NSMutableArray *keys=[NSMutableArray arrayWithObject:PSSelectedTheme(prefs)];
    for (NSString *slot in @[@"trackOff",@"trackOn",@"thumbOff",@"thumbOn"]) {
        id value=prefs[slot]; [keys addObject:PSValidAssetName(value) ? value : @""];
    }
    BOOL imagesChanged=![self.imageKeys isEqualToArray:keys];
    BOOL reconfigured=!self.configured || ![self.preferences isEqualToDictionary:prefs];
    BOOL reduced=UIAccessibilityIsReduceMotionEnabled();
    BOOL onChanged=self.configured && self.lastOn!=on;
    BOOL geometryChanged=!CGRectEqualToRect(self.lastBounds,bounds) || self.lastRTL!=rtl;
    BOOL canAnimate=animated && onChanged && !reconfigured && !geometryChanged &&
        self.lastActive && active && self.lastEnabled && enabled && !reduced;
    BOOL mustSettle=!self.configured || reconfigured || geometryChanged ||
        !active || !enabled || reduced || !self.lastActive || !self.lastEnabled ||
        (onChanged && !canAnimate);

    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (reconfigured) self.preferences=[prefs copy];
    if (imagesChanged) {
        [self settle]; self.imageKeys=[keys copy];
        for (NSUInteger i=0;i<2;i++) {
            [self.tracks[i] removeAnimationForKey:@"ps.frames"];
            [self.thumbs[i] removeAnimationForKey:@"ps.frames"];
            self.tracks[i].contents=nil; self.thumbs[i].contents=nil;
            self.trackImages[i]=NSNull.null; self.thumbImages[i]=NSNull.null;
        }
    }
    self.lastOn=on; self.lastRTL=rtl; self.lastBounds=bounds;
    self.lastEnabled=enabled; self.lastActive=active; self.reducedMotion=reduced;
    self.root.bounds=CGRectMake(0,0,51,31);
    CGFloat scale=MIN(bounds.size.width/51.0,bounds.size.height/31.0);
    self.root.transform=CATransform3DMakeScale(scale,scale,1);
    self.root.position=CGPointMake(CGRectGetMidX(bounds),CGRectGetMidY(bounds));
    self.root.opacity=enabled ? 1 : .45;
    // Decoration only: native centers/track and nominal 27 pt thumb/spin stay fixed.
    // Each state owns its circle, so outgoing/incoming art keeps its own size while
    // crossfading under the shared rotation. No common 27 pt mask clips large art.
    // At 180% the diameter is 48.6 pt: 8.8 pt beyond the 31 pt track envelope.
    // Our parents allow overflow, but clipping by the host/ancestors is unavoidable.
    for (NSUInteger i=0;i<2;i++) {
        CGFloat thumbSide=27.0*PSThumbScaleForState(prefs,i==1);
        CALayer *layer=self.thumbs[i];
        layer.bounds=CGRectMake(0,0,thumbSide,thumbSide);
        layer.position=CGPointMake(13.5,13.5);
        layer.cornerRadius=thumbSide/2.0;
    }
    [self loadState:on];

    if (canAnimate) {
        // Capture presentation BEFORE replacing explicit animations. On rapid
        // reversal these are the actual pixels' position/weights, not old targets.
        CALayer *present=(CALayer *)self.thumb.presentationLayer;
        CGPoint from=present ? present.position : self.thumb.position;
        NSMutableArray *weights=[NSMutableArray arrayWithCapacity:4];
        for (CALayer *layer in [self.tracks arrayByAddingObjectsFromArray:self.thumbs]) {
            CALayer *p=(CALayer *)layer.presentationLayer;
            [weights addObject:@(p ? p.opacity : layer.opacity)];
        }
        self.transitionSerial++; self.transitioning=YES;
        [self.thumb removeAnimationForKey:@"ps.position"];
        CGPoint to=CGPointMake((on!=rtl) ? 35.5 : 15.5,15.5);
        self.thumb.position=to;
        CABasicAnimation *move=[CABasicAnimation animationWithKeyPath:@"position"];
        move.fromValue=[NSValue valueWithCGPoint:from]; move.toValue=[NSValue valueWithCGPoint:to];
        move.duration=.25;
        move.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        move.delegate=self; [move setValue:@(self.transitionSerial) forKey:@"ps.serial"];
        [self.thumb addAnimation:move forKey:@"ps.position"];
        NSUInteger i=0;
        for (CALayer *layer in [self.tracks arrayByAddingObjectsFromArray:self.thumbs]) {
            [layer removeAnimationForKey:@"ps.fade"];
            float target=(i%2)==(on ? 1u : 0u) ? 1 : 0;
            layer.opacity=target;
            CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue=weights[i++]; fade.toValue=@(target); fade.duration=.25;
            fade.timingFunction=move.timingFunction;
            [layer addAnimation:fade forKey:@"ps.fade"];
        }
    } else if (mustSettle) {
        [self settle];
    }
    self.configured=YES;
    [self updateLoops];
    [CATransaction commit];
}

- (void)animationDidStop:(CAAnimation *)animation finished:(BOOL)finished {
    NSNumber *serial=[animation valueForKey:@"ps.serial"];
    if (!finished || !serial || serial.unsignedIntegerValue!=self.transitionSerial) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.transitioning=NO;
    [self updateLoops]; // Stop only outgoing GIFs; never restart visible loops.
    [self discardHiddenState];
    [CATransaction commit];
}
@end
