#pragma once
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <math.h>

#import "PSGlobalAccess.h"
#import "PSVideoThemes.h"
#import "PSSimpleThemes.h"
#import "PSRingMorphTheme.h"
#import "PSReferenceThemes.h"

// Header-only API shared by the injected runtime and Preferences preview.
// Themes 03/04/05 and 09 use 64pt decoration; never resize the native control.
static inline BOOL PSIsEye345Theme(NSString *theme) {
    return [@[@"sharingan3",@"mangekyo3",@"mangekyo6"] containsObject:theme];
}
static inline BOOL PSUsesWideTrack(NSString *theme) {
    return PSIsEye345Theme(theme) || [theme isEqualToString:@"v_susanoonight"];
}
static inline BOOL PSKeepsCustomAppearance(NSString *theme) {
    return PSIsReferenceTheme(theme) || PSIsRingMorphTheme(theme) || PSIsSimpleTheme(theme) || PSUsesWideTrack(theme) || [theme isEqualToString:@"v_mintflow"] ||
        [theme isEqualToString:@"v_voidvortex"] || [theme isEqualToString:@"v_suntrailbear"];
}
static inline CGSize PSTrackSizeForTheme(NSString *theme) {
    return CGSizeMake(PSUsesWideTrack(theme) ? 64 : 51,31);
}

static inline NSArray<NSString *> *PSThemeNames(void) {
    NSArray *retained=[[@[@"purple", @"blue", @"sharingan3", @"mangekyo3", @"mangekyo6", @"liquid27", @"susanoo", @"nightguy"] arrayByAddingObjectsFromArray:[PSVideoThemeNames() arrayByAddingObjectsFromArray:PSSimpleThemeNames()]] arrayByAddingObject:@"v_ringmorph"];
    return [retained arrayByAddingObjectsFromArray:PSReferenceThemeNames()];
}
// Retained special tracks plus eight video-inspired scenes own vector energy loops.
static inline NSString *PSTrackMotionKind(NSString *theme) {
    if (PSIsReferenceTheme(theme)) return PSReferenceThemeMotionKind(theme);
    if (PSIsRingMorphTheme(theme)) return @"video.ringmorph";
    if (PSIsSimpleTheme(theme)) return PSSimpleMotionKind(theme);
    if ([theme isEqualToString:@"sharingan3"]) return @"chakra";
    if ([theme isEqualToString:@"mangekyo3"]) return @"triblade";
    if ([theme isEqualToString:@"mangekyo6"]) return @"electric";
    if ([theme isEqualToString:@"susanoo"]) return @"spectral";
    if ([theme isEqualToString:@"nightguy"]) return @"eightgate";
    if ([theme isEqualToString:@"v_susanoonight"]) return @"video.armor";
    if ([theme isEqualToString:@"v_crowdove"]) return @"video.birds";
    if ([theme isEqualToString:@"v_sunmoon"]) return @"video.celestial";
    if ([theme isEqualToString:@"v_rainbowcloud"]) return @"video.cloud";
    if ([theme isEqualToString:@"v_sunset"]) return @"video.sunset";
    if ([theme isEqualToString:@"v_coral"]) return @"video.coral";
    if ([theme isEqualToString:@"v_nebula"]) return @"video.nebula";
    if ([theme isEqualToString:@"v_icecrystal"]) return @"video.ice";
    if ([theme isEqualToString:@"v_mintflow"]) return @"video.flow";
    if ([theme isEqualToString:@"v_voidvortex"]) return @"video.voidvortex";
    if ([theme isEqualToString:@"v_suntrailbear"]) return @"video.suntrailblue";
    return nil;
}
static inline NSDictionary<NSString *, NSString *> *PSThemeDisplayNames(void) {
    NSMutableDictionary *names=[@{
        @"purple":@"写轮风·紫", @"blue":@"写轮风·蓝",
        @"sharingan3":@"曲刃·赤瞳", @"mangekyo3":@"圆瓣·万花筒", @"mangekyo6":@"斜翼·万花筒",
        @"liquid27":@"iOS 27 · 液态玻璃",
        @"susanoo":@"须佐", @"nightguy":@"夜凯"
    } mutableCopy];
    [names addEntriesFromDictionary:PSVideoThemeDisplayNames()];
    [names addEntriesFromDictionary:PSSimpleThemeDisplayNames()];
    [names addEntriesFromDictionary:PSReferenceThemeDisplayNames()];
    names[@"v_ringmorph"]=@"双环流转";
    names[@"v_suntrailbear"]=@"蓝熊·一眠一醒";
    return [names copy];
}
static inline NSDictionary *PSReadPreferences(void) {
    return PSReadGlobalPreferences();
}
static inline BOOL PSBool(NSDictionary *d, NSString *key, BOOL fallback) {
    id n = d[key];
    return [n isKindOfClass:NSNumber.class] ? [n boolValue] : fallback;
}
static inline CGFloat PSSpeed(NSDictionary *d) {
    id n = d[@"speed"];
    double s = [n isKindOfClass:NSNumber.class] ? [n doubleValue] : 2.4;
    return isfinite(s) ? MIN(8.0, MAX(0.6, s)) : 2.4;
}
// Legacy fallback only; both legacy and state-specific values share 60–180% limits.
static inline CGFloat PSThumbScale(NSDictionary *prefs) {
    id n = prefs[@"thumbScale"];
    double scale = [n isKindOfClass:NSNumber.class] ? [n doubleValue] : 1.0;
    return isfinite(scale) ? MIN(1.8, MAX(0.6, scale)) : 1.0;
}
static inline CGFloat PSThumbScaleForState(NSDictionary *prefs, BOOL on) {
    id n = prefs[on ? @"thumbScaleOn" : @"thumbScaleOff"];
    // Only absence permits legacy fallback. An invalid override defaults on its own.
    if (!n) return PSThumbScale(prefs);
    double scale = [n isKindOfClass:NSNumber.class] ? [n doubleValue] : 1.0;
    return isfinite(scale) ? MIN(1.8, MAX(0.6, scale)) : 1.0;
}
static inline NSString *PSSelectedTheme(NSDictionary *d) {
    id t = d[@"theme"];
    if (![t isKindOfClass:NSString.class]) return @"purple";
    // Resolve persisted 24-40 IDs against the scene registry directly, before
    // any legacy catalogue lookup. Plist strings need not be literal objects.
    if ([t hasPrefix:@"ref_"]) {
        for (NSString *scene in PSReferenceThemeNames())
            if ([scene isEqualToString:t]) return scene;
        return @"purple";
    }
    return [PSThemeNames() containsObject:t] ? t : @"purple";
}
static inline UIColor *PSColor(CGFloat r, CGFloat g, CGFloat b) {
    return [UIColor colorWithRed:r green:g blue:b alpha:1];
}
static inline NSArray<UIColor *> *PSPalette(NSString *theme) {
    if (PSIsReferenceTheme(theme)) return PSReferenceThemePalette(theme,YES);
    if (PSIsRingMorphTheme(theme)) return @[PSRingMorphTrackColor(YES),PSRingMorphTrackColor(YES)];
    if (PSIsVideoTheme(theme)) return PSVideoThemePalette(theme,YES);
    if ([theme isEqualToString:@"blue"]) return @[PSColor(.10,.36,.96), PSColor(.24,.91,1)];
    if ([theme isEqualToString:@"red"]) return @[PSColor(.69,.04,.21), PSColor(1,.43,.30)];
    if ([theme isEqualToString:@"pink"]) return @[PSColor(.77,.15,.62), PSColor(1,.65,.83)];
    if ([theme isEqualToString:@"green"]) return @[PSColor(.04,.49,.35), PSColor(.57,.97,.49)];
    if ([theme isEqualToString:@"aurora"]) return @[PSColor(.16,.15,.55), PSColor(.22,1,.74)];
    if ([theme isEqualToString:@"sunset"]) return @[PSColor(.64,.16,.53), PSColor(1,.65,.25)];
    if ([theme isEqualToString:@"sakura"]) return @[PSColor(.89,.38,.59), PSColor(1,.84,.88)];
    if ([theme isEqualToString:@"nebula"]) return @[PSColor(.15,.10,.40), PSColor(.56,.48,1)];
    if ([theme isEqualToString:@"firefly"]) return @[PSColor(.07,.28,.24), PSColor(.77,.98,.25)];
    if ([theme isEqualToString:@"rainbow"]) return @[PSColor(.44,.24,.91), PSColor(1,.54,.35)];
    if ([theme isEqualToString:@"coral"]) return @[PSColor(.94,.26,.31), PSColor(1,.75,.54)];
    if ([theme isEqualToString:@"sharingan3"]) return @[PSColor(.55,.025,.055), PSColor(.98,.14,.17)];
    if ([theme isEqualToString:@"mangekyo3"]) return @[PSColor(.40,.01,.07), PSColor(.88,.07,.14)];
    if ([theme isEqualToString:@"mangekyo6"]) return @[PSColor(.34,.01,.06), PSColor(1,.19,.24)];
    if ([theme isEqualToString:@"icecrystal"]) return @[PSColor(.035,.27,.55), PSColor(.32,.86,1)];
    if ([theme isEqualToString:@"amberpulse"]) return @[PSColor(.42,.12,.015), PSColor(1,.68,.12)];
    if ([theme isEqualToString:@"mintglass"]) return @[PSColor(.025,.40,.34), PSColor(.54,.98,.80)];
    if ([theme isEqualToString:@"liquid27"]) return @[PSColor(.10,.72,.36), PSColor(.37,.88,.56)];
    if ([theme isEqualToString:@"susanoo"]) return @[PSColor(.19,.035,.42), PSColor(.76,.40,1)];
    if ([theme isEqualToString:@"nightguy"]) return @[PSColor(.56,.025,.035), PSColor(1,.48,.08)];
    return @[PSColor(.38,.16,.83), PSColor(.88,.57,1)];
}

