#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

// Original, deterministic vector bases. No reference pixels, bundled art or I/O.
// Header-only on purpose: importable before PSTheme.h without a dependency cycle.
// All coordinates are points; render scale is always 2, never device-dependent.
static inline NSArray<NSString *> *PSVideoThemeNames(void) {
    return @[@"v_susanoonight", @"v_crowdove", @"v_sunmoon", @"v_rainbowcloud",
             @"v_sunset", @"v_coral", @"v_nebula", @"v_icecrystal", @"v_mintflow", @"v_voidvortex", @"v_suntrailbear"];
}
static inline NSDictionary<NSString *, NSString *> *PSVideoThemeDisplayNames(void) {
    return @{@"v_susanoonight":@"须佐与夜凯·联动", @"v_crowdove":@"鸦影与白羽",
             @"v_sunmoon":@"日月星珠", @"v_rainbowcloud":@"彩虹云·流动",
             @"v_sunset":@"日落·流动", @"v_coral":@"荧光珊瑚·流动",
             @"v_nebula":@"星云·流动", @"v_icecrystal":@"冰晶·流动", @"v_mintflow":@"薄荷流线", @"v_voidvortex":@"虚空旋涡·雷", @"v_suntrailbear":@"星月拖尾·蓝"};
}
static inline BOOL PSIsVideoTheme(NSString *theme) {
    return [theme isKindOfClass:NSString.class] && [PSVideoThemeNames() containsObject:theme];
}
static inline UIColor *PSVideoColor(NSUInteger rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0
                           green:((rgb >> 8) & 255)/255.0
                            blue:(rgb & 255)/255.0 alpha:alpha];
}
// Two state-specific track colors. Unknown identifiers have no palette or image.
static inline NSArray<UIColor *> *PSVideoThemePalette(NSString *theme, BOOL on) {
    if (!PSIsVideoTheme(theme)) return nil;
    NSUInteger a = 0, b = 0;
    if ([theme isEqualToString:@"v_susanoonight"]) { a=on?0x1B0D30:0x6D293E; b=on?0x38204E:0xBA7183; }
    else if ([theme isEqualToString:@"v_crowdove"]) { a=on?0x48091D:0x101D40; b=on?0xC31B4E:0x3F598B; }
    else if ([theme isEqualToString:@"v_sunmoon"]) { a=on?0x640DC2:0x350E7B; b=on?0xA23EEE:0x782CC3; }
    else if ([theme isEqualToString:@"v_rainbowcloud"]) { a=on?0x8DDDD7:0x1A244E; b=on?0xFFF0BE:0x51417D; }
    else if ([theme isEqualToString:@"v_sunset"]) { a=on?0xFF9CA9:0x421C50; b=on?0xFFD389:0x9A4C68; }
    else if ([theme isEqualToString:@"v_coral"]) { a=on?0x58B9C1:0x0C3B50; b=on?0xC0F6D9:0x246A78; }
    else if ([theme isEqualToString:@"v_nebula"]) { a=on?0xB88BE5:0x191A49; b=on?0xF8CADF:0x594183; }
    else if ([theme isEqualToString:@"v_mintflow"]) { a=b=on?0xA8C3AB:0x777377; }
    else if ([theme isEqualToString:@"v_voidvortex"]) { a=on?0x120727:0x090611; b=on?0x4A1768:0x26103F; }
    else if ([theme isEqualToString:@"v_suntrailbear"]) { a=on?0x709BC2:0x71869A; b=on?0x507CAD:0x71869A; }
    else { a=on?0x39B5D3:0x274E68; b=on?0xC0F8FF:0x729EB6; }
    return @[PSVideoColor(a,1), PSVideoColor(b,1)];
}

// Private drawing helpers are also prefixed PSVideo to avoid host collisions.
static inline void PSVideoPaint(UIBezierPath *p, UIColor *fill, UIColor *stroke, CGFloat width) {
    if (fill) { [fill setFill]; [p fill]; }
    if (stroke && width > 0) {
        p.lineWidth=width; p.lineCapStyle=kCGLineCapRound; p.lineJoinStyle=kCGLineJoinRound;
        [stroke setStroke]; [p stroke];
    }
}
static inline void PSVideoOval(CGRect r, UIColor *fill, UIColor *stroke, CGFloat width) {
    PSVideoPaint([UIBezierPath bezierPathWithOvalInRect:r],fill,stroke,width);
}
static inline void PSVideoGradient(CGContextRef c, CGRect r, NSArray<UIColor *> *colors, BOOL vertical) {
    NSMutableArray *stops=[NSMutableArray arrayWithCapacity:colors.count];
    for (UIColor *color in colors) [stops addObject:(__bridge id)color.CGColor];
    CGGradientRef g=CGGradientCreateWithColors(NULL,(__bridge CFArrayRef)stops,NULL);
    if (g) {
        CGContextDrawLinearGradient(c,g,CGPointMake(CGRectGetMinX(r),CGRectGetMinY(r)),
            CGPointMake(vertical?CGRectGetMinX(r):CGRectGetMaxX(r),CGRectGetMaxY(r)),
            kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(g);
    }
}
static inline void PSVideoGlow(CGContextRef c, CGPoint center, CGFloat radius, UIColor *color) {
    NSArray *colors=@[(__bridge id)color.CGColor,
                      (__bridge id)[color colorWithAlphaComponent:0].CGColor];
    CGGradientRef g=CGGradientCreateWithColors(NULL,(__bridge CFArrayRef)colors,NULL);
    if (g) {
        CGContextDrawRadialGradient(c,g,center,0,center,radius,0);
        CGGradientRelease(g);
    }
}
static inline void PSVideoArc(CGPoint center, CGFloat r, CGFloat a, CGFloat b, UIColor *color, CGFloat width) {
    UIBezierPath *p=[UIBezierPath bezierPathWithArcCenter:center radius:r startAngle:a endAngle:b clockwise:YES];
    PSVideoPaint(p,nil,color,width);
}
static inline void PSVideoStar(CGFloat x, CGFloat y, CGFloat r, UIColor *color) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(x,y-r)]; [p addLineToPoint:CGPointMake(x+r*.27,y-r*.27)];
    [p addLineToPoint:CGPointMake(x+r,y)]; [p addLineToPoint:CGPointMake(x+r*.27,y+r*.27)];
    [p addLineToPoint:CGPointMake(x,y+r)]; [p addLineToPoint:CGPointMake(x-r*.27,y+r*.27)];
    [p addLineToPoint:CGPointMake(x-r,y)]; [p addLineToPoint:CGPointMake(x-r*.27,y-r*.27)];
    [p closePath]; PSVideoPaint(p,color,nil,0);
}
static inline void PSVideoSnowflake(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, CGFloat angle, UIColor *color, CGFloat width) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y); CGContextRotateCTM(c,angle);
    UIBezierPath *p=[UIBezierPath bezierPath];
    for (NSInteger i=0;i<6;i++) {
        CGFloat a=i*M_PI/3, cs=cos(a), sn=sin(a);
        [p moveToPoint:CGPointZero]; [p addLineToPoint:CGPointMake(cs*r,sn*r)];
        for (NSInteger side=-1;side<=1;side+=2) {
            CGFloat t=a+side*.64;
            [p moveToPoint:CGPointMake(cs*r*.57,sn*r*.57)];
            [p addLineToPoint:CGPointMake(cs*r*.57+cos(t)*r*.29,sn*r*.57+sin(t)*r*.29)];
        }
    }
    PSVideoPaint(p,nil,color,width); CGContextRestoreGState(c);
}
static inline void PSVideoGlassThumb(CGContextRef c, NSUInteger top, NSUInteger bottom, NSUInteger accent) {
    CGRect r=CGRectMake(1,1,25,25);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:r] addClip];
    PSVideoGradient(c,r,@[PSVideoColor(top,1),PSVideoColor(bottom,1)],YES);
    PSVideoGlow(c,CGPointMake(7.5,6.5),15,PSVideoColor(0xFFFFFF,.68));
    PSVideoGlow(c,CGPointMake(19,23),13,PSVideoColor(bottom,.55));
    PSVideoGlow(c,CGPointMake(9,19),8,PSVideoColor(accent,.20));
    CGContextRestoreGState(c);
    PSVideoOval(r,nil,PSVideoColor(0xFFFFFF,.65),.65);
    PSVideoOval(CGRectMake(2.4,2.4,22.2,22.2),nil,PSVideoColor(accent,.28),.55);
    // Asymmetric arcs belong to the thumb; they remain legible during rotation.
    PSVideoArc(CGPointMake(13.5,13.5),10.7,3.45,5.22,PSVideoColor(0xFFFFFF,.93),.95);
    PSVideoArc(CGPointMake(13.5,13.5),8.8,.10,1.38,PSVideoColor(accent,.92),.8);
    PSVideoArc(CGPointMake(13.5,13.5),11.9,.47,1.61,PSVideoColor(0xFFFFFF,.26),.5);
    PSVideoOval(CGRectMake(6.4,4.8,3,1.4),PSVideoColor(0xFFFFFF,.7),nil,0);
}

#import "PSTheme20.h"

// Theme 09 wide-art contract (64 x 31; thumb 27 x 27; centers 15.5 / 48.5).
// Shared vector API, ALL track paths in absolute 64 x 31 coordinates:
// PSVideoWideArmorMaskPath(on), PSVideoWideArmorEyesPath(on),
// PSVideoWideArmorFacePath(on), PSVideoWideArmorRibsPath(),
// PSVideoWideArmorEnergyPath(on). No scaling of the old 51-point drawing.
// Neutral PSVideoWideArmorBaseImage(on): opaque capsule + broad background
// bands ONLY. No mask, eyes, ribs or energy paths; safe under moving vectors.
// Full PSVideoThemeImage still returns complete, deterministic static artwork.

