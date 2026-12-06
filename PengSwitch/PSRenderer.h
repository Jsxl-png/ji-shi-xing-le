#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "PSTheme.h"

// A separate Objective-C class in each binary avoids runtime/Preferences collisions.
#ifndef PS_RENDERER_CLASS
#define PS_RENDERER_CLASS PSRuntimeRenderer
#endif

// The existing runtime hides its decoration while native dragging is in charge
// and may return before applyPreferences:. Observe only OUR layer's lifecycle so
// hidden track energy is removed without changing that handler or old loops.
#define PS_FX_JOIN_INNER(a,b) a##b
#define PS_FX_JOIN(a,b) PS_FX_JOIN_INNER(a,b)
#define PS_TRACK_ROOT_CLASS PS_FX_JOIN(PS_RENDERER_CLASS,TrackRoot)
@class PS_RENDERER_CLASS;
@interface PS_TRACK_ROOT_CLASS : CALayer
@property(nonatomic,weak) PS_RENDERER_CLASS *trackEffectsOwner;
@end

// Original, bounded vector energy. These layers live INSIDE a state image layer;
// inherited ps.fade opacity and the existing 51x31 track clip remain authoritative.
static inline CAShapeLayer *PSFXShape(CALayer *root, NSString *name, UIBezierPath *path,
                                     UIColor *color, CGFloat width, BOOL filled) {
    CAShapeLayer *shape=[CAShapeLayer layer]; shape.name=name; shape.frame=root.bounds;
    shape.contentsScale=2; // fixed vector sampling, matching the static artwork
    shape.path=path.CGPath; shape.fillColor=filled ? color.CGColor : UIColor.clearColor.CGColor;
    shape.strokeColor=filled ? NULL : color.CGColor; shape.lineWidth=width;
    shape.lineCap=kCALineCapRound; shape.lineJoin=kCALineJoinRound;
    [root addSublayer:shape]; return shape;
}
static inline UIBezierPath *PSFXOrbitPath(void) {
    return [UIBezierPath bezierPathWithRoundedRect:CGRectMake(4,4,43,23) cornerRadius:11.5];
}
static inline UIBezierPath *PSFXFlamePath(NSUInteger index, BOOL lifted) {
    CGFloat y=5.5+index*6.5, bend=lifted ? -3 : 3;
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(-5,y+4)];
    [p addCurveToPoint:CGPointMake(56,y-2) controlPoint1:CGPointMake(12,y-5+bend) controlPoint2:CGPointMake(35,y+5-bend)];
    [p addCurveToPoint:CGPointMake(20,y+4) controlPoint1:CGPointMake(42,y+1) controlPoint2:CGPointMake(30,y+2+bend)];
    [p addCurveToPoint:CGPointMake(-5,y+4) controlPoint1:CGPointMake(11,y+8-bend) controlPoint2:CGPointMake(3,y+1)];
    [p closePath]; return p;
}
// Video-inspired scenes are original paths, not traced frames or character assets.
// Every morph below has identical segment topology at both endpoints.
static inline UIBezierPath *PSVPlaced(UIBezierPath *path, CGFloat x, CGFloat y, CGFloat scale) {
    UIBezierPath *p=[path copy]; [p applyTransform:CGAffineTransformMakeScale(scale,scale)];
    [p applyTransform:CGAffineTransformMakeTranslation(x,y)]; return p;
}
static inline UIBezierPath *PSVBirdPath(BOOL lifted, BOOL dove) {
    CGFloat wing=lifted ? -5.0 : 3.0, tip=dove ? 6.5 : 8.0;
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(-1,0)];
    [p addCurveToPoint:CGPointMake(-tip,wing) controlPoint1:CGPointMake(-3,-3) controlPoint2:CGPointMake(-5,wing-2)];
    [p addCurveToPoint:CGPointMake(-2,2) controlPoint1:CGPointMake(-6,wing+3) controlPoint2:CGPointMake(-4,3)];
    [p addLineToPoint:CGPointMake(0,5)]; [p addLineToPoint:CGPointMake(1,2)];
    [p addCurveToPoint:CGPointMake(tip,wing-1) controlPoint1:CGPointMake(4,2) controlPoint2:CGPointMake(6,wing+1)];
    [p addCurveToPoint:CGPointMake(2,-1) controlPoint1:CGPointMake(5,wing-3) controlPoint2:CGPointMake(3,-3)];
    [p addLineToPoint:CGPointMake(3,-2)]; [p addLineToPoint:CGPointMake(1,-2)];
    [p closePath]; return p;
}
static inline UIBezierPath *PSVWavePath(NSUInteger index, BOOL lifted) {
    CGFloat y=8+index*7.0, bend=lifted ? -3.0 : 3.0;
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(-6,y)];
    [p addCurveToPoint:CGPointMake(25.5,y+1) controlPoint1:CGPointMake(4,y+bend) controlPoint2:CGPointMake(15,y-bend)];
    [p addCurveToPoint:CGPointMake(57,y) controlPoint1:CGPointMake(36,y+bend) controlPoint2:CGPointMake(46,y-bend)];
    return p;
}
static inline UIBezierPath *PSVJellyPath(BOOL lifted) {
    CGFloat sway=lifted ? -2.5 : 2.5;
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(-6,0)];
    [p addCurveToPoint:CGPointMake(6,0) controlPoint1:CGPointMake(-6,-9) controlPoint2:CGPointMake(6,-9)];
    [p addCurveToPoint:CGPointMake(-6,0) controlPoint1:CGPointMake(2,2) controlPoint2:CGPointMake(-2,2)];
    [p closePath];
    for (NSUInteger i=0;i<3;i++) {
        CGFloat x=-3+i*3.0; [p moveToPoint:CGPointMake(x,1)];
        [p addCurveToPoint:CGPointMake(x+sway,9) controlPoint1:CGPointMake(x+sway,4) controlPoint2:CGPointMake(x-sway,6)];
    }
    return p;
}
static inline UIBezierPath *PSVSnowPath(CGFloat radius) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    for (NSUInteger i=0;i<6;i++) {
        CGFloat u=i*M_PI/3; CGPoint tip=CGPointMake(radius*cos(u),radius*sin(u));
        [p moveToPoint:CGPointZero]; [p addLineToPoint:tip];
        for (NSInteger side=-1;side<=1;side+=2) {
            CGFloat v=u+side*.65;
            [p moveToPoint:CGPointMake(radius*.56*cos(u),radius*.56*sin(u))];
            [p addLineToPoint:CGPointMake(tip.x-radius*.43*cos(v),tip.y-radius*.43*sin(v))];
        }
    }
    return p;
}
static inline UIBezierPath *PSVStarPath(CGFloat x, CGFloat y, CGFloat radius) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    for (NSUInteger i=0;i<8;i++) {
        CGFloat u=-M_PI_2+i*M_PI/4, r=i%2 ? radius*.28 : radius;
        CGPoint q=CGPointMake(x+r*cos(u),y+r*sin(u));
        if (!i) [p moveToPoint:q]; else [p addLineToPoint:q];
    }
    [p closePath]; return p;
}