// Original small vector artwork. No bundled assets or third-party artwork.
// Track is 51 x 31 pt, thumb is 27 x 27 pt; callers may scale proportionally.
// 04:12 frozen six-eye SVGs. Coordinates remain circular 27pt; only track
// x coordinates were widened by the reference generator. No old eye helper runs.
static inline NSUInteger PSEye345Number(NSString *theme) {
    return [theme isEqualToString:@"sharingan3"] ? 3u : ([theme isEqualToString:@"mangekyo3"] ? 4u : 5u);
}
static inline UIColor *PSEye345Color(unsigned rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:alpha];
}
static inline UIBezierPath *PSEye345SilhouettePath(NSUInteger number, BOOL on, NSUInteger part) {
    CGMutablePathRef p=CGPathCreateMutable();
    if (number==3 && on==NO && part==0) { // frozen SVG 3-off path 0
        CGPathMoveToPoint(p,NULL,-8.8,5.8);
        CGPathAddCurveToPoint(p,NULL,-10,-0.8,-5.8,-8.8,1.1,-9.2);
        CGPathAddCurveToPoint(p,NULL,-2.1,-6.8,-3.8,-4.5,-2.6,-2.2);
        CGPathAddCurveToPoint(p,NULL,-0.6,0.4,4.5,-1.3,7.9,-5.1);
        CGPathAddCurveToPoint(p,NULL,7.4,0.6,3.8,6.8,-1.8,8.7);
        CGPathAddCurveToPoint(p,NULL,0.2,5.4,0.1,3.3,-2.2,2.9);
        CGPathAddCurveToPoint(p,NULL,-4.6,2.3,-6.5,3.9,-8.8,5.8);
        CGPathCloseSubpath(p);
    }
    if (number==3 && on==NO && part==1) { // frozen SVG 3-off path 1
        CGPathMoveToPoint(p,NULL,-7.1,1.5);
        CGPathAddQuadCurveToPoint(p,NULL,-6.9,-4.5,-2,-6.9);
        CGPathAddQuadCurveToPoint(p,NULL,-4.7,-3.7,-4.6,-1);
        CGPathCloseSubpath(p);
    }
    if (number==3 && on==YES && part==0) { // frozen SVG 3-on path 0
        CGPathMoveToPoint(p,NULL,-9,-5.8);
        CGPathAddLineToPoint(p,NULL,-6.1,-8.6);
        CGPathAddLineToPoint(p,NULL,-5.8,-6.3);
        CGPathAddLineToPoint(p,NULL,-3.5,-7.6);
        CGPathAddLineToPoint(p,NULL,-3.8,-4.7);
        CGPathAddLineToPoint(p,NULL,-1.3,-5.2);
        CGPathAddLineToPoint(p,NULL,-2.8,-1.8);
        CGPathAddCurveToPoint(p,NULL,-5.7,-1.2,-7.9,-2.2,-9,-5.8);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,9,5.8);
        CGPathAddLineToPoint(p,NULL,6.1,8.6);
        CGPathAddLineToPoint(p,NULL,5.8,6.3);
        CGPathAddLineToPoint(p,NULL,3.5,7.6);
        CGPathAddLineToPoint(p,NULL,3.8,4.7);
        CGPathAddLineToPoint(p,NULL,1.3,5.2);
        CGPathAddLineToPoint(p,NULL,2.8,1.8);
        CGPathAddCurveToPoint(p,NULL,5.7,1.2,7.9,2.2,9,5.8);
        CGPathCloseSubpath(p);
    }
    if (number==3 && on==YES && part==1) { // frozen SVG 3-on path 1
        CGPathMoveToPoint(p,NULL,-7.8,6.7);
        CGPathAddQuadCurveToPoint(p,NULL,-7.9,1.4,-3.3,0.7);
        CGPathAddLineToPoint(p,NULL,-4.8,3.8);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,7.8,-6.7);
        CGPathAddQuadCurveToPoint(p,NULL,7.9,-1.4,3.3,-0.7);
        CGPathAddLineToPoint(p,NULL,4.8,-3.8);
        CGPathCloseSubpath(p);
    }
    if (number==4 && on==NO && part==0) { // frozen SVG 4-off path 0
        CGPathMoveToPoint(p,NULL,0,-10);
        CGPathAddCurveToPoint(p,NULL,5.5,-8,7.5,-4.6,6.3,0);
        CGPathAddCurveToPoint(p,NULL,7.5,4.6,5.5,8,0,10);
        CGPathAddCurveToPoint(p,NULL,-5.5,8,-7.5,4.6,-6.3,0);
        CGPathAddCurveToPoint(p,NULL,-7.5,-4.6,-5.5,-8,0,-10);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,0,-7.7);
        CGPathAddCurveToPoint(p,NULL,-2.4,-5.6,-3.7,-4.5,-3.1,-2.5);
        CGPathAddLineToPoint(p,NULL,-1,-3.6);
        CGPathAddLineToPoint(p,NULL,1,-3.6);
        CGPathAddLineToPoint(p,NULL,3.1,-2.5);
        CGPathAddCurveToPoint(p,NULL,3.7,-4.5,2.4,-5.6,0,-7.7);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,0,7.7);
        CGPathAddCurveToPoint(p,NULL,2.4,5.6,3.7,4.5,3.1,2.5);
        CGPathAddLineToPoint(p,NULL,1,3.6);
        CGPathAddLineToPoint(p,NULL,-1,3.6);
        CGPathAddLineToPoint(p,NULL,-3.1,2.5);
        CGPathAddCurveToPoint(p,NULL,-3.7,4.5,-2.4,5.6,0,7.7);
        CGPathCloseSubpath(p);
    }
    if (number==4 && on==YES && part==0) { // frozen SVG 4-on path 0
        CGPathMoveToPoint(p,NULL,-2.3,-3.7);
        CGPathAddCurveToPoint(p,NULL,-7.2,-3.2,-8.2,-5.3,-6.9,-7.4);
        CGPathAddCurveToPoint(p,NULL,-5.4,-9.6,-2.1,-8.5,-1.1,-5.3);
        CGPathAddLineToPoint(p,NULL,0,-3.7);
        CGPathAddLineToPoint(p,NULL,1.1,-5.3);
        CGPathAddCurveToPoint(p,NULL,2.1,-8.5,5.4,-9.6,6.9,-7.4);
        CGPathAddCurveToPoint(p,NULL,8.2,-5.3,7.2,-3.2,2.3,-3.7);
        CGPathAddQuadCurveToPoint(p,NULL,0,-2.4,-2.3,-3.7);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,3.7,-2.3);
        CGPathAddCurveToPoint(p,NULL,3.2,-7.2,5.3,-8.2,7.4,-6.9);
        CGPathAddCurveToPoint(p,NULL,9.6,-5.4,8.5,-2.1,5.3,-1.1);
        CGPathAddLineToPoint(p,NULL,3.7,0);
        CGPathAddLineToPoint(p,NULL,5.3,1.1);
        CGPathAddCurveToPoint(p,NULL,8.5,2.1,9.6,5.4,7.4,6.9);
        CGPathAddCurveToPoint(p,NULL,5.3,8.2,3.2,7.2,3.7,2.3);
        CGPathAddQuadCurveToPoint(p,NULL,2.4,0,3.7,-2.3);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,2.3,3.7);
        CGPathAddCurveToPoint(p,NULL,7.2,3.2,8.2,5.3,6.9,7.4);
        CGPathAddCurveToPoint(p,NULL,5.4,9.6,2.1,8.5,1.1,5.3);
        CGPathAddLineToPoint(p,NULL,0,3.7);
        CGPathAddLineToPoint(p,NULL,-1.1,5.3);
        CGPathAddCurveToPoint(p,NULL,-2.1,8.5,-5.4,9.6,-6.9,7.4);
        CGPathAddCurveToPoint(p,NULL,-8.2,5.3,-7.2,3.2,-2.3,3.7);
        CGPathAddQuadCurveToPoint(p,NULL,0,2.4,2.3,3.7);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,-3.7,2.3);
        CGPathAddCurveToPoint(p,NULL,-3.2,7.2,-5.3,8.2,-7.4,6.9);
        CGPathAddCurveToPoint(p,NULL,-9.6,5.4,-8.5,2.1,-5.3,1.1);
        CGPathAddLineToPoint(p,NULL,-3.7,0);
        CGPathAddLineToPoint(p,NULL,-5.3,-1.1);
        CGPathAddCurveToPoint(p,NULL,-8.5,-2.1,-9.6,-5.4,-7.4,-6.9);
        CGPathAddCurveToPoint(p,NULL,-5.3,-8.2,-3.2,-7.2,-3.7,-2.3);
        CGPathAddQuadCurveToPoint(p,NULL,-2.4,0,-3.7,2.3);
        CGPathCloseSubpath(p);
    }
    if (number==5 && on==NO && part==0) { // frozen SVG 5-off path 0
        CGPathMoveToPoint(p,NULL,-8.8,-4.8);
        CGPathAddLineToPoint(p,NULL,-5,-8.3);
        CGPathAddLineToPoint(p,NULL,-5,-5.6);
        CGPathAddLineToPoint(p,NULL,0.3,-5.6);
        CGPathAddLineToPoint(p,NULL,0.3,-8.9);
        CGPathAddLineToPoint(p,NULL,5,-6.8);
        CGPathAddLineToPoint(p,NULL,5,-2.7);
        CGPathAddLineToPoint(p,NULL,1.8,-2.7);
        CGPathAddLineToPoint(p,NULL,1.8,-3.7);
        CGPathAddLineToPoint(p,NULL,-3.2,-3.7);
        CGPathAddLineToPoint(p,NULL,-3.2,-0.8);
        CGPathAddLineToPoint(p,NULL,-6,-0.8);
        CGPathAddLineToPoint(p,NULL,-6,-4.8);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,8.8,4.8);
        CGPathAddLineToPoint(p,NULL,5,8.3);
        CGPathAddLineToPoint(p,NULL,5,5.6);
        CGPathAddLineToPoint(p,NULL,-0.3,5.6);
        CGPathAddLineToPoint(p,NULL,-0.3,8.9);
        CGPathAddLineToPoint(p,NULL,-5,6.8);
        CGPathAddLineToPoint(p,NULL,-5,2.7);
        CGPathAddLineToPoint(p,NULL,-1.8,2.7);
        CGPathAddLineToPoint(p,NULL,-1.8,3.7);
        CGPathAddLineToPoint(p,NULL,3.2,3.7);
        CGPathAddLineToPoint(p,NULL,3.2,0.8);
        CGPathAddLineToPoint(p,NULL,6,0.8);
        CGPathAddLineToPoint(p,NULL,6,4.8);
        CGPathCloseSubpath(p);
    }
    if (number==5 && on==YES && part==0) { // frozen SVG 5-on path 0
        CGPathMoveToPoint(p,NULL,-9.3,-1.9);
        CGPathAddLineToPoint(p,NULL,-5.7,-7.4);
        CGPathAddLineToPoint(p,NULL,-1.3,-9.3);
        CGPathAddLineToPoint(p,NULL,-3.2,-4.6);
        CGPathAddLineToPoint(p,NULL,-1.6,-3.4);
        CGPathAddLineToPoint(p,NULL,-4,-2.8);
        CGPathAddLineToPoint(p,NULL,-6.4,-4);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,2.5,-9.1);
        CGPathAddLineToPoint(p,NULL,8.6,-4.7);
        CGPathAddLineToPoint(p,NULL,9.4,0.2);
        CGPathAddLineToPoint(p,NULL,5.9,-2.9);
        CGPathAddLineToPoint(p,NULL,3.4,-1.7);
        CGPathAddLineToPoint(p,NULL,3.2,-4.2);
        CGPathAddLineToPoint(p,NULL,5.1,-5.2);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,8.2,5.1);
        CGPathAddLineToPoint(p,NULL,2.6,9.4);
        CGPathAddLineToPoint(p,NULL,-2.2,9);
        CGPathAddLineToPoint(p,NULL,1.8,6.4);
        CGPathAddLineToPoint(p,NULL,1.4,3.8);
        CGPathAddLineToPoint(p,NULL,3.9,4.6);
        CGPathAddLineToPoint(p,NULL,4.2,6.6);
        CGPathCloseSubpath(p);
        CGPathMoveToPoint(p,NULL,-6.1,7.5);
        CGPathAddLineToPoint(p,NULL,-9.6,2.9);
        CGPathAddLineToPoint(p,NULL,-5.1,3.4);
        CGPathAddLineToPoint(p,NULL,-3.6,1.7);
        CGPathAddLineToPoint(p,NULL,-2.9,4.1);
        CGPathAddLineToPoint(p,NULL,-4.5,5);
        CGPathCloseSubpath(p);
    }
    UIBezierPath *result=[UIBezierPath bezierPathWithCGPath:p]; CGPathRelease(p);
    result.usesEvenOddFillRule=number==4 && !on; return result;
}
static inline UIBezierPath *PSEye345LanePath(NSUInteger number, BOOL on, NSUInteger i) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    // Horizontal widening is baked into track control points, NEVER the thumb.
    const CGFloat w=64.0/51.0;
    if (number==3) {
        CGFloat y=7.5+i*8;
        [p moveToPoint:CGPointMake(-4*w,y)];
        if (on) {
            [p addCurveToPoint:CGPointMake(25.5*w,y) controlPoint1:CGPointMake(6*w,y-5) controlPoint2:CGPointMake(15*w,y+5)];
            [p addCurveToPoint:CGPointMake(55*w,y) controlPoint1:CGPointMake(36*w,y-5) controlPoint2:CGPointMake(46*w,y+5)];
        } else [p addCurveToPoint:CGPointMake(55*w,y) controlPoint1:CGPointMake(12*w,y-4) controlPoint2:CGPointMake(34*w,y+4)];
    } else {
        CGFloat y=on ? 5+i*7 : 9+i*13;
        const CGPoint off[]={{-5,0},{13,0},{23,3},{34,-2.5},{42,0},{56,0}};
        const CGPoint lit[]={{-5,0},{6,0},{12,3},{18,-2},{24,2},{30,-3},{37,1},{44,0},{56,0}};
        const CGPoint *v=on ? lit : off; NSUInteger count=on ? 9 : 6;
        for (NSUInteger j=0;j<count;j++) {
            CGPoint q=CGPointMake(v[j].x*w,y+v[j].y);
            if (!j) [p moveToPoint:q]; else [p addLineToPoint:q];
        }
    }
    return p;
}
static inline UIBezierPath *PSEye345PulsePath(BOOL on, CGFloat phase) {
    // preview.js draw(), NOT the generator's pre-JS 51pt pulse: 8 / 11 vertices.
    const CGPoint off[]={{-2,16},{14,16},{20,11},{27,19},{34,13},{40,18},{48,16},{67,16}};
    const CGPoint lit[]={{-2,16},{10,16},{15,8},{20,23},{26,10},{32,19},{39,7},{45,23},{51,13},{57,16},{67,16}};
    const CGPoint *v=on ? lit : off; NSUInteger count=on ? 11 : 8;
    UIBezierPath *p=[UIBezierPath bezierPath];
    for (NSUInteger i=0;i<count;i++) {
        CGFloat a=on ? .84+.16*sin(phase*3.6-i*.72) : .72+.28*sin(phase*2.3);
        CGPoint q=CGPointMake(v[i].x,16+(v[i].y-16)*a);
        if (!i) [p moveToPoint:q]; else [p addLineToPoint:q];
    }
    return p;
}
static inline UIBezierPath *PSEye345PulseRailPath(BOOL on) {
    const CGPoint off[]={{-2,16},{11,16},{16,11},{21,19},{27,13},{32,18},{38,16},{54,16}};
    const CGPoint lit[]={{-2,16},{8,16},{12,8},{16,23},{21,10},{26,19},{31,7},{36,23},{41,13},{46,16},{54,16}};
    const CGPoint *v=on ? lit : off; NSUInteger count=on ? 11 : 8;
    UIBezierPath *p=[UIBezierPath bezierPath];
    for (NSUInteger i=0;i<count;i++) {
        CGPoint q=CGPointMake(v[i].x*64.0/51.0,v[i].y);
        if (!i) [p moveToPoint:q]; else [p addLineToPoint:q];
    }
    return p;
}
static inline CGPoint PSEye345SparkCenter(BOOL on, NSUInteger i) {
    const CGPoint off[]={{8,23},{33,8},{44,24}};
    const CGPoint lit[]={{6,23},{15,7},{24,25},{35,7},{46,24}};
    CGPoint p=on ? lit[i%5] : off[i%3]; p.x=p.x*64.0/51.0; return p;
}
static inline UIColor *PSEye345LaneColor(NSUInteger number, NSUInteger i) {
    const unsigned curve[]={0xFF8799,0xFFE3C4,0xFF526E};
    return PSEye345Color(number==3 ? curve[i%3] : (i%2 ? 0xFFD4E6 : 0xFF6F9D),1);
}
static inline NSArray<NSNumber *> *PSEye345Dash(NSUInteger number, BOOL on) {
    return number==3 ? (on ? @[@11,@10,@6,@29] : @[@9,@51]) : (on ? @[@4,@6,@3,@12] : @[@20,@64]);
}
static inline CGFloat PSEye345LaneWidth(NSUInteger number, NSUInteger i) {
    const CGFloat widths[]={1.2,1.04,.88}; return number==3 ? widths[i%3] : 1.05;
}
static inline CGFloat PSEye345Wave(CGFloat x) { return .5+.5*sin(x); }
static inline void PSEye345LaneSample(NSUInteger number, BOOL on, NSUInteger i, CGFloat phase,
                                     CGFloat *offset, CGFloat *opacity, CGFloat *length) {
    if (number==3 && !on) {
        *offset=-fmod(34+phase*10+i*2,74); *opacity=.32+.68*pow(PSEye345Wave(phase*2.5-i*2.094),2);
    } else if (number==3) {
        *offset=-fmod(phase*21+i*15+6*sin(phase*1.3+i),70); *opacity=.82+.18*PSEye345Wave(phase*2+i);
    } else if (!on) {
        *offset=-fmod(34+phase*11+i*5,88); *opacity=.45+.55*pow(PSEye345Wave(phase*2.1-i*3.14),2);
    } else {
        *offset=-fmod(phase*22+i*8+5*sin(phase*2+i*.8),30); *opacity=.8+.2*PSEye345Wave(phase*2+i);
    }
    *length=20+8*PSEye345Wave(phase*2.1-i*3.14);
}
// OFF 4 uses two trimmed copies rather than relying on animated lineDashPattern.
// Both have exactly the same six-point polyline; native trim properties are used.
// Varying strokeStart/End retains the prototype's 20..28pt long-segment relay.
static inline CGFloat PSEye345FoldLength(void) {
    const CGFloat w=64.0/51.0;
    return 18*w+hypot(10*w,3)+hypot(11*w,5.5)+hypot(8*w,2.5)+14*w;
}
static inline void PSEye345FoldTrim(NSUInteger i, NSUInteger copy, CGFloat phase,
                                   CGFloat *start, CGFloat *end, CGFloat *opacity) {
    CGFloat offset,alpha,length; PSEye345LaneSample(4,NO,i,phase,&offset,&alpha,&length);
    CGFloat total=PSEye345FoldLength(),a=-offset+(NSInteger)copy*(length+64),b=a+length;
    // copy 0 covers the leading segment; copy 1 represents its previous repeat.
    if (copy) { a=-offset-(length+64); b=a+length; }
    *start=MIN(1,MAX(0,a/total)); *end=MIN(1,MAX(0,b/total));
    *opacity=b>0 && a<total ? alpha : 0;
}
static inline UIColor *PSEye345TrackColor(NSString *theme, BOOL on) {
    return PSEye345Color(on ? (PSEye345Number(theme)==5 ? 0x70241C : 0x521325) : 0x291019,1);
}
static inline void PSEye345DrawTrackArt(CGContextRef c, NSUInteger number, BOOL on) {
    UIBezierPath *rim=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2,2,60,27) cornerRadius:13.5];
    [PSEye345Color(0xFFB09B,.22) setStroke]; rim.lineWidth=.65; [rim stroke];
    if (number!=5) {
        NSUInteger count=number==3 ? 3u : (on ? 4u : 2u);
        for (NSUInteger i=0;i<count;i++) {
            UIBezierPath *p=PSEye345LanePath(number,on,i); UIColor *color=PSEye345LaneColor(number,i);
            p.lineCapStyle=kCGLineCapRound; p.lineJoinStyle=kCGLineJoinRound;
            [[color colorWithAlphaComponent:.13] setStroke]; p.lineWidth=.5; [p stroke];
            CGFloat offset,opacity,length; PSEye345LaneSample(number,on,i,0,&offset,&opacity,&length);
            NSArray *dash=PSEye345Dash(number,on); CGFloat d[4];
            for (NSUInteger k=0;k<dash.count;k++) d[k]=[dash[k] doubleValue];
            if (number==4 && !on) d[0]=length;
            [p setLineDash:d count:dash.count phase:offset];
            [[color colorWithAlphaComponent:opacity] setStroke]; p.lineWidth=PSEye345LaneWidth(number,i); [p stroke];
        }
    } else {
        UIBezierPath *rail=PSEye345PulseRailPath(on); rail.lineCapStyle=kCGLineCapRound; rail.lineJoinStyle=kCGLineJoinRound;
        [PSEye345Color(0xFF9865,.15) setStroke]; rail.lineWidth=.6; [rail stroke];
        rail=PSEye345PulsePath(on,0); rail.lineCapStyle=kCGLineCapRound; rail.lineJoinStyle=kCGLineJoinRound;
        CGFloat alpha=on ? .75+.25*PSEye345Wave(0) : .48+.44*PSEye345Wave(0);
        [PSEye345Color(0xFF9865,alpha) setStroke]; rail.lineWidth=on ? 1.3 : 1.15; [rail stroke];
        if (on) { CGFloat dash[]={5,18}; [rail setLineDash:dash count:2 phase:0]; [PSEye345Color(0xFFE6BC,1) setStroke]; rail.lineWidth=.48; [rail stroke]; }
        for (NSUInteger i=0;i<(on ? 5u : 3u);i++) {
            CGFloat flash=pow(PSEye345Wave(-(CGFloat)i*(on ? 1.1 : 2.094)),on ? 4 : 2),r=.6+.3*flash;
            CGPoint q=PSEye345SparkCenter(on,i);
            [PSEye345Color(0xFFE6BC,.25+.75*flash) setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(q.x-r,q.y-r,2*r,2*r)] fill];
        }
    }
}
static inline UIImage *PSEye345Image(NSString *theme, BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb ? CGSizeMake(27,27) : CGSizeMake(64,31);
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat]; format.scale=2; format.opaque=NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext; CGRect rect=(CGRect){CGPointZero,size};
        [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:size.height/2] addClip];
        if (!thumb) {
            UIColor *top=PSEye345TrackColor(theme,on),*bottom=PSEye345Color(on ? (PSEye345Number(theme)==5 ? 0xB93524 : 0xAE2639) : 0x48202D,1);
            CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
            CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)@[(__bridge id)top.CGColor,(__bridge id)bottom.CGColor],NULL);
            CGContextDrawLinearGradient(c,gradient,CGPointZero,CGPointMake(0,31),0); CGGradientRelease(gradient); CGColorSpaceRelease(space);
            if (!neutral) PSEye345DrawTrackArt(c,PSEye345Number(theme),on);
            return;
        }
        CGContextTranslateCTM(c,13.5,13.5);
        const CGFloat radius[]={13.5,12.7,12.05}; const unsigned shell[]={0x100F16,0xC4A0A4,0x28212B};
        for (NSUInteger i=0;i<3;i++) {
            [PSEye345Color(shell[i],1) setFill]; CGFloat r=radius[i],y=i ? -.15 : 0;
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-r,y-r,2*r,2*r)] fill];
        }
        CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-10.8,-10.8,21.6,21.6)] addClip];
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGFloat stops[]={0,.65,1};
        CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)@[
            (__bridge id)PSEye345Color(0xFF6370,1).CGColor,(__bridge id)PSEye345Color(0xE42B41,1).CGColor,(__bridge id)PSEye345Color(0xAA142B,1).CGColor],stops);
        // SVG objectBoundingBox radialGradient cx=39%,cy=30%,r=50%, fx=cx,fy=cy.
        CGContextDrawRadialGradient(c,gradient,CGPointMake(-2.376,-4.32),0,CGPointMake(-2.376,-4.32),10.8,kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient); CGColorSpaceRelease(space); CGContextRestoreGState(c);
        [PSEye345Color(0xFF6975,.38) setStroke]; UIBezierPath *ring=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-10.7,-10.7,21.4,21.4)]; ring.lineWidth=.35; [ring stroke];
        if (neutral) return; // shell/iris only; live foreground supplies motif/pupils/glint
        NSUInteger n=PSEye345Number(theme),count=n==3 ? 2u : 1u;
        for (NSUInteger i=0;i<count;i++) {
            [PSEye345Color(n==3 && !on && i==1 ? 0xEE243B : 0x100E14,1) setFill];
            [PSEye345SilhouettePath(n,on,i) fill];
        }
        [PSEye345Color(0xEF273B,1) setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.65,-2.65,5.3,5.3)] fill];
        [PSEye345Color(0x0A0A10,1) setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.12,-2.12,4.24,4.24)] fill];
        UIBezierPath *glint=[UIBezierPath bezierPath]; [glint moveToPoint:CGPointMake(-8.5,-7.6)];
        [glint addQuadCurveToPoint:CGPointMake(5.6,-9.6) controlPoint:CGPointMake(-2,-12.6)];
        [PSEye345Color(0xFFB3BA,.55) setStroke]; glint.lineWidth=.45; glint.lineCapStyle=kCGLineCapRound; [glint stroke];
    }];
}