static inline UIBezierPath *PSVideoWideArmorMaskPath(BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    // ON: tall crown and broad cheek plates. OFF: smaller flame-edged mask.
    const CGPoint purple[]={{10.6,8.5},{12,6.5},{10.7,1.8},{15.4,5.9},
        {17.5,1.9},{19.4,6.1},{22.5,1.1},{23.5,6.3},{28.2,2.9},
        {26.5,9},{29.4,11.2},{26.7,15},{25.4,19.7},{22,19},
        {19.6,21.9},{16.6,19.4},{12.7,19.2},{11.9,15.3},{9.1,12.8}};
    const CGPoint crimson[]={{29,13.3},{31.7,12.5},{30.9,7.1},{34.6,10.1},
        {35.1,5.9},{38.3,8.8},{41,5.7},{41.1,11.1},{45.6,8.8},
        {44.3,13},{47.3,12.2},{45.7,16.4},{44.4,18.2},{45.1,20.4},
        {41.7,20.5},{39.6,23.4},{37.1,21.9},{34.8,22.4},{33.6,19},
        {30.7,17.9},{32.3,15.9}};
    const CGPoint *points=on?purple:crimson;
    NSUInteger count=on?sizeof(purple)/sizeof(purple[0]):sizeof(crimson)/sizeof(crimson[0]);
    [p moveToPoint:points[0]];
    for (NSUInteger i=1;i<count;i++) [p addLineToPoint:points[i]];
    [p closePath]; return p;
}
static inline UIBezierPath *PSVideoWideArmorEyesPath(BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    if (on) {
        [p moveToPoint:CGPointMake(12.3,11.9)]; [p addLineToPoint:CGPointMake(17.8,13.8)];
        [p addLineToPoint:CGPointMake(17.1,15.4)]; [p addLineToPoint:CGPointMake(13.2,14.4)]; [p closePath];
        [p moveToPoint:CGPointMake(20.9,13.8)]; [p addLineToPoint:CGPointMake(25.7,11.8)];
        [p addLineToPoint:CGPointMake(24.8,14.6)]; [p addLineToPoint:CGPointMake(21.6,15.6)]; [p closePath];
    } else {
        [p moveToPoint:CGPointMake(33,13.1)]; [p addLineToPoint:CGPointMake(36.9,14.9)];
        [p addLineToPoint:CGPointMake(36.5,17.3)]; [p addLineToPoint:CGPointMake(34.1,16.2)]; [p closePath];
        [p moveToPoint:CGPointMake(39.8,14.7)]; [p addLineToPoint:CGPointMake(43.8,13)];
        [p addLineToPoint:CGPointMake(42.5,16.2)]; [p addLineToPoint:CGPointMake(40.1,17.3)]; [p closePath];
    }
    return p;
}
static inline UIBezierPath *PSVideoWideArmorFacePath(BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    if (on) {
        [p moveToPoint:CGPointMake(19.2,13.7)]; [p addLineToPoint:CGPointMake(18.2,17)];
        [p addLineToPoint:CGPointMake(20.6,17.3)]; [p addLineToPoint:CGPointMake(20.1,15.2)];
        [p moveToPoint:CGPointMake(14.7,17)]; [p addLineToPoint:CGPointMake(17.2,18.1)];
        [p addLineToPoint:CGPointMake(19.7,18.6)]; [p addLineToPoint:CGPointMake(23.2,17.4)];
        [p moveToPoint:CGPointMake(16.8,20.3)]; [p addLineToPoint:CGPointMake(19.6,22.9)];
        [p addLineToPoint:CGPointMake(22.3,20.5)];
    } else {
        [p moveToPoint:CGPointMake(36,9.5)];
        [p addQuadCurveToPoint:CGPointMake(38.2,12.4) controlPoint:CGPointMake(38.5,10.5)];
        [p addQuadCurveToPoint:CGPointMake(39.5,9.1) controlPoint:CGPointMake(40.3,11.6)];
        [p moveToPoint:CGPointMake(38.2,16.9)]; [p addLineToPoint:CGPointMake(37.3,19.2)];
        [p addLineToPoint:CGPointMake(39.3,20.3)]; [p addLineToPoint:CGPointMake(40.5,18.5)];
        [p moveToPoint:CGPointMake(33.6,18.2)]; [p addLineToPoint:CGPointMake(35.7,19.3)];
        [p moveToPoint:CGPointMake(41.8,18.9)]; [p addLineToPoint:CGPointMake(43.8,17.6)];
    }
    return p;
}
static inline UIBezierPath *PSVideoWideArmorRibsPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    // Shoulder plates and a three-rib cage, continuing below the capsule clip.
    [p moveToPoint:CGPointMake(14.7,21.2)];
    [p addCurveToPoint:CGPointMake(5.8,20.5) controlPoint1:CGPointMake(10.1,19.8) controlPoint2:CGPointMake(7.3,18.1)];
    [p addLineToPoint:CGPointMake(4.5,23.6)]; [p addLineToPoint:CGPointMake(11.6,27.2)];
    [p addLineToPoint:CGPointMake(15.3,24.7)];
    [p moveToPoint:CGPointMake(23.9,21.1)];
    [p addCurveToPoint:CGPointMake(34.8,21.8) controlPoint1:CGPointMake(29.4,19.2) controlPoint2:CGPointMake(32.6,19.7)];
    [p addLineToPoint:CGPointMake(31.2,26.6)]; [p addLineToPoint:CGPointMake(25.6,24.5)];
    for (NSUInteger i=0;i<3;i++) {
        CGFloat y=25.2+i*1.85;
        [p moveToPoint:CGPointMake(12.3,y+1)];
        [p addCurveToPoint:CGPointMake(28.6,y+.9) controlPoint1:CGPointMake(17.1,y-1.6) controlPoint2:CGPointMake(23.6,y-1.4)];
    }
    [p moveToPoint:CGPointMake(16,23.2)]; [p addLineToPoint:CGPointMake(15.6,31.3)];
    [p moveToPoint:CGPointMake(24.7,23)]; [p addLineToPoint:CGPointMake(25.2,31.3)];
    [p moveToPoint:CGPointMake(19.9,24.4)]; [p addLineToPoint:CGPointMake(20.1,31.4)];
    return p;
}
static inline UIBezierPath *PSVideoWideArmorEnergyPath(BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    if (on) {
        // Disjoint descending rain/filaments, not dots or generic sparkle stars.
        const CGFloat x[]={4.8,7.9,10.1,14.4,23.9,29.6,32.8,36.1,41.5,57.3};
        const CGFloat y[]={13.1,5.7,18.2,-1.4,23.8,1.8,13.8,23.1,1.2,20.4};
        for (NSUInteger i=0;i<10;i++) {
            CGFloat bend=i%2?-.8:.65, length=4+(i%3)*2.1;
            [p moveToPoint:CGPointMake(x[i],y[i])];
            [p addCurveToPoint:CGPointMake(x[i]+bend,y[i]+length)
                controlPoint1:CGPointMake(x[i]-.6,y[i]+length*.38)
                controlPoint2:CGPointMake(x[i]+1,y[i]+length*.66)];
        }
        [p moveToPoint:CGPointMake(7.2,16.5)]; [p addLineToPoint:CGPointMake(8.1,19.9)];
        [p addLineToPoint:CGPointMake(6.6,22.1)]; [p addLineToPoint:CGPointMake(8.7,25.6)];
        [p moveToPoint:CGPointMake(30.7,6.8)]; [p addLineToPoint:CGPointMake(31.2,9.4)];
    } else {
        // Two upper ribbons turn past the mask; the lower one curls under it.
        [p moveToPoint:CGPointMake(27.5,14)];
        [p addCurveToPoint:CGPointMake(46,12.3) controlPoint1:CGPointMake(34,16.1) controlPoint2:CGPointMake(39.2,10.1)];
        [p addCurveToPoint:CGPointMake(65.5,10.7) controlPoint1:CGPointMake(55,8.6) controlPoint2:CGPointMake(57.7,18.2)];
        [p moveToPoint:CGPointMake(28.8,16.8)];
        [p addCurveToPoint:CGPointMake(46.6,15.3) controlPoint1:CGPointMake(35.1,19.3) controlPoint2:CGPointMake(39.8,13)];
        [p addCurveToPoint:CGPointMake(65.5,13.7) controlPoint1:CGPointMake(55.4,12.1) controlPoint2:CGPointMake(59,21.5)];
        [p moveToPoint:CGPointMake(21.6,22.6)];
        [p addCurveToPoint:CGPointMake(41.7,25.4) controlPoint1:CGPointMake(28.9,27.9) controlPoint2:CGPointMake(34,29.7)];
    }
    return p;
}

