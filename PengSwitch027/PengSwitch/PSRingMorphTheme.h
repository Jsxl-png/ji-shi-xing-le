#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

// Theme 23: original analytic vectors, not video frames. Full 51 x 31 plane.
// Large ring is thumb-owned; the faint opposite ring is track-owned. Renderer
// keeps these independent so a decoded custom part suppresses ONLY its own art.
static inline BOOL PSIsRingMorphTheme(NSString *theme) {
    return [theme isEqualToString:@"v_ringmorph"];
}
static inline UIColor *PSRingMorphTrackColor(BOOL on) {
    return on ? [UIColor colorWithRed:193/255.0 green:205/255.0 blue:189/255.0 alpha:1] :
                [UIColor colorWithRed:107/255.0 green:103/255.0 blue:107/255.0 alpha:1];
}
static inline CGFloat PSRingMorphClamp(CGFloat x) { return MIN(1,MAX(0,x)); }
static inline CFTimeInterval PSRingMorphDuration(CGFloat speed) {
    // Existing slider is seconds (larger = slower), not a frequency. Reference
    // large-ring travel ~.50s; opposite-ring recovery continues to ~.85s.
    // At default 2.4 the complete shot is .85s; slider .6...8 scales it
    // proportionally to .2125...2.8333s (no repeating period is introduced).
    CGFloat s=isfinite(speed) ? MIN(8,MAX(.6,speed)) : 2.4;
    return .85*s/2.4;
}
// One C1-continuous master contour: fixed-center circular lobes joined by a
// descending cubic S bridge. The .30 rad attachment angle opens the circles
// slightly above/below their nearest points instead of faking a translating oval.
static inline CGPoint PSRingMorphMaster(CGFloat u, CGFloat radius, BOOL derivative) {
    CGFloat angle=0, omega=0, center=0;
    if (u<=1) { angle=2*M_PI*u-.30; omega=2*M_PI; center=15.5; }
    else if (u>=1.08) { angle=M_PI-.30-2*M_PI*(u-1.08); omega=-2*M_PI; center=35.5; }
    else {
        CGFloat t=(u-1)/.08, q=1-t;
        CGPoint a=CGPointMake(15.5+radius*cos(.30),15.5-radius*sin(.30));
        CGPoint b=CGPointMake(35.5-radius*cos(.30),15.5+radius*sin(.30));
        CGPoint d=CGPointMake(2*M_PI*radius*sin(.30)*.08/3,2*M_PI*radius*cos(.30)*.08/3);
        CGPoint c=CGPointMake(a.x+d.x,a.y+d.y), e=CGPointMake(b.x-d.x,b.y-d.y);
        if (derivative) return CGPointMake((3*q*q*(c.x-a.x)+6*q*t*(e.x-c.x)+3*t*t*(b.x-e.x))/.08,
            (3*q*q*(c.y-a.y)+6*q*t*(e.y-c.y)+3*t*t*(b.y-e.y))/.08);
        return CGPointMake(q*q*q*a.x+3*q*q*t*c.x+3*q*t*t*e.x+t*t*t*b.x,
                           q*q*q*a.y+3*q*q*t*c.y+3*q*t*t*e.y+t*t*t*b.y);
    }
    if (derivative) return CGPointMake(-radius*sin(angle)*omega,radius*cos(angle)*omega);
    return CGPointMake(center+radius*cos(angle),15.5+radius*sin(angle));
}
static inline CGFloat PSRingMorphWindow(CGFloat p, BOOL leading) {
    // Measured silhouettes constrain the two moving exposed ends independently.
    // Main phase .233s gives left (~7,16), right (~42,10); .267s gives
    // left (~12.4,7.3), right (~32.4,7.7). These are authored approximations.
    const CGFloat knots[]={0,.08,.20,.334,.466,.534,.666,.80,.90,1};
    const CGFloat starts[]={0,0,0,.18,.50,.69,.75,.85,.94,1};
    const CGFloat ends[]={1,1,1.17,1.28,1.61,1.78,2,2,2,2};
    const CGFloat *values=leading ? ends : starts;
    for (NSUInteger i=1;i<10;i++) if (p<=knots[i]) {
        CGFloat t=(p-knots[i-1])/(knots[i]-knots[i-1]);
        CGFloat value=values[i-1]+(values[i]-values[i-1])*t;
        return leading ? 1+(value-1)*1.08 : value*1.08;
    }
    return leading ? 2.08 : 1.08;
}
static inline UIBezierPath *PSRingMorphPath(CGFloat progress, CGFloat scale) {
    CGFloat p=PSRingMorphClamp(progress), r=8.5*scale;
    CGFloat first=PSRingMorphWindow(p,NO), last=PSRingMorphWindow(p,YES);
    // ALWAYS exactly M + 16 cubic elements, including static endpoints.
    // No closePath: rest uses coincident endpoints; open-S keyframes retain
    // identical topology for CA interpolation and interruption capture.
    UIBezierPath *path=[UIBezierPath bezierPath];
    [path moveToPoint:PSRingMorphMaster(first,r,NO)];
    CGFloat step=(last-first)/16.0;
    for (NSUInteger i=0;i<16;i++) {
        CGFloat a=first+i*step, b=a+step;
        CGPoint x=PSRingMorphMaster(a,r,NO), y=PSRingMorphMaster(b,r,NO);
        CGPoint dx=PSRingMorphMaster(a,r,YES), dy=PSRingMorphMaster(b,r,YES);
        [path addCurveToPoint:y controlPoint1:CGPointMake(x.x+dx.x*step/3,x.y+dx.y*step/3)
                          controlPoint2:CGPointMake(y.x-dy.x*step/3,y.y-dy.y*step/3)];
    }
    return path;
}
static inline UIBezierPath *PSRingMorphSmallPath(BOOL right) {
    return [UIBezierPath bezierPathWithOvalInRect:CGRectMake((right ? 35.5 : 15.5)-3.5,12,7,7)];
}
// Complete deterministic static two-part API. The renderer substitutes a neutral
// capsule and hides its built-in thumb bitmap while the shared-plane vectors
// are installed, so there is no duplicate small ring or filled generic knob.
static inline UIImage *PSRingMorphImage(BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb ? CGSizeMake(27,27) : CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        if (!thumb) {
            [PSRingMorphTrackColor(on) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,size} cornerRadius:15.5] fill];
        }
        if (neutral) return;
        UIBezierPath *p=thumb ? [UIBezierPath bezierPathWithOvalInRect:CGRectMake(5,5,17,17)] : PSRingMorphSmallPath(!on);
        [(thumb ? UIColor.whiteColor : [UIColor colorWithWhite:238/255.0 alpha:1]) setStroke];
        p.lineWidth=thumb ? 2.5 : 2; p.lineCapStyle=kCGLineCapRound; [p stroke];
    }];
}
static inline CAShapeLayer *PSRingMorphShape(CALayer *scene, NSString *name) {
    CAShapeLayer *s=[CAShapeLayer layer]; s.name=name; s.frame=scene.bounds;
    s.contentsScale=2; s.fillColor=UIColor.clearColor.CGColor;
    s.strokeColor=UIColor.whiteColor.CGColor; s.lineCap=kCALineCapRound; s.lineJoin=kCALineJoinRound;
    [scene addSublayer:s]; return s;
}
// No timers, display links, asynchronous blocks, file I/O or autonomous loops.
// The renderer owns serial validation and installs a finite completion sentinel.
static inline void PSRingMorphAnimateOnce(CAShapeLayer *large, NSArray<CAShapeLayer *> *small,
        BOOL on, BOOL morphLarge, BOOL animateSmall, CGFloat fromScale, CGFloat toScale,
        CGFloat speed, UIBezierPath *interruptedPath, NSNumber *interruptedWidth,
        NSArray<NSNumber *> *interruptedSmall) {
    CFTimeInterval duration=PSRingMorphDuration(speed);
    NSArray<NSNumber *> *times=@[@0,@(.04/.85),@(.05/.85),@(.10/.85),@(.167/.85),@(.233/.85),@(.267/.85),@(.333/.85),@(.40/.85),@(.45/.85),@(.46/.85),@(.50/.85),@(.53/.85),@1];
    if (morphLarge) {
        NSMutableArray *paths=[NSMutableArray arrayWithCapacity:times.count];
        NSMutableArray *widths=[NSMutableArray arrayWithCapacity:times.count];
        for (NSNumber *time in times) {
            CGFloat t=time.doubleValue, travel=PSRingMorphClamp(t*.85/.50);
            CGFloat p=on ? travel : 1-travel;
            CGFloat scale=fromScale+(toScale-fromScale)*travel;
            [paths addObject:(__bridge id)PSRingMorphPath(p,scale).CGPath];
            [widths addObject:@(2.5*scale)];
        }
        if (interruptedPath) paths[0]=(__bridge id)interruptedPath.CGPath;
        if (interruptedWidth) widths[0]=interruptedWidth;
        CAKeyframeAnimation *path=[CAKeyframeAnimation animationWithKeyPath:@"path"];
        path.values=paths; path.keyTimes=times; path.duration=duration;
        path.calculationMode=kCAAnimationLinear; path.repeatCount=0;
        [large addAnimation:path forKey:@"ps.ring.path"];
        CAKeyframeAnimation *width=[CAKeyframeAnimation animationWithKeyPath:@"lineWidth"];
        width.values=widths; width.keyTimes=times; width.duration=duration;
        width.calculationMode=kCAAnimationLinear; width.repeatCount=0;
        [large addAnimation:width forKey:@"ps.ring.width"];
    }
    if (animateSmall) {
        for (NSUInteger i=0;i<2;i++) {
            BOOL incoming=i==(on ? 0u : 1u);
            CGFloat start=interruptedSmall.count==2 ? interruptedSmall[i].doubleValue : (incoming ? 0 : 1);
            CAKeyframeAnimation *fade=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            fade.values=incoming ? @[@(start),@0,@0,@1] : @[@(start),@0,@0,@0];
            fade.keyTimes=@[@0,@(.15/.85),@(.53/.85),@1]; fade.duration=duration;
            fade.calculationMode=kCAAnimationLinear; fade.repeatCount=0;
            [small[i] addAnimation:fade forKey:@"ps.ring.small"];
        }
    }
}
