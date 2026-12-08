#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

// Original restrained vectors, standard decoration geometry; no native UI hooks.
static inline NSArray<NSString *> *PSSimpleThemeNames(void) {
    return @[@"m_dotline", @"m_softsquare", @"m_dualring"];
}
static inline BOOL PSIsSimpleTheme(NSString *theme) {
    return [theme isKindOfClass:NSString.class] && [PSSimpleThemeNames() containsObject:theme];
}
static inline NSDictionary<NSString *,NSString *> *PSSimpleThemeDisplayNames(void) {
    return @{@"m_dotline":@"点线·极简", @"m_softsquare":@"方圆·留白", @"m_dualring":@"双环·素色"};
}
static inline NSString *PSSimpleMotionKind(NSString *theme) {
    if ([theme isEqualToString:@"m_dotline"]) return @"simple.dotline";
    if ([theme isEqualToString:@"m_softsquare"]) return @"simple.softsquare";
    if ([theme isEqualToString:@"m_dualring"]) return @"simple.dualring";
    return nil;
}
static inline UIColor *PSSimpleColor(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static inline UIColor *PSSimpleTrackColor(NSString *theme, BOOL on) {
    if ([theme isEqualToString:@"m_dotline"]) return PSSimpleColor(on?0xCFE9F5:0xE5E7EB);
    if ([theme isEqualToString:@"m_softsquare"]) return PSSimpleColor(on?0xD8ECE3:0xECEDEB);
    return PSSimpleColor(on?0xE8EBEF:0x343A40);
}
static inline UIColor *PSSimpleInk(NSString *theme, BOOL on, BOOL thumb) {
    if ([theme isEqualToString:@"m_dotline"]) return PSSimpleColor(on?0xF8FDFF:(thumb?0x69727B:0x8A929A));
    if ([theme isEqualToString:@"m_softsquare"]) return PSSimpleColor(on?(thumb?0x3E9475:0x1D775A):(thumb?0x6F7A74:0x9EA9A3));
    return PSSimpleColor(on?(thumb?0x3C4651:0x9BA6B1):0x9CA7B2);
}
static inline UIBezierPath *PSSimpleLine(CGFloat x, CGFloat y, CGFloat end) {
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(x,y)];
    [p addLineToPoint:CGPointMake(end,y)]; return p;
}
static inline UIBezierPath *PSSimpleRails(BOOL on, BOOL pinched) {
    CGFloat x=on?7:31, end=on?23:44, inset=pinched?.45:0;
    UIBezierPath *p=PSSimpleLine(x,13+inset,end);
    [p appendPath:PSSimpleLine(x,18-inset,end)]; return p;
}
static inline UIBezierPath *PSSimpleTrackPath(NSString *theme, BOOL on) {
    if ([theme isEqualToString:@"m_dotline"]) return PSSimpleLine(on?7:31,15.5,on?23:44);
    if ([theme isEqualToString:@"m_softsquare"]) return PSSimpleLine(on?8:33,15.5,on?13:40);
    return PSSimpleRails(on,NO);
}
static inline UIBezierPath *PSSimpleThumbPath(NSString *theme, BOOL on) {
    if ([theme isEqualToString:@"m_dotline"]) return on?PSSimpleLine(9,13.5,18):[UIBezierPath bezierPathWithOvalInRect:CGRectMake(5,5,17,17)];
    if ([theme isEqualToString:@"m_softsquare"]) return on?[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3.5,3.5,20,20)]:
        [UIBezierPath bezierPathWithRoundedRect:CGRectMake(4,4,19,19) cornerRadius:4.5];
    if (!on) return [UIBezierPath bezierPathWithArcCenter:CGPointMake(13.5,13.5) radius:6.7 startAngle:-.8 endAngle:.8 clockwise:YES];
    UIBezierPath *p=PSSimpleLine(10,11.5,17); [p appendPath:PSSimpleLine(10,15.5,17)]; return p;
}
static inline CGFloat PSSimpleWidth(NSString *theme, BOOL thumb) {
    return thumb?([theme isEqualToString:@"m_dotline"]?1.5:1.35):.9;
}
static inline NSArray<NSNumber *> *PSSimpleDashes(NSString *theme, BOOL on) {
    if ([theme isEqualToString:@"m_dotline"] && !on) return @[@2,@6];
    if ([theme isEqualToString:@"m_dualring"] && on) return @[@6,@9];
    return nil;
}
static inline void PSSimplePaint(UIBezierPath *p, UIColor *fill, UIColor *stroke, CGFloat width) {
    if (fill) { [fill setFill]; [p fill]; }
    if (stroke) { [stroke setStroke]; p.lineWidth=width; p.lineCapStyle=kCGLineCapRound; [p stroke]; }
}
static inline void PSSimpleBase(NSString *theme, BOOL on, BOOL thumb) {
    if (!thumb) {
        PSSimplePaint([UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,51,31) cornerRadius:15.5],PSSimpleTrackColor(theme,on),nil,0);
        UIColor *rim=[PSSimpleInk(theme,on,NO) colorWithAlphaComponent:.22];
        PSSimplePaint([UIBezierPath bezierPathWithRoundedRect:CGRectMake(.6,.6,49.8,29.8) cornerRadius:14.9],nil,rim,.6);
    } else if ([theme isEqualToString:@"m_dotline"] && on) {
        PSSimplePaint([UIBezierPath bezierPathWithOvalInRect:CGRectMake(3,3,21,21)],PSSimpleColor(0x75C6E9),nil,0);
    } else if ([theme isEqualToString:@"m_dualring"]) {
        UIBezierPath *disk=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3.5,3.5,20,20)];
        PSSimplePaint(disk,on?PSSimpleColor(0xFAFCFE):nil,on?nil:PSSimpleColor(0x151A20),1.8);
    }
}
static inline UIImage *PSSimpleImage(NSString *theme, BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextSaveGState(rc.CGContext);
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,size} cornerRadius:size.height/2] addClip];
        PSSimpleBase(theme,on,thumb);
        if (!neutral) {
            UIBezierPath *p=thumb?PSSimpleThumbPath(theme,on):PSSimpleTrackPath(theme,on);
            NSArray *dashes=thumb?nil:PSSimpleDashes(theme,on);
            if (dashes) { CGFloat dash[2]={[dashes[0] doubleValue],[dashes[1] doubleValue]}; [p setLineDash:dash count:2 phase:0]; }
            BOOL solid=thumb && on && [theme isEqualToString:@"m_softsquare"];
            PSSimplePaint(p,solid?PSSimpleInk(theme,on,thumb):nil,solid?nil:PSSimpleInk(theme,on,thumb),PSSimpleWidth(theme,thumb));
        }
        CGContextRestoreGState(rc.CGContext);
    }];
}