static inline UIImage *PSThemeImage(NSString *theme, BOOL on, BOOL thumb) {
    if (PSIsReferenceTheme(theme)) return PSReferenceThemeImage(theme,on,thumb,NO);
    if (PSIsEye345Theme(theme)) return PSEye345Image(theme,on,thumb,NO);
    if (PSIsRingMorphTheme(theme)) return PSRingMorphImage(on,thumb,NO);
    if (PSIsSimpleTheme(theme)) return PSSimpleImage(theme,on,thumb,NO);
    if (PSIsVideoTheme(theme)) return PSVideoThemeImage(theme,on,thumb);
    if (![PSThemeNames() containsObject:theme]) theme = @"purple";
    CGSize size = thumb ? CGSizeMake(27,27) : CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 2; // predictable, bounded allocation; no UIScreen access
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c = rc.CGContext;
        NSArray<UIColor *> *p = PSPalette(theme);
        CGRect r = (CGRect){CGPointZero,size};
        UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:size.height/2];
        [clip addClip];
        UIColor *a = on ? p[0] : PSColor(.24,.26,.34);
        UIColor *b = on ? p[1] : PSColor(.53,.56,.65);
        BOOL eyeTheme=[@[@"sharingan3",@"mangekyo3",@"mangekyo6"] containsObject:theme];
        if (eyeTheme && !on) { a=PSColor(.11,.025,.035); b=PSColor(.25,.06,.08); }
        if (thumb && !eyeTheme) { a = PSColor(.98,.97,1); b = on ? p[1] : PSColor(.78,.81,.89); }
        BOOL iceTheme=[theme isEqualToString:@"icecrystal"];
        BOOL amberTheme=[theme isEqualToString:@"amberpulse"];
        BOOL mintTheme=[theme isEqualToString:@"mintglass"];
        BOOL liquidTheme=[theme isEqualToString:@"liquid27"];
        BOOL spectralTheme=[theme isEqualToString:@"susanoo"];
        BOOL gateTheme=[theme isEqualToString:@"nightguy"];
        // New tracks keep their own low-light material when switched OFF.
        if (spectralTheme || gateTheme) {
            a=thumb ? (on ? PSColor(.98,.94,1) : PSColor(.46,.38,.50)) :
                (on ? p[0] : (spectralTheme ? PSColor(.075,.035,.12) : PSColor(.15,.035,.025)));
            b=thumb ? (on ? p[1] : [p[0] colorWithAlphaComponent:.9]) :
                (on ? p[1] : (spectralTheme ? PSColor(.24,.12,.34) : PSColor(.34,.12,.045)));
        }
        // New themes retain their material identity in OFF, with subdued light.
        if (iceTheme) {
            a=thumb ? (on ? PSColor(.91,.99,1) : PSColor(.63,.77,.83)) : (on ? p[0] : PSColor(.08,.14,.22));
            b=thumb ? (on ? PSColor(.35,.80,.98) : PSColor(.23,.43,.55)) : (on ? p[1] : PSColor(.25,.39,.48));
        } else if (amberTheme) {
            a=thumb ? (on ? PSColor(1,.91,.55) : PSColor(.69,.56,.36)) : (on ? p[0] : PSColor(.18,.13,.08));
            b=thumb ? (on ? PSColor(.94,.46,.05) : PSColor(.37,.26,.14)) : (on ? p[1] : PSColor(.42,.31,.16));
        } else if (mintTheme) {
            a=thumb ? (on ? PSColor(.91,1,.96) : PSColor(.61,.77,.71)) : (on ? p[0] : PSColor(.07,.18,.16));
            b=thumb ? (on ? PSColor(.39,.88,.73) : PSColor(.24,.43,.37)) : (on ? p[1] : PSColor(.24,.43,.37));
        } else if (liquidTheme) {
            // Original system-like approximation, not Apple artwork or live refraction.
            a=thumb ? PSColor(.99,1,1) : (on ? p[0] : PSColor(.47,.50,.54));
            b=thumb ? (on ? PSColor(.82,.91,.86) : PSColor(.80,.83,.87)) : (on ? p[1] : PSColor(.69,.72,.75));
            a=[a colorWithAlphaComponent:thumb ? .97 : .86];
            b=[b colorWithAlphaComponent:thumb ? .94 : .80];
        }
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef grad = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(__bridge id)a.CGColor,(__bridge id)b.CGColor], NULL);
        CGContextDrawLinearGradient(c,grad,CGPointZero,CGPointMake(size.width,size.height),0);
        CGGradientRelease(grad); CGColorSpaceRelease(space);
        if (spectralTheme || gateTheme) {
            // Original geometric crests and quiet underpainting, not character art.
            UIColor *ink=thumb ? p[0] : PSColor(.94,.76,1);
            if (gateTheme) ink=thumb ? PSColor(.43,.035,.025) : PSColor(1,.79,.40);
            if (thumb) {
                UIBezierPath *crest=[UIBezierPath bezierPath];
                if (spectralTheme) {
                    [crest moveToPoint:CGPointMake(13.5,4)]; [crest addLineToPoint:CGPointMake(22,8)];
                    [crest addLineToPoint:CGPointMake(20,17)]; [crest addLineToPoint:CGPointMake(13.5,23)];
                    [crest addLineToPoint:CGPointMake(7,17)]; [crest addLineToPoint:CGPointMake(5,8)]; [crest closePath];
                    [[ink colorWithAlphaComponent:.16] setFill]; [crest fill];
                    [ink setStroke]; crest.lineWidth=1.3; [crest stroke];
                    for (NSInteger i=0;i<3;i++) {
                        UIBezierPath *rib=[UIBezierPath bezierPath]; CGFloat y=9+i*3.5;
                        [rib moveToPoint:CGPointMake(8,y)]; [rib addLineToPoint:CGPointMake(13.5,y+3)];
                        [rib addLineToPoint:CGPointMake(19,y)]; rib.lineWidth=1.1; [rib stroke];
                    }
                } else {
                    [crest moveToPoint:CGPointMake(13.5,3)];
                    [crest addCurveToPoint:CGPointMake(21,17) controlPoint1:CGPointMake(13,10) controlPoint2:CGPointMake(25,10)];
                    [crest addCurveToPoint:CGPointMake(7,20) controlPoint1:CGPointMake(21,25) controlPoint2:CGPointMake(11,25)];
                    [crest addCurveToPoint:CGPointMake(10,10) controlPoint1:CGPointMake(3,15) controlPoint2:CGPointMake(8,10)];
                    [crest addLineToPoint:CGPointMake(11,16)]; [crest closePath];
                    [[ink colorWithAlphaComponent:on ? .9 : .7] setFill]; [crest fill];
                    for (NSInteger i=0;i<8;i++) {
                        CGFloat u=i*M_PI/4;
                        UIBezierPath *ray=[UIBezierPath bezierPath];
                        [ray moveToPoint:CGPointMake(13.5+9.5*cos(u),13.5+9.5*sin(u))];
                        [ray addLineToPoint:CGPointMake(13.5+11*cos(u),13.5+11*sin(u))];
                        [ink setStroke]; ray.lineWidth=.9; [ray stroke];
                    }
                }
            } else if (spectralTheme) {
                for (NSInteger i=0;i<4;i++) {
                    CGFloat x=9+i*11;
                    UIBezierPath *rib=[UIBezierPath bezierPath];
                    [rib moveToPoint:CGPointMake(x,4)];
                    [rib addCurveToPoint:CGPointMake(x,27) controlPoint1:CGPointMake(x-8,11) controlPoint2:CGPointMake(x-8,20)];
                    [[ink colorWithAlphaComponent:on ? .30 : .17] setStroke]; rib.lineWidth=1.1; [rib stroke];
                }
                UIBezierPath *armor=[UIBezierPath bezierPath];
                [armor moveToPoint:CGPointMake(4,15.5)]; [armor addLineToPoint:CGPointMake(13,7)];
                [armor addLineToPoint:CGPointMake(25.5,11)]; [armor addLineToPoint:CGPointMake(38,7)];
                [armor addLineToPoint:CGPointMake(47,15.5)];
                [[ink colorWithAlphaComponent:on ? .34 : .19] setStroke]; armor.lineWidth=1; [armor stroke];
            } else {
                for (NSInteger i=0;i<3;i++) {
                    CGFloat y=7+i*8;
                    UIBezierPath *trail=[UIBezierPath bezierPath];
                    [trail moveToPoint:CGPointMake(-2,y+3)];
                    [trail addCurveToPoint:CGPointMake(54,y-2) controlPoint1:CGPointMake(17,y-9) controlPoint2:CGPointMake(35,y+8)];
                    [[ink colorWithAlphaComponent:on ? .24 : .13] setStroke]; trail.lineWidth=2.4-i*.4; [trail stroke];
                }
            }
        } else if (iceTheme) {
            // Faceted hexagonal ice with a six-armed snow engraving, not petals.
            if (thumb) {
                CGPoint center=CGPointMake(13.5,13.5);
                for (NSInteger i=0;i<6;i++) {
                    CGFloat u=-M_PI_2+i*M_PI/3, v=u+M_PI/3;
                    UIBezierPath *facet=[UIBezierPath bezierPath];
                    [facet moveToPoint:center];
                    [facet addLineToPoint:CGPointMake(13.5+11*cos(u),13.5+11*sin(u))];
                    [facet addLineToPoint:CGPointMake(13.5+11*cos(v),13.5+11*sin(v))];
                    [facet closePath];
                    [[(i%2 ? UIColor.whiteColor : p[0]) colorWithAlphaComponent:on ? .28 : .20] setFill]; [facet fill];
                    [[p[0] colorWithAlphaComponent:.55] setStroke]; facet.lineWidth=.7; [facet stroke];
                }
                CGContextSaveGState(c); CGContextTranslateCTM(c,13.5,13.5);
                for (NSInteger i=0;i<6;i++) {
                    CGContextSaveGState(c); CGContextRotateCTM(c,i*M_PI/3);
                    UIBezierPath *arm=[UIBezierPath bezierPath];
                    [arm moveToPoint:CGPointMake(0,-2)]; [arm addLineToPoint:CGPointMake(0,-9)];
                    [arm moveToPoint:CGPointMake(-2,-8)]; [arm addLineToPoint:CGPointMake(0,-6)]; [arm addLineToPoint:CGPointMake(2,-8)];
                    [[UIColor colorWithWhite:1 alpha:on ? .95 : .72] setStroke]; arm.lineWidth=1.1; [arm stroke];
                    CGContextRestoreGState(c);
                }
                CGContextRestoreGState(c);
            } else {
                for (NSInteger i=0;i<4;i++) {
                    CGFloat x=2+i*11;
                    UIBezierPath *shard=[UIBezierPath bezierPath];
                    [shard moveToPoint:CGPointMake(x,27)]; [shard addLineToPoint:CGPointMake(x+7,4+(i%2)*5)];
                    [shard addLineToPoint:CGPointMake(x+15,27)]; [shard closePath];
                    [[UIColor colorWithWhite:1 alpha:on ? .16+(i%2)*.12 : .12] setFill]; [shard fill];
                    [[UIColor colorWithWhite:1 alpha:on ? .55 : .34] setStroke]; shard.lineWidth=.7; [shard stroke];
                }
                for (NSInteger i=0;i<2;i++) {
                    CGPoint center=CGPointMake(i ? 40 : 11,14);
                    UIBezierPath *snow=[UIBezierPath bezierPath];
                    for (NSInteger j=0;j<3;j++) {
                        CGFloat angle=j*M_PI/3;
                        [snow moveToPoint:CGPointMake(center.x-4*cos(angle),center.y-4*sin(angle))];
                        [snow addLineToPoint:CGPointMake(center.x+4*cos(angle),center.y+4*sin(angle))];
                    }
                    [[UIColor colorWithWhite:1 alpha:on ? .9 : .62] setStroke]; snow.lineWidth=1; [snow stroke];
                }
            }
        } else if (amberTheme) {
            // Angular copper traces and an asymmetric oscilloscope pulse.
            UIColor *ink=thumb ? PSColor(.29,.10,.015) : PSColor(1,.88,.48);
            if (thumb) {
                UIBezierPath *chip=[UIBezierPath bezierPath];
                for (NSInteger i=0;i<8;i++) {
                    CGFloat angle=M_PI/8+i*M_PI/4;
                    CGPoint point=CGPointMake(13.5+10.5*cos(angle),13.5+10.5*sin(angle));
                    if (i==0) [chip moveToPoint:point]; else [chip addLineToPoint:point];
                }
                [chip closePath]; [[ink colorWithAlphaComponent:.12] setFill]; [chip fill];
                [[ink colorWithAlphaComponent:on ? .85 : .7] setStroke]; chip.lineWidth=1; [chip stroke];
            } else {
                UIBezierPath *traces=[UIBezierPath bezierPath];
                [traces moveToPoint:CGPointMake(5,9)]; [traces addLineToPoint:CGPointMake(17,9)]; [traces addLineToPoint:CGPointMake(21,5)];
                [traces moveToPoint:CGPointMake(30,26)]; [traces addLineToPoint:CGPointMake(35,22)]; [traces addLineToPoint:CGPointMake(46,22)];
                [[ink colorWithAlphaComponent:on ? .5 : .36] setStroke]; traces.lineWidth=.9; [traces stroke];
            }
            UIBezierPath *pulse=[UIBezierPath bezierPath];
            if (thumb) {
                [pulse moveToPoint:CGPointMake(5,14)]; [pulse addLineToPoint:CGPointMake(9,14)];
                [pulse addLineToPoint:CGPointMake(11,8)]; [pulse addLineToPoint:CGPointMake(14,19)];
                [pulse addLineToPoint:CGPointMake(17,11)]; [pulse addLineToPoint:CGPointMake(19,14)]; [pulse addLineToPoint:CGPointMake(22,14)];
            } else {
                [pulse moveToPoint:CGPointMake(2,16)]; [pulse addLineToPoint:CGPointMake(12,16)];
                [pulse addLineToPoint:CGPointMake(17,10)]; [pulse addLineToPoint:CGPointMake(22,22)];
                [pulse addLineToPoint:CGPointMake(28,8)]; [pulse addLineToPoint:CGPointMake(34,16)]; [pulse addLineToPoint:CGPointMake(49,16)];
            }
            [[ink colorWithAlphaComponent:on ? .96 : .78] setStroke]; pulse.lineWidth=thumb ? 1.65 : 1.5; [pulse stroke];
            [ink setFill];
            for (NSInteger i=0;i<2;i++) {
                CGFloat x=thumb ? (i ? 20.5 : 5) : (i ? 43 : 7), y=thumb ? 14 : 16;
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-1.4,y-1.4,2.8,2.8)] fill];
            }
        } else if (mintTheme) {
            // Translucent glass lens, separate bubbles and curved specular glints.
            UIBezierPath *lens=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r,3,3) cornerRadius:(size.height-6)/2];
            [[UIColor colorWithWhite:1 alpha:on ? .12 : .08] setFill]; [lens fill];
            [[(thumb ? p[0] : UIColor.whiteColor) colorWithAlphaComponent:on ? .56 : .42] setStroke]; lens.lineWidth=.85; [lens stroke];
            UIBezierPath *sheen=[UIBezierPath bezierPath];
            [sheen moveToPoint:CGPointMake(0,thumb ? 12 : 14)];
            [sheen addCurveToPoint:CGPointMake(size.width,4) controlPoint1:CGPointMake(size.width*.3,1) controlPoint2:CGPointMake(size.width*.7,12)];
            [sheen addLineToPoint:CGPointMake(size.width,0)]; [sheen addLineToPoint:CGPointZero]; [sheen closePath];
            [[UIColor colorWithWhite:1 alpha:on ? .22 : .13] setFill]; [sheen fill];
            const CGPoint thumbCenters[]={{9,10},{17.5,17.5},{18,6.5}};
            const CGFloat thumbRadii[]={4.2,4,2.1};
            const CGPoint trackCenters[]={{9,19},{21,9},{34,19},{44,11}};
            const CGFloat trackRadii[]={4,2.5,4.5,3};
            for (NSUInteger i=0;i<(thumb ? 3u : 4u);i++) {
                CGPoint center=thumb ? thumbCenters[i] : trackCenters[i];
                CGFloat radius=thumb ? thumbRadii[i] : trackRadii[i];
                UIBezierPath *bubble=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(center.x-radius,center.y-radius,radius*2,radius*2)];
                [[UIColor colorWithWhite:1 alpha:on ? .19 : .10] setFill]; [bubble fill];
                [[(thumb ? p[0] : UIColor.whiteColor) colorWithAlphaComponent:on ? .76 : .63] setStroke]; bubble.lineWidth=.9; [bubble stroke];
                UIBezierPath *glint=[UIBezierPath bezierPathWithArcCenter:center radius:radius*.66 startAngle:M_PI endAngle:1.5*M_PI clockwise:YES];
                [[UIColor colorWithWhite:1 alpha:on ? .98 : .8] setStroke]; glint.lineWidth=1.1; [glint stroke];
            }
        } else if (liquidTheme) {
            // Quiet system-toggle silhouette: luminous rim and crescent, no bubbles.
            UIBezierPath *rim=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r,1.2,1.2) cornerRadius:(size.height-2.4)/2];
            [[UIColor colorWithWhite:1 alpha:thumb ? .88 : .38] setStroke]; rim.lineWidth=.9; [rim stroke];
            UIBezierPath *bevel=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r,2.4,2.4) cornerRadius:(size.height-4.8)/2];
            [[PSColor(.10,.20,.16) colorWithAlphaComponent:thumb ? .12 : .09] setStroke]; bevel.lineWidth=.8; [bevel stroke];
            if (thumb) {
                CGPoint center=CGPointMake(13.5,13.5);
                for (NSInteger i=0;i<3;i++) {
                    UIBezierPath *shade=[UIBezierPath bezierPathWithArcCenter:center radius:10.8-i*.65 startAngle:.12*M_PI endAngle:.84*M_PI clockwise:YES];
                    [[PSColor(.16,.25,.21) colorWithAlphaComponent:.055-i*.012] setStroke]; shade.lineWidth=1; [shade stroke];
                }
                UIBezierPath *crescent=[UIBezierPath bezierPathWithArcCenter:center radius:10.5 startAngle:1.08*M_PI endAngle:1.79*M_PI clockwise:YES];
                [[UIColor colorWithWhite:1 alpha:.96] setStroke]; crescent.lineWidth=1.8; crescent.lineCapStyle=kCGLineCapRound; [crescent stroke];
            } else {
                UIBezierPath *reflection=[UIBezierPath bezierPath];
                [reflection moveToPoint:CGPointMake(8,8)];
                [reflection addCurveToPoint:CGPointMake(43,8) controlPoint1:CGPointMake(16,3.5) controlPoint2:CGPointMake(35,3.5)];
                [[UIColor colorWithWhite:1 alpha:on ? .38 : .31] setStroke]; reflection.lineWidth=1; reflection.lineCapStyle=kCGLineCapRound; [reflection stroke];
            }
        } else if (thumb && eyeTheme) {
            // Original compact eye motifs; geometry stays in the nominal 27 pt art.
            CGContextSaveGState(c); CGContextTranslateCTM(c,13.5,13.5);
            UIColor *ink=[PSColor(.025,.008,.015) colorWithAlphaComponent:on ? .98 : .82];
            [ink setStroke];
            UIBezierPath *iris=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-11.3,-11.3,22.6,22.6)];
            iris.lineWidth=1.2; [iris stroke];
            UIBezierPath *ring=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-7.1,-7.1,14.2,14.2)];
            ring.lineWidth=.65; [ring stroke];
            [ink setFill];
            if ([theme isEqualToString:@"sharingan3"]) {
                // Three separated comma-shaped tomoe around a clean round pupil.
                for (NSInteger i=0;i<3;i++) {
                    CGContextSaveGState(c); CGContextRotateCTM(c,i*2*M_PI/3);
                    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-1.8,-8.9,3.6,3.6)] fill];
                    UIBezierPath *tail=[UIBezierPath bezierPath];
                    [tail moveToPoint:CGPointMake(.5,-8.8)];
                    [tail addCurveToPoint:CGPointMake(5.2,-6.8) controlPoint1:CGPointMake(2.5,-9.2) controlPoint2:CGPointMake(4.5,-8)];
                    [tail addCurveToPoint:CGPointMake(.9,-5.6) controlPoint1:CGPointMake(3.6,-7) controlPoint2:CGPointMake(2.4,-4.8)];
                    [tail closePath]; [tail fill]; CGContextRestoreGState(c);
                }
            } else if ([theme isEqualToString:@"mangekyo3"]) {
                // Three swept blades, not the legacy six-petal pinwheel.
                for (NSInteger i=0;i<3;i++) {
                    CGContextSaveGState(c); CGContextRotateCTM(c,i*2*M_PI/3);
                    UIBezierPath *blade=[UIBezierPath bezierPath];
                    [blade moveToPoint:CGPointMake(0,-2.2)];
                    [blade addCurveToPoint:CGPointMake(1.8,-10.5) controlPoint1:CGPointMake(-4.8,-4.6) controlPoint2:CGPointMake(-3,-9.3)];
                    [blade addCurveToPoint:CGPointMake(8.8,-3.8) controlPoint1:CGPointMake(5.5,-10.1) controlPoint2:CGPointMake(8.7,-7.4)];
                    [blade addCurveToPoint:CGPointMake(1.8,-.5) controlPoint1:CGPointMake(5.7,-6.3) controlPoint2:CGPointMake(4.3,-2.8)];
                    [blade closePath]; [blade fill]; CGContextRestoreGState(c);
                }
            } else {
                // Six radial points with a red inner iris and black central pupil.
                UIBezierPath *star=[UIBezierPath bezierPath];
                for (NSInteger i=0;i<12;i++) {
                    CGFloat angle=-M_PI_2+i*M_PI/6, radius=i%2 ? 4.7 : 10.5;
                    CGPoint point=CGPointMake(cos(angle)*radius,sin(angle)*radius);
                    if (i==0) [star moveToPoint:point]; else [star addLineToPoint:point];
                }
                [star closePath]; [star fill];
                [(on ? p[1] : PSColor(.30,.055,.075)) setFill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-4.1,-4.1,8.2,8.2)] fill];
            }
            [ink setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.6,-2.6,5.2,5.2)] fill];
            CGContextRestoreGState(c);
        } else if (thumb) {
            // Six curved petals form a pinwheel; its asymmetric center makes rotation legible.
            CGPoint center = CGPointMake(13.5,13.5);
            for (NSInteger i=0;i<6;i++) {
                CGContextSaveGState(c);
                CGContextTranslateCTM(c,center.x,center.y);
                CGContextRotateCTM(c,i*M_PI/3);
                UIBezierPath *petal = [UIBezierPath bezierPath];
                [petal moveToPoint:CGPointMake(0,-1)];
                [petal addCurveToPoint:CGPointMake(0,-10) controlPoint1:CGPointMake(-9,-8) controlPoint2:CGPointMake(3,-12)];
                [petal addCurveToPoint:CGPointMake(0,-1) controlPoint1:CGPointMake(6,-7) controlPoint2:CGPointMake(5,-3)];
                [[p[i%2] colorWithAlphaComponent:on ? .72 : .33] setFill]; [petal fill];
                CGContextRestoreGState(c);
            }
            [[UIColor whiteColor] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.5,10.5,6,6)] fill];
            [p[0] setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(12,11.5,2.5,2.5)] fill];
        } else {
            // Flowing orbital ribbon, constellations, and theme-specific motifs.
            UIBezierPath *wave = [UIBezierPath bezierPath];
            [wave moveToPoint:CGPointMake(-4,25)];
            [wave addCurveToPoint:CGPointMake(57,5) controlPoint1:CGPointMake(16,-5) controlPoint2:CGPointMake(34,40)];
            [[UIColor colorWithWhite:1 alpha:on ? .26 : .12] setStroke]; wave.lineWidth=5; [wave stroke];
            for (NSInteger i=0;i<7;i++) {
                CGFloat x=5+((i*13)%43), y=5+((i*7)%21);
                CGFloat radius = [theme isEqualToString:@"firefly"] ? 1.4 : .8;
                [[UIColor colorWithWhite:1 alpha:on ? .72 : .25] setFill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x,y,radius*2,radius*2)] fill];
            }
            if ([theme isEqualToString:@"sakura"]) {
                for (NSInteger j=0;j<5;j++) {
                    CGContextSaveGState(c); CGContextTranslateCTM(c,12,14); CGContextRotateCTM(c,j*2*M_PI/5);
                    [[UIColor colorWithWhite:1 alpha:.5] setFill];
                    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2,-7,4,7)] fill]; CGContextRestoreGState(c);
                }
            }
            if ([theme isEqualToString:@"rainbow"]) {
                for (NSInteger j=0;j<6;j++) {
                    [[UIColor colorWithHue:j/6.0 saturation:.8 brightness:1 alpha:.4] setStroke];
                    UIBezierPath *arc=[UIBezierPath bezierPathWithArcCenter:CGPointMake(25,34) radius:14+j*2 startAngle:M_PI endAngle:2*M_PI clockwise:YES];
                    arc.lineWidth=2; [arc stroke];
                }
            }
        }
        [[UIColor colorWithWhite:1 alpha:.30] setStroke];
        UIBezierPath *border=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r,.5,.5) cornerRadius:(size.height-1)/2];
        border.lineWidth=1; [border stroke];
    }];
}