// Foreground paths are shared with the complete 64pt static artwork, so stopping
// motion never swaps to a different face or leaves a second painted silhouette.
static inline UIBezierPath *PSVWideArmorFlowPath(BOOL lifted) {
    if (!lifted) return PSVideoWideArmorEnergyPath(NO);
    UIBezierPath *p=[UIBezierPath bezierPath];
    // Same M/C topology as the three original rose ribbons. The broad bends
    // travel several points, including OFF, instead of sub-point breathing.
    [p moveToPoint:CGPointMake(27.5,11.8)];
    [p addCurveToPoint:CGPointMake(46,16.3) controlPoint1:CGPointMake(34,6.5) controlPoint2:CGPointMake(39.2,22.6)];
    [p addCurveToPoint:CGPointMake(65.5,7.9) controlPoint1:CGPointMake(55,18.5) controlPoint2:CGPointMake(57.7,5.3)];
    [p moveToPoint:CGPointMake(28.8,14.6)];
    [p addCurveToPoint:CGPointMake(46.6,19.3) controlPoint1:CGPointMake(35.1,9.3) controlPoint2:CGPointMake(39.8,25.5)];
    [p addCurveToPoint:CGPointMake(65.5,10.9) controlPoint1:CGPointMake(55.4,21.4) controlPoint2:CGPointMake(59,8.6)];
    [p moveToPoint:CGPointMake(21.6,24.4)];
    [p addCurveToPoint:CGPointMake(41.7,21.8) controlPoint1:CGPointMake(28.9,18.2) controlPoint2:CGPointMake(34,19.3)];
    return p;
}
static inline void PSBuildWideArmorScene(CALayer *fx, BOOL on) {
    UIBezierPath *energy=PSVideoWideArmorEnergyPath(on);
    if (on) {
        CAShapeLayer *filaments=PSFXShape(fx,@"v.wide.filament",energy,PSVideoColor(0xB385D4,.42),.38,NO);
        filaments.lineDashPattern=@[@4,@6];
        PSFXShape(fx,@"v.wide.ribs",PSVideoWideArmorRibsPath(),PSVideoColor(0xB18ADA,.83),.58,NO);
    } else {
        PSFXShape(fx,@"v.wide.band.dark",energy,PSVideoColor(0x78253E,.95),2.2,NO);
        PSFXShape(fx,@"v.wide.band.rose",energy,PSVideoColor(0xECA9AC,.95),.95,NO);
    }
    CAShapeLayer *face=PSFXShape(fx,@"v.wide.face",PSVideoWideArmorMaskPath(on),
        PSVideoColor(on?0x9E7BB9:0xCF8490,.9),.55,NO);
    face.fillColor=PSVideoColor(on?0x20112F:0x250F19,1).CGColor;
    PSFXShape(fx,@"v.wide.detail",PSVideoWideArmorFacePath(on),PSVideoColor(on?0xB795CB:0xCA8790,.9),.48,NO);
    PSFXShape(fx,@"v.wide.eyes",PSVideoWideArmorEyesPath(on),PSVideoColor(on?0xD7A4EF:0xF5E581,1),0,YES);
}

