#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "PSTheme.h"
#include <string.h>

// A separate Objective-C class in each binary avoids runtime/Preferences collisions.
#ifndef PS_RENDERER_CLASS
#define PS_RENDERER_CLASS PengSwitchCoreRenderer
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
    if ([kind isEqualToString:@"video.suntrailblue"]) {
        // Exactly two finite vector layers in either state; no particle field.
        if (on) {
            PSFXShape(fx,@"v.suntrail.upperRim",PSVideoSunTrailUpperRimPath(),PSVideoColor(0xE1EFFA,.55),.6,NO);
            CAShapeLayer *sweep=PSFXShape(fx,@"v.suntrail.lowerSweep",PSVideoSunTrailLowerSweepPath(),PSVideoColor(0xF3F9FF,.62),.75,NO);
            sweep.strokeStart=.02; sweep.strokeEnd=.16;
        } else {
            for (NSUInteger i=0;i<2;i++) {
                CAShapeLayer *rest=PSFXShape(fx,[NSString stringWithFormat:@"v.suntrail.rest.%lu",(unsigned long)i],
                    PSVideoSunTrailRestPath(i),PSVideoColor(0xD0DDE7,1),1.05,NO);
                rest.opacity=i==0?.38:.28;
            }
        }
    } else if ([kind isEqualToString:@"video.flow"]) {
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
    } else if ([kind isEqualToString:@"video.voidvortex"]) {
        UIColor *violet=PSVideoColor(on?0xC16BFF:0x8C45D2,.92);
        UIColor *bright=PSVideoColor(on?0xF1B4FF:0xBE76FF,.88);
        for (NSUInteger i=0;i<3;i++) {
            CAShapeLayer *arc=PSFXShape(fx,[NSString stringWithFormat:@"v.vortex.arc.%lu",(unsigned long)i],
                PSVideoVoidVortexArcPath(i,on),i==1?bright:violet,1.0-i*.12,NO);
            arc.lineDashPattern=@[@5,@9];
        }
        CAShapeLayer *outline=PSFXShape(fx,@"v.vortex.outline",PSVideoVoidVortexOutlinePath(),
            PSVideoColor(on?0xB455FF:0x7939C0,.78),.78,NO);
        outline.lineDashPattern=@[@8,@13];
        CAShapeLayer *energy=PSFXShape(fx,@"v.vortex.energy",PSVideoVoidVortexEnergyPath(on),
            PSVideoColor(on?0xD083FF:0xA658EE,1),1.25,NO);
        energy.lineDashPattern=@[@3,@5,@1,@4];
        PSFXShape(fx,@"v.vortex.core",PSVideoVoidVortexGlowPath(on),
            PSVideoColor(on?0xF33458:0xBC204B,.34),0,YES);
    } else if ([kind isEqualToString:@"video.ice"]) {
        // Reference showed OFF only; the brighter ON partner is an original design.
        for (NSUInteger i=0;i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.snow.%lu",(unsigned long)i],
            PSVPlaced(PSVSnowPath(5-i*.7),10+i*15.0,10+(i%2)*10.0,1),on ? white : cyan,.9,NO);
        CAShapeLayer *frost=PSFXShape(fx,@"v.frost",PSFXOrbitPath(),white,.9,NO); frost.lineDashPattern=@[@2,@8];
        for (NSUInteger i=0;i<2;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.star.%lu",(unsigned long)i],
            PSVStarPath(17+i*18.0,25-i*18.0,2),white,0,YES);
    }
}

// First-track line light only: no 03:53 tile texture / moon / fan / thorns.
static inline void PSBuildEye345Scene(CALayer *fx, NSString *theme, BOOL on) {
    NSUInteger n=PSEye345Number(theme); fx.opacity=1;
    fx.name=[NSString stringWithFormat:@"PengSwitch.TrackFX.eye345.%lu.%@",(unsigned long)n,on ? @"on" : @"off"];
    CAShapeLayer *rim=PSFXShape(fx,@"eye345.rim",[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2,2,60,27) cornerRadius:13.5],PSEye345Color(0xFFB09B,.22),.65,NO);
    rim.opacity=1;
    if (n!=5) {
        NSUInteger count=n==3 ? 3u : (on ? 4u : 2u);
        for (NSUInteger i=0;i<count;i++) {
            UIBezierPath *p=PSEye345LanePath(n,on,i); UIColor *color=PSEye345LaneColor(n,i);
            CAShapeLayer *rail=PSFXShape(fx,@"eye345.rail",p,color,.5,NO); rail.opacity=.13;
            NSUInteger copies=n==4 && !on ? 2u : 1u;
            for (NSUInteger copy=0;copy<copies;copy++) {
                NSString *name=[NSString stringWithFormat:@"eye345.beam.%lu.%lu",(unsigned long)i,(unsigned long)copy];
                CAShapeLayer *beam=PSFXShape(fx,name,p,color,PSEye345LaneWidth(n,i),NO);
                CGFloat offset,opacity,length; PSEye345LaneSample(n,on,i,0,&offset,&opacity,&length);
                beam.lineDashPhase=offset; beam.opacity=opacity;
                if (n==4 && !on) {
                    CGFloat start,end,alpha; PSEye345FoldTrim(i,copy,0,&start,&end,&alpha);
                    beam.strokeStart=start; beam.strokeEnd=end; beam.opacity=alpha;
                } else beam.lineDashPattern=PSEye345Dash(n,on);
            }
        }
    } else {
        CAShapeLayer *rail=PSFXShape(fx,@"eye345.pulse.rail",PSEye345PulseRailPath(on),PSEye345Color(0xFF9865,1),.6,NO); rail.opacity=.15;
        CAShapeLayer *main=PSFXShape(fx,@"eye345.pulse.main",PSEye345PulsePath(on,0),PSEye345Color(0xFF9865,1),on ? 1.3 : 1.15,NO);
        main.opacity=on ? .875 : .70;
        if (on) {
            CAShapeLayer *hot=PSFXShape(fx,@"eye345.pulse.hot",PSEye345PulsePath(on,0),PSEye345Color(0xFFE6BC,1),.48,NO);
            hot.lineDashPattern=@[@5,@18];
        }
        for (NSUInteger i=0;i<(on ? 5u : 3u);i++) {
            CAShapeLayer *spark=PSFXShape(fx,[NSString stringWithFormat:@"eye345.spark.%lu",(unsigned long)i],
                [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-1,-1,2,2)],PSEye345Color(0xFFE6BC,1),0,YES);
            spark.bounds=CGRectMake(-1,-1,2,2); spark.position=PSEye345SparkCenter(on,i);
            CGFloat flash=pow(PSEye345Wave(-(CGFloat)i*(on ? 1.1 : 2.094)),on ? 4 : 2);
            spark.opacity=.25+.75*flash; CGFloat radius=.6+.3*flash;
            spark.transform=CATransform3DMakeScale(radius,radius,1);
        }
    }
}