static inline NSCache<NSString *, UIImage *> *PSImageCache(void) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache=[NSCache new]; cache.totalCostLimit=24*1024*1024; cache.countLimit=48; });
    return cache;
}
static inline void PSClearImageCache(void) { [PSImageCache() removeAllObjects]; }

// Shared import/runtime limits are based on ImageIO's actual content type, never a suffix.
static const NSUInteger PSAssetStaticMaxBytes = 16 * 1024 * 1024;
static const NSUInteger PSAssetGIFMaxBytes = 35 * 1024 * 1024;
static const size_t PSAssetDecodedMaxBytes = 12 * 1024 * 1024;
static inline BOOL PSAssetIsHEIF(CFStringRef type) {
    return type && (CFEqual(type,CFSTR("public.heic")) || CFEqual(type,CFSTR("public.heif")));
}
static inline NSUInteger PSAssetByteLimit(CFStringRef type, BOOL allowHEIF) {
    if (!type) return 0;
    if (CFEqual(type,CFSTR("com.compuserve.gif"))) return PSAssetGIFMaxBytes;
    if (CFEqual(type,CFSTR("public.png")) || CFEqual(type,CFSTR("public.jpeg")) || (allowHEIF && PSAssetIsHEIF(type))) return PSAssetStaticMaxBytes;
    return 0;
}
static inline BOOL PSAssetFileUnchanged(const struct stat *a, const struct stat *b) {
    return S_ISREG(b->st_mode) && a->st_dev==b->st_dev && a->st_ino==b->st_ino && a->st_size==b->st_size &&
        a->st_mtimespec.tv_sec==b->st_mtimespec.tv_sec && a->st_mtimespec.tv_nsec==b->st_mtimespec.tv_nsec &&
        a->st_ctimespec.tv_sec==b->st_ctimespec.tv_sec && a->st_ctimespec.tv_nsec==b->st_ctimespec.tv_nsec;
}
// Snapshot one already-open regular file. Detect growth, truncation and replacement;
// store/allocate at most 35MiB, with one extra EOF probe to detect a grown file.
static inline NSData *PSReadBoundedAssetFD(int fd) {
    struct stat before, after;
    if (fstat(fd,&before) || !S_ISREG(before.st_mode) || before.st_size<=0 || before.st_size>(off_t)PSAssetGIFMaxBytes) return nil;
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)before.st_size];
    size_t offset=0;
    while (offset<data.length) {
        ssize_t n=read(fd,(uint8_t *)data.mutableBytes+offset,data.length-offset);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) return nil;
        offset+=(size_t)n;
    }
    uint8_t extra; ssize_t n;
    do { n=read(fd,&extra,1); } while (n<0 && errno==EINTR);
    if (n!=0 || fstat(fd,&after) || !PSAssetFileUnchanged(&before,&after)) return nil;
    return data;
}
// ALL metadata is checked before ANY thumbnail decode (including HEIC conversion).
static inline BOOL PSAssetMetadataOK(CGImageSourceRef source, NSUInteger length, BOOL allowHEIF) {
    if (!source || CGImageSourceGetStatus(source)!=kCGImageStatusComplete) return NO;
    CFStringRef type=CGImageSourceGetType(source);
    NSUInteger limit=PSAssetByteLimit(type,allowHEIF);
    size_t count=CGImageSourceGetCount(source);
    if (!limit || !length || length>limit || !count || count>120 || (PSAssetIsHEIF(type) && count!=1)) return NO;
    double total=0;
    for (size_t i=0;i<count;i++) {
        if (CGImageSourceGetStatusAtIndex(source,i)!=kCGImageStatusComplete) return NO;
        id props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,i,NULL));
        if (![props isKindOfClass:NSDictionary.class]) return NO;
        id width=props[(id)kCGImagePropertyPixelWidth], height=props[(id)kCGImagePropertyPixelHeight];
        if (![width isKindOfClass:NSNumber.class] || ![height isKindOfClass:NSNumber.class]) return NO;
        double w=[width doubleValue], h=[height doubleValue];
        if (!isfinite(w) || !isfinite(h) || w<1 || h<1 || w>4096 || h>4096 || floor(w)!=w || floor(h)!=h || w*h>16000000) return NO;
        total+=w*h; if (total>96000000) return NO;
        id gif=props[(id)kCGImagePropertyGIFDictionary];
        if (gif && ![gif isKindOfClass:NSDictionary.class]) return NO;
        id delay=gif[(id)kCGImagePropertyGIFUnclampedDelayTime] ?: gif[(id)kCGImagePropertyGIFDelayTime];
        if (delay && ![delay isKindOfClass:NSNumber.class]) return NO;
    }
    return YES;
}
static inline BOOL PSAssetAccumulateDecoded(CGImageRef image, size_t edge, size_t *cost) {
    if (!image || *cost>PSAssetDecodedMaxBytes) return NO;
    size_t w=CGImageGetWidth(image), h=CGImageGetHeight(image), row=CGImageGetBytesPerRow(image);
    if (!w || !h || w>edge || h>edge || !row || row>(PSAssetDecodedMaxBytes-*cost)/h) return NO;
    *cost+=row*h; return YES;
}