static inline void PSBuildVideoTrackScene(CALayer *fx, NSString *kind, BOOL on) {
    UIColor *white=PSColor(.97,.97,1), *cyan=PSColor(.54,.96,1), *pink=PSColor(1,.52,.76);
    if ([kind isEqualToString:@"video.flow"]) {
        // Three state-directed round trails, sharing the static artwork paths.
        // The halo belongs to the thumb image; no second halo or particles.
        for (NSUInteger i=0;i<3;i++) {
            CGFloat alpha=i==0 ? .34 : (i==1 ? .64 : .96);
            PSFXShape(fx,[NSString stringWithFormat:@"v.flow.%lu",(unsigned long)i],
                PSVideoFlowLinePath(i,on),[UIColor.whiteColor colorWithAlphaComponent:alpha],2.6,NO);
        }
    } else if ([kind isEqualToString:@"video.armor"]) {
        PSBuildWideArmorScene(fx,on);
    } else if ([kind isEqualToString:@"video.birds"]) {
        for (NSUInteger i=0;i<3;i++) {
            NSString *role=[NSString stringWithFormat:@"v.bird.%@.%lu",on ? @"raven" : @"dove",(unsigned long)i];
            PSFXShape(fx,role,PSVPlaced(PSVBirdPath(NO,!on),9+i*15.0,9+(i%2)*10.0,.65),
                      on ? PSColor(.045,.012,.04) : white,0,YES);
        }
        for (NSUInteger i=0;i<2;i++) {
            UIBezierPath *feather=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(9+i*25.0,7+i*13.0,4,1.3)];
            PSFXShape(fx,[NSString stringWithFormat:@"v.feather.%lu",(unsigned long)i],feather,
                      [white colorWithAlphaComponent:on ? .35 : .70],0,YES);
        }
    } else if ([kind isEqualToString:@"video.celestial"]) {
        if (on) {
            UIBezierPath *sun=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(18.5,8.5,14,14)];
            for (NSUInteger i=0;i<8;i++) {
                CGFloat u=i*M_PI/4;
                [sun moveToPoint:CGPointMake(25.5+8.5*cos(u),15.5+8.5*sin(u))];
                [sun addLineToPoint:CGPointMake(25.5+11*cos(u),15.5+11*sin(u))];
            }
            PSFXShape(fx,@"v.sun",sun,PSColor(1,.88,.51),1,NO);
        } else {
            UIBezierPath *moon=[UIBezierPath bezierPath]; [moon moveToPoint:CGPointMake(29,5)];
            [moon addCurveToPoint:CGPointMake(29,26) controlPoint1:CGPointMake(11,5) controlPoint2:CGPointMake(11,26)];
            [moon addCurveToPoint:CGPointMake(29,5) controlPoint1:CGPointMake(20,21) controlPoint2:CGPointMake(20,10)]; [moon closePath];
            PSFXShape(fx,@"v.moon",moon,PSColor(.90,.82,1),0,YES);
        }
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.pearl.%lu",(unsigned long)i],
            [UIBezierPath bezierPathWithOvalInRect:CGRectMake(24.1,14.1,2.8,2.8)],white,0,YES);
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.star.%lu",(unsigned long)i],
            PSVStarPath(8+i*34.0,8+i*14.0,2.3),white,0,YES);
    } else if ([kind isEqualToString:@"video.cloud"]) {
        // A cloud with two lobes rides a flexing three-colour ribbon.
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.trail.%lu",(unsigned long)i],
            PSVWavePath(i,NO),on ? @[pink,PSColor(1,.86,.37),cyan][i] : @[PSColor(.46,.35,.88),cyan,pink][i],1.7,NO);
        UIBezierPath *cloud=[UIBezierPath bezierPath]; [cloud moveToPoint:CGPointMake(16,19)];
        [cloud addCurveToPoint:CGPointMake(19,11) controlPoint1:CGPointMake(11,18) controlPoint2:CGPointMake(13,10)];
        [cloud addCurveToPoint:CGPointMake(30,10) controlPoint1:CGPointMake(19,3) controlPoint2:CGPointMake(29,3)];
        [cloud addCurveToPoint:CGPointMake(36,19) controlPoint1:CGPointMake(38,8) controlPoint2:CGPointMake(41,19)];
        [cloud closePath]; PSFXShape(fx,@"v.cloud",cloud,[white colorWithAlphaComponent:on ? .90 : .72],0,YES);
        PSFXShape(fx,@"v.star.0",PSVStarPath(43,7,2.6),on ? pink : white,0,YES);
    } else if ([kind isEqualToString:@"video.sunset"]) {
        PSFXShape(fx,@"v.sun",[UIBezierPath bezierPathWithOvalInRect:CGRectMake(18.5,9,14,14)],
                  on ? PSColor(1,.81,.28) : PSColor(1,.45,.37),0,YES);
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.horizon.%lu",(unsigned long)i],
            PSVWavePath(i+1,NO),i%2 ? PSColor(1,.65,.58) : PSColor(.93,.43,.56),1.15+i*.35,NO);
        PSFXShape(fx,@"v.star.0",PSVStarPath(42,7,2.5),white,0,YES);
    } else if ([kind isEqualToString:@"video.coral"]) {
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.jelly.%lu",(unsigned long)i],
            PSVPlaced(PSVJellyPath(NO),14+i*23.0,12+i*3.0,.70),on ? pink : cyan,1.1,NO);
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.bubble.%lu",(unsigned long)i],
            [UIBezierPath bezierPathWithOvalInRect:CGRectMake(7+i*16.0,22-i*5.0,3+i*.6,3+i*.6)],white,.8,NO);
        UIBezierPath *coral=[UIBezierPath bezierPath];
        [coral moveToPoint:CGPointMake(27,30)]; [coral addLineToPoint:CGPointMake(27,17)];
        [coral moveToPoint:CGPointMake(27,24)]; [coral addLineToPoint:CGPointMake(22,20)]; [coral addLineToPoint:CGPointMake(21,15)];
        [coral moveToPoint:CGPointMake(27,22)]; [coral addLineToPoint:CGPointMake(32,18)]; [coral addLineToPoint:CGPointMake(33,13)];
        PSFXShape(fx,@"v.coral",coral,on ? PSColor(.97,.64,.72) : cyan,1.5,NO);
    } else if ([kind isEqualToString:@"video.nebula"]) {
        // Ring and planet share the same bob, while pearls orbit independently.
        PSFXShape(fx,@"v.planet",[UIBezierPath bezierPathWithOvalInRect:CGRectMake(19.5,9.5,12,12)],pink,0,YES);
        UIBezierPath *ring=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(11,11,29,9)];
        CGAffineTransform t=CGAffineTransformMakeTranslation(-25.5,-15.5); [ring applyTransform:t];
        [ring applyTransform:CGAffineTransformMakeRotation(-.38)]; [ring applyTransform:CGAffineTransformMakeTranslation(25.5,15.5)];
        PSFXShape(fx,@"v.ring",ring,cyan,1.15,NO);
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.pearl.%lu",(unsigned long)i],
            [UIBezierPath bezierPathWithOvalInRect:CGRectMake(24.5,14.5,2,2)],white,0,YES);
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.star.%lu",(unsigned long)i],
            PSVStarPath(7+i*37.0,7+i*16.0,2.6),white,0,YES);
    } else if ([kind isEqualToString:@"video.ice"]) {
        // Reference showed OFF only; the brighter ON partner is an original design.
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.snow.%lu",(unsigned long)i],
            PSVPlaced(PSVSnowPath(5-i*.7),10+i*15.0,10+(i%2)*10.0,1),on ? white : cyan,.9,NO);
        CAShapeLayer *frost=PSFXShape(fx,@"v.frost",PSFXOrbitPath(),white,.9,NO); frost.lineDashPattern=@[@2,@8];
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.star.%lu",(unsigned long)i],
            PSVStarPath(17+i*18.0,25-i*18.0,2),white,0,YES);
    }
}