// Background-only drawing. A solid-alpha gradient covers the entire capsule;
// the two broad bands are atmospheric ground, never foreground energy paths.
static inline void PSVideoWideArmorBase(CGContextRef c, BOOL on) {
    const CGRect r=CGRectMake(0,0,64,31);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:15.5] addClip];
    PSVideoGradient(c,r,PSVideoThemePalette(@"v_susanoonight",on),YES);
    UIBezierPath *band=[UIBezierPath bezierPath];
    if (on) {
        [band moveToPoint:CGPointMake(-3,22)];
        [band addCurveToPoint:CGPointMake(67,24) controlPoint1:CGPointMake(17,14) controlPoint2:CGPointMake(39,34)];
        [band addLineToPoint:CGPointMake(67,33)]; [band addLineToPoint:CGPointMake(-3,33)]; [band closePath];
        PSVideoPaint(band,PSVideoColor(0x753F91,.18),nil,0);
        UIBezierPath *shade=[UIBezierPath bezierPath];
        [shade moveToPoint:CGPointMake(-3,1)];
        [shade addCurveToPoint:CGPointMake(67,7) controlPoint1:CGPointMake(17,8) controlPoint2:CGPointMake(40,-4)];
        [shade addLineToPoint:CGPointMake(67,-2)]; [shade addLineToPoint:CGPointMake(-3,-2)]; [shade closePath];
        PSVideoPaint(shade,PSVideoColor(0x12091F,.24),nil,0);
    } else {
        [band moveToPoint:CGPointMake(-3,21)];
        [band addCurveToPoint:CGPointMake(68,21) controlPoint1:CGPointMake(20,9) controlPoint2:CGPointMake(43,31)];
        [band addCurveToPoint:CGPointMake(37,26) controlPoint1:CGPointMake(55,27) controlPoint2:CGPointMake(46,20)];
        [band addCurveToPoint:CGPointMake(-3,28) controlPoint1:CGPointMake(18,34) controlPoint2:CGPointMake(12,20)];
        [band closePath]; PSVideoPaint(band,PSVideoColor(0x542333,.50),nil,0);
        UIBezierPath *rose=[UIBezierPath bezierPath];
        [rose moveToPoint:CGPointMake(18,25)];
        [rose addCurveToPoint:CGPointMake(45,23) controlPoint1:CGPointMake(29,17) controlPoint2:CGPointMake(36,28)];
        [rose addCurveToPoint:CGPointMake(66,27) controlPoint1:CGPointMake(54,20) controlPoint2:CGPointMake(57,29)];
        [rose addLineToPoint:CGPointMake(66,32)];
        [rose addCurveToPoint:CGPointMake(39,28) controlPoint1:CGPointMake(53,36) controlPoint2:CGPointMake(49,25)];
        [rose addCurveToPoint:CGPointMake(18,25) controlPoint1:CGPointMake(29,31) controlPoint2:CGPointMake(25,23)];
        [rose closePath]; PSVideoPaint(rose,PSVideoColor(0xD99BA7,.61),nil,0);
    }
    UIBezierPath *rim=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r,.4,.4) cornerRadius:15.1];
    PSVideoPaint(rim,nil,PSVideoColor(on?0x9B66BF:0xD998A9,.55),.65);
    CGContextRestoreGState(c);
}
// Complete static foreground styling, also the reference for runtime layers:
// mask fill 20112F/250F19, outline 9E7BB9/CF8490 (.9), width .55;
// eyes D7A4EF/F5E581; face B795CB/CA8790 (.9), width .48;
// ribs B18ADA (.83), width .58; energy B385D4 (.42), width .38 ON;
// OFF energy dark 78253E (.95), width 2.2 + ECA9AC (.95), width .95.
static inline void PSVideoWideArmorTrack(CGContextRef c, BOOL on) {
    PSVideoWideArmorBase(c,on);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,64,31) cornerRadius:15.5] addClip];
    UIBezierPath *energy=PSVideoWideArmorEnergyPath(on);
    if (on) PSVideoPaint(energy,nil,PSVideoColor(0xB385D4,.42),.38);
    else {
        PSVideoPaint(energy,nil,PSVideoColor(0x78253E,.95),2.2);
        PSVideoPaint(energy,nil,PSVideoColor(0xECA9AC,.95),.95);
    }
    if (on) PSVideoPaint(PSVideoWideArmorRibsPath(),nil,PSVideoColor(0xB18ADA,.83),.58);
    PSVideoPaint(PSVideoWideArmorMaskPath(on),PSVideoColor(on?0x20112F:0x250F19,1),
                 PSVideoColor(on?0x9E7BB9:0xCF8490,.9),.55);
    PSVideoPaint(PSVideoWideArmorFacePath(on),nil,PSVideoColor(on?0xB795CB:0xCA8790,.9),.48);
    PSVideoPaint(PSVideoWideArmorEyesPath(on),PSVideoColor(on?0xD7A4EF:0xF5E581,1),nil,0);
    CGContextRestoreGState(c);
}
// A single original rounded petal in thumb-centered coordinates, repeated six
// times. Unlike an ellipse it narrows into the dark six-lobed central rosette.
static inline UIBezierPath *PSVideoWideArmorPetalPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0,-2.7)];
    [p addCurveToPoint:CGPointMake(-3.1,-9.5) controlPoint1:CGPointMake(-3.8,-4.4) controlPoint2:CGPointMake(-4.5,-7.5)];
    [p addCurveToPoint:CGPointMake(3.1,-9.5) controlPoint1:CGPointMake(-1.6,-11.7) controlPoint2:CGPointMake(1.8,-11.7)];
    [p addCurveToPoint:CGPointMake(0,-2.7) controlPoint1:CGPointMake(4.5,-7.3) controlPoint2:CGPointMake(3.5,-4.1)];
    [p closePath]; return p;
}
static inline void PSVideoWideArmorThumb(CGContextRef c, BOOL on) {
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0,0,27,27)] addClip];
    PSVideoGradient(c,CGRectMake(0,0,27,27),
        @[PSVideoColor(on?0x200D2B:0x260C19,1),PSVideoColor(0x0C0912,1)],YES);
    PSVideoOval(CGRectMake(.7,.7,25.6,25.6),nil,PSVideoColor(on?0xAC228D:0xAD173D,1),1.1);
    PSVideoOval(CGRectMake(1.7,1.7,23.6,23.6),nil,PSVideoColor(on?0xE12ABC:0xEF2D58,.58),.45);
    CGContextTranslateCTM(c,13.5,13.5);
    if (on) {
        for (NSUInteger i=0;i<6;i++) {
            CGContextSaveGState(c); CGContextRotateCTM(c,i*M_PI/3+.12);
            PSVideoPaint(PSVideoWideArmorPetalPath(),PSVideoColor(0xD20CB4,1),PSVideoColor(0xEE32CE,.6),.38);
            UIBezierPath *vein=[UIBezierPath bezierPath];
            [vein moveToPoint:CGPointMake(-1.5,-7.7)];
            [vein addQuadCurveToPoint:CGPointMake(0,-3.7) controlPoint:CGPointMake(.5,-6.9)];
            [vein addQuadCurveToPoint:CGPointMake(1.6,-7.6) controlPoint:CGPointMake(1.2,-5.3)];
            PSVideoPaint(vein,nil,PSVideoColor(0x7C117D,.7),.52);
            CGContextRestoreGState(c);
        }
        UIBezierPath *rosette=[UIBezierPath bezierPath];
        for (NSUInteger i=0;i<12;i++) {
            CGFloat a=i*M_PI/6-M_PI_2+.12, r=i%2?3.2:4.3;
            CGPoint v=CGPointMake(cos(a)*r,sin(a)*r);
            if (i==0) [rosette moveToPoint:v]; else [rosette addLineToPoint:v];
        }
        [rosette closePath]; PSVideoPaint(rosette,PSVideoColor(0x4A0D50,1),PSVideoColor(0x991187,.9),.4);
        PSVideoOval(CGRectMake(-2.35,-2.35,4.7,4.7),PSVideoColor(0xE72ACB,1),nil,0);
        PSVideoOval(CGRectMake(-1.1,-1.1,2.2,2.2),PSVideoColor(0x210C2C,1),nil,0);
    } else {
        // Three curved crimson blades surround TWO fine interlocking triangles;
        // this is the reference's star-line eye, not a generic filled sparkle.
        for (NSUInteger i=0;i<3;i++) {
            CGContextSaveGState(c); CGContextRotateCTM(c,i*M_PI*2/3+.18);
            UIBezierPath *blade=[UIBezierPath bezierPath];
            [blade moveToPoint:CGPointMake(-.8,-11.6)];
            [blade addCurveToPoint:CGPointMake(10,6.6) controlPoint1:CGPointMake(8,-9.1) controlPoint2:CGPointMake(9.1,1.5)];
            [blade addQuadCurveToPoint:CGPointMake(6.3,2.3) controlPoint:CGPointMake(7.1,4.9)];
            [blade addCurveToPoint:CGPointMake(-.8,-11.6) controlPoint1:CGPointMake(7.1,-3.4) controlPoint2:CGPointMake(5,-8.9)];
            [blade closePath]; PSVideoPaint(blade,PSVideoColor(0xD5224C,1),PSVideoColor(0xF34467,.7),.35);
            CGContextRestoreGState(c);
        }
        for (NSUInteger t=0;t<2;t++) {
            UIBezierPath *triangle=[UIBezierPath bezierPath];
            for (NSUInteger i=0;i<3;i++) {
                CGFloat a=i*M_PI*2/3-M_PI_2+.18+t*M_PI, r=t?8.5:10.5;
                CGPoint v=CGPointMake(cos(a)*r,sin(a)*r);
                if (i==0) [triangle moveToPoint:v]; else [triangle addLineToPoint:v];
            }
            [triangle closePath]; PSVideoPaint(triangle,nil,PSVideoColor(t?0xEAB2BF:0xFF5A7E,.95),t?.45:.72);
        }
        for (NSUInteger i=0;i<3;i++) {
            CGFloat a=i*M_PI*2/3+M_PI_2+.18;
            PSVideoOval(CGRectMake(cos(a)*7.6-.58,sin(a)*7.6-.58,1.16,1.16),
                PSVideoColor(0x26101E,1),PSVideoColor(0xE5A8BA,.9),.3);
        }
        PSVideoOval(CGRectMake(-2.2,-2.2,4.4,4.4),PSVideoColor(0xD32C57,1),PSVideoColor(0xF4597C,.7),.4);
        PSVideoOval(CGRectMake(-1,-1,2,2),PSVideoColor(0x160B19,1),nil,0);
    }
    CGContextRestoreGState(c);
    PSVideoArc(CGPointMake(13.5,13.5),12.5,3.7,5.1,PSVideoColor(on?0xE658CB:0xFF7894,.75),.6);
    PSVideoArc(CGPointMake(13.5,13.5),12.1,.35,1.52,PSVideoColor(on?0xAE389C:0xC64766,.72),.65);
}
// Same bounded 2x renderer for the neutral image and the complete static image.
// Full track: CGImage 128 x 62; thumb: 54 x 54. Transparent OUTSIDE capsule.
static inline UIImage *PSVideoWideArmorImage(BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(64,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext; CGContextSaveGState(c);
        CGContextSetShouldAntialias(c,YES);
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,size} cornerRadius:size.height/2] addClip];
        if (thumb) PSVideoWideArmorThumb(c,on);
        else if (neutral) PSVideoWideArmorBase(c,on);
        else PSVideoWideArmorTrack(c,on);
        CGContextRestoreGState(c);
    }];
}
static inline UIImage *PSVideoWideArmorBaseImage(BOOL on) {
    return PSVideoWideArmorImage(on,NO,YES);
}