// UUID.ext only. Files are opened relative to a verified directory, never via a
// user-controlled path; O_NOFOLLOW and fstat reject symlinks and non-regular files.
static inline BOOL PSValidAssetName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length>48) return NO;
    NSString *ext=name.pathExtension.lowercaseString;
    if (![@[@"png",@"jpg",@"jpeg",@"gif"] containsObject:ext]) return NO;
    return [[NSUUID alloc] initWithUUIDString:name.stringByDeletingPathExtension] != nil;
}
static inline UIImage *PSSafeImage(NSString *name) {
    if (!PSValidAssetName(name)) return nil;
    UIImage *cached=[PSImageCache() objectForKey:name]; if (cached) return cached;
    // Failure sentinel avoids repeated disk I/O for missing/corrupt assets.
    NSString *failureKey=[@"invalid:" stringByAppendingString:name];
    if ([PSImageCache() objectForKey:failureKey]) return nil;
    int dir=PSOpenGlobalReadOnly(PSResourceDirectory,YES), fd=-1;
    // Authorization/initial directory absence must not poison the image cache.
    if (dir<0) return nil;
    struct stat ds;
    if (fstat(dir,&ds)!=0 || !S_ISDIR(ds.st_mode)) { close(dir); return nil; }
    fd=openat(dir,name.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    int openError=fd<0 ? errno : 0;
    if (fd<0 && PSReadWasDenied(openError)) {
        PSRequestGlobalReadAccess();
        fd=openat(dir,name.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
        if (fd<0 && PSReadWasDenied(errno)) { close(dir); return nil; }
    }
    NSData *data=fd>=0 ? PSReadBoundedAssetFD(fd) : nil;
    if (fd>=0) close(fd); close(dir);
    CGImageSourceRef source=data ? CGImageSourceCreateWithData((__bridge CFDataRef)data,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    UIImage *result=nil; NSUInteger cost=0;
    if (source) {
        size_t count=CGImageSourceGetCount(source);
        // Shared content-type/byte/metadata gate runs before any runtime decode.
        BOOL metadataOK=PSAssetMetadataOK(source,data.length,NO);
        // Reject rather than silently truncating oversized animations.
        if (metadataOK) {
            NSMutableArray<UIImage *> *frames=[NSMutableArray arrayWithCapacity:count];
            NSTimeInterval duration=0;
            NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@160,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceShouldCacheImmediately:@YES};
            BOOL good=YES;
            for (size_t i=0;i<count;i++) {
                CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(source,i,(__bridge CFDictionaryRef)options);
                if (!cg) { good=NO; break; }
                size_t decodedCost=cost;
                if (!PSAssetAccumulateDecoded(cg,160,&decodedCost)) { CGImageRelease(cg); good=NO; break; }
                cost=decodedCost;
                [frames addObject:[UIImage imageWithCGImage:cg scale:2 orientation:UIImageOrientationUp]];
                CGImageRelease(cg);
                id props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,i,NULL));
                id gif=[props isKindOfClass:NSDictionary.class] ? props[(id)kCGImagePropertyGIFDictionary] : nil;
                if (gif && ![gif isKindOfClass:NSDictionary.class]) { good=NO; break; }
                id delay=gif[(id)kCGImagePropertyGIFUnclampedDelayTime] ?: gif[(id)kCGImagePropertyGIFDelayTime];
                if (delay && ![delay isKindOfClass:NSNumber.class]) { good=NO; break; }
                double dt=[delay doubleValue];
                duration+=isfinite(dt) && dt>=.02 ? MIN(dt,10) : .1;
            }
            if (good && frames.count==count) result=count==1 ? frames.firstObject : [UIImage animatedImageWithImages:frames duration:duration];
        }
        CFRelease(source);
    }
    if (result) [PSImageCache() setObject:result forKey:name cost:cost];
    else [PSImageCache() setObject:[UIImage new] forKey:failureKey cost:1];
    return result;
}