static inline CALayer *PSCreateTrackEffects(NSString *theme, BOOL on) {
    NSString *kind=PSTrackMotionKind(theme); if (!kind) return nil;
    CALayer *fx=[CALayer layer]; fx.frame=(CGRect){CGPointZero,PSTrackSizeForTheme(theme)};
    fx.name=[@"PengSwitch.TrackFX." stringByAppendingString:kind];
    fx.cornerRadius=15.5; fx.masksToBounds=YES; fx.opacity=on ? .92 : .40;
    if ([kind hasPrefix:@"video."]) {
        fx.opacity=PSKeepsCustomAppearance(theme) ? 1 : (on ? .92 : .60);
        PSBuildVideoTrackScene(fx,kind,on); return fx;
    }
    UIColor *red=PSColor(1,.20,.26), *light=PSColor(1,.66,.57);
    if ([kind isEqualToString:@"chakra"]) {
        CAShapeLayer *current=PSFXShape(fx,@"current",PSFXOrbitPath(),red,1.65,NO);
        current.lineDashPattern=@[@3,@7];
        UIBezierPath *stream=[UIBezierPath bezierPath]; [stream moveToPoint:CGPointMake(-3,24)];
        [stream addCurveToPoint:CGPointMake(54,7) controlPoint1:CGPointMake(14,-4) controlPoint2:CGPointMake(36,37)];
        CAShapeLayer *inner=PSFXShape(fx,@"current.inner",stream,light,.9,NO); inner.lineDashPattern=@[@1,@6];
        PSFXShape(fx,@"orbit",[UIBezierPath bezierPathWithOvalInRect:CGRectMake(24.25,14.25,2.5,2.5)],light,0,YES);
    } else if ([kind isEqualToString:@"triblade"]) {
        // Three long hooked bands carry crimson current around an abstract rotor.
        for (NSUInteger i=0;i<3;i++) {
            CGFloat y=6+i*8;
            UIBezierPath *band=[UIBezierPath bezierPath]; [band moveToPoint:CGPointMake(-7,y+6)];
            [band addCurveToPoint:CGPointMake(58,y-2) controlPoint1:CGPointMake(12,y-10) controlPoint2:CGPointMake(37,y+11)];
            CAShapeLayer *shape=PSFXShape(fx,[NSString stringWithFormat:@"blades.%lu",(unsigned long)i],band,
                                         i==1 ? light : red,2.1-i*.25,NO);
            shape.lineDashPattern=@[@14,@24];
        }
        UIBezierPath *rotor=[UIBezierPath bezierPath];
        for (NSUInteger i=0;i<3;i++) {
            UIBezierPath *blade=[UIBezierPath bezierPath]; [blade moveToPoint:CGPointMake(1,-3)];
            [blade addCurveToPoint:CGPointMake(4,-12) controlPoint1:CGPointMake(-7,-7) controlPoint2:CGPointMake(-1,-14)];
            [blade addCurveToPoint:CGPointMake(8,-4) controlPoint1:CGPointMake(10,-12) controlPoint2:CGPointMake(12,-6)];
            [blade addCurveToPoint:CGPointMake(1,-3) controlPoint1:CGPointMake(5,-7) controlPoint2:CGPointMake(4,-2)];
            [blade closePath]; [blade applyTransform:CGAffineTransformMakeRotation(i*2*M_PI/3)];
            [blade applyTransform:CGAffineTransformMakeTranslation(25.5,15.5)]; [rotor appendPath:blade];
        }
        PSFXShape(fx,@"arc",rotor,[red colorWithAlphaComponent:.50],0,YES);
    } else if ([kind isEqualToString:@"electric"]) {
        UIBezierPath *star=[UIBezierPath bezierPath];
        for (NSUInteger i=0;i<12;i++) {
            CGFloat u=-M_PI_2+i*M_PI/6, r=i%2 ? 5.3 : 13;
            CGPoint p=CGPointMake(25.5+r*cos(u),15.5+r*sin(u));
            if (!i) [star moveToPoint:p]; else [star addLineToPoint:p];
        }
        [star closePath]; PSFXShape(fx,@"orbit",star,red,1.05,NO);
        for (NSUInteger i=0;i<2;i++) {
            UIBezierPath *bolt=[UIBezierPath bezierPath];
            for (NSUInteger j=0;j<10;j++) {
                CGFloat x=-3+j*6.4, y=(i ? 23 : 7)+(j%2 ? -3 : 2);
                CGPoint p=CGPointMake(x,y); if (!j) [bolt moveToPoint:p]; else [bolt addLineToPoint:p];
            }
            CAShapeLayer *shape=PSFXShape(fx,i ? @"spark" : @"arc",bolt,i ? light : red,i ? .9 : 1.5,NO);
            shape.lineDashPattern=@[@4,@2,@1,@4];
        }
    } else if ([kind isEqualToString:@"spectral"]) {
        UIColor *violet=PSColor(.80,.48,1), *bone=PSColor(.95,.80,1);
        for (NSUInteger i=0;i<4;i++) {
            CGFloat x=9+i*11;
            UIBezierPath *rib=[UIBezierPath bezierPath]; [rib moveToPoint:CGPointMake(x,2)];
            [rib addCurveToPoint:CGPointMake(x,29) controlPoint1:CGPointMake(x-10,10) controlPoint2:CGPointMake(x-10,21)];
            CAShapeLayer *shape=PSFXShape(fx,[NSString stringWithFormat:@"ribs.%lu",(unsigned long)i],rib,
                                         i%2 ? bone : violet,1.55,NO);
            shape.lineDashPattern=@[@8,@10];
        }
        UIBezierPath *armor=[UIBezierPath bezierPath];
        [armor moveToPoint:CGPointMake(0,15.5)]; [armor addLineToPoint:CGPointMake(12,3)];
        [armor addLineToPoint:CGPointMake(25.5,9)]; [armor addLineToPoint:CGPointMake(39,3)];
        [armor addLineToPoint:CGPointMake(51,15.5)]; [armor addLineToPoint:CGPointMake(39,28)];
        [armor addLineToPoint:CGPointMake(25.5,22)]; [armor addLineToPoint:CGPointMake(12,28)]; [armor closePath];
        PSFXShape(fx,@"armor",armor,violet,1.2,NO);
        UIBezierPath *spine=[UIBezierPath bezierPath]; [spine moveToPoint:CGPointMake(2,15.5)]; [spine addLineToPoint:CGPointMake(49,15.5)];
        CAShapeLayer *seam=PSFXShape(fx,@"current",spine,bone,.8,NO); seam.lineDashPattern=@[@2,@7];
    } else if ([kind isEqualToString:@"eightgate"]) {
        for (NSUInteger i=0;i<4;i++) {
            UIColor *fire=i%2 ? PSColor(1,.68,.16) : PSColor(1,.16,.055);
            PSFXShape(fx,[NSString stringWithFormat:@"flame.%lu",(unsigned long)i],PSFXFlamePath(i,NO),
                      [fire colorWithAlphaComponent:i%2 ? .66 : .80],0,YES);
        }
        UIBezierPath *embers=[UIBezierPath bezierPath];
        for (NSUInteger i=0;i<3;i++) {
            [embers moveToPoint:CGPointMake(-4,10+i*7)];
            [embers addLineToPoint:CGPointMake(56,1+i*7)];
        }
        CAShapeLayer *ash=PSFXShape(fx,@"embers",embers,PSColor(1,.86,.45),1.2,NO); ash.lineDashPattern=@[@1,@13];
    }
    return fx;
}