// Theme 17 flow-art contract: 51 x 31 track, 27 x 27 thumb image.
// Index 0/1/2 = top/middle/bottom; ON left, OFF mirrored across x=25.5.
// Settled paths anchor beside the halo; runtime slides the WHOLE lines inward
// from the capsule edge, top then middle then bottom, with a small overshoot.
// Shared static/runtime style: round caps, width 2.6, white alpha .34/.64/.96.
static inline UIBezierPath *PSVideoFlowLinePath(NSUInteger index, BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    p.lineWidth=2.6; p.lineCapStyle=kCGLineCapRound; p.lineJoinStyle=kCGLineJoinRound;
    if (index>=3) return p;
    CGFloat y=10.5+index*5.0, length=8.0+index*4.0;
    CGFloat start=24.5, end=start-length;
    [p moveToPoint:CGPointMake(on?start:51.0-start,y)];
    [p addLineToPoint:CGPointMake(on?end:51.0-end,y)];
    return p;
}
// Opaque interior, transparent outside the capsule; no trails, thumb or halo.
static inline void PSVideoFlowBase(CGContextRef c, BOOL on) {
    CGRect bounds=CGRectMake(0,0,51,31);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:15.5] addClip];
    PSVideoGradient(c,bounds,PSVideoThemePalette(@"v_mintflow",on),NO);
    CGContextRestoreGState(c);
}
static inline void PSVideoFlowTrack(CGContextRef c, BOOL on) {
    PSVideoFlowBase(c,on);
    for (NSUInteger i=0;i<3;i++) {
        CGFloat alpha=i==0?.34:(i==1?.64:.96);
        PSVideoPaint(PSVideoFlowLinePath(i,on),nil,PSVideoColor(0xFFFFFF,alpha),2.6);
    }
}
static inline void PSVideoFlowThumb(CGContextRef c, BOOL on) {
    // Matte 25-point pale halo and a smaller 16-point white core, measured
    // against the reference's 31-point track. No glass, shadow or shimmer.
    PSVideoOval(CGRectMake(1,1,25,25),PSVideoColor(on?0xC3D8C8:0xA5A1A5,1),nil,0);
    PSVideoOval(CGRectMake(5.5,5.5,16,16),PSVideoColor(0xFFFFFF,1),nil,0);
}
static inline UIImage *PSVideoFlowImage(BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext; CGContextSaveGState(c);
        CGContextSetShouldAntialias(c,YES);
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,size} cornerRadius:size.height/2] addClip];
        if (thumb) PSVideoFlowThumb(c,on);
        else if (neutral) PSVideoFlowBase(c,on);
        else PSVideoFlowTrack(c,on);
        CGContextRestoreGState(c);
    }];
}
static inline UIImage *PSVideoFlowBaseImage(BOOL on) {
    return PSVideoFlowImage(on,NO,YES);
}

// Theme 18: a deterministic dark void-vortex track. The neutral base is only
// the capsule material; all neon arcs, red atmospheric glow, and zig-zag energy
// are separate paths so the runtime can animate them without double painting.
static inline UIBezierPath *PSVideoVoidVortexOutlinePath(void) {
    return [UIBezierPath bezierPathWithRoundedRect:CGRectMake(.65,.65,49.7,29.7) cornerRadius:14.85];
}
static inline UIBezierPath *PSVideoVoidVortexArcPath(NSUInteger index, BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    if (index>=3) return p;
    CGPoint center=CGPointMake(25.5,15.5);
    CGFloat radius=13.4-index*2.15;
    CGFloat start=(on ? -.92 : 2.22)+index*.31;
    CGFloat span=1.12+(index==1?.24:0);
    [p addArcWithCenter:center radius:radius startAngle:start endAngle:start+span clockwise:YES];
    return p;
}
static inline UIBezierPath *PSVideoVoidVortexEnergyPath(BOOL on) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    // ON exits from the right side of the thumb; OFF mirrors the same
    // deterministic zig-zag toward the left. Both are clipped by the capsule.
    const CGPoint onPts[]={{39.0,15.5},{41.8,12.2},{44.0,16.2},{46.7,11.6},{49.2,14.2},{53.0,12.7}};
    const CGPoint offPts[]={{12.0,15.5},{9.2,18.8},{7.0,14.8},{4.3,19.4},{1.8,16.8},{-2.0,18.3}};
    const CGPoint *pts=on?onPts:offPts;
    [p moveToPoint:pts[0]];
    for (NSUInteger i=1;i<6;i++) [p addLineToPoint:pts[i]];
    return p;
}
static inline UIBezierPath *PSVideoVoidVortexGlowPath(BOOL on) {
    CGFloat x=on?38.0:13.0;
    return [UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-5.2,10.3,10.4,10.4)];
}
static inline void PSVideoVoidVortexBase(CGContextRef c, BOOL on) {
    CGRect bounds=CGRectMake(0,0,51,31);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:15.5] addClip];
    PSVideoGradient(c,bounds,PSVideoThemePalette(@"v_voidvortex",on),YES);
    // Low-contrast inner atmospheric band keeps OFF visibly distinct without
    // becoming a second foreground energy drawing.
    UIBezierPath *band=[UIBezierPath bezierPath];
    [band moveToPoint:CGPointMake(-4,23)];
    [band addCurveToPoint:CGPointMake(55,20) controlPoint1:CGPointMake(12,13) controlPoint2:CGPointMake(37,30)];
    [band addLineToPoint:CGPointMake(55,34)]; [band addLineToPoint:CGPointMake(-4,34)]; [band closePath];
    PSVideoPaint(band,PSVideoColor(on?0x3A1258:0x160C29,.24),nil,0);
    CGContextRestoreGState(c);
}
static inline void PSVideoVoidVortexTrack(CGContextRef c, BOOL on, BOOL neutral) {
    PSVideoVoidVortexBase(c,on); if (neutral) return;
    CGFloat x=on?38.0:13.0;
    PSVideoGlow(c,CGPointMake(x,15.5),10.5,PSVideoColor(on?0xF02C55:0xB51C49,.22));
    UIColor *violet=PSVideoColor(on?0xC16BFF:0x8C45D2,.9);
    UIColor *bright=PSVideoColor(on?0xF1B4FF:0xBE76FF,.85);
    for (NSUInteger i=0;i<3;i++)
        PSVideoPaint(PSVideoVoidVortexArcPath(i,on),nil,i==1?bright:violet,1.0-i*.12);
    PSVideoPaint(PSVideoVoidVortexOutlinePath(),nil,PSVideoColor(on?0xA84BFF:0x7133B9,.72),.75);
    PSVideoPaint(PSVideoVoidVortexEnergyPath(on),nil,PSVideoColor(on?0xC47AFF:0x9E50E7,.95),1.2);
}
static inline void PSVideoVoidVortexThumb(CGContextRef c, BOOL on) {
    CGRect r=CGRectMake(1,1,25,25);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:r] addClip];
    PSVideoGradient(c,r,@[PSVideoColor(on?0x120918:0x090611,1),PSVideoColor(on?0x2A103B:0x180C28,1)],YES);
    PSVideoGlow(c,CGPointMake(13.5,13.5),7.1,PSVideoColor(on?0xE7254F:0xC31D46,.74));
    // Four unequal arcs form the black vortex disc; no bitmap or frame data.
    UIColor *ink=PSVideoColor(0x050308,.98), *violet=PSVideoColor(on?0x9C4CE2:0x7137B2,.88);
    PSVideoArc(CGPointMake(13.5,13.5),10.5,.10,1.72,ink,2.0);
    PSVideoArc(CGPointMake(13.5,13.5),8.6,1.84,3.42,violet,1.25);
    PSVideoArc(CGPointMake(13.5,13.5),6.5,3.55,5.10,ink,1.65);
    PSVideoArc(CGPointMake(13.5,13.5),4.7,5.18,6.53,PSVideoColor(on?0xC86AFF:0x8C43CB,.82),1.0);
    CGContextRestoreGState(c);
    PSVideoOval(r,nil,PSVideoColor(on?0xB85AFF:0x7734A5,.92),.72);
    PSVideoOval(CGRectMake(7.3,7.3,12.4,12.4),nil,PSVideoColor(on?0xFF3C5D:0xD72750,.76),.8);
    PSVideoOval(CGRectMake(10.1,10.1,6.8,6.8),PSVideoColor(on?0x7D112D:0x4C102A,1),PSVideoColor(0xF54762,.88),.55);
    PSVideoOval(CGRectMake(12.0,12.0,3.0,3.0),PSVideoColor(0x17040D,1),nil,0);
}
static inline UIImage *PSVideoVoidVortexImage(BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext; CGContextSaveGState(c); CGContextSetShouldAntialias(c,YES);
        CGRect bounds=(CGRect){CGPointZero,size};
        [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:size.height/2] addClip];
        if (thumb) PSVideoVoidVortexThumb(c,on);
        else PSVideoVoidVortexTrack(c,on,neutral);
        CGContextRestoreGState(c);
    }];
}
static inline UIImage *PSVideoVoidVortexBaseImage(BOOL on) {
    return PSVideoVoidVortexImage(on,NO,YES);
}

