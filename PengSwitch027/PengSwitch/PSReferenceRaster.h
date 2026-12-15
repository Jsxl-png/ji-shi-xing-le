#pragma once

#import "PSReferenceData.h"
#include <string.h>
static inline const PSRefScene *PSRefSceneFor(NSString *theme, BOOL on, BOOL thumb) {
    if (!PSIsReferenceTheme(theme)) return NULL;
    NSUInteger i=[PSReferenceThemeNames() indexOfObject:theme];
    return &PSRefScenes[4*i+(on ? 2 : 0)+(thumb ? 1 : 0)];
}
static inline NSArray<UIColor *> *PSReferenceThemePalette(NSString *theme, BOOL on) {
    const PSRefScene *sc=PSRefSceneFor(theme,on,NO); if (!sc) return nil;
    const PSRefOp *o=&PSRefOps[PSRefGroups[sc->first].first];
    return @[PSReferenceRGB(o->fill,1),PSReferenceRGB(o->end,1)];
}
static inline CGFloat PSRefDiameter(NSString *theme) {
    return ([theme isEqualToString:@"ref_square"] || [theme isEqualToString:@"ref_onoff"]) ? 31 : 27;
}
static inline BOOL PSRefRight(NSString *theme, BOOL on, BOOL rtl) {
    (void)theme; return on!=rtl;
}
static inline UIBezierPath *PSRefPath(const PSRefOp *o) {
    CGFloat x=o->x,y=o->y,u=o->u,v=o->v;
    if(o->op=='r')return [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x,y,u,v) cornerRadius:o->r];
    if(o->op=='e')return [UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-u,y-v,2*u,2*v)];
    UIBezierPath *p=[UIBezierPath bezierPath];
    if(o->op=='l'){[p moveToPoint:CGPointMake(x,y)];[p addLineToPoint:CGPointMake(u,v)];return p;}
    const float *a=PSRefPathData+o->path;
    for(;;){
        int tag=(int)*a++;
        switch(tag){
            case 0:[p closePath];break;
            case 1:[p moveToPoint:CGPointMake(a[0],a[1])];a+=2;break;
            case 2:[p addLineToPoint:CGPointMake(a[0],a[1])];a+=2;break;
            case 3:[p addQuadCurveToPoint:CGPointMake(a[2],a[3]) controlPoint:CGPointMake(a[0],a[1])];a+=4;break;
            case 4:[p addCurveToPoint:CGPointMake(a[4],a[5]) controlPoint1:CGPointMake(a[0],a[1]) controlPoint2:CGPointMake(a[2],a[3])];a+=6;break;
            default:return p;
        }
    }
}
static inline void PSRefPaint(const PSRefOp *o, CGContextRef ctx, BOOL rtl) {
    CGContextSaveGState(ctx); CGContextSetAlpha(ctx,o->alpha);
    if(o->op=='t'){
        NSString *str=[NSString stringWithUTF8String:o->text];
        NSDictionary *attrs=@{NSFontAttributeName:[UIFont systemFontOfSize:o->v weight:UIFontWeightHeavy],NSForegroundColorAttributeName:PSReferenceRGB(o->fill,1)};
        CGSize size=[str sizeWithAttributes:attrs];
        CGContextTranslateCTM(ctx,o->x,o->y);
        CGContextScaleCTM(ctx,(rtl?-1:1)*o->u/MAX(1,size.width),1);
        [str drawAtPoint:CGPointMake(-size.width/2,-size.height/2) withAttributes:attrs];
    } else {
        UIBezierPath *path=PSRefPath(o);
        if(o->fill && o->fill!=o->end){
            CGRect b=path.bounds; CGContextSaveGState(ctx); [path addClip];
            NSArray *cs=@[(__bridge id)PSReferenceRGB(o->fill,1).CGColor,(__bridge id)PSReferenceRGB(o->end,1).CGColor];
            CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
            CGGradientRef g=CGGradientCreateWithColors(rgb,(__bridge CFArrayRef)cs,NULL);
            if(g){CGContextDrawLinearGradient(ctx,g,CGPointMake(0,CGRectGetMinY(b)),CGPointMake(0,CGRectGetMaxY(b)),0);CGGradientRelease(g);}
            CGColorSpaceRelease(rgb); CGContextRestoreGState(ctx);
        } else if(o->fill){[PSReferenceRGB(o->fill,1) setFill];[path fill];}
        if(o->stroke && o->width>0){path.lineWidth=o->width;path.lineCapStyle=kCGLineCapRound;path.lineJoinStyle=kCGLineJoinRound;[PSReferenceRGB(o->stroke,1) setStroke];[path stroke];}
    }
    CGContextRestoreGState(ctx);
}
static inline BOOL PSRefTransient(const char *k){return !strcmp(k,"scan") || !strncmp(k,"splash",6);}
// -2: only the first static group (or transparent); -1: complete; otherwise a single group.
static inline UIImage *PSRefRaster(NSString *theme, BOOL on, BOOL thumb, NSInteger which, BOOL rtl) {
    const PSRefScene *scene=PSRefSceneFor(theme,on,thumb); if(!scene)return nil;
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once,^{cache=[NSCache new];cache.countLimit=160;cache.totalCostLimit=5*1024*1024;});
    NSString *key=[NSString stringWithFormat:@"%@-%d-%d-%ld-%d",theme,on,thumb,(long)which,rtl];
    UIImage *hit=[cache objectForKey:key];if(hit)return hit;
    CGFloat side=PSRefDiameter(theme); CGSize size=thumb?CGSizeMake(side,side):CGSizeMake(51,31);
    UIGraphicsImageRendererFormat *fmt=[UIGraphicsImageRendererFormat defaultFormat];fmt.opaque=NO;fmt.scale=3;
    UIGraphicsImageRenderer *canvas=[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    UIImage *img=[canvas imageWithActions:^(UIGraphicsImageRendererContext *rc){
        CGContextRef ctx=rc.CGContext;
        if(thumb)CGContextTranslateCTM(ctx,(side-27)/2,(side-27)/2);
        else [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,51,31) cornerRadius:[theme isEqualToString:@"ref_square"]?7.55:15.5] addClip];
        for(int i=0;i<scene->count;i++){
            const PSRefGroup *g=&PSRefGroups[scene->first+i];
            if(which==-2 && (i!=0 || strcmp(g->key,"base")))continue;
            if(which==-1 && PSRefTransient(g->key))continue;
            if(which>=0 && which!=i)continue;
            for(int j=0;j<g->count;j++)PSRefPaint(&PSRefOps[g->first+j],ctx,rtl);
        }
    }];
    if(img)[cache setObject:img forKey:key cost:(NSUInteger)(size.width*size.height*36)];return img;
}
static inline UIImage *PSReferenceThemeImage(NSString *theme, BOOL on, BOOL thumb, BOOL neutral){
    return PSRefRaster(theme,on,thumb,neutral?-2:-1,NO);
}