static inline CABasicAnimation *PSVBasic(NSString *path, id from, id to) {
    CABasicAnimation *a=[CABasicAnimation animationWithKeyPath:path]; a.fromValue=from; a.toValue=to; return a;
}
static inline CAKeyframeAnimation *PSVFrames(NSString *path, NSArray *values) {
    CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:path]; a.values=values; return a;
}
static inline void PSVLoop(CALayer *layer, CAAnimation *animation, NSString *key, CGFloat speed, CGFloat phase) {
    animation.duration=speed; animation.repeatCount=HUGE_VALF; animation.timeOffset=speed*phase;
    animation.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [layer addAnimation:animation forKey:key];
}
static inline void PSAnimateVideoTrackEffects(CALayer *fx, NSString *kind, CGFloat speed) {
    NSUInteger ordinal=0;
    for (CALayer *child in fx.sublayers) {
        CAShapeLayer *shape=(CAShapeLayer *)child; NSString *role=shape.name;
        NSUInteger i=[[role componentsSeparatedByString:@"."].lastObject integerValue];
        CGFloat phase=(ordinal++%8)/8.0; CAAnimation *a=nil; NSString *key=nil;
        if ([role hasPrefix:@"v.flow."]) {
            // Two bounded keys per line, six total. Reference lines enter from
            // the OUTER edge toward the halo (not strokeEnd growing outward).
            // The three entries are delayed top -> middle -> bottom; a brief
            // overshoot settles into the shared static path, then a matte fade
            // clears them in the same order before the next continuous cycle.
            BOOL on=CGRectGetMidX(CGPathGetBoundingBox(shape.path))<25.5;
            CGFloat delay=.08+i*.05, leave=.82+i*.025;
            NSNumber *outside=@(on ? -32.0 : 32.0), *overshoot=@(on ? 2.2 : -2.2);
            CAKeyframeAnimation *travel=PSVFrames(@"transform.translation.x",
                @[outside,outside,overshoot,@0,@0,@0,outside,outside]);
            travel.keyTimes=@[@0,@(delay),@(delay+.065),@(delay+.105),@(leave),@(leave+.05),@.96,@1];
            CAMediaTimingFunction *ease=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            travel.timingFunctions=@[ease,ease,ease,ease,ease,ease,ease];
            // Preserve the released stable key; its length/reveal effect is
            // now whole-line travel, rather than changing the CAShape stroke.
            PSVLoop(shape,travel,@"ps.track.video.flow.length",speed,0);
            CAKeyframeAnimation *fade=PSVFrames(@"opacity",@[@0,@0,@1,@1,@0,@0]);
            fade.keyTimes=@[@0,@(delay),@(delay+.015),@(leave),@(leave+.05),@1];
            PSVLoop(shape,fade,@"ps.track.video.flow.fade",speed,0);
            continue;
        } else if ([role hasPrefix:@"v.wide."]) {
            if ([role hasPrefix:@"v.wide.band."]) {
                phase=0; // Both edges of the same ribbon share its deformation.
                UIBezierPath *p=PSVWideArmorFlowPath(NO), *q=PSVWideArmorFlowPath(YES);
                a=PSVFrames(@"path",@[(__bridge id)p.CGPath,(__bridge id)q.CGPath,(__bridge id)p.CGPath]);
                key=@"ps.track.video.wide.band";
            } else if ([role isEqualToString:@"v.wide.filament"]) {
                a=PSVBasic(@"lineDashPhase",@0,@(-40)); key=@"ps.track.video.wide.filament";
                PSVLoop(shape,PSVFrames(@"transform.translation.y",@[@(-3),@5,@(-3)]),
                        @"ps.track.video.wide.rain",speed,phase);
            } else {
                // One rigid transform per foreground piece, all at phase zero:
                // 3.6pt vertical / 2.2pt horizontal excursion in BOTH states.
                // Face/detail/eyes/ribs stay registered, with no static double.
                phase=0; a=PSVFrames(@"transform",@[
                    [NSValue valueWithCATransform3D:CATransform3DIdentity],
                    [NSValue valueWithCATransform3D:CATransform3DMakeTranslation(1.1,-1.8,0)],
                    [NSValue valueWithCATransform3D:CATransform3DIdentity],
                    [NSValue valueWithCATransform3D:CATransform3DMakeTranslation(-1.1,1.8,0)],
                    [NSValue valueWithCATransform3D:CATransform3DIdentity]]);
                key=@"ps.track.video.wide.armor";
            }
        } else if ([role hasPrefix:@"v.bird."]) {
            BOOL dove=[role containsString:@".dove."];
            UIBezierPath *down=PSVPlaced(PSVBirdPath(NO,dove),9+i*15.0,9+(i%2)*10.0,.65);
            UIBezierPath *up=PSVPlaced(PSVBirdPath(YES,dove),9+i*15.0,9+(i%2)*10.0,.65);
            CAKeyframeAnimation *flap=PSVFrames(@"path",@[(__bridge id)down.CGPath,(__bridge id)up.CGPath,
                                                                      (__bridge id)down.CGPath,(__bridge id)up.CGPath,(__bridge id)down.CGPath]);
            PSVLoop(shape,flap,@"ps.track.video.wings",speed,phase);
            PSVLoop(shape,PSVBasic(@"transform.translation.x",@(-50),@50),@"ps.track.video.flight",speed,phase);
            CAKeyframeAnimation *fade=PSVFrames(@"opacity",@[@0,@1,@1,@0]); fade.keyTimes=@[@0,@.14,@.86,@1];
            PSVLoop(shape,fade,@"ps.track.video.flockFade",speed,phase); continue;
        } else if ([role hasPrefix:@"v.feather."]) {
            a=PSVFrames(@"transform.translation.y",@[@(-3),@4,@(-3)]); key=@"ps.track.video.feather";
        } else if ([role isEqualToString:@"v.mask"]) {
            a=PSVFrames(@"strokeEnd",@[@.35,@1,@.35]); key=@"ps.track.video.armor";
        } else if ([role hasPrefix:@"v.rib."]) {
            a=PSVBasic(@"lineDashPhase",@0,@(-26)); key=@"ps.track.video.ribs";
        } else if ([role hasPrefix:@"v.energy."] || [role hasPrefix:@"v.trail."] || [role hasPrefix:@"v.horizon."]) {
            NSUInteger waveIndex=[role hasPrefix:@"v.horizon."] ? i+1 : i;
            UIBezierPath *p=PSVWavePath(waveIndex,NO), *q=PSVWavePath(waveIndex,YES);
            a=PSVFrames(@"path",@[(__bridge id)p.CGPath,(__bridge id)q.CGPath,(__bridge id)p.CGPath]);
            key=[role hasPrefix:@"v.energy."] ? @"ps.track.video.energy" :
                ([role hasPrefix:@"v.trail."] ? @"ps.track.video.rainbow" : @"ps.track.video.horizon");
            if ([role hasPrefix:@"v.energy."])
                PSVLoop(shape,PSVBasic(@"lineDashPhase",@0,@(-34)),@"ps.track.video.current",speed,phase);
        } else if ([role isEqualToString:@"v.sun"]) {
            if ([kind isEqualToString:@"video.celestial"]) {
                a=PSVBasic(@"transform.rotation.z",@0,@(2*M_PI)); key=@"ps.track.video.sunRays";
            } else {
                a=PSVFrames(@"transform.translation.y",@[@1,@(-2),@1]); key=@"ps.track.video.sunrise";
            }
        } else if ([role isEqualToString:@"v.moon"]) {
            a=PSVFrames(@"transform.rotation.z",@[@(-.15),@.15,@(-.15)]); key=@"ps.track.video.moon";
        } else if ([role hasPrefix:@"v.pearl."]) {
            CAKeyframeAnimation *orbit=[CAKeyframeAnimation animationWithKeyPath:@"position"];
            UIBezierPath *oval=[UIBezierPath bezierPathWithOvalInRect:[kind isEqualToString:@"video.nebula"] ?
                               CGRectMake(8,8,35,15) : CGRectMake(7,5,37,21)];
            orbit.path=oval.CGPath; orbit.calculationMode=kCAAnimationPaced;
            a=orbit; key=@"ps.track.video.pearls";
        } else if ([role hasPrefix:@"v.star."]) {
            a=PSVFrames(@"opacity",@[@.25,@1,@.25]); key=@"ps.track.video.stars";
        } else if ([role isEqualToString:@"v.cloud"]) {
            a=PSVFrames(@"transform.translation.y",@[@0,@(-2.5),@0,@2,@0]); key=@"ps.track.video.cloud";
        } else if ([role hasPrefix:@"v.jelly."]) {
            UIBezierPath *p=PSVPlaced(PSVJellyPath(NO),14+i*23.0,12+i*3.0,.70);
            UIBezierPath *q=PSVPlaced(PSVJellyPath(YES),14+i*23.0,12+i*3.0,.70);
            a=PSVFrames(@"path",@[(__bridge id)p.CGPath,(__bridge id)q.CGPath,(__bridge id)p.CGPath]); key=@"ps.track.video.jelly";
            PSVLoop(shape,PSVFrames(@"transform.translation.y",@[@2,@(-3),@2]),@"ps.track.video.swim",speed,phase);
        } else if ([role hasPrefix:@"v.bubble."]) {
            a=PSVFrames(@"transform.translation.y",@[@4,@(-7),@4]); key=@"ps.track.video.bubbles";
        } else if ([role isEqualToString:@"v.coral"]) {
            a=PSVFrames(@"transform.rotation.z",@[@(-.06),@.06,@(-.06)]); key=@"ps.track.video.coral";
        } else if ([role isEqualToString:@"v.planet"] || [role isEqualToString:@"v.ring"]) {
            // The ring must not wobble away from its planet: both share phase zero.
            phase=0; a=PSVFrames(@"transform.translation.y",@[@0,@(-2),@0,@2,@0]); key=@"ps.track.video.planet";
        } else if ([role hasPrefix:@"v.snow."]) {
            a=PSVFrames(@"transform.translation.y",@[@(-3),@3,@(-3)]); key=@"ps.track.video.snow";
            PSVLoop(shape,PSVFrames(@"transform.rotation.z",@[@(-.18),@.18,@(-.18)]),@"ps.track.video.crystal",speed,phase);
        } else if ([role isEqualToString:@"v.frost"]) {
            a=PSVBasic(@"lineDashPhase",@0,@(-40)); key=@"ps.track.video.frost";
        }
        if (a && key) PSVLoop(shape,a,key,speed,phase);
    }
}