static inline void PSVideoSpectralTrack(CGContextRef c, BOOL on) {
    UIColor *line=PSVideoColor(on?0xDCA2FF:0xFF805E,.80);
    PSVideoGlow(c,CGPointMake(on?14:38,17),24,PSVideoColor(on?0xB144FF:0xFF3624,.45));
    for (NSInteger i=0;i<9;i++) {
        CGFloat x=2+i*6;
        UIBezierPath *p=[UIBezierPath bezierPath];
        if (on) {
            [p moveToPoint:CGPointMake(x-1,-2)];
            [p addCurveToPoint:CGPointMake(x+2,33) controlPoint1:CGPointMake(x+8,9) controlPoint2:CGPointMake(x-7,23)];
        } else {
            [p moveToPoint:CGPointMake(-3,x*.63)];
            [p addCurveToPoint:CGPointMake(55,x*.63-5) controlPoint1:CGPointMake(17,x*.63+5) controlPoint2:CGPointMake(35,x*.63-12)];
        }
        PSVideoPaint(p,nil,[line colorWithAlphaComponent:on?.23:.32],i%3==0?.7:.35);
    }
    CGContextSaveGState(c); CGContextTranslateCTM(c,on?14.5:37,15.5);
    UIBezierPath *mask=[UIBezierPath bezierPath];
    if (on) {
        const CGPoint pts[]={{-11,-3},{-8,-7},{-9,-12},{-3,-9},{1,-13},{4,-7},{9,-10},{7,-3},{11,0},{7,4},{3,5},{0,9},{-4,6},{-9,5},{-7,1}};
        [mask moveToPoint:pts[0]]; for (NSInteger i=1;i<15;i++) [mask addLineToPoint:pts[i]];
    } else {
        [mask moveToPoint:CGPointMake(-10,-3)];
        [mask addCurveToPoint:CGPointMake(-7,-11) controlPoint1:CGPointMake(-6,-5) controlPoint2:CGPointMake(-5,-8)];
        [mask addLineToPoint:CGPointMake(-2,-7)]; [mask addLineToPoint:CGPointMake(2,-12)];
        [mask addLineToPoint:CGPointMake(4,-6)]; [mask addLineToPoint:CGPointMake(10,-10)];
        [mask addCurveToPoint:CGPointMake(8,1) controlPoint1:CGPointMake(7,-5) controlPoint2:CGPointMake(13,-2)];
        [mask addLineToPoint:CGPointMake(5,6)]; [mask addLineToPoint:CGPointMake(1,4)];
        [mask addLineToPoint:CGPointMake(-2,8)]; [mask addLineToPoint:CGPointMake(-5,3)];
        [mask addLineToPoint:CGPointMake(-10,4)]; [mask addLineToPoint:CGPointMake(-7,0)];
    }
    [mask closePath]; PSVideoPaint(mask,PSVideoColor(on?0x170D2E:0x360B12,.85),line,.65);
    for (NSInteger side=-1;side<=1;side+=2) {
        UIBezierPath *eye=[UIBezierPath bezierPath];
        [eye moveToPoint:CGPointMake(side*1.7,-1.7)]; [eye addLineToPoint:CGPointMake(side*7,-3.2)];
        [eye addLineToPoint:CGPointMake(side*5.7,.1)]; [eye addLineToPoint:CGPointMake(side*2.3,.5)];
        [eye closePath]; PSVideoPaint(eye,PSVideoColor(on?0xE9ACFF:0xFFE4AD,1),nil,0);
        UIBezierPath *cheek=[UIBezierPath bezierPath];
        [cheek moveToPoint:CGPointMake(side*2,3)]; [cheek addLineToPoint:CGPointMake(side*4,4)];
        [cheek addLineToPoint:CGPointMake(side*8,2)]; PSVideoPaint(cheek,nil,line,.5);
    }
    UIBezierPath *ridge=[UIBezierPath bezierPath];
    [ridge moveToPoint:CGPointMake(0,-1.5)]; [ridge addLineToPoint:CGPointMake(-1,1.8)];
    [ridge addLineToPoint:CGPointMake(1.5,1.8)];
    [ridge moveToPoint:CGPointMake(-2,5)]; [ridge addLineToPoint:CGPointMake(0,5.8)];
    [ridge addLineToPoint:CGPointMake(2.5,4.8)]; PSVideoPaint(ridge,nil,line,.5);
    if (on) {
        for (NSInteger i=0;i<3;i++) {
            UIBezierPath *armor=[UIBezierPath bezierPath];
            [armor moveToPoint:CGPointMake(-13+i,9+i*2)];
            [armor addQuadCurveToPoint:CGPointMake(13-i,10+i*2) controlPoint:CGPointMake(0,3+i*2)];
            PSVideoPaint(armor,nil,[line colorWithAlphaComponent:.6-i*.12],.7);
        }
    } else {
        for (NSInteger i=0;i<3;i++) {
            UIBezierPath *stream=[UIBezierPath bezierPath];
            [stream moveToPoint:CGPointMake(-17,8+i*2)];
            [stream addCurveToPoint:CGPointMake(14,3+i*3) controlPoint1:CGPointMake(-6,2-i) controlPoint2:CGPointMake(3,15+i)];
            PSVideoPaint(stream,nil,PSVideoColor(i==1?0xFFD184:0xFF5741,.68),.65);
        }
    }
    CGContextRestoreGState(c);
    for (NSInteger i=0;i<12;i++) {
        CGFloat x=3+(i*17)%46, y=2+(i*11)%27;
        PSVideoOval(CGRectMake(x,y,.5,.9),PSVideoColor(on?0xF2C4FF:0xFFDCA7,.52),nil,0);
    }
}
static inline void PSVideoSpectralThumb(CGContextRef c, BOOL on) {
    PSVideoOval(CGRectMake(.8,.8,25.4,25.4),PSVideoColor(0x160D20,1),PSVideoColor(on?0xD537CF:0xF5454E,.9),.7);
    PSVideoOval(CGRectMake(2,2,23,23),nil,PSVideoColor(on?0xFF57EA:0x9A2336,.7),.45);
    CGContextSaveGState(c); CGContextTranslateCTM(c,13.5,13.5);
    if (on) {
        for (NSInteger i=0;i<6;i++) {
            CGContextSaveGState(c); CGContextRotateCTM(c,i*M_PI/3);
            PSVideoOval(CGRectMake(-3.4,-10.4,6.8,10.4),PSVideoColor(0xEE20CD,1),PSVideoColor(0xFF68E5,.55),.35);
            UIBezierPath *vein=[UIBezierPath bezierPath];
            [vein moveToPoint:CGPointMake(0,-8.2)]; [vein addLineToPoint:CGPointMake(1.2,-3)];
            PSVideoPaint(vein,nil,PSVideoColor(0x650E69,.85),.55); CGContextRestoreGState(c);
        }
        UIBezierPath *iris=[UIBezierPath bezierPath];
        for (NSInteger i=0;i<12;i++) {
            CGFloat a=i*M_PI/6-M_PI_2,r=i%2?3.1:6;
            CGPoint p=CGPointMake(cos(a)*r,sin(a)*r);
            if (i==0) [iris moveToPoint:p]; else [iris addLineToPoint:p];
        }
        [iris closePath]; PSVideoPaint(iris,PSVideoColor(0x5B075F,.55),PSVideoColor(0x38083F,1),.65);
    } else {
        UIBezierPath *star=[UIBezierPath bezierPath];
        for (NSInteger i=0;i<12;i++) {
            CGFloat a=i*M_PI/6-M_PI_2,r=i%2?4.8:10.1;
            CGPoint p=CGPointMake(cos(a)*r,sin(a)*r);
            if (i==0) [star moveToPoint:p]; else [star addLineToPoint:p];
        }
        [star closePath]; PSVideoPaint(star,PSVideoColor(0x941626,.4),PSVideoColor(0xFF3C50,1),.8);
        for (NSInteger i=0;i<3;i++) {
            CGContextSaveGState(c); CGContextRotateCTM(c,i*M_PI*2/3);
            UIBezierPath *blade=[UIBezierPath bezierPath];
            [blade moveToPoint:CGPointMake(-2.1,-3.5)]; [blade addLineToPoint:CGPointMake(0,-8.5)];
            [blade addLineToPoint:CGPointMake(2.1,-3.5)]; [blade closePath];
            PSVideoPaint(blade,PSVideoColor(0xF02B43,.9),nil,0); CGContextRestoreGState(c);
        }
    }
    PSVideoOval(CGRectMake(-3,-3,6,6),PSVideoColor(0x170C24,1),PSVideoColor(on?0xFF7BEA:0xFF5361,1),.6);
    PSVideoOval(CGRectMake(-.95,-.95,1.9,1.9),PSVideoColor(on?0xFD39DF:0xDF2035,1),nil,0);
    CGContextRestoreGState(c);
}