// Only the silhouette group breathes/turns, matching preview.js. The circular
// shell, iris, pupils and highlight are not rotated or horizontally stretched.
static inline CALayer *PSCreateEye345Thumb(NSString *theme, BOOL on) {
    CALayer *fx=[CALayer layer]; fx.frame=CGRectMake(0,0,27,27);
    fx.name=[NSString stringWithFormat:@"PengSwitch.ThumbFX.eye345.%lu.%@",(unsigned long)PSEye345Number(theme),on ? @"on" : @"off"];
    CALayer *motif=[CALayer layer]; motif.frame=fx.bounds; motif.name=@"eye345.motif"; [fx addSublayer:motif];
    NSUInteger n=PSEye345Number(theme),count=n==3 ? 2u : 1u;
    for (NSUInteger i=0;i<count;i++) {
        UIBezierPath *p=PSEye345SilhouettePath(n,on,i); [p applyTransform:CGAffineTransformMakeTranslation(13.5,13.5)];
        CAShapeLayer *s=PSFXShape(motif,@"eye345.silhouette",p,PSEye345Color(n==3 && !on && i==1 ? 0xEE243B : 0x100E14,1),0,YES);
        if (n==4 && !on) s.fillRule=kCAFillRuleEvenOdd;
    }
    PSFXShape(fx,@"eye345.pupil.red",[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.85,10.85,5.3,5.3)],PSEye345Color(0xEF273B,1),0,YES);
    PSFXShape(fx,@"eye345.pupil.black",[UIBezierPath bezierPathWithOvalInRect:CGRectMake(11.38,11.38,4.24,4.24)],PSEye345Color(0x0A0A10,1),0,YES);
    UIBezierPath *glint=[UIBezierPath bezierPath]; [glint moveToPoint:CGPointMake(5,5.9)];
    [glint addQuadCurveToPoint:CGPointMake(19.1,3.9) controlPoint:CGPointMake(11.5,.9)];
    PSFXShape(fx,@"eye345.glint",glint,PSEye345Color(0xFFB3BA,.55),.45,NO);
    return fx;
}