// Called only when a per-state motion key starts/changes, never on stable layout.
static inline void PSAnimateTrackEffects(CALayer *fx, NSString *kind, CGFloat speed) {
    if ([kind hasPrefix:@"video."]) { PSAnimateVideoTrackEffects(fx,kind,speed); return; }
    NSUInteger phase=0;
    for (CAShapeLayer *shape in fx.sublayers) {
        NSString *role=shape.name, *key=nil; CAAnimation *animation=nil;
        if ([role isEqualToString:@"orbit"] ||
            ([role isEqualToString:@"arc"] && [kind isEqualToString:@"triblade"])) {
            if ([kind isEqualToString:@"chakra"]) {
                CAKeyframeAnimation *travel=[CAKeyframeAnimation animationWithKeyPath:@"position"];
                travel.path=PSFXOrbitPath().CGPath; travel.calculationMode=kCAAnimationPaced;
                animation=travel;
            } else {
                CABasicAnimation *turn=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                turn.fromValue=@0; turn.toValue=@(-2*M_PI); animation=turn;
            }
            key=[role isEqualToString:@"orbit"] ? @"ps.track.orbit" : @"ps.track.arc";
        } else if ([role hasPrefix:@"flame."]) {
            NSUInteger i=[[role componentsSeparatedByString:@"."].lastObject integerValue];
            CAKeyframeAnimation *fire=[CAKeyframeAnimation animationWithKeyPath:@"path"];
            fire.values=@[(__bridge id)PSFXFlamePath(i,NO).CGPath,(__bridge id)PSFXFlamePath(i,YES).CGPath,
                          (__bridge id)PSFXFlamePath(i,NO).CGPath];
            fire.keyTimes=@[@0,@.5,@1];
            fire.timingFunctions=@[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
                                   [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
            animation=fire; key=@"ps.track.flame";
        } else if ([role isEqualToString:@"spark"]) {
            CAKeyframeAnimation *flash=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            flash.values=@[@.18,@1,@.35,@.88,@.18]; flash.keyTimes=@[@0,@.18,@.45,@.68,@1];
            animation=flash; key=@"ps.track.spark";
        } else if ([role isEqualToString:@"armor"]) {
            CAKeyframeAnimation *head=[CAKeyframeAnimation animationWithKeyPath:@"strokeEnd"];
            head.values=@[@0,@1,@1]; head.keyTimes=@[@0,@.7,@1]; head.duration=speed;
            CAKeyframeAnimation *tail=[CAKeyframeAnimation animationWithKeyPath:@"strokeStart"];
            tail.values=@[@0,@0,@1]; tail.keyTimes=@[@0,@.2,@1]; tail.duration=speed;
            CAAnimationGroup *scan=[CAAnimationGroup animation]; scan.animations=@[head,tail];
            animation=scan; key=@"ps.track.armor";
        } else {
            CABasicAnimation *flow=[CABasicAnimation animationWithKeyPath:@"lineDashPhase"];
            flow.fromValue=@0;
            if ([role hasPrefix:@"blades."]) { flow.toValue=@(-76); key=@"ps.track.blades"; }
            else if ([role hasPrefix:@"ribs."]) { flow.toValue=@(-36); key=@"ps.track.ribs"; }
            else if ([role isEqualToString:@"embers"]) { flow.toValue=@(-56); key=@"ps.track.embers"; }
            else if ([role isEqualToString:@"arc"]) { flow.toValue=@(-44); key=@"ps.track.arc"; }
            else {
                flow.toValue=[role isEqualToString:@"current.inner"] ? @28 :
                    ([kind isEqualToString:@"chakra"] ? @(-40) : @(-36)); key=@"ps.track.current";
            }
            animation=flow;
        }
        animation.duration=speed; animation.repeatCount=HUGE_VALF;
        animation.timeOffset=speed*(phase++/8.0);
        animation.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [shape addAnimation:animation forKey:key];
    }
}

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
// Cached only at loadState:, never generated by layout/animation callbacks.
@property(nonatomic,strong) NSMutableArray *neutralBaseImages;
// NSNull for absent state roots/keys; provenance is recorded at decode time.
@property(nonatomic,strong) NSMutableArray *trackEffects;
@property(nonatomic,strong) NSMutableArray *trackEffectKeys;
@property(nonatomic,strong) NSMutableArray<NSNumber *> *trackCustomOrigins;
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
- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed;
- (void)clearTrackEffectsForState:(NSUInteger)index;
- (void)clearTrackEffects;
- (void)settle;
@end

@implementation PS_RENDERER_CLASS
- (instancetype)init {
    if ((self=[super init])) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        PS_TRACK_ROOT_CLASS *decorationRoot=[PS_TRACK_ROOT_CLASS layer];
        decorationRoot.trackEffectsOwner=self;
        _root=decorationRoot; _root.name=@"PengSwitch.Decoration";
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
        _neutralBaseImages=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _trackEffects=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _trackEffectKeys=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _trackCustomOrigins=[NSMutableArray arrayWithObjects:@NO,@NO,nil];
        [CATransaction commit];
    }
    return self;
}

- (void)loadState:(BOOL)on {
    NSUInteger index=on ? 1 : 0;
    if (self.trackImages[index]==NSNull.null) {
        BOOL customOrigin=NO;
        UIImage *image=PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin);
        self.trackCustomOrigins[index]=@(customOrigin);
        self.trackImages[index]=image ?: (id)NSNull.null;
        UIImage *first=image.images.firstObject ?: image;
        self.tracks[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
        NSString *theme=PSSelectedTheme(self.preferences);
        if (PSKeepsCustomAppearance(theme) && !customOrigin) {
            NSString *key=[NSString stringWithFormat:@"vector:%@:base:%d",theme,on];
            UIImage *base=[PSImageCache() objectForKey:key];
            if (!base) {
                base=PSUsesWideTrack(theme) ? PSVideoWideArmorBaseImage(on) : PSVideoFlowBaseImage(on);
                CGSize size=PSTrackSizeForTheme(theme);
                if (base) [PSImageCache() setObject:base forKey:key cost:(NSUInteger)(size.width*size.height*16)];
            }
            self.neutralBaseImages[index]=base ?: (id)NSNull.null;
        }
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

- (void)clearTrackEffectsForState:(NSUInteger)index {
    id value=self.trackEffects[index]; if (value==NSNull.null) return;
    CALayer *fx=value;
    // Wide running mode uses a neutral base. Restore the complete cached static
    // image in this same transaction before discarding its moving foreground.
    if (self.neutralBaseImages[index]!=NSNull.null) {
        id value=self.trackImages[index];
        UIImage *image=[value isKindOfClass:UIImage.class] ? value : nil;
        UIImage *first=image.images.firstObject ?: image;
        self.tracks[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
    }
    for (CALayer *child in fx.sublayers) [child removeAllAnimations];
    [fx removeAllAnimations]; [fx removeFromSuperlayer];
    self.trackEffects[index]=NSNull.null; self.trackEffectKeys[index]=NSNull.null;
}
- (void)clearTrackEffects {
    for (NSUInteger i=0;i<2;i++) [self clearTrackEffectsForState:i];
}
- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed {
    NSString *theme=PSSelectedTheme(self.preferences), *kind=PSTrackMotionKind(theme);
    if (!run || self.root.hidden || !kind || [self.trackCustomOrigins[index] boolValue] ||
        self.trackImages[index]==NSNull.null) {
        [self clearTrackEffectsForState:index]; return;
    }
    NSString *key=[NSString stringWithFormat:@"%@:%lu:%.6f",theme,(unsigned long)index,(double)speed];
    // In particular, thumb rotation/scale, repeated layouts and fade interruptions
    // do NOT reset this key or recreate a live layer/CAAnimation.
    if ([self.trackEffectKeys[index] isEqual:key] && self.trackEffects[index]!=NSNull.null) return;
    [self clearTrackEffectsForState:index];
    // Never layer moving armor over its already-complete static foreground.
    // If the neutral base is unavailable, prefer the full static fallback.
    UIImage *base=[self.neutralBaseImages[index] isKindOfClass:UIImage.class] ? self.neutralBaseImages[index] : nil;
    if (PSKeepsCustomAppearance(theme) && !base.CGImage) return;
    CALayer *fx=PSCreateTrackEffects(theme,index==1); if (!fx) return;
    if (PSKeepsCustomAppearance(theme)) self.tracks[index].contents=(__bridge id)base.CGImage;
    self.trackEffects[index]=fx; self.trackEffectKeys[index]=key;
    [self.tracks[index] addSublayer:fx];
    PSAnimateTrackEffects(fx,kind,speed);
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
        [self updateTrackEffectsForState:i run:run && visible speed:speed];
        [self setFramesForLayer:self.tracks[i] image:self.trackImages[i] run:run && visible];
        [self setFramesForLayer:self.thumbs[i] image:self.thumbImages[i] run:run && visible];
    }
    if (!run) return;
    // Only theme 17 is matte in the reference. Keep the shared run/speed gates,
    // but do not impose a global brightness pulse over its three line motions.
    BOOL matteFlow=[PSSelectedTheme(self.preferences) isEqualToString:@"v_mintflow"];
    if (matteFlow) [self.track removeAnimationForKey:@"ps.breathe"];
    if (!matteFlow && ![self.track animationForKey:@"ps.breathe"]) {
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
    [self clearTrackEffectsForState:hidden]; self.trackCustomOrigins[hidden]=@NO;
    [self.tracks[hidden] removeAnimationForKey:@"ps.frames"];
    [self.thumbs[hidden] removeAnimationForKey:@"ps.frames"];
    self.tracks[hidden].contents=nil; self.thumbs[hidden].contents=nil;
    self.trackImages[hidden]=NSNull.null; self.thumbImages[hidden]=NSNull.null;
    self.neutralBaseImages[hidden]=NSNull.null;
}

- (void)settle {
    // Invalidate delegates before removing animations (removal can call them).
    self.transitionSerial++; self.transitioning=NO;
    [self.thumb removeAnimationForKey:@"ps.position"];
    BOOL right=self.lastOn != self.lastRTL;
    self.thumb.position=CGPointMake(right ? self.root.bounds.size.width-15.5 : 15.5,15.5);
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
    [self clearTrackEffects];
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
    BOOL wide=PSUsesWideTrack(PSSelectedTheme(prefs));
    BOOL wasWide=PSUsesWideTrack(PSSelectedTheme(self.preferences));
    BOOL keepCustom=PSKeepsCustomAppearance(PSSelectedTheme(prefs));
    BOOL wasCustom=PSKeepsCustomAppearance(PSSelectedTheme(self.preferences));
    BOOL customReload=imagesChanged && (keepCustom || wasCustom);
    CGSize designSize=PSTrackSizeForTheme(PSSelectedTheme(prefs));
    BOOL reconfigured=!self.configured || ![self.preferences isEqualToDictionary:prefs];
    BOOL reduced=UIAccessibilityIsReduceMotionEnabled();
    BOOL onChanged=self.configured && self.lastOn!=on;
    BOOL geometryChanged=!CGRectEqualToRect(self.lastBounds,bounds) || self.lastRTL!=rtl || wide!=wasWide;
    BOOL canAnimate=animated && onChanged && !reconfigured && !geometryChanged && !customReload &&
        self.lastActive && active && self.lastEnabled && enabled && !reduced;
    BOOL mustSettle=!self.configured || reconfigured || geometryChanged || customReload ||
        !active || !enabled || reduced || !self.lastActive || !self.lastEnabled ||
        (onChanged && !canAnimate);

    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (reconfigured) self.preferences=[prefs copy];
    if (imagesChanged) {
        [self settle]; [self clearTrackEffects]; self.imageKeys=[keys copy];
        for (NSUInteger i=0;i<2;i++) {
            self.trackCustomOrigins[i]=@NO;
            [self.tracks[i] removeAnimationForKey:@"ps.frames"];
            [self.thumbs[i] removeAnimationForKey:@"ps.frames"];
            self.tracks[i].contents=nil; self.thumbs[i].contents=nil;
            self.trackImages[i]=NSNull.null; self.thumbImages[i]=NSNull.null;
            self.neutralBaseImages[i]=NSNull.null;
        }
    }
    self.lastOn=on; self.lastRTL=rtl; self.lastBounds=bounds;
    self.lastEnabled=enabled; self.lastActive=active; self.reducedMotion=reduced;
    self.root.bounds=(CGRect){CGPointZero,designSize};
    // Height-based scaling preserves all 64 design points. Trailing alignment
    // extends LEFT by 13 native points in LTR, RIGHT in RTL at 31pt height.
    // This is decoration only: hit testing/constraints/native bounds stay 51pt.
    CGFloat scale=wide ? bounds.size.height/31.0 : MIN(bounds.size.width/51.0,bounds.size.height/31.0);
    self.root.transform=CATransform3DMakeScale(scale,scale,1);
    CGFloat centerX=wide ? (rtl ? CGRectGetMinX(bounds)+designSize.width*scale/2.0 :
                                  CGRectGetMaxX(bounds)-designSize.width*scale/2.0) : CGRectGetMidX(bounds);
    self.root.position=CGPointMake(centerX,CGRectGetMidY(bounds));
    self.track.frame=self.root.bounds;
    for (CALayer *layer in self.tracks) {
        // Bounds/position remain well-defined even when RTL mirrors built-in art.
        layer.bounds=self.track.bounds;
        layer.position=CGPointMake(designSize.width/2.0,designSize.height/2.0);
    }
    // Own opaque capsule is BELOW all fading/transparent art and breathing FX.
    // Never dim the cover itself: .45 root opacity would reveal native green or
    // white during disabled/tracking states. No opaque rectangle outside it.
    self.root.backgroundColor=keepCustom ?
        [PSVideoThemePalette(PSSelectedTheme(prefs),on).firstObject colorWithAlphaComponent:1].CGColor : NULL;
    self.root.cornerRadius=keepCustom ? 15.5 : 0;
    self.root.opacity=keepCustom ? 1 : (enabled ? 1 : .45);
    self.track.opacity=(keepCustom && !enabled) ? .45 : 1;
    self.thumb.opacity=(keepCustom && !enabled) ? .45 : 1;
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
    for (NSUInteger i=0;i<2;i++) {
        // Mirror only built-in 09/17 foreground + base together. User-supplied
        // track images keep their original orientation, including text/logos.
        BOOL mirror=keepCustom && rtl && ![self.trackCustomOrigins[i] boolValue];
        self.tracks[i].transform=mirror ? CATransform3DMakeScale(-1,1,1) : CATransform3DIdentity;
    }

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
        CGPoint to=CGPointMake((on!=rtl) ? self.root.bounds.size.width-15.5 : 15.5,15.5);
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

@implementation PS_TRACK_ROOT_CLASS
- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    if (!hidden || !self.trackEffectsOwner) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (PSKeepsCustomAppearance(PSSelectedTheme(self.trackEffectsOwner.preferences)))
        [self.trackEffectsOwner stop];
    else [self.trackEffectsOwner clearTrackEffects];
    [CATransaction commit];
}
- (void)removeFromSuperlayer {
    if (self.trackEffectsOwner) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (PSKeepsCustomAppearance(PSSelectedTheme(self.trackEffectsOwner.preferences)))
            [self.trackEffectsOwner stop];
        else [self.trackEffectsOwner clearTrackEffects];
        [CATransaction commit];
    }
    [super removeFromSuperlayer];
}
@end
#undef PS_TRACK_ROOT_CLASS
#undef PS_FX_JOIN
#undef PS_FX_JOIN_INNER