// A profile, not a traced silhouette: hooked raven / rounded white dove wings.
static inline void PSVideoBird(CGContextRef c, CGFloat x, CGFloat y, CGFloat scale, CGFloat angle, BOOL raven) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y); CGContextRotateCTM(c,angle); CGContextScaleCTM(c,scale,scale);
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(-6,1)]; [p addLineToPoint:CGPointMake(-2.7,-.8)];
    if (raven) {
        [p addLineToPoint:CGPointMake(-5,-5.5)]; [p addLineToPoint:CGPointMake(-1.9,-4.3)];
        [p addLineToPoint:CGPointMake(-2.4,-6.5)]; [p addLineToPoint:CGPointMake(1.8,-2.2)];
    } else {
        [p addCurveToPoint:CGPointMake(-1.5,-6) controlPoint1:CGPointMake(-4,-4.5) controlPoint2:CGPointMake(-5,-7)];
        [p addQuadCurveToPoint:CGPointMake(1.8,-2.2) controlPoint:CGPointMake(1,-5.7)];
    }
    [p addQuadCurveToPoint:CGPointMake(4.1,-2.8) controlPoint:CGPointMake(3.8,-4.5)];
    [p addLineToPoint:CGPointMake(6,-1.6)]; [p addLineToPoint:CGPointMake(4,-1.1)];
    [p addCurveToPoint:CGPointMake(-1.4,2.2) controlPoint1:CGPointMake(3,1.7) controlPoint2:CGPointMake(.5,2)];
    [p addLineToPoint:CGPointMake(-4,3.5)]; [p addLineToPoint:CGPointMake(-3.3,1.7)];
    [p closePath]; PSVideoPaint(p,PSVideoColor(raven?0x140C20:0xF3FAFF,1),PSVideoColor(raven?0xF2698C:0xC5D9FF,.65),.35);
    PSVideoOval(CGRectMake(3,-2.6,.45,.45),PSVideoColor(raven?0xFF7D98:0x8EADCF,1),nil,0);
    CGContextRestoreGState(c);
}
static inline void PSVideoBirdTrack(CGContextRef c, BOOL on) {
    PSVideoGlow(c,CGPointMake(on?16:36,17),24,PSVideoColor(on?0xFE286C:0x7C9CD7,.42));
    for (NSInteger i=0;i<10;i++) {
        CGFloat x=(i*13)%48+1,y=(i*7)%28+2;
        UIBezierPath *dash=[UIBezierPath bezierPath];
        [dash moveToPoint:CGPointMake(x,y)]; [dash addLineToPoint:CGPointMake(x+2.5,y-.5)];
        PSVideoPaint(dash,nil,PSVideoColor(on?0xFFB3C6:0xB2D8FF,.22),.45);
    }
    // Foreground flock is on the end exposed by the moving thumb.
    CGFloat offset=on?0:23;
    PSVideoBird(c,offset+9,10,.66,-.13,on);
    PSVideoBird(c,offset+19,20,.76,.1,on);
    PSVideoBird(c,offset+5,24,.43,-.25,on);
    PSVideoBird(c,offset+24,6,.43,.18,on);
    PSVideoBird(c,on?42:10,16,.42,-.14,on);
}
static inline void PSVideoBirdThumb(CGContextRef c, BOOL on) {
    CGRect disc=CGRectMake(1,1,25,25);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:disc] addClip];
    PSVideoGradient(c,disc,on?@[PSVideoColor(0xFF527A,1),PSVideoColor(0xCF1242,1)]:@[PSVideoColor(0xF8F7FF,1),PSVideoColor(0xBBCDEB,1)],YES);
    PSVideoGlow(c,CGPointMake(9,7),16,PSVideoColor(0xFFFFFF,on?.22:.75));
    CGContextRestoreGState(c);
    PSVideoOval(disc,nil,PSVideoColor(0xFFF0FF,.9),.65);
    PSVideoOval(CGRectMake(3,3,21,21),nil,PSVideoColor(on?0x5D1132:0xFFFFFF,on?.5:.8),.5);
    if (on) {
        PSVideoOval(CGRectMake(6.1,6.1,14.8,14.8),nil,PSVideoColor(0x400F29,.75),.55);
        CGContextSaveGState(c); CGContextTranslateCTM(c,13.5,13.5);
        for (NSInteger i=0;i<3;i++) {
            CGContextSaveGState(c); CGContextRotateCTM(c,i*2*M_PI/3+.2);
            UIBezierPath *comma=[UIBezierPath bezierPath];
            [comma moveToPoint:CGPointMake(1,-10)];
            [comma addCurveToPoint:CGPointMake(-2.7,-5) controlPoint1:CGPointMake(4,-8.7) controlPoint2:CGPointMake(2.2,-4.1)];
            [comma addCurveToPoint:CGPointMake(-.5,-8.1) controlPoint1:CGPointMake(-5,-5.3) controlPoint2:CGPointMake(-2.5,-9.4)];
            [comma addQuadCurveToPoint:CGPointMake(1,-10) controlPoint:CGPointMake(1.2,-8.1)];
            [comma closePath]; PSVideoPaint(comma,PSVideoColor(0x1D1026,1),nil,0); CGContextRestoreGState(c);
        }
        CGContextRestoreGState(c);
        PSVideoOval(CGRectMake(10.6,10.6,5.8,5.8),PSVideoColor(0x28112B,1),nil,0);
        PSVideoOval(CGRectMake(12,11.3,1.15,1.15),PSVideoColor(0xFFBACD,.9),nil,0);
    } else {
        UIBezierPath *rays=[UIBezierPath bezierPath];
        for (NSInteger i=0;i<24;i++) {
            CGFloat a=i*M_PI/12;
            [rays moveToPoint:CGPointMake(13.5+cos(a)*4.7,13.5+sin(a)*4.7)];
            [rays addLineToPoint:CGPointMake(13.5+cos(a)*(i%2?9:10.1),13.5+sin(a)*(i%2?9:10.1))];
        }
        PSVideoPaint(rays,nil,PSVideoColor(0xFFFFFF,1),.7);
        PSVideoOval(CGRectMake(8.4,8.4,10.2,10.2),PSVideoColor(0xF9FCFF,1),PSVideoColor(0x99B9D8,.8),.45);
        PSVideoOval(CGRectMake(11.2,11.2,4.6,4.6),PSVideoColor(0xDBEAFB,1),PSVideoColor(0xFFFFFF,1),.6);
        PSVideoStar(13.5,13.5,1.7,PSVideoColor(0xFFFFFF,1));
    }
}

static inline void PSVideoSunMoonTrack(CGContextRef c, BOOL on) {
    CGFloat x=on?11.8:39.2;
    PSVideoGlow(c,CGPointMake(x,15.5),16,PSVideoColor(on?0xEE99FF:0xB888FF,.3));
    PSVideoArc(CGPointMake(x,15.5),12.4,on?1.8:4.2,on?4.55:7.05,PSVideoColor(0xF6DAFF,.66),.6);
    if (on) {
        for (NSInteger i=0;i<8;i++) {
            CGFloat a=i*M_PI/4;
            UIBezierPath *ray=[UIBezierPath bezierPath];
            [ray moveToPoint:CGPointMake(x+cos(a)*5,15.5+sin(a)*5)];
            [ray addLineToPoint:CGPointMake(x+cos(a)*6.6,15.5+sin(a)*6.6)];
            PSVideoPaint(ray,nil,PSVideoColor(0xFFE5FF,.9),1.1);
        }
        PSVideoOval(CGRectMake(x-4.4,11.1,8.8,8.8),PSVideoColor(0xEBC5FF,1),nil,0);
        PSVideoOval(CGRectMake(x-2.8,12.7,5.6,5.6),PSVideoColor(0xFFF0FF,1),nil,0);
    } else {
        UIBezierPath *moon=[UIBezierPath bezierPath];
        [moon moveToPoint:CGPointMake(x+2,9.1)];
        [moon addCurveToPoint:CGPointMake(x+3.7,20.6) controlPoint1:CGPointMake(x-6.4,7.5) controlPoint2:CGPointMake(x-7.1,21.8)];
        [moon addCurveToPoint:CGPointMake(x+2,9.1) controlPoint1:CGPointMake(x-2.5,18.5) controlPoint2:CGPointMake(x-3.7,12.1)];
        [moon closePath]; PSVideoPaint(moon,PSVideoColor(0xF3D8FF,1),nil,0);
    }
    PSVideoStar(on?22:29,8,1.7,PSVideoColor(0xF8D8FF,.95));
    PSVideoStar(on?24:27,23,1.1,PSVideoColor(0xFFFFFF,.82));
    for (NSInteger i=0;i<3;i++) {
        PSVideoOval(CGRectMake(on?18+i*3:26+i*3,on?3.4:26,1.4,1.4),PSVideoColor(0xEFCFFF,.8),nil,0);
    }
}
static inline void PSVideoSunMoonThumb(CGContextRef c, BOOL on) {
    CGRect r=CGRectMake(1,1,25,25);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:r] addClip];
    PSVideoGradient(c,r,@[PSVideoColor(on?0xCEA2EC:0xAD87CF,1),PSVideoColor(on?0xA568CE:0x7B54B3,1)],YES);
    PSVideoGlow(c,CGPointMake(8,5),12,PSVideoColor(0xFFFFFF,.25)); CGContextRestoreGState(c);
    PSVideoOval(r,nil,PSVideoColor(0xEFCCFF,.55),.55);
    PSVideoOval(CGRectMake(5.5,5.5,16,16),nil,PSVideoColor(0xFFF1FF,.96),.65);
    for (NSInteger i=0;i<3;i++) {
        CGFloat a=i*M_PI*2/3-.55;
        CGFloat x=13.5+cos(a)*8,y=13.5+sin(a)*8;
        PSVideoOval(CGRectMake(x-2.05,y-2.05,4.1,4.1),PSVideoColor(0xFFF4FF,1),nil,0);
        PSVideoStar(x+1.8,y-1.8,1.2,PSVideoColor(0xFFF7FF,.9));
    }
    PSVideoOval(CGRectMake(10.9,10.9,5.2,5.2),PSVideoColor(0xFFF3FF,1),nil,0);
}

static inline void PSVideoCloud(CGContextRef c, CGFloat x, CGFloat y, BOOL on) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y);
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(-6,2.2)];
    [p addCurveToPoint:CGPointMake(-4,-2.1) controlPoint1:CGPointMake(-8,-.5) controlPoint2:CGPointMake(-6.8,-3)];
    [p addCurveToPoint:CGPointMake(1,-3.8) controlPoint1:CGPointMake(-4.2,-7) controlPoint2:CGPointMake(.7,-6.8)];
    [p addCurveToPoint:CGPointMake(5.1,-1.3) controlPoint1:CGPointMake(3.6,-5.3) controlPoint2:CGPointMake(6,-3.9)];
    [p addCurveToPoint:CGPointMake(5.3,3) controlPoint1:CGPointMake(8.5,-1.9) controlPoint2:CGPointMake(8.3,3.5)];
    [p addQuadCurveToPoint:CGPointMake(-6,2.2) controlPoint:CGPointMake(0,4.5)];
    [p closePath]; PSVideoPaint(p,PSVideoColor(on?0xFFFFEE:0x9FADDC,on?.97:.9),PSVideoColor(0xFFFFFF,on?.7:.3),.35);
    UIColor *face=PSVideoColor(on?0x3D8F91:0x414E88,.9);
    PSVideoOval(CGRectMake(-3.2,-1.7,.65,1),face,nil,0);
    PSVideoOval(CGRectMake(1.6,-1.7,.65,1),face,nil,0);
    UIBezierPath *mouth=[UIBezierPath bezierPath];
    [mouth moveToPoint:CGPointMake(-1.6,.2)];
    [mouth addQuadCurveToPoint:CGPointMake(1.4,.2) controlPoint:CGPointMake(0,on?2.3:-.8)];
    PSVideoPaint(mouth,nil,face,.55);
    if (on) {
        PSVideoOval(CGRectMake(-4.4,.4,1.8,.8),PSVideoColor(0xFFA6BC,.6),nil,0);
        PSVideoOval(CGRectMake(2.3,.4,1.8,.8),PSVideoColor(0xFFA6BC,.6),nil,0);
    }
    CGContextRestoreGState(c);
}
static inline void PSVideoCloudTrack(CGContextRef c, BOOL on) {
    PSVideoGlow(c,CGPointMake(on?10:41,on?6:9),19,PSVideoColor(on?0xEFFFF9:0x9985DE,.38));
    // Soft cloud banks, not a second fixed thumb.
    for (NSInteger i=0;i<5;i++)
        PSVideoOval(CGRectMake(i*13-7,26-i%2*2,22,10),PSVideoColor(on?0xFAFFEF:0x8D8CC5,on?.32:.16),nil,0);
    if (on) {
        const NSUInteger rainbow[]={0xFA9EB9,0xF4CF86,0xB6E6BA,0x9CCDEB};
        for (NSInteger i=0;i<4;i++) {
            UIBezierPath *tail=[UIBezierPath bezierPath];
            [tail moveToPoint:CGPointMake(8,18+i*1.2)];
            [tail addCurveToPoint:CGPointMake(29,22+i*1.2) controlPoint1:CGPointMake(19,13+i*1.2) controlPoint2:CGPointMake(18,25+i*1.2)];
            PSVideoPaint(tail,nil,PSVideoColor(rainbow[i],.95),1.15);
        }
        PSVideoCloud(c,10.5,16.3,YES);
        PSVideoStar(23,8,1.2,PSVideoColor(0xFFFFFF,.9));
        PSVideoOval(CGRectMake(4,7,.85,.85),PSVideoColor(0xFAFFEB,.95),nil,0);
    } else {
        UIBezierPath *moon=[UIBezierPath bezierPath];
        [moon moveToPoint:CGPointMake(41,3.4)];
        [moon addCurveToPoint:CGPointMake(45,10.8) controlPoint1:CGPointMake(34.2,3) controlPoint2:CGPointMake(37.4,14)];
        [moon addCurveToPoint:CGPointMake(41,3.4) controlPoint1:CGPointMake(39.8,10.6) controlPoint2:CGPointMake(39.2,6.8)];
        [moon closePath]; PSVideoPaint(moon,PSVideoColor(0xF4E8CC,.95),nil,0);
        PSVideoCloud(c,37.8,20.5,NO);
        PSVideoStar(28,9,1.55,PSVideoColor(0xE6E9FF,.92));
        PSVideoStar(46,17,1,PSVideoColor(0xD9E4FF,.85));
        PSVideoOval(CGRectMake(32,4,.8,.8),PSVideoColor(0xFFFFFF,.8),nil,0);
    }
}