static inline CALayer *PSCreateTrackEffects(NSString *theme, BOOL on) {
    if (PSIsReferenceTheme(theme)) return PSReferenceCreateEffects(theme,on,NO,NO);
    if (PSIsSimpleTheme(theme)) return PSSimpleEffects(theme,on,NO);
    NSString *kind=PSTrackMotionKind(theme); if (!kind) return nil;
    CALayer *fx=[CALayer layer]; fx.frame=(CGRect){CGPointZero,PSTrackSizeForTheme(theme)};
    fx.name=[@"PengSwitch.TrackFX." stringByAppendingString:kind];
    fx.cornerRadius=15.5; fx.masksToBounds=YES; fx.opacity=on ? .92 : .40;
    if ([kind hasPrefix:@"video."]) {
        fx.opacity=PSKeepsCustomAppearance(theme) ? 1 : (on ? .92 : .60);
        PSBuildVideoTrackScene(fx,kind,on); return fx;
    }
    if (PSIsEye345Theme(theme)) { PSBuildEye345Scene(fx,theme,on); return fx; }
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
// Theme 17 follows the very same finite ordinary thumb move. The scene is in
// the fixed clipped track plane, not a fading state layer. Its three halo-side
// anchors stay rigid relative to the thumb; only trail LENGTH settles locally.
static inline UIBezierPath *PSFlowFollowingPath(NSUInteger index, BOOL on, BOOL rtl, CGFloat thumbX) {
    UIBezierPath *path=PSVideoFlowLinePath(index,on);
    if (rtl) [path applyTransform:CGAffineTransformMake(-1,0,0,1,51,0)];
    [path applyTransform:CGAffineTransformMakeTranslation(-thumbX,0)];
    return path;
}
// Theme 17 alone resolves one origin before removing the old ps.position.
// An uncommitted animation holds its first value, not its model destination.
static inline CGPoint PSFlowThumbMoveOrigin(CALayer *thumb) {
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
}
// Finite released-025 ENTRY only. Delays live inside keyTimes, so beginTime
// zero retains its correct shared-CATransaction meaning; no future model flash.
static inline void PSAnimateFlowFollowingTrack(CALayer *fx, BOOL on, BOOL rtl,
    CGPoint from, CGPoint to, CAAnimation *move, NSArray<NSDictionary *> *snapshot,
    id<CAAnimationDelegate> delegate, NSUInteger serial, NSUInteger state, CGFloat speed) {
    // The thumb's resolved origin is authoritative; scene snapshots retain only
    // line-local translation/opacity and must not substitute another first X.
    CGFloat fromX=from.x;
    CAAnimation *follow=[move copy]; follow.delegate=nil;
    [follow setValue:nil forKey:@"ps.serial"];
    if ([follow isKindOfClass:CAKeyframeAnimation.class]) {
        CAKeyframeAnimation *frames=(CAKeyframeAnimation *)follow;
        NSMutableArray *positions=[NSMutableArray arrayWithCapacity:frames.values.count];
        for (NSValue *value in frames.values) {
            CGPoint point=value.CGPointValue;
            // Thumb/root X is the fixed track-plane world X. Only Y differs.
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
    for (CAShapeLayer *shape in fx.sublayers) {
        if (![shape.name hasPrefix:@"v.flow."]) continue;
        NSUInteger i=[[shape.name componentsSeparatedByString:@"."].lastObject integerValue];
        NSDictionary *entry=i<snapshot.count ? snapshot[i] : nil;
        BOOL live=[entry[@"live"] boolValue];
        CGFloat sign=(on ? 1.0 : -1.0)*(rtl ? -1.0 : 1.0);
        NSNumber *outside=@(-32.0*sign), *overshoot=@(2.2*sign);
        NSNumber *held=live && entry[@"offsetX"] ? entry[@"offsetX"] : outside;
        NSNumber *alpha=live && entry[@"opacity"] ? entry[@"opacity"] : @0;
        CGFloat delay=.08+i*.05, settle=delay+.105, visible=delay+.015;
        shape.path=PSFlowFollowingPath(i,on,rtl,to.x).CGPath; shape.opacity=1;
        // Whole lines travel from the OUTER edge; do not grow strokeEnd or
        // restore the 025 loop's later leave/fadeout/return-to-outside stages.
        CAKeyframeAnimation *travel=PSVFrames(@"transform.translation.x",@[held,held,overshoot,@0]);
        travel.keyTimes=@[@0,@(delay/settle),@((delay+.065)/settle),@1];
        CAMediaTimingFunction *ease=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        travel.timingFunctions=@[ease,ease,ease];
        travel.duration=settle*speed; travel.beginTime=move.beginTime;
        travel.fillMode=kCAFillModeBackwards; travel.repeatCount=0; travel.removedOnCompletion=YES;
        [shape addAnimation:travel forKey:@"ps.track.video.flow.length"];
        CAKeyframeAnimation *fade=PSVFrames(@"opacity",@[alpha,alpha,@1]);
        fade.keyTimes=@[@0,@(delay/visible),@1];
        fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        fade.duration=visible*speed; fade.beginTime=move.beginTime;
        fade.fillMode=kCAFillModeBackwards; fade.repeatCount=0; fade.removedOnCompletion=YES;
        [shape addAnimation:fade forKey:@"ps.track.video.flow.fade"];
    }
    // Fade completes earlier than travel. Neither it NOR the .25s generic
    // thumb callback owns this shot. At speed .6, thumb can finish last.
    CABasicAnimation *done=PSVBasic(@"opacity",@(fx.opacity),@(fx.opacity));
    done.duration=MAX(move.duration,(.08+2*.05+.105)*speed);
    done.beginTime=move.beginTime; done.fillMode=kCAFillModeBackwards;
    done.repeatCount=0; done.removedOnCompletion=YES; done.delegate=delegate;
    [done setValue:@(serial) forKey:@"ps.flow.serial"];
    [done setValue:@(state) forKey:@"ps.flow.state"];
    [fx addAnimation:done forKey:@"ps.track.video.flow.done"];
}
static inline void PSAnimateVideoTrackEffects(CALayer *fx, NSString *kind, CGFloat speed) {
    // Defensive exclusion as well as the per-renderer gate: no generic caller
    // can accidentally revive theme 17's former infinite track loop.
    if ([kind isEqualToString:@"video.flow"]) return;
    NSUInteger ordinal=0;
    for (CALayer *child in fx.sublayers) {
        CAShapeLayer *shape=(CAShapeLayer *)child; NSString *role=shape.name;
        NSUInteger i=[[role componentsSeparatedByString:@"."].lastObject integerValue];
        CGFloat phase=(ordinal++%8)/8.0; CAAnimation *a=nil; NSString *key=nil;
        if ([kind isEqualToString:@"video.suntrailblue"]) {
            // Separate mechanisms: OFF fixed bars breathe once, then hold;
            // ON transports one 14% lower-edge segment and fades its tail.
            // Periods scale from the default speed=2.4 without widening gates.
            if ([role hasPrefix:@"v.suntrail.rest."]) {
                NSMutableArray *values=[NSMutableArray arrayWithCapacity:34];
                NSMutableArray *times=[NSMutableArray arrayWithCapacity:34];
                CGFloat base=i==0?.38:.28, amplitude=i==0?.30:.27;
                for (NSUInteger sample=0;sample<=32;sample++) {
                    CGFloat rise=sin(M_PI*sample/32.0);
                    [values addObject:@(base+amplitude*rise*rise)];
                    [times addObject:@((sample/32.0)*4.0/6.4)];
                }
                [values addObject:@(base)]; [times addObject:@1];
                CAKeyframeAnimation *breath=PSVFrames(@"opacity",values);
                breath.keyTimes=times; breath.calculationMode=kCAAnimationLinear;
                [breath setValue:PSVideoSunTrailLegacyMarkers() forKey:@"ps.suntrail.compatibilityKeys"];
                PSVLoop(shape,breath,@"ps.track.video.suntrail.restBreath",PSVideoSunTrailPeriod(NO,speed),0);
            } else if ([role isEqualToString:@"v.suntrail.lowerSweep"]) {
                CGFloat period=PSVideoSunTrailPeriod(YES,speed);
                CABasicAnimation *start=PSVBasic(@"strokeStart",@.02,@.86);
                [start setValue:PSVideoSunTrailLegacyMarkers() forKey:@"ps.suntrail.compatibilityKeys"];
                PSVLoop(shape,start,@"ps.track.video.suntrail.lowerStart",period,0);
                PSVLoop(shape,PSVBasic(@"strokeEnd",@.16,@1),@"ps.track.video.suntrail.lowerEnd",period,0);
                CAKeyframeAnimation *fade=PSVFrames(@"opacity",@[@1,@1,@0]);
                fade.keyTimes=@[@0,@.85,@1];
                PSVLoop(shape,fade,@"ps.track.video.suntrail.lowerFade",period,0);
            }
            continue;
        } else if ([role hasPrefix:@"v.vortex.arc."]) {
            a=PSVBasic(@"lineDashPhase",@0,@(-38)); key=@"ps.track.video.voidvortex.arc";
        } else if ([role isEqualToString:@"v.vortex.outline"]) {
            a=PSVBasic(@"lineDashPhase",@0,@(-46)); key=@"ps.track.video.voidvortex.outline";
        } else if ([role isEqualToString:@"v.vortex.energy"]) {
            a=PSVBasic(@"lineDashPhase",@0,@(-30)); key=@"ps.track.video.voidvortex.energy";
        } else if ([role isEqualToString:@"v.vortex.core"]) {
            a=PSVFrames(@"opacity",@[@.20,@.72,@.20]); key=@"ps.track.video.voidvortex.core";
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

// CA owns playback. Samples are allocated ONLY when a motion key is created;
// no timer, display link, frame bitmap or playback-time image/file I/O.
// 97 evenly spaced vector samples approximate preview.js's nonlinear waves.
static inline void PSEye345Loop(CALayer *layer, NSString *path, NSArray *values,
                                NSArray<NSNumber *> *times, NSString *key, CGFloat speed) {
    CAKeyframeAnimation *a=PSVFrames(path,values); a.keyTimes=times;
    a.calculationMode=kCAAnimationLinear; PSVLoop(layer,a,key,speed,0);
}
static inline void PSAnimateEye345Scene(CALayer *fx, CGFloat speed) {
    NSArray<NSString *> *state=[fx.name componentsSeparatedByString:@"."];
    NSUInteger n=[state[state.count-2] integerValue]; BOOL on=[state.lastObject isEqualToString:@"on"];
    NSMutableArray<NSNumber *> *times=[NSMutableArray arrayWithCapacity:97];
    for (NSUInteger k=0;k<=96;k++) [times addObject:@(k/96.0)];
    for (CAShapeLayer *shape in fx.sublayers) {
        NSString *role=shape.name;
        if ([role hasPrefix:@"eye345.beam."]) {
            NSArray *bits=[role componentsSeparatedByString:@"."];
            NSUInteger i=[bits[2] integerValue],copy=[bits[3] integerValue];
            NSMutableArray *offsets=[NSMutableArray arrayWithCapacity:97],*alphas=[NSMutableArray arrayWithCapacity:97];
            NSMutableArray *starts=[NSMutableArray arrayWithCapacity:97],*ends=[NSMutableArray arrayWithCapacity:97];
            for (NSUInteger k=0;k<=96;k++) {
                CGFloat t=2.4*k/96.0,offset,alpha,length;
                PSEye345LaneSample(n,on,i,t,&offset,&alpha,&length);
                if (n==4 && !on) {
                    CGFloat start,end; PSEye345FoldTrim(i,copy,t,&start,&end,&alpha);
                    [starts addObject:@(start)]; [ends addObject:@(end)];
                }
                [offsets addObject:@(offset)]; [alphas addObject:@(alpha)];
            }
            if (n==4 && !on) {
                PSEye345Loop(shape,@"strokeStart",starts,times,@"ps.track.eye345.foldStart",speed);
                PSEye345Loop(shape,@"strokeEnd",ends,times,@"ps.track.eye345.foldEnd",speed);
            } else PSEye345Loop(shape,@"lineDashPhase",offsets,times,@"ps.track.eye345.laneTravel",speed);
            PSEye345Loop(shape,@"opacity",alphas,times,@"ps.track.eye345.laneOpacity",speed);
        } else if ([role isEqualToString:@"eye345.pulse.main"] || [role isEqualToString:@"eye345.pulse.hot"]) {
            NSMutableArray *paths=[NSMutableArray arrayWithCapacity:97],*alphas=[NSMutableArray arrayWithCapacity:97],*offsets=[NSMutableArray arrayWithCapacity:97];
            for (NSUInteger k=0;k<=96;k++) {
                CGFloat t=2.4*k/96.0;
                [paths addObject:(__bridge id)PSEye345PulsePath(on,t).CGPath];
                [alphas addObject:@(on ? .75+.25*PSEye345Wave(t*4.2) : .48+.44*PSEye345Wave(t*2.3))];
                [offsets addObject:@(-t*28)];
            }
            PSEye345Loop(shape,@"path",paths,times,@"ps.track.eye345.pulsePath",speed);
            if ([role isEqualToString:@"eye345.pulse.hot"])
                PSEye345Loop(shape,@"lineDashPhase",offsets,times,@"ps.track.eye345.pulseTravel",speed);
            else PSEye345Loop(shape,@"opacity",alphas,times,@"ps.track.eye345.pulseOpacity",speed);
        } else if ([role hasPrefix:@"eye345.spark."]) {
            NSUInteger i=[[role componentsSeparatedByString:@"."].lastObject integerValue];
            NSMutableArray *alphas=[NSMutableArray arrayWithCapacity:97],*radii=[NSMutableArray arrayWithCapacity:97];
            for (NSUInteger k=0;k<=96;k++) {
                CGFloat t=2.4*k/96.0,flash=pow(PSEye345Wave(t*(on ? 5 : 2.3)-i*(on ? 1.1 : 2.094)),on ? 4 : 2);
                [alphas addObject:@(.25+.75*flash)]; [radii addObject:@(.6+.3*flash)];
            }
            PSEye345Loop(shape,@"opacity",alphas,times,@"ps.track.eye345.sparkOpacity",speed);
            PSEye345Loop(shape,@"transform.scale",radii,times,@"ps.track.eye345.sparkScale",speed);
        }
    }
}

static inline void PSAnimateEye345Thumb(CALayer *fx, NSString *theme, BOOL on, CGFloat speed) {
    NSUInteger j=(PSEye345Number(theme)-3)*2+(on ? 1u : 0u);
    const CGFloat amplitude[]={2.2,4.8,1.4,3.3,1.5,3.7};
    const CGFloat frequency[]={.7,1,.85,.75,.65,.9};
    const CGFloat breath[]={.012,.02,.016,.023,.01,.018};
    NSMutableArray *angles=[NSMutableArray arrayWithCapacity:97],*scales=[NSMutableArray arrayWithCapacity:97],*times=[NSMutableArray arrayWithCapacity:97];
    for (NSUInteger k=0;k<=96;k++) {
        CGFloat t=2.4*k/96.0;
        [times addObject:@(k/96.0)]; [angles addObject:@(amplitude[j]*sin(t*frequency[j])*M_PI/180.0)];
        [scales addObject:@(1+breath[j]*sin(t*.9+j*.7))];
    }
    CALayer *motif=fx.sublayers.firstObject;
    PSEye345Loop(motif,@"transform.rotation.z",angles,times,@"ps.thumb.eye345.rock",speed);
    PSEye345Loop(motif,@"transform.scale",scales,times,@"ps.thumb.eye345.breathe",speed);
}

// Called only when a per-state motion key starts/changes, never on stable layout.
static inline void PSAnimateTrackEffects(CALayer *fx, NSString *kind, BOOL on, CGFloat speed) {
    NSString *referenceTheme=nil;
    for (NSString *candidate in PSReferenceThemeNames()) if ([PSTrackMotionKind(candidate) isEqualToString:kind]) { referenceTheme=candidate; break; }
    if (referenceTheme) { PSRefIdle(fx,referenceTheme,on,speed,YES); return; }
    if ([fx.name hasPrefix:@"PengSwitch.TrackFX.eye345."]) { PSAnimateEye345Scene(fx,speed); return; }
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
// Per-state thumb provenance is independent of track origin and rotation flags.
@property(nonatomic,strong) NSMutableArray<NSNumber *> *simpleThumbCustomOrigins;
@property(nonatomic,strong) NSMutableArray *simpleThumbBases;
@property(nonatomic,strong) NSMutableArray *simpleThumbEffects;
@property(nonatomic,strong) NSMutableArray *simpleThumbEffectKeys;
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
// Theme 17 owns only a finite shared-track scene; the whole 025 thumb is never split.
@property(nonatomic,strong) CALayer *flowScene;
@property(nonatomic) NSUInteger flowSerial;
@property(nonatomic) NSUInteger flowState;
@property(nonatomic) BOOL flowRunning;
// Theme 23 owns one full-track-plane scene and a distinct finite-shot token.
@property(nonatomic,strong) CALayer *ringScene;
@property(nonatomic,strong) CAShapeLayer *ringLarge;
@property(nonatomic,strong) NSArray<CAShapeLayer *> *ringSmall;
@property(nonatomic) NSUInteger ringSerial;
@property(nonatomic) NSUInteger ringState;
@property(nonatomic) BOOL ringRunning;
// Mixed custom/built-in parts use complete cached bitmaps during the ordinary
// .25s transition. Only its validated transitionSerial callback may finish it.
@property(nonatomic) BOOL ringThumbHandoff;
@property(nonatomic) BOOL ringTrackHandoff;
@property(nonatomic) CGRect lastBounds;
- (NSArray<NSDictionary *> *)flowSnapshot;
- (void)finishRingHandoffs;
- (void)finishInterruptedRingHandoff;
- (void)cancelRingShot;
- (void)syncRingScene;
- (void)startRingShotForState:(NSUInteger)index morphLarge:(BOOL)morphLarge
                   fromPath:(UIBezierPath *)fromPath width:(NSNumber *)width small:(NSArray<NSNumber *> *)small;
- (void)cancelFlowShot;
- (void)startFlowShotForState:(NSUInteger)index from:(CGPoint)from to:(CGPoint)to
                         move:(CAAnimation *)move snapshot:(NSArray<NSDictionary *> *)snapshot;
- (void)updateLoops;
- (void)updateReferenceLoops;
- (void)startReferenceShot;
- (void)cancelReferenceShots;
- (void)stopReferenceMotion;
- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed;
- (void)clearTrackEffectsForState:(NSUInteger)index;
- (void)clearTrackEffects;
- (void)clearSimpleThumbForState:(NSUInteger)index;
- (void)updateSimpleThumbForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed;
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
        _simpleThumbCustomOrigins=[NSMutableArray arrayWithObjects:@NO,@NO,nil];
        _simpleThumbBases=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _simpleThumbEffects=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        _simpleThumbEffectKeys=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];
        [CATransaction commit];
    }
    return self;
}

- (void)loadState:(BOOL)on {
    NSUInteger index=on ? 1 : 0;
    if (self.trackImages[index]==NSNull.null) {
        BOOL customOrigin=NO;
        NSString *reference=PSSelectedTheme(self.preferences);
        NSString *slot=on?@"trackOn":@"trackOff";
        UIImage *image=nil;
        if(PSIsReferenceTheme(reference)){
            image=PSSafeImage(self.preferences[slot]);customOrigin=image!=nil;
            if(!image)image=PSRefRaster(reference,on,NO,-1,self.lastRTL);
        }else image=PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin);
        self.trackCustomOrigins[index]=@(customOrigin);
        self.trackImages[index]=image ?: (id)NSNull.null;
        UIImage *first=image.images.firstObject ?: image;
        self.tracks[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
        NSString *theme=PSSelectedTheme(self.preferences);
        if (PSKeepsCustomAppearance(theme) && !customOrigin) {
            NSString *key=[NSString stringWithFormat:@"vector:%@:base:%d",theme,on];
            UIImage *base=[PSImageCache() objectForKey:key];
            if (!base) {
                if (PSIsEye345Theme(theme)) base=PSEye345Image(theme,on,NO,YES);
                else if (PSIsReferenceTheme(theme)) base=PSReferenceThemeImage(theme,on,NO,YES);
                else if (PSIsRingMorphTheme(theme)) base=PSRingMorphImage(on,NO,YES);
                else if (PSIsSimpleTheme(theme)) base=PSSimpleImage(theme,on,NO,YES);
                else if ([theme isEqualToString:@"v_suntrailbear"]) base=PSVideoSunTrailBaseImage(on);
                else if ([theme isEqualToString:@"v_voidvortex"]) base=PSVideoVoidVortexBaseImage(on);
                else base=PSUsesWideTrack(theme) ? PSVideoWideArmorBaseImage(on) : PSVideoFlowBaseImage(on);
                CGSize size=PSTrackSizeForTheme(theme);
                if (base) [PSImageCache() setObject:base forKey:key cost:(NSUInteger)(size.width*size.height*16)];
            }
            self.neutralBaseImages[index]=base ?: (id)NSNull.null;
        }
    }
    if (self.thumbImages[index]==NSNull.null) {
        BOOL customOrigin=NO;
        NSString *reference=PSSelectedTheme(self.preferences);
        NSString *slot=on?@"thumbOn":@"thumbOff";
        UIImage *image=nil;
        if(PSIsReferenceTheme(reference)){
            image=PSSafeImage(self.preferences[slot]);customOrigin=image!=nil;
            if(!image)image=PSReferenceThemeImage(reference,on,YES,NO);
        }else image=PSResolvedImageWithOrigin(self.preferences,on,YES,&customOrigin);
        self.simpleThumbCustomOrigins[index]=@(customOrigin);
        self.thumbImages[index]=image ?: (id)NSNull.null;
        UIImage *first=image.images.firstObject ?: image;
        self.thumbs[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
        NSString *theme=PSSelectedTheme(self.preferences);
        if ((PSIsReferenceTheme(theme) || PSIsSimpleTheme(theme) || PSIsEye345Theme(theme)) && !customOrigin) {
            NSString *key=[NSString stringWithFormat:@"vector:%@:thumbbase:%d",theme,on];
            UIImage *base=[PSImageCache() objectForKey:key];
            if (!base) {
                base=PSIsReferenceTheme(theme) ? PSReferenceThemeImage(theme,on,YES,YES) : (PSIsEye345Theme(theme) ? PSEye345Image(theme,on,YES,YES) : PSSimpleImage(theme,on,YES,YES));
                if (base) [PSImageCache() setObject:base forKey:key cost:27*27*16];
            }
            self.simpleThumbBases[index]=base ?: (id)NSNull.null;
        }
    }
}

- (void)cancelRingShot {
    if (!self.ringRunning) return;
    // Invalidate BEFORE removal: synchronous delegate callbacks must be stale.
    self.ringSerial++; self.ringRunning=NO;
    [self.ringScene removeAllAnimations];
    [self.ringLarge removeAllAnimations];
    for (CAShapeLayer *small in self.ringSmall) [small removeAllAnimations];
    // Model values already contain the current state's complete static face.
}
- (void)finishRingHandoffs {
    if (!self.ringThumbHandoff && !self.ringTrackHandoff) return;
    self.ringThumbHandoff=NO; self.ringTrackHandoff=NO;
    // Caller disables implicit actions: full bitmap -> neutral/vector is atomic.
    [self syncRingScene];
}
- (void)finishInterruptedRingHandoff {
    if (!self.ringThumbHandoff && !self.ringTrackHandoff) return;
    // A current generic interruption owns ONLY the .25s bitmap handoff.
    // Keep the independent ring token, paths and .85s sentinel untouched.
    // Invalidate first: removing ordinary animations can synchronously callback.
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
    [self finishRingHandoffs];
    [self updateLoops];
    [self discardHiddenState];
}
- (void)syncRingScene {
    if (!PSIsRingMorphTheme(PSSelectedTheme(self.preferences))) {
        [self cancelRingShot]; [self.ringScene removeFromSuperlayer];
        self.ringScene=nil; self.ringLarge=nil; self.ringSmall=nil; return;
    }
    if (!self.ringScene) {
        self.ringScene=[CALayer layer]; self.ringScene.name=@"ps.ring.scene";
        self.ringScene.bounds=CGRectMake(0,0,51,31);
        self.ringScene.position=CGPointMake(25.5,15.5); self.ringScene.masksToBounds=NO;
        // Above the track, below user thumb art; no moving 27pt thumb clipping.
        [self.root insertSublayer:self.ringScene below:self.thumb];
        self.ringLarge=PSRingMorphShape(self.ringScene,@"ps.ring.large");
        self.ringSmall=@[PSRingMorphShape(self.ringScene,@"ps.ring.small.left"),
                         PSRingMorphShape(self.ringScene,@"ps.ring.small.right")];
        for (NSUInteger i=0;i<2;i++) {
            self.ringSmall[i].path=PSRingMorphSmallPath(i==1).CGPath;
            self.ringSmall[i].lineWidth=2;
            self.ringSmall[i].strokeColor=[UIColor colorWithWhite:238/255.0 alpha:1].CGColor;
        }
    }
    NSUInteger state=self.lastOn ? 1u : 0u;
    BOOL builtThumb=![self.simpleThumbCustomOrigins[state] boolValue] && self.thumbImages[state]!=NSNull.null;
    UIImage *base=[self.neutralBaseImages[state] isKindOfClass:UIImage.class] ? self.neutralBaseImages[state] : nil;
    BOOL builtTrack=![self.trackCustomOrigins[state] boolValue] && base.CGImage;
    self.ringScene.opacity=self.lastEnabled ? 1 : .45;
    self.ringScene.transform=self.lastRTL ? CATransform3DMakeScale(-1,1,1) : CATransform3DIdentity;
    self.ringLarge.hidden=!builtThumb || self.ringThumbHandoff;
    // Mixed parts retain FULL built-in art in the existing per-state bitmap
    // layers. Their presentation weights/position and custom GIFs remain owned
    // by the ordinary .25s transition, including stable layouts and reversals.
    for (NSUInteger i=0;i<2;i++) {
        if (![self.simpleThumbCustomOrigins[i] boolValue] && self.thumbImages[i]!=NSNull.null) {
            UIImage *image=self.thumbImages[i]; UIImage *first=image.images.firstObject ?: image;
            self.thumbs[i].contents=self.ringThumbHandoff && first.CGImage ? (__bridge id)first.CGImage : nil;
        }
        if (![self.trackCustomOrigins[i] boolValue] && self.neutralBaseImages[i]!=NSNull.null) {
            UIImage *image=self.ringTrackHandoff ? self.trackImages[i] : self.neutralBaseImages[i];
            UIImage *first=image.images.firstObject ?: image;
            self.tracks[i].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
        }
        self.ringSmall[i].hidden=!builtTrack || self.ringTrackHandoff;
    }
    if (!self.ringRunning) {
        CGFloat scale=PSThumbScaleForState(self.preferences,self.lastOn);
        self.ringLarge.path=PSRingMorphPath(self.lastOn ? 1 : 0,scale).CGPath;
        self.ringLarge.lineWidth=2.5*scale;
        for (NSUInteger i=0;i<2;i++) self.ringSmall[i].opacity=i==(self.lastOn ? 0u : 1u) ? 1 : 0;
    }
}
- (void)startRingShotForState:(NSUInteger)index morphLarge:(BOOL)morphLarge
                   fromPath:(UIBezierPath *)fromPath width:(NSNumber *)width small:(NSArray<NSNumber *> *)small {
    if (index>1 || self.ringRunning || !self.ringScene || self.root.hidden ||
        !self.lastActive || !self.lastEnabled || self.reducedMotion ||
        !PSIsRingMorphTheme(PSSelectedTheme(self.preferences))) return;
    BOOL animateLarge=morphLarge && !self.ringLarge.hidden;
    BOOL animateSmall=!self.ringSmall.firstObject.hidden;
    if (!animateLarge && !animateSmall) return;
    self.ringSerial++; self.ringState=index; self.ringRunning=YES;
    PSRingMorphAnimateOnce(self.ringLarge,self.ringSmall,index==1,animateLarge,animateSmall,
        PSThumbScaleForState(self.preferences,index!=1),PSThumbScaleForState(self.preferences,index==1),
        PSSpeed(self.preferences),fromPath,width,small);
    // Independent sentinel: ordinary .25s move completion cannot shorten this.
    CABasicAnimation *done=[CABasicAnimation animationWithKeyPath:@"opacity"];
    done.fromValue=@(self.ringScene.opacity); done.toValue=done.fromValue;
    done.duration=PSRingMorphDuration(PSSpeed(self.preferences)); done.repeatCount=0;
    done.delegate=self; [done setValue:@(self.ringSerial) forKey:@"ps.ring.serial"];
    [done setValue:@(index) forKey:@"ps.ring.state"];
    [self.ringScene addAnimation:done forKey:@"ps.ring.done"];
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
- (NSArray<NSDictionary *> *)flowSnapshot {
    NSMutableArray *snapshot=[NSMutableArray arrayWithCapacity:3];
    if (self.flowRunning && self.flowScene) {
        CALayer *scene=(CALayer *)self.flowScene.presentationLayer;
        CAAnimation *position=[self.flowScene animationForKey:@"ps.track.video.flow.follow.position"];
        NSValue *held=nil;
        if ([position isKindOfClass:CAKeyframeAnimation.class]) held=((CAKeyframeAnimation *)position).values.firstObject;
        else if ([position isKindOfClass:CABasicAnimation.class]) held=((CABasicAnimation *)position).fromValue;
        CGFloat x=scene ? scene.position.x : (held ? held.CGPointValue.x : self.flowScene.position.x);
        for (CAShapeLayer *shape in self.flowScene.sublayers) {
            CAShapeLayer *present=(CAShapeLayer *)shape.presentationLayer;
            CAKeyframeAnimation *travel=(CAKeyframeAnimation *)[shape animationForKey:@"ps.track.video.flow.length"];
            CAKeyframeAnimation *fade=(CAKeyframeAnimation *)[shape animationForKey:@"ps.track.video.flow.fade"];
            // Before the first commit there is no presentation layer. The
            // animations' first values are the visible held state, NOT model
            // endpoints (position=to, transform=0, opacity=1).
            NSNumber *firstOffset=travel.values.firstObject, *firstAlpha=fade.values.firstObject;
            CGFloat offset=present ? present.transform.m41 : (firstOffset ? firstOffset.doubleValue : shape.transform.m41);
            CGFloat opacity=present ? present.opacity : (firstAlpha ? firstAlpha.doubleValue : shape.opacity);
            [snapshot addObject:@{@"sceneX":@(x),@"offsetX":@(offset),@"opacity":@(opacity),@"live":@YES}];
        }
    }
    return snapshot.count==3 ? snapshot : nil;
}
- (void)cancelFlowShot {
    if (!self.flowRunning && !self.flowScene) return;
    // Invalidate BEFORE removal, including interruption's synchronous callbacks.
    self.flowSerial++; self.flowRunning=NO;
    for (CALayer *child in self.flowScene.sublayers) [child removeAllAnimations];
    [self.flowScene removeAllAnimations]; [self.flowScene removeFromSuperlayer]; self.flowScene=nil;
    for (NSUInteger i=0;i<2;i++) {
        if ([self.trackCustomOrigins[i] boolValue]) continue;
        UIImage *image=[self.trackImages[i] isKindOfClass:UIImage.class] ? self.trackImages[i] : nil;
        UIImage *first=image.images.firstObject ?: image;
        self.tracks[i].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
    }
}
- (void)startFlowShotForState:(NSUInteger)index from:(CGPoint)from to:(CGPoint)to
                         move:(CAAnimation *)move snapshot:(NSArray<NSDictionary *> *)snapshot {
    if (self.flowRunning || index>1 || self.root.hidden || !self.lastActive ||
        !self.lastEnabled || self.reducedMotion || !move ||
        ![PSSelectedTheme(self.preferences) isEqualToString:@"v_mintflow"] ||
        [self.trackCustomOrigins[index] boolValue] || self.trackImages[index]==NSNull.null) return;
    UIImage *base=[self.neutralBaseImages[index] isKindOfClass:UIImage.class] ? self.neutralBaseImages[index] : nil;
    if (!base.CGImage) return; // Full 025 static fallback, never double-painted.
    CALayer *fx=PSCreateTrackEffects(@"v_mintflow",index==1); if (!fx) return;
    // Fixed self.track supplies the 51x31 capsule clip. A moving scene must NOT
    // clip its thumb-relative paths at its own (translated) bounds.
    fx.masksToBounds=NO; fx.anchorPoint=CGPointZero; fx.position=CGPointMake(to.x,0);
    self.flowSerial++; self.flowState=index; self.flowRunning=YES; self.flowScene=fx;
    for (NSUInteger i=0;i<2;i++) {
        UIImage *neutral=[self.neutralBaseImages[i] isKindOfClass:UIImage.class] ? self.neutralBaseImages[i] : nil;
        if (![self.trackCustomOrigins[i] boolValue] && neutral.CGImage)
            self.tracks[i].contents=(__bridge id)neutral.CGImage;
    }
    [self.track addSublayer:fx];
    PSAnimateFlowFollowingTrack(fx,index==1,self.lastRTL,from,to,move,snapshot,self,self.flowSerial,index,PSSpeed(self.preferences));
}
- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed {
    NSString *theme=PSSelectedTheme(self.preferences), *kind=PSTrackMotionKind(theme);
    if (PSIsRingMorphTheme(theme)) return; // Only the finite shared-plane scene owns theme 23.
    if ([theme isEqualToString:@"v_mintflow"]) return; // Only the actual-toggle following scene owns it.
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
    if (PSIsSimpleTheme(theme)) PSSimpleAnimate(fx,theme,index==1,NO,speed);
    else PSAnimateTrackEffects(fx,kind,index==1,speed);
}

- (void)clearSimpleThumbForState:(NSUInteger)index {
    [self.thumbs[index] removeAnimationForKey:@"ps.ref.custom-spin"];
    PSRefCancelShots(self.thumbs[index]);
    id value=self.simpleThumbEffects[index]; if (value==NSNull.null) return;
    CALayer *fx=value;
    UIImage *image=[self.thumbImages[index] isKindOfClass:UIImage.class] ? self.thumbImages[index] : nil;
    UIImage *first=image.images.firstObject ?: image;
    self.thumbs[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;
    for (CALayer *child in fx.sublayers) [child removeAllAnimations];
    [fx removeAllAnimations]; [fx removeFromSuperlayer];
    self.simpleThumbEffects[index]=NSNull.null; self.simpleThumbEffectKeys[index]=NSNull.null;
}
- (void)updateSimpleThumbForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed {
    NSString *theme=PSSelectedTheme(self.preferences);
    if (!run || self.root.hidden || !(PSIsReferenceTheme(theme) || PSIsSimpleTheme(theme) || PSIsEye345Theme(theme)) ||
        [self.simpleThumbCustomOrigins[index] boolValue] || self.thumbImages[index]==NSNull.null) {
        [self clearSimpleThumbForState:index]; return;
    }
    NSString *key=[NSString stringWithFormat:@"%@:%lu:%.6f",theme,(unsigned long)index,(double)speed];
    CALayer *fx=self.simpleThumbEffects[index]==NSNull.null ? nil : self.simpleThumbEffects[index];
    if (![self.simpleThumbEffectKeys[index] isEqual:key] || !fx) {
        [self clearSimpleThumbForState:index];
        UIImage *base=[self.simpleThumbBases[index] isKindOfClass:UIImage.class] ? self.simpleThumbBases[index] : nil;
        if (!base.CGImage) return; // full static fallback, never duplicate foreground
        fx=PSIsReferenceTheme(theme) ? PSReferenceCreateEffects(theme,index==1,YES,NO) : (PSIsEye345Theme(theme) ? PSCreateEye345Thumb(theme,index==1) : PSSimpleEffects(theme,index==1,YES));
        self.thumbs[index].contents=(__bridge id)base.CGImage;
        self.simpleThumbEffects[index]=fx; self.simpleThumbEffectKeys[index]=key;
        [self.thumbs[index] addSublayer:fx];
        if (PSIsReferenceTheme(theme)) PSRefIdle(fx,theme,index==1,speed,YES);
        else if (PSIsEye345Theme(theme)) PSAnimateEye345Thumb(fx,theme,index==1,speed);
        else PSSimpleAnimate(fx,theme,index==1,YES,speed);
    }
    // State-specific user decoration scaling does not restart an existing loop.
    CGSize size=self.thumbs[index].bounds.size;
    fx.position=CGPointMake(size.width/2,size.height/2);
    fx.transform=CATransform3DMakeScale(size.width/27.0,size.height/27.0,1);
}

#include "PSReferenceRenderer.inc"
- (void)updateLoops {
    if(PSIsReferenceTheme(PSSelectedTheme(self.preferences))){[self updateReferenceLoops];return;}
    BOOL ringMorph=PSIsRingMorphTheme(PSSelectedTheme(self.preferences));
    if (ringMorph && (!self.lastActive || !self.lastEnabled || self.reducedMotion || self.root.hidden))
        [self cancelRingShot];
    if (ringMorph) {
        [self.track removeAnimationForKey:@"ps.breathe"];
        [self.spin removeAnimationForKey:@"ps.rotate"];
    }
    BOOL matteFlow=[PSSelectedTheme(self.preferences) isEqualToString:@"v_mintflow"];
    if (matteFlow && (!self.lastActive || !self.lastEnabled || self.reducedMotion || self.root.hidden))
        [self cancelFlowShot];
    BOOL run=self.lastActive && self.lastEnabled && !self.reducedMotion &&
        PSBool(self.preferences,@"continuous",YES);
    BOOL rotate=PSBool(self.preferences,@"rotate",YES);
    // The restored 025 circles need no invisible perpetual spin. Imported
    // thumbs (including mixed transitions) retain the ordinary rotation path.
    NSUInteger flowVisible=self.lastOn ? 1u : 0u;
    BOOL flowWholeThumb=matteFlow && ![self.simpleThumbCustomOrigins[flowVisible] boolValue] &&
        (!self.transitioning || ![self.simpleThumbCustomOrigins[1u-flowVisible] boolValue]);
    BOOL eye345=PSIsEye345Theme(PSSelectedTheme(self.preferences));
    BOOL simple=PSIsSimpleTheme(PSSelectedTheme(self.preferences)) || eye345;
    // Keep motif animation for themes 3–5 and allow shared full-thumb rotation.
    BOOL suppressWholeThumbSpin=(simple && !eye345) || ringMorph || flowWholeThumb;
    CGFloat speed=PSSpeed(self.preferences);
    NSString *key=[NSString stringWithFormat:@"%d:%d:%.6f",run,rotate,(double)speed];
    if (![self.motionKey isEqualToString:key]) {
        [self.track removeAnimationForKey:@"ps.breathe"];
        [self.spin removeAnimationForKey:@"ps.rotate"];
        self.motionKey=key;
    }
    for (NSUInteger i=0;i<2;i++) {
        BOOL visible=self.transitioning || i==(self.lastOn ? 1u : 0u);
        if (!matteFlow && !ringMorph) [self updateTrackEffectsForState:i run:run && visible speed:speed];
        [self updateSimpleThumbForState:i run:run && visible && rotate speed:speed];
        [self setFramesForLayer:self.tracks[i] image:self.trackImages[i] run:run && visible];
        [self setFramesForLayer:self.thumbs[i] image:self.thumbImages[i] run:run && visible];
    }
    if (!run) return;
    // Theme 17's finite shot is independent of continuous playback. Its track
    // remains matte; simple themes also supply their own foreground motion.
    if (matteFlow || simple || ringMorph) [self.track removeAnimationForKey:@"ps.breathe"];
    if (!matteFlow && !simple && !ringMorph && ![self.track animationForKey:@"ps.breathe"]) {
        CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue=@1; pulse.toValue=@.72; pulse.duration=speed;
        pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
        [self.track addAnimation:pulse forKey:@"ps.breathe"];
    }
    if (suppressWholeThumbSpin) [self.spin removeAnimationForKey:@"ps.rotate"];
    if (rotate && !suppressWholeThumbSpin && ![self.spin animationForKey:@"ps.rotate"]) {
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
    [self clearSimpleThumbForState:hidden]; self.simpleThumbCustomOrigins[hidden]=@NO;
    self.simpleThumbBases[hidden]=NSNull.null;
    [self.tracks[hidden] removeAnimationForKey:@"ps.frames"];
    [self.thumbs[hidden] removeAnimationForKey:@"ps.frames"];
    self.tracks[hidden].contents=nil; self.thumbs[hidden].contents=nil;
    self.trackImages[hidden]=NSNull.null; self.thumbImages[hidden]=NSNull.null;
    self.neutralBaseImages[hidden]=NSNull.null;
}

- (void)settle {
    if(PSIsReferenceTheme(PSSelectedTheme(self.preferences))) [self stopReferenceMotion];
    [self cancelRingShot];
    // Invalidate delegates before removing animations (removal can call them).
    self.transitionSerial++; self.transitioning=NO;
    [self cancelFlowShot];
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
    [self finishRingHandoffs];
}

- (void)stop {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    [self cancelFlowShot];
    [self settle]; self.lastActive=NO; self.motionKey=nil;
    [self clearTrackEffects];
    for (NSUInteger i=0;i<2;i++) [self clearSimpleThumbForState:i];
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
    // Static reference tracks pre-flip lettering in RTL, then mirror the art.
    // Re-rasterize on direction changes even in Reduce Motion / idle-off mode.
    if (PSIsReferenceTheme(PSSelectedTheme(prefs))) [keys addObject:@(rtl)];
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
    BOOL flowToggle=canAnimate && !imagesChanged && !self.root.hidden &&
        [PSSelectedTheme(prefs) isEqualToString:@"v_mintflow"];
    // Snapshot BEFORE cancel/removal: a reversal starts at the visible lines.
    NSArray<NSDictionary *> *flowFrom=flowToggle ? [self flowSnapshot] : nil;
    BOOL ringTheme=PSIsRingMorphTheme(PSSelectedTheme(prefs));
    BOOL ringToggle=canAnimate && !imagesChanged && !self.root.hidden && ringTheme;
    NSUInteger ringSource=self.lastOn ? 1u : 0u;
    BOOL ringSourceBuiltin=![self.simpleThumbCustomOrigins[ringSource] boolValue];
    BOOL ringSourceTrackBuiltin=![self.trackCustomOrigins[ringSource] boolValue];
    UIBezierPath *ringFrom=nil; NSNumber *ringWidth=nil;
    NSMutableArray<NSNumber *> *ringSmallFrom=nil;
    if (ringToggle && self.ringScene) {
        if (self.ringRunning) {
            CAShapeLayer *present=(CAShapeLayer *)self.ringLarge.presentationLayer;
            if (present.path) ringFrom=[UIBezierPath bezierPathWithCGPath:present.path];
            if (present) ringWidth=@(present.lineWidth);
        }
        ringSmallFrom=[NSMutableArray arrayWithCapacity:2];
        for (CAShapeLayer *small in self.ringSmall) {
            CAShapeLayer *p=(CAShapeLayer *)small.presentationLayer;
            // A previous custom track had NO built-in small ring to fade out.
            [ringSmallFrom addObject:@(small.hidden ? 0 : (p ? p.opacity : small.opacity))];
        }
    }

    [CATransaction begin]; [CATransaction setDisableActions:YES];
    // Consume this state change even when cancelled: no pending/replay flag.
    // A rapid real reversal replaces the old token before any CA removal.
    if (onChanged || mustSettle || self.root.hidden) [self cancelFlowShot];
    if (onChanged || mustSettle || self.root.hidden) [self cancelRingShot];
    if (mustSettle || !ringTheme) {
        self.ringThumbHandoff=NO; self.ringTrackHandoff=NO;
    }
    if (reconfigured) self.preferences=[prefs copy];
    if (imagesChanged) {
        [self settle]; [self clearTrackEffects]; self.imageKeys=[keys copy];
        for (NSUInteger i=0;i<2;i++) {
            self.trackCustomOrigins[i]=@NO;
            [self clearSimpleThumbForState:i]; self.simpleThumbCustomOrigins[i]=@NO;
            self.simpleThumbBases[i]=NSNull.null;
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
        (PSIsEye345Theme(PSSelectedTheme(prefs)) ? PSEye345TrackColor(PSSelectedTheme(prefs),on) :
        (ringTheme ? PSRingMorphTrackColor(on) :
        (PSIsSimpleTheme(PSSelectedTheme(prefs)) ? PSSimpleTrackColor(PSSelectedTheme(prefs),on) :
        [PSVideoThemePalette(PSSelectedTheme(prefs),on).firstObject colorWithAlphaComponent:1]))).CGColor : NULL;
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
    NSString *referenceTheme=PSSelectedTheme(prefs);
    BOOL reference17=PSIsReferenceTheme(referenceTheme);
    self.track.cornerRadius=[referenceTheme isEqualToString:@"ref_square"] ? 7.55 : 15.5;
    if(reference17){
        self.root.cornerRadius=self.track.cornerRadius;
        self.root.backgroundColor=PSReferenceThemePalette(referenceTheme,on).firstObject.CGColor;
        for(NSUInteger i=0;i<2;i++){
            BOOL built=![self.simpleThumbCustomOrigins[i] boolValue];
            CGFloat side=(built?PSRefDiameter(referenceTheme):27.0)*PSThumbScaleForState(prefs,i==1);
            self.thumbs[i].bounds=CGRectMake(0,0,side,side);
            self.thumbs[i].masksToBounds=!(built && [referenceTheme isEqualToString:@"ref_square"]);
            self.thumbs[i].cornerRadius=self.thumbs[i].masksToBounds?side/2:0;
        }
    } else for(CALayer *layer in self.thumbs)layer.masksToBounds=YES;
    if (ringToggle) {
        // Decide only for a real toggle AFTER destination decode. Unchanged
        // layouts retain these flags until the serial-validated .25s callback.
        NSUInteger destination=on ? 1u : 0u;
        self.ringThumbHandoff=ringSourceBuiltin != ![self.simpleThumbCustomOrigins[destination] boolValue];
        self.ringTrackHandoff=ringSourceTrackBuiltin != ![self.trackCustomOrigins[destination] boolValue];
    }
    for (NSUInteger i=0;i<2;i++) {
        // Mirror only built-in 09/17 foreground + base together. User-supplied
        // track images keep their original orientation, including text/logos.
        BOOL mirror=keepCustom && rtl && ![self.trackCustomOrigins[i] boolValue];
        self.tracks[i].transform=mirror ? CATransform3DMakeScale(-1,1,1) : CATransform3DIdentity;
    }

    [self syncRingScene]; // Static on initial entry/re-entry; no pending replay.
    if (canAnimate) {
        // Capture presentation BEFORE replacing explicit animations. On rapid
        // reversal these are the actual pixels' position/weights, not old targets.
        CALayer *present=(CALayer *)self.thumb.presentationLayer;
        CGPoint from=flowToggle ? PSFlowThumbMoveOrigin(self.thumb) :
            (present ? present.position : self.thumb.position);
        NSMutableArray *weights=[NSMutableArray arrayWithCapacity:4];
        for (CALayer *layer in [self.tracks arrayByAddingObjectsFromArray:self.thumbs]) {
            CALayer *p=(CALayer *)layer.presentationLayer;
            [weights addObject:@(p ? p.opacity : layer.opacity)];
        }
        self.transitionSerial++; self.transitioning=YES;
        [self.thumb removeAnimationForKey:@"ps.position"];
        CGPoint to=CGPointMake((on!=rtl) ? self.root.bounds.size.width-15.5 : 15.5,15.5);
        self.thumb.position=to;
        CAMediaTimingFunction *crossTiming=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        // Theme 17 builtin WHOLE thumb: one deterministic horizontal rebound.
        // Imported thumb parts keep the original ordinary .25s path unchanged.
        CAAnimation *move=nil;
        BOOL flowBounce=flowToggle && ![self.simpleThumbCustomOrigins[0] boolValue] &&
            ![self.simpleThumbCustomOrigins[1] boolValue];
        if (flowBounce) {
            CGFloat direction=(on!=rtl) ? 1.0 : -1.0;
            CAKeyframeAnimation *bounce=PSVFrames(@"position",@[
                [NSValue valueWithCGPoint:from],
                [NSValue valueWithCGPoint:CGPointMake(to.x+direction*1.2,to.y)],
                [NSValue valueWithCGPoint:to]]);
            bounce.keyTimes=@[@0,@.76,@1]; bounce.duration=.30;
            bounce.calculationMode=kCAAnimationLinear;
            bounce.timingFunctions=@[
                [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],
                [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
            move=bounce;
        } else {
            CABasicAnimation *ordinary=[CABasicAnimation animationWithKeyPath:@"position"];
            ordinary.fromValue=[NSValue valueWithCGPoint:from]; ordinary.toValue=[NSValue valueWithCGPoint:to];
            ordinary.duration=.25; ordinary.timingFunction=crossTiming; move=ordinary;
        }
        if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));
        move.repeatCount=0; move.removedOnCompletion=YES;
        move.delegate=self; [move setValue:@(self.transitionSerial) forKey:@"ps.serial"];
        [self.thumb addAnimation:move forKey:@"ps.position"];
        if (flowToggle) [self startFlowShotForState:on ? 1u : 0u
            from:from to:to move:move snapshot:flowFrom];
        NSUInteger i=0;
        for (CALayer *layer in [self.tracks arrayByAddingObjectsFromArray:self.thumbs]) {
            [layer removeAnimationForKey:@"ps.fade"];
            float target=(i%2)==(on ? 1u : 0u) ? 1 : 0;
            layer.opacity=target;
            // Reference switches the matte color at onset, not a .25s dissolve.
            // Custom track PNG/GIF slots keep the old per-part crossfade.
            if (ringTheme && i<2 && ![self.trackCustomOrigins[0] boolValue] &&
                ![self.trackCustomOrigins[1] boolValue]) { i++; continue; }
            CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue=weights[i++]; fade.toValue=@(target); fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;
            fade.timingFunction=crossTiming;
            [layer addAnimation:fade forKey:@"ps.fade"];
        }
    } else if (mustSettle) {
        [self settle];
    }
    self.configured=YES;
    if (ringToggle) [self startRingShotForState:on ? 1u : 0u
        morphLarge:ringSourceBuiltin && ![self.simpleThumbCustomOrigins[on ? 1u : 0u] boolValue]
        fromPath:ringFrom width:ringWidth small:ringSmallFrom];
    [self updateLoops];
    if(reference17 && canAnimate)[self startReferenceShot];
    [CATransaction commit];
}

- (void)animationDidStop:(CAAnimation *)animation finished:(BOOL)finished {
    NSNumber *ringSerial=[animation valueForKey:@"ps.ring.serial"];
    if (ringSerial) {
        NSNumber *state=[animation valueForKey:@"ps.ring.state"];
        if (!state || !self.ringRunning || ringSerial.unsignedIntegerValue!=self.ringSerial ||
            state.unsignedIntegerValue!=self.ringState || self.ringState!=(self.lastOn ? 1u : 0u)) return;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        [self cancelRingShot]; // Completion OR matching interruption settles current model.
        [CATransaction commit]; return;
    }
    NSNumber *flowSerial=[animation valueForKey:@"ps.flow.serial"];
    if (flowSerial) {
        NSNumber *state=[animation valueForKey:@"ps.flow.state"];
        if (!state || !self.flowRunning || flowSerial.unsignedIntegerValue!=self.flowSerial ||
            state.unsignedIntegerValue!=self.flowState || self.flowState!=(self.lastOn ? 1u : 0u)) return;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        // Matching completion (or interruption) settles ONLY this track shot.
        // Invalidating first also makes callbacks caused by removal harmless.
        [self cancelFlowShot];
        [CATransaction commit];
        return;
    }
    NSNumber *serial=[animation valueForKey:@"ps.serial"];
    if (serial && serial.unsignedIntegerValue==self.transitionSerial &&
        [PSSelectedTheme(self.preferences) isEqualToString:@"v_mintflow"] && !finished) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        [self settle]; // Matching interrupted theme-17 move also cancels its following scene.
        [CATransaction commit]; return;
    }
    if (!serial || serial.unsignedIntegerValue!=self.transitionSerial) return;
    if (!finished) {
        if(PSIsReferenceTheme(PSSelectedTheme(self.preferences))){
            [CATransaction begin];[CATransaction setDisableActions:YES];
            [self settle];[self updateLoops];[CATransaction commit];return;
        }
        if (self.ringThumbHandoff || self.ringTrackHandoff) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            [self finishInterruptedRingHandoff];
            [CATransaction commit];
        }
        return;
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.transitioning=NO;
    if(PSIsReferenceTheme(PSSelectedTheme(self.preferences)))[self cancelReferenceShots];
    [self finishRingHandoffs];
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
