#pragma once
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <math.h>

#import "PSGlobalAccess.h"

// Header-only API shared by the injected runtime and Preferences preview.

static inline NSArray<NSString *> *PSThemeNames(void) {
    return @[@"purple", @"blue", @"red", @"pink", @"green", @"aurora", @"sunset", @"sakura", @"nebula", @"firefly", @"rainbow", @"coral", @"sharingan3", @"mangekyo3", @"mangekyo6"];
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
static inline CGFloat PSThumbScale(NSDictionary *prefs) {
    id n = prefs[@"thumbScale"];
    double scale = [n isKindOfClass:NSNumber.class] ? [n doubleValue] : 1.0;
    return isfinite(scale) ? MIN(1.4, MAX(0.6, scale)) : 1.0;
}
static inline NSString *PSSelectedTheme(NSDictionary *d) {
    id t = d[@"theme"];
    return [t isKindOfClass:NSString.class] && [PSThemeNames() containsObject:t] ? t : @"purple";
}
static inline UIColor *PSColor(CGFloat r, CGFloat g, CGFloat b) {
    return [UIColor colorWithRed:r green:g blue:b alpha:1];
}
static inline NSArray<UIColor *> *PSPalette(NSString *theme) {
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
    return @[PSColor(.38,.16,.83), PSColor(.88,.57,1)];
}

// Original small vector artwork. No bundled assets or third-party artwork.
// Track is 51 x 31 pt, thumb is 27 x 27 pt; callers may scale proportionally.
static inline UIImage *PSThemeImage(NSString *theme, BOOL on, BOOL thumb) {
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
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef grad = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(__bridge id)a.CGColor,(__bridge id)b.CGColor], NULL);
        CGContextDrawLinearGradient(c,grad,CGPointZero,CGPointMake(size.width,size.height),0);
        CGGradientRelease(grad); CGColorSpaceRelease(space);
        if (thumb && eyeTheme) {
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
    NSData *data=nil;
    struct stat st;
    if (fd>=0 && fstat(fd,&st)==0 && S_ISREG(st.st_mode) && st.st_size>0 && st.st_size<=16*1024*1024) {
        NSMutableData *buffer=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
        size_t offset=0;
        while (offset<buffer.length) {
            ssize_t n=read(fd,(uint8_t *)buffer.mutableBytes+offset,buffer.length-offset);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) break;
            offset+=(size_t)n;
        }
        if (offset==buffer.length) data=buffer;
    }
    if (fd>=0) close(fd); close(dir);
    CGImageSourceRef source=data ? CGImageSourceCreateWithData((__bridge CFDataRef)data,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    UIImage *result=nil; NSUInteger cost=0;
    if (source) {
        size_t count=CGImageSourceGetCount(source);
        CFStringRef type=CGImageSourceGetType(source);
        BOOL goodType=type && (CFEqual(type,CFSTR("public.png")) || CFEqual(type,CFSTR("public.jpeg")) || CFEqual(type,CFSTR("com.compuserve.gif")));
        // Inspect every original frame BEFORE asking ImageIO to decode a thumbnail.
        // Metadata is untrusted: no coercion of strings, NaN, fractions or containers.
        BOOL metadataOK=goodType && count>0 && count<=120;
        double totalPixels=0;
        for (size_t i=0; metadataOK && i<count; i++) {
            id props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,i,NULL));
            if (![props isKindOfClass:NSDictionary.class]) { metadataOK=NO; break; }
            id width=props[(id)kCGImagePropertyPixelWidth], height=props[(id)kCGImagePropertyPixelHeight];
            if (![width isKindOfClass:NSNumber.class] || ![height isKindOfClass:NSNumber.class]) { metadataOK=NO; break; }
            double w=[width doubleValue], h=[height doubleValue];
            if (!isfinite(w) || !isfinite(h) || w<1 || h<1 || w>4096 || h>4096 || floor(w)!=w || floor(h)!=h || w*h>16000000) { metadataOK=NO; break; }
            totalPixels+=w*h;
            if (totalPixels>96000000) metadataOK=NO;
        }
        // Reject rather than silently truncating oversized animations.
        if (metadataOK) {
            NSMutableArray<UIImage *> *frames=[NSMutableArray arrayWithCapacity:count];
            NSTimeInterval duration=0;
            NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@160,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceShouldCacheImmediately:@YES};
            BOOL good=YES;
            for (size_t i=0;i<count;i++) {
                CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(source,i,(__bridge CFDictionaryRef)options);
                if (!cg) { good=NO; break; }
                size_t bytes=CGImageGetBytesPerRow(cg)*CGImageGetHeight(cg);
                if (bytes>12*1024*1024-cost) { CGImageRelease(cg); good=NO; break; }
                cost+=bytes;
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
static inline UIImage *PSResolvedImage(NSDictionary *preferences, BOOL on, BOOL thumb) {
    NSString *slot=thumb ? (on ? @"thumbOn" : @"thumbOff") : (on ? @"trackOn" : @"trackOff");
    UIImage *custom=PSSafeImage(preferences[slot]);
    if (custom) return custom;
    NSString *theme=PSSelectedTheme(preferences);
    NSString *key=[NSString stringWithFormat:@"vector:%@:%d:%d",theme,on,thumb];
    UIImage *image=[PSImageCache() objectForKey:key];
    if (!image) { image=PSThemeImage(theme,on,thumb); [PSImageCache() setObject:image forKey:key cost:51*31*16]; }
    return image;
}