static inline void PSVideoSunsetTrack(CGContextRef c, BOOL on) {
    CGFloat x=on?14:37;
    PSVideoGlow(c,CGPointMake(x,17),18,PSVideoColor(on?0xFFF6AF:0xF6AD8C,on?.65:.40));
    // Long cloud streaks and horizon bands are designed to read at 51 x 31.
    PSVideoOval(CGRectMake(on?3:29,8,17,2.3),PSVideoColor(on?0xFFF1D8:0xE6B6CD,.28),nil,0);
    PSVideoOval(CGRectMake(on?12:21,12.5,13,1.3),PSVideoColor(0xFFE4BF,.28),nil,0);
    for (NSInteger i=0;i<8;i++) {
        CGFloat a=i*M_PI/4;
        UIBezierPath *ray=[UIBezierPath bezierPath];
        [ray moveToPoint:CGPointMake(x+cos(a)*6.6,17+sin(a)*6.6)];
        [ray addLineToPoint:CGPointMake(x+cos(a)*8,17+sin(a)*8)];
        PSVideoPaint(ray,nil,PSVideoColor(on?0xFFE2A0:0xE1A8B6,.45),.45);
    }
    PSVideoOval(CGRectMake(x-5.2,11.8,10.4,10.4),PSVideoColor(on?0xFFE8A0:0xF4BB92,1),PSVideoColor(0xFFF5D7,.65),.45);
    PSVideoOval(CGRectMake(x-3.1,12.8,3,1.1),PSVideoColor(0xFFFCEB,.58),nil,0);
    const NSUInteger day[]={0xEDB2AB,0xF4BD9A,0xEBA58F,0xFAD1A5};
    const NSUInteger night[]={0x694365,0x86526C,0x57374F,0xA56F82};
    for (NSInteger i=0;i<4;i++) {
        CGFloat y=21+i*2.7;
        UIBezierPath *band=[UIBezierPath bezierPath];
        [band moveToPoint:CGPointMake(-2,y+1.5)];
        [band addCurveToPoint:CGPointMake(53,y-.5) controlPoint1:CGPointMake(17,y-2) controlPoint2:CGPointMake(34,y+2.2)];
        [band addLineToPoint:CGPointMake(53,33)]; [band addLineToPoint:CGPointMake(-2,33)]; [band closePath];
        PSVideoPaint(band,PSVideoColor(on?day[i]:night[i],1),nil,0);
        UIBezierPath *glint=[UIBezierPath bezierPath];
        [glint moveToPoint:CGPointMake(x-4+i,y+.25)]; [glint addLineToPoint:CGPointMake(x+5-i,y+.25)];
        PSVideoPaint(glint,nil,PSVideoColor(on?0xFFF0C9:0xE7ADAC,.6),.45);
    }
    if (!on) {
        PSVideoStar(43,6,1.25,PSVideoColor(0xFFE0DB,.9));
        PSVideoStar(29,11,.85,PSVideoColor(0xF7D6E5,.8));
    }
}

static inline void PSVideoJellyfish(CGContextRef c, CGFloat x, CGFloat y, BOOL on) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y);
    UIColor *edge=PSVideoColor(on?0xFFF0F5:0xD4FBFF,.95);
    for (NSInteger i=0;i<4;i++) {
        CGFloat a=-3+i*2;
        UIBezierPath *t=[UIBezierPath bezierPath];
        [t moveToPoint:CGPointMake(a,2)];
        [t addCurveToPoint:CGPointMake(a-1.2,9) controlPoint1:CGPointMake(a+2,5) controlPoint2:CGPointMake(a-3,7)];
        PSVideoPaint(t,nil,PSVideoColor(on?0xF7BDD6:0xA8F1EE,.75),.55);
    }
    UIBezierPath *bell=[UIBezierPath bezierPath];
    [bell moveToPoint:CGPointMake(-5,2)];
    [bell addCurveToPoint:CGPointMake(0,-5.5) controlPoint1:CGPointMake(-5.2,-1) controlPoint2:CGPointMake(-3,-5.5)];
    [bell addCurveToPoint:CGPointMake(5,2) controlPoint1:CGPointMake(3,-5.5) controlPoint2:CGPointMake(5.2,-1)];
    [bell addCurveToPoint:CGPointMake(-5,2) controlPoint1:CGPointMake(2,4.6) controlPoint2:CGPointMake(-1,1.1)];
    [bell closePath];
    PSVideoPaint(bell,PSVideoColor(on?0xF6B5D2:0x99E9F2,.95),edge,.5);
    PSVideoArc(CGPointMake(0,0),3.5,3.55,4.7,PSVideoColor(0xFFFFFF,.85),.7);
    PSVideoOval(CGRectMake(-1,-3,2,1),PSVideoColor(0xFFFFFF,.65),nil,0);
    CGContextRestoreGState(c);
}
static inline void PSVideoCoralBranch(CGContextRef c, CGFloat x, CGFloat y, CGFloat flip, UIColor *color) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y); CGContextScaleCTM(c,flip,1);
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0,1)]; [p addCurveToPoint:CGPointMake(1,-11) controlPoint1:CGPointMake(-1,-3) controlPoint2:CGPointMake(2,-7)];
    [p moveToPoint:CGPointMake(.1,-3)]; [p addQuadCurveToPoint:CGPointMake(-5.5,-7.5) controlPoint:CGPointMake(-5,-2.5)];
    [p moveToPoint:CGPointMake(-3.8,-4.9)]; [p addLineToPoint:CGPointMake(-3.6,-9.6)];
    [p moveToPoint:CGPointMake(.8,-6.5)]; [p addQuadCurveToPoint:CGPointMake(6,-10.2) controlPoint:CGPointMake(5,-5.5)];
    [p moveToPoint:CGPointMake(4,-7.1)]; [p addLineToPoint:CGPointMake(3.9,-12.2)];
    PSVideoPaint(p,nil,color,1.05); CGContextRestoreGState(c);
}
static inline void PSVideoCoralTrack(CGContextRef c, BOOL on) {
    PSVideoGlow(c,CGPointMake(on?15:37,8),20,PSVideoColor(on?0xC4FFE7:0x79DBE6,.38));
    for (NSInteger i=0;i<3;i++) {
        UIBezierPath *wave=[UIBezierPath bezierPath];
        [wave moveToPoint:CGPointMake(-3,3+i*5)];
        [wave addCurveToPoint:CGPointMake(54,1+i*5) controlPoint1:CGPointMake(16,8+i*5) controlPoint2:CGPointMake(29,-2+i*5)];
        PSVideoPaint(wave,nil,PSVideoColor(on?0xE2FFF1:0x9BE1E3,.14),.6);
    }
    PSVideoCoralBranch(c,on?6:46,31,on?1:-1,PSVideoColor(on?0xEBA2B5:0x609BAE,.87));
    PSVideoCoralBranch(c,on?25:26,32,on?-.6:.6,PSVideoColor(on?0x99D8B8:0x479595,.7));
    PSVideoJellyfish(c,on?16.5:36,16.5,on);
    for (NSInteger i=0;i<5;i++) {
        CGFloat x=on?(4+(i*7)%24):(27+(i*7)%22), y=4+(i*7)%23, r=i%2?1.3:.8;
        PSVideoOval(CGRectMake(x-r,y-r,r*2,r*1.4),nil,PSVideoColor(0xD3FFFF,.78),.45);
    }
    PSVideoStar(on?24:29,20,1.5,PSVideoColor(0xD9FFF8,.92));
}