// Exactly one foreground shape per root. Static artwork and runtime use the
// SAME paths; neutral images omit only the foreground replaced by this shape.
static inline CALayer *PSSimpleEffects(NSString *theme, BOOL on, BOOL thumb) {
    CALayer *fx=[CALayer layer]; fx.bounds=thumb?CGRectMake(0,0,27,27):CGRectMake(0,0,51,31);
    fx.position=thumb?CGPointMake(13.5,13.5):CGPointMake(25.5,15.5);
    fx.name=[NSString stringWithFormat:@"PengSwitch.Simple.%@.%d.%d",theme,on,thumb];
    fx.masksToBounds=YES; fx.cornerRadius=fx.bounds.size.height/2;
    CAShapeLayer *shape=[CAShapeLayer layer]; shape.frame=fx.bounds; shape.contentsScale=2;
    shape.name=thumb?@"simple.thumb.foreground":@"simple.track.foreground";
    shape.path=(thumb?PSSimpleThumbPath(theme,on):PSSimpleTrackPath(theme,on)).CGPath;
    BOOL solid=thumb && on && [theme isEqualToString:@"m_softsquare"];
    shape.fillColor=solid?PSSimpleInk(theme,on,thumb).CGColor:UIColor.clearColor.CGColor;
    shape.strokeColor=solid?NULL:PSSimpleInk(theme,on,thumb).CGColor;
    shape.lineWidth=PSSimpleWidth(theme,thumb); shape.lineCap=kCALineCapRound;
    shape.lineJoin=kCALineJoinRound; if (!thumb) shape.lineDashPattern=PSSimpleDashes(theme,on);
    [fx addSublayer:shape]; return fx;
}
static inline CAKeyframeAnimation *PSSimpleFrames(NSString *path, NSArray *values) {
    CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:path]; a.values=values;
    a.keyTimes=@[@0,@.5,@1]; return a;
}
static inline void PSSimpleLoop(CALayer *layer, CAAnimation *animation, NSString *key, CGFloat speed) {
    animation.duration=speed; animation.repeatCount=HUGE_VALF;
    animation.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:animation forKey:key];
}
static inline void PSSimpleAnimate( CALayer *fx, NSString *theme, BOOL on, BOOL thumb, CGFloat speed) {
    CAShapeLayer *shape=(CAShapeLayer *)fx.sublayers.firstObject;
    CAAnimation *a=nil; NSString *key=nil;
    if ([theme isEqualToString:@"m_dotline"]) {
        if (thumb) {
            if (on) { a=PSSimpleFrames(@"strokeEnd",@[@1,@.45,@1]); key=@"ps.simple.dotline.thumb.on.write"; }
            else { a=PSSimpleFrames(@"lineWidth",@[@1.5,@1.05,@1.5]); key=@"ps.simple.dotline.thumb.off.ink"; }
        } else if (on) {
            CAKeyframeAnimation *head=PSSimpleFrames(@"strokeEnd",@[@0,@1,@1]);
            CAKeyframeAnimation *tail=PSSimpleFrames(@"strokeStart",@[@0,@0,@1]);
            CAAnimationGroup *sweep=[CAAnimationGroup animation];
            head.duration=speed; tail.duration=speed; sweep.animations=@[head,tail]; a=sweep;
            key=@"ps.simple.dotline.track.on.sweep";
        } else { a=PSSimpleFrames(@"lineDashPhase",@[@0,@(-4),@(-8)]); key=@"ps.simple.dotline.track.off.dashes"; }
    } else if ([theme isEqualToString:@"m_softsquare"]) {
        if (thumb) {
            if (on) { a=PSSimpleFrames(@"transform.scale",@[@1,@1.025,@1]); key=@"ps.simple.softsquare.thumb.on.scale"; }
            else { a=PSSimpleFrames(@"transform.rotation.z",@[@0,@.075,@0]); key=@"ps.simple.softsquare.thumb.off.yaw"; }
        } else if (on) { a=PSSimpleFrames(@"transform.translation.x",@[@0,@7,@0]); key=@"ps.simple.softsquare.track.on.jade"; }
        else { a=PSSimpleFrames(@"opacity",@[@1,@.42,@1]); key=@"ps.simple.softsquare.track.off.dash"; }
    } else if ([theme isEqualToString:@"m_dualring"]) {
        if (thumb) {
            if (on) { a=PSSimpleFrames(@"transform.translation.y",@[@0,@.65,@0]); key=@"ps.simple.dualring.thumb.on.nod"; }
            else { a=PSSimpleFrames(@"transform.rotation.z",@[@0,@(M_PI),@(2*M_PI)]); key=@"ps.simple.dualring.thumb.off.orbit"; }
        } else if (on) { a=PSSimpleFrames(@"lineDashPhase",@[@0,@(-7.5),@(-15)]); key=@"ps.simple.dualring.track.on.rail"; }
        else {
            id rest=(__bridge id)PSSimpleRails(NO,NO).CGPath, pinch=(__bridge id)PSSimpleRails(NO,YES).CGPath;
            a=PSSimpleFrames(@"path",@[rest,pinch,rest]); key=@"ps.simple.dualring.track.off.pinch";
        }
    }
    if (a && key) PSSimpleLoop(shape,a,key,speed);
}