// Slot keys: thumbOn / thumbOff / trackOn / trackOff. Invalid assets fall back.
// Capture provenance during the one existing decode; animation/layout never probe files.
static inline UIImage *PSResolvedImageWithOrigin(NSDictionary *preferences, BOOL on, BOOL thumb, BOOL *customOrigin) {
    NSString *slot=thumb ? (on ? @"thumbOn" : @"thumbOff") : (on ? @"trackOn" : @"trackOff");
    UIImage *custom=PSSafeImage(preferences[slot]);
    if (customOrigin) *customOrigin=(custom!=nil);
    if (custom) return custom;
    NSString *theme=PSSelectedTheme(preferences);
    NSString *key=[NSString stringWithFormat:@"vector:%@:%d:%d",theme,on,thumb];
    UIImage *image=[PSImageCache() objectForKey:key];
    if (!image) { image=PSThemeImage(theme,on,thumb); [PSImageCache() setObject:image forKey:key cost:(PSIsEye345Theme(theme) && !thumb ? 64 : 51)*31*16]; }
    return image;
}
// Backwards-compatible entry point for static menu thumbnails and existing callers.
static inline UIImage *PSResolvedImage(NSDictionary *preferences, BOOL on, BOOL thumb) {
    return PSResolvedImageWithOrigin(preferences,on,thumb,NULL);
}
