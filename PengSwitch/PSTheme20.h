#pragma once
// Theme 19 (legacy filename/API): blue bear, one sleeping profile / awake front.
// Geometry: sealed 20261208T0443 SVGs; points, fixed 2x, no assets or runtime I/O.
// OFF bars and ON rim/sweep are the ONLY foreground; neutral is base-only.
static inline UIBezierPath *PSVideoSunTrailOffSilhouettePath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(6.4,15)];
    [p addCurveToPoint:CGPointMake(8.3,10.8) controlPoint1:CGPointMake(5.7,13.2) controlPoint2:CGPointMake(6.6,10.9)];
    [p addCurveToPoint:CGPointMake(9.9,6.5) controlPoint1:CGPointMake(7.4,8.9) controlPoint2:CGPointMake(8,6.9)];
    [p addCurveToPoint:CGPointMake(13.2,9) controlPoint1:CGPointMake(11.8,6.1) controlPoint2:CGPointMake(13.2,7.4)];
    [p addCurveToPoint:CGPointMake(19.8,11.6) controlPoint1:CGPointMake(16,8.6) controlPoint2:CGPointMake(18.5,9.6)];
    [p addCurveToPoint:CGPointMake(21.6,13.8) controlPoint1:CGPointMake(20.6,12.7) controlPoint2:CGPointMake(20.5,13.1)];
    [p addCurveToPoint:CGPointMake(20.9,17) controlPoint1:CGPointMake(22.5,14.4) controlPoint2:CGPointMake(22.2,16.4)];
    [p addCurveToPoint:CGPointMake(12.4,20.4) controlPoint1:CGPointMake(20.2,20.3) controlPoint2:CGPointMake(16.4,21.2)];
    [p addCurveToPoint:CGPointMake(6.4,15) controlPoint1:CGPointMake(9.3,20) controlPoint2:CGPointMake(7.3,18)];
    [p closePath];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailInnerEarPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(9.3,9.4)];
    [p addQuadCurveToPoint:CGPointMake(10.6,8.5) controlPoint:CGPointMake(9.1,8)];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailClosedEyePath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(14,13.9)];
    [p addQuadCurveToPoint:CGPointMake(17,14.2) controlPoint:CGPointMake(15.5,15.6)];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailProfileNosePath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(20.2,13.8)];
    [p addQuadCurveToPoint:CGPointMake(21.5,14.3) controlPoint:CGPointMake(21.3,13.6)];
    [p addQuadCurveToPoint:CGPointMake(20.5,15.2) controlPoint:CGPointMake(21.3,15)];
    [p closePath];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailOnSilhouettePath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(6.2,10.2)];
    [p addCurveToPoint:CGPointMake(7,6.1) controlPoint1:CGPointMake(4.7,9.2) controlPoint2:CGPointMake(5.2,6.6)];
    [p addCurveToPoint:CGPointMake(10.2,7.8) controlPoint1:CGPointMake(8.6,5.5) controlPoint2:CGPointMake(10,6.4)];
    [p addCurveToPoint:CGPointMake(16.8,7.8) controlPoint1:CGPointMake(12.3,7) controlPoint2:CGPointMake(14.7,7)];
    [p addCurveToPoint:CGPointMake(20,6.1) controlPoint1:CGPointMake(17,6.4) controlPoint2:CGPointMake(18.4,5.5)];
    [p addCurveToPoint:CGPointMake(20.8,10.2) controlPoint1:CGPointMake(21.8,6.6) controlPoint2:CGPointMake(22.3,9.2)];
    [p addCurveToPoint:CGPointMake(20.1,19.2) controlPoint1:CGPointMake(22.8,12.6) controlPoint2:CGPointMake(22.5,16.8)];
    [p addCurveToPoint:CGPointMake(6.9,19.2) controlPoint1:CGPointMake(16.7,22.2) controlPoint2:CGPointMake(10.3,22.2)];
    [p addCurveToPoint:CGPointMake(6.2,10.2) controlPoint1:CGPointMake(4.5,16.8) controlPoint2:CGPointMake(4.2,12.6)];
    [p closePath];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailFrontNosePath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(12.6,15.8)];
    [p addQuadCurveToPoint:CGPointMake(14.4,15.8) controlPoint:CGPointMake(13.5,15.3)];
    [p addQuadCurveToPoint:CGPointMake(13.5,16.8) controlPoint:CGPointMake(14.4,16.2)];
    [p addQuadCurveToPoint:CGPointMake(12.6,15.8) controlPoint:CGPointMake(12.6,16.2)];
    [p closePath];
    return p;
}