static inline void PSVideoPlanet(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, BOOL on) {
    CGContextSaveGState(c); CGContextTranslateCTM(c,x,y); CGContextRotateCTM(c,-.35);
    UIColor *ring=PSVideoColor(on?0xFFE2FE:0xD8B8FF,.9);
    PSVideoOval(CGRectMake(-r*1.9,-r*.48,r*3.8,r*.96),nil,[ring colorWithAlphaComponent:.48],.65);
    CGContextSaveGState(c);
    UIBezierPath *orb=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-r,-r,2*r,2*r)]; [orb addClip];
    PSVideoGradient(c,CGRectMake(-r,-r,2*r,2*r),
        @[PSVideoColor(on?0xFFDEFA:0xB298E4,1),PSVideoColor(on?0xA882E1:0x694B9C,1)],YES);
    PSVideoGlow(c,CGPointMake(-r*.3,-r*.5),r*1.2,PSVideoColor(0xFFFFFF,.45));
    for (NSInteger i=0;i<2;i++) {
        UIBezierPath *band=[UIBezierPath bezierPath];
        [band moveToPoint:CGPointMake(-r-1,-1+i*2.6)];
        [band addQuadCurveToPoint:CGPointMake(r+1,-1+i*2.6) controlPoint:CGPointMake(0,2+i*2.6)];
        PSVideoPaint(band,nil,PSVideoColor(0xE9C2FF,.25),.7);
    }
    CGContextRestoreGState(c);
    PSVideoOval(CGRectMake(-r,-r,2*r,2*r),nil,PSVideoColor(0xF9E3FF,.68),.4);
    UIBezierPath *front=[UIBezierPath bezierPath];
    [front moveToPoint:CGPointMake(r*1.9,0)];
    [front addCurveToPoint:CGPointMake(-r*1.9,0) controlPoint1:CGPointMake(r*1.9,r*.64) controlPoint2:CGPointMake(-r*1.9,r*.64)];
    PSVideoPaint(front,nil,ring,.8);
    PSVideoOval(CGRectMake(-r*.5,-r*.7,r*.4,r*.2),PSVideoColor(0xFFFFFF,.75),nil,0);
    CGContextRestoreGState(c);
}
static inline void PSVideoNebulaTrack(CGContextRef c, BOOL on) {
    PSVideoGlow(c,CGPointMake(on?12:37,16),22,PSVideoColor(on?0xFFD7F0:0x9775DE,.36));
    CGContextSaveGState(c); CGContextTranslateCTM(c,25.5,16); CGContextRotateCTM(c,-.24);
    PSVideoOval(CGRectMake(-28,-5.2,56,10.4),nil,PSVideoColor(on?0xF4DDFF:0xAA99D8,.48),.55);
    PSVideoOval(CGRectMake(-24,-8,48,16),nil,PSVideoColor(on?0xBC9DEB:0x8D74BB,.18),.45);
    CGContextRestoreGState(c);
    PSVideoPlanet(c,on?13.5:37,18,5.2,on);
    PSVideoStar(on?22:28.2,8,1.7,PSVideoColor(0xFFF4FF,.95));
    PSVideoStar(on?5.5:46,9.5,.9,PSVideoColor(0xF9E4FF,.86));
    PSVideoStar(on?24:27,25,1,PSVideoColor(0xE6D6FF,.85));
    PSVideoOval(CGRectMake(on?17:34,4.8,1.4,.8),PSVideoColor(0xFFF2F9,.95),nil,0);
    PSVideoOval(CGRectMake(on?3:46,23.7,1.9,.7),PSVideoColor(on?0xAFECE7:0x9FCBD4,.8),nil,0);
}

// Six-facet geometry is authored here, not extracted from the small reference.
static inline void PSVideoHexCrystal(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, BOOL on) {
    CGPoint points[6];
    for (NSInteger i=0;i<6;i++) {
        CGFloat a=i*M_PI/3-M_PI_2; points[i]=CGPointMake(x+cos(a)*r,y+sin(a)*r);
    }
    UIBezierPath *hex=[UIBezierPath bezierPath]; [hex moveToPoint:points[0]];
    for (NSInteger i=1;i<6;i++) [hex addLineToPoint:points[i]];
    [hex closePath]; PSVideoPaint(hex,PSVideoColor(on?0xBCF7FF:0x9BC5DF,.32),PSVideoColor(0xE1FAFF,.75),.55);
    for (NSInteger i=0;i<6;i++) {
        UIBezierPath *facet=[UIBezierPath bezierPath];
        [facet moveToPoint:CGPointMake(x,y)]; [facet addLineToPoint:points[i]]; [facet addLineToPoint:points[(i+1)%6]];
        [facet closePath]; PSVideoPaint(facet,PSVideoColor(i%2?0xFFFFFF:0x4FAECF,i%2?.24:.20),PSVideoColor(0xE5FCFF,.25),.3);
    }
}
static inline void PSVideoIceTrack(CGContextRef c, BOOL on) {
    CGFloat x=on?11.8:39.2;
    PSVideoGlow(c,CGPointMake(x,15),20,PSVideoColor(on?0xE0FFFF:0xBFEAFF,.4));
    for (NSInteger i=0;i<4;i++) {
        UIBezierPath *p=[UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(i*15-8,31)]; [p addLineToPoint:CGPointMake(i*15+5,3+i%2*6)];
        [p addLineToPoint:CGPointMake(i*15+19,31)]; [p closePath];
        PSVideoPaint(p,PSVideoColor(0xD7F8FF,.07),nil,0);
    }
    PSVideoHexCrystal(c,x,15.5,8,on);
    PSVideoSnowflake(c,x,15.5,5.3,0,PSVideoColor(0xF2FEFF,.95),.6);
    PSVideoSnowflake(c,on?22:28,7,2.2,.14,PSVideoColor(0xE2FAFF,.78),.45);
    PSVideoStar(on?5:46,25,1.1,PSVideoColor(0xE9FFFF,.9));
    PSVideoStar(on?23:27,23,1.35,PSVideoColor(0xE9FFFF,.8));
    for (NSInteger i=0;i<4;i++)
        PSVideoOval(CGRectMake(on?4+i*5:28+i*5,3+(i*7)%23,.65,.65),PSVideoColor(0xF1FFFF,.72),nil,0);
}
static inline void PSVideoIceThumb(CGContextRef c, BOOL on) {
    CGRect r=CGRectMake(1,1,25,25);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:r] addClip];
    PSVideoGradient(c,r,@[PSVideoColor(on?0xD7FFFF:0xADDBEF,1),PSVideoColor(on?0x51CBE1:0x5482A9,1)],YES);
    PSVideoGlow(c,CGPointMake(8,6),14,PSVideoColor(0xFFFFFF,.7));
    PSVideoHexCrystal(c,13.5,13.5,11.5,on); CGContextRestoreGState(c);
    PSVideoOval(r,nil,PSVideoColor(0xE8FDFF,.85),.65);
    PSVideoOval(CGRectMake(2.3,2.3,22.4,22.4),nil,PSVideoColor(0xC6F8FF,.48),.5);
    PSVideoSnowflake(c,13.5,13.5,8.5,M_PI/6,PSVideoColor(0xF7FFFF,1),1);
    PSVideoOval(CGRectMake(11.9,11.9,3.2,3.2),PSVideoColor(on?0xD2FFFF:0xD6EFFF,1),PSVideoColor(0xFFFFFF,1),.45);
    PSVideoArc(CGPointMake(13.5,13.5),11,3.6,4.7,PSVideoColor(0xFFFFFF,.85),.75);
}

// Public renderer: 9 themes x 2 states x 2 parts = 36 complete static variants.
// This does not start animations or cache full images. Runtime may overlay its
// own bounded vector motion while Reduce Motion / stopped loops keep this base.
static inline UIImage *PSVideoThemeImage(NSString *theme, BOOL on, BOOL thumb) {
    if (!PSIsVideoTheme(theme)) return nil;
    if ([theme isEqualToString:@"v_susanoonight"]) return PSVideoWideArmorImage(on,thumb,NO);
    if ([theme isEqualToString:@"v_mintflow"]) return PSVideoFlowImage(on,thumb,NO);
    if ([theme isEqualToString:@"v_suntrailbear"]) return PSVideoSunTrailImage(on,thumb,NO);
    if ([theme isEqualToString:@"v_voidvortex"]) return PSVideoVoidVortexImage(on,thumb,NO);
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2;
    format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext;
        CGContextSaveGState(c);
        CGContextSetShouldAntialias(c,YES);
        CGRect bounds=(CGRect){CGPointZero,size};
        [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:size.height/2] addClip];
        if (thumb) {
            if ([theme isEqualToString:@"v_susanoonight"]) PSVideoSpectralThumb(c,on);
            else if ([theme isEqualToString:@"v_crowdove"]) PSVideoBirdThumb(c,on);
            else if ([theme isEqualToString:@"v_sunmoon"]) PSVideoSunMoonThumb(c,on);
            else if ([theme isEqualToString:@"v_rainbowcloud"])
                PSVideoGlassThumb(c,on?0xA9F3DC:0xA78EE1,on?0x43B9B6:0x57408C,on?0xD6FFF9:0xA9EAFF);
            else if ([theme isEqualToString:@"v_sunset"])
                PSVideoGlassThumb(c,on?0xFFE9AE:0xC18CD7,on?0xE8909E:0x703E91,on?0xBDFFE6:0xBCEEF4);
            else if ([theme isEqualToString:@"v_coral"])
                PSVideoGlassThumb(c,on?0xE0FFFF:0x88BBDD,on?0x77D4D7:0x435E9D,on?0xBEFFF3:0xA6EDFF);
            else if ([theme isEqualToString:@"v_nebula"])
                PSVideoGlassThumb(c,on?0xFBD6FF:0x9F7DCE,on?0xB773DC:0x4B2D80,on?0xA4F5DF:0xB5E5FF);
            else PSVideoIceThumb(c,on);
        } else {
            PSVideoGradient(c,bounds,PSVideoThemePalette(theme,on),NO);
            if ([theme isEqualToString:@"v_susanoonight"]) PSVideoSpectralTrack(c,on);
            else if ([theme isEqualToString:@"v_crowdove"]) PSVideoBirdTrack(c,on);
            else if ([theme isEqualToString:@"v_sunmoon"]) PSVideoSunMoonTrack(c,on);
            else if ([theme isEqualToString:@"v_rainbowcloud"]) PSVideoCloudTrack(c,on);
            else if ([theme isEqualToString:@"v_sunset"]) PSVideoSunsetTrack(c,on);
            else if ([theme isEqualToString:@"v_coral"]) PSVideoCoralTrack(c,on);
            else if ([theme isEqualToString:@"v_nebula"]) PSVideoNebulaTrack(c,on);
            else PSVideoIceTrack(c,on);
            UIColor *edge=PSVideoColor(0xFFFFFF,on?.40:.27);
            if ([theme isEqualToString:@"v_susanoonight"]) edge=PSVideoColor(on?0xD087F8:0xFF8C79,.7);
            if ([theme isEqualToString:@"v_sunmoon"]) edge=PSVideoColor(0xDB96FF,.8);
            UIBezierPath *rim=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds,.45,.45) cornerRadius:15.05];
            PSVideoPaint(rim,nil,edge,.7);
        }
        CGContextRestoreGState(c);
    }];
}