static inline UIBezierPath *PSVideoSunTrailMouthPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(13.5,16.6)];
    [p addLineToPoint:CGPointMake(13.5,17.4)];
    [p addQuadCurveToPoint:CGPointMake(14.7,17.5) controlPoint:CGPointMake(14.1,18)];
    return p;
}
// Exact t=0 normalized lower edge segment [0.02,0.16], split offline by
// arclength; no runtime path walking or per-frame bitmap work.
static inline UIBezierPath *PSVideoSunTrailStaticSweepPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(5.8745199547,21.2104424599)];
    [p addCurveToPoint:CGPointMake(10.2765933962,25.4836428723) controlPoint1:CGPointMake(6.8959110904,23.2088659330) controlPoint2:CGPointMake(8.3711295636,24.5672365315)]; return p;
}
static inline UIBezierPath *PSVideoSunTrailRestPath(NSUInteger index) {
    UIBezierPath *p=[UIBezierPath bezierPath]; if (index>1) return p;
    [p moveToPoint:CGPointMake(index==0?33:41,15.5)];
    [p addLineToPoint:CGPointMake(index==0?38.2:44.4,15.5)]; return p;
}
static inline UIBezierPath *PSVideoSunTrailUpperRimPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(6.8,7.7)];
    [p addCurveToPoint:CGPointMake(23,2.9) controlPoint1:CGPointMake(10.4,3.8) controlPoint2:CGPointMake(15,2.9)];
    [p addLineToPoint:CGPointMake(35,2.9)]; return p;
}
static inline UIBezierPath *PSVideoSunTrailLowerSweepPath(void) {
    UIBezierPath *p=[UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(5.5,20.4)];
    [p addCurveToPoint:CGPointMake(23,27.3) controlPoint1:CGPointMake(8,26.4) controlPoint2:CGPointMake(14,27.3)];
    [p addCurveToPoint:CGPointMake(45.5,21) controlPoint1:CGPointMake(33,27.3) controlPoint2:CGPointMake(43,27)]; return p;
}
// Literal compatibility metadata, NOT attached as animation keys or old motifs.
// Retained in a reachable real animation's metadata for prior binary scanners.
static inline NSArray<NSString *> *PSVideoSunTrailLegacyMarkers(void) {
    return @[@"ps.track.video.suntrail.starDrift",@"ps.track.video.suntrail.starTwinkle",
             @"ps.track.video.suntrail.trailTravel",@"ps.track.video.suntrail.trailFade",
             @"ps.track.video.suntrail.sheen"];
}
static inline CGFloat PSVideoSunTrailPeriod(BOOL on, CGFloat speed) {
    CGFloat bounded=isfinite(speed)?MIN(8.0,MAX(.6,speed)):2.4;
    return bounded*(on?5.6:6.4)/2.4;
}
static inline void PSVideoSunTrailBase(CGContextRef c, BOOL on) {
    CGRect r=CGRectMake(0,0,51,31);
    CGContextSaveGState(c); [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:15.5] addClip];
    // SVG gradient from (0,0) to (51,31); OFF is exactly flat #71869a.
    PSVideoGradient(c,r,PSVideoThemePalette(@"v_suntrailbear",on),NO);
    CGContextRestoreGState(c);
}
static inline void PSVideoSunTrailTrack(CGContextRef c, BOOL on, BOOL neutral) {
    PSVideoSunTrailBase(c,on); if (neutral) return;
    if (on) {
        PSVideoPaint(PSVideoSunTrailUpperRimPath(),nil,PSVideoColor(0xE1EFFA,.55),.6);
        PSVideoPaint(PSVideoSunTrailStaticSweepPath(),nil,PSVideoColor(0xF3F9FF,.62),.75);
    } else {
        for (NSUInteger i=0;i<2;i++)
            PSVideoPaint(PSVideoSunTrailRestPath(i),nil,PSVideoColor(0xD0DDE7,i==0?.38:.28),1.05);
    }
}
static inline void PSVideoSunTrailThumb(CGContextRef c, BOOL on) {
    PSVideoOval(CGRectMake(.25,.25,26.5,26.5),PSVideoColor(0xF3F6F8,1),PSVideoColor(0xD8E2E9,1),.35);
    PSVideoPaint(on?PSVideoSunTrailOnSilhouettePath():PSVideoSunTrailOffSilhouettePath(),
        PSVideoColor(on?0x799FBD:0x8BA8C0,1),nil,0);
    if (on) {
        // The two SVG A(.75,.9) semicircle pairs are complete filled ellipses.
        UIColor *ink=PSVideoColor(0x304F69,1);
        PSVideoOval(CGRectMake(10.05,13.4,1.5,1.8),ink,nil,0);
        PSVideoOval(CGRectMake(15.45,13.4,1.5,1.8),ink,nil,0);
        PSVideoPaint(PSVideoSunTrailFrontNosePath(),ink,nil,0);
        PSVideoPaint(PSVideoSunTrailMouthPath(),nil,ink,.65);
    } else {
        UIColor *ink=PSVideoColor(0x35536C,1);
        PSVideoPaint(PSVideoSunTrailInnerEarPath(),nil,PSVideoColor(0xC6D6E3,1),.9);
        PSVideoPaint(PSVideoSunTrailClosedEyePath(),nil,ink,1);
        PSVideoPaint(PSVideoSunTrailProfileNosePath(),ink,nil,0);
    }
}
static inline UIImage *PSVideoSunTrailImage(BOOL on, BOOL thumb, BOOL neutral) {
    CGSize size=thumb?CGSizeMake(27,27):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *format=[[UIGraphicsImageRendererFormat alloc] init];
    format.scale=2; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef c=rc.CGContext; CGContextSaveGState(c); CGContextSetShouldAntialias(c,YES);
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,size} cornerRadius:size.height/2] addClip];
        if (thumb) PSVideoSunTrailThumb(c,on); else PSVideoSunTrailTrack(c,on,neutral);
        CGContextRestoreGState(c);
    }];
}
static inline UIImage *PSVideoSunTrailBaseImage(BOOL on) {
    return PSVideoSunTrailImage(on,NO,YES);
}
