// Offline repair candidate support. Native views are never hidden/reordered.
#ifndef LSBG_REPAIR_SUPPORT_H
#define LSBG_REPAIR_SUPPORT_H
#include <math.h>
#include <string.h>
#include <stdlib.h>
static inline int LSBGFiniteRectValues(double x, double y, double w, double h) {
    return isfinite(x) && isfinite(y) && isfinite(w) && isfinite(h) && w > 0 && h > 0;
}
static inline int LSBGOrderedPlanes(long b, long f, double bz, double fz) {
    return b >= 0 && f > b && isfinite(bz) && isfinite(fz) && bz <= fz;
}
#ifdef __OBJC__
static BOOL LSBGRectOK(CGRect r) {
    return LSBGFiniteRectValues(r.origin.x, r.origin.y, r.size.width, r.size.height);
}
static const char *LSBGType(const char *t) {
    if (!t) return "";
    while (*t && strchr("rnNoORV", *t)) ++t;
    return t;
}
// Only known zero-argument object getters; no speculative ivar/KVC traversal.
static UIView *LSBGViewGetter(id object, NSString *name) {
    @try {
        SEL sel = NSSelectorFromString(name);
        if (!object || ![object respondsToSelector:sel]) return nil;
        NSMethodSignature *sig = [object methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments != 2 || *LSBGType(sig.methodReturnType) != '@') return nil;
        id v = ((id(*)(id,SEL))objc_msgSend)(object, sel);
        return [v isKindOfClass:UIView.class] ? v : nil;
    } @catch (__unused NSException *e) { return nil; }
}
static BOOL LSBGViewVisible(UIView *v) {
    if (!v || !v.window || v.window.screen != UIScreen.mainScreen || !LSBGRectOK(v.bounds)) return NO;
    NSUInteger depth = 0;
    for (UIView *p = v; p; p = p.superview) {
        if (++depth > 64 || p.hidden || !isfinite(p.alpha) || p.alpha < .02) return NO;
    }
    CGRect r = [v convertRect:v.bounds toView:v.window];
    CGRect clipped = CGRectIntersection(r, v.window.bounds);
    return LSBGRectOK(clipped);
}
static UIView *LSBGDirectBranch(UIView *v, UIView *parent) {
    for (NSUInteger n=0; v && n<64; ++n, v=v.superview)
        if (v.superview == parent) return v;
    return nil;
}
static BOOL LSBGLowerBackgroundSafe(NSArray<UIView *> *roots) {
    NSMutableArray *pending=[roots mutableCopy]; NSUInteger visited=0;
    while (pending.count) {
        if (++visited>128) return NO;
        UIView *v=pending.lastObject; [pending removeLastObject];
        if (!isfinite(v.alpha)) return NO;
        if (v.hidden || v.alpha<.02) continue;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UILabel.class]) return NO;
        NSString *name=NSStringFromClass(v.class);
        for (NSString *token in @[@"Clock",@"Date",@"Widget",@"Complication",@"Notification",@"Icon",@"Module",@"Button",@"Label",@"ScenePresentation",@"LayerHost"])
            if ([name containsString:token]) return NO;
        if (pending.count+v.subviews.count>128) return NO;
        [pending addObjectsFromArray:v.subviews];
    }
    return YES;
}
// A validated bracket, not a replacement for a device composition observation.
// Insert immediately ABOVE the known native background and BELOW its foreground.
static BOOL LSBGMountBracket(UIView *surface, UIView *owner, UIView *background, UIView *foreground) {
    if (!surface || !owner || !background || !foreground || background == owner ||
        ![background isDescendantOfView:owner] || ![foreground isDescendantOfView:owner] ||
        !LSBGViewVisible(owner) || !LSBGViewVisible(background)) return NO;
    UIView *parent = background.superview;
    UIView *front = LSBGDirectBranch(foreground, parent);
    if (!parent || !front || front == background) return NO;
    NSArray *children = parent.subviews;
    NSUInteger b = [children indexOfObjectIdenticalTo:background];
    NSUInteger f = [children indexOfObjectIdenticalTo:front];
    if (b == NSNotFound || f == NSNotFound || !LSBGOrderedPlanes((long)b,(long)f,background.layer.zPosition,front.layer.zPosition)) return NO;
    CGRect rect = [background convertRect:background.bounds toView:parent];
    CGRect coverage = CGRectIntersection([background convertRect:background.bounds toView:owner], owner.bounds);
    if (!LSBGRectOK(rect) || !LSBGRectOK(coverage) || coverage.size.width < owner.bounds.size.width*.85 || coverage.size.height < owner.bounds.size.height*.85) return NO;
    // A lower native foreground could show through translucent wallpaper. Do not cover it.
    NSMutableArray *lower=[NSMutableArray array];
    for (NSUInteger i=0;i<b;i++) if (children[i]!=surface) [lower addObject:children[i]];
    if (!LSBGLowerBackgroundSafe(lower) || !LSBGLowerBackgroundSafe(@[background])) return NO;
    for (NSUInteger i=b+1;i<children.count;i++) {
        UIView *v = children[i];
        if (v == surface || v.hidden || v.alpha < .02) continue;
        if (!isfinite(v.layer.zPosition) || v.layer.zPosition < background.layer.zPosition) return NO;
    }
    surface.userInteractionEnabled = NO;
    surface.frame = rect;
    surface.layer.zPosition = background.layer.zPosition;
    if (surface.superview != parent) [parent insertSubview:surface aboveSubview:background];
    else {
        NSUInteger s = [parent.subviews indexOfObjectIdenticalTo:surface];
        NSUInteger currentB = [parent.subviews indexOfObjectIdenticalTo:background];
        if (s != currentB + 1) [parent insertSubview:surface aboveSubview:background];
    }
    return YES;
}
#endif
#endif
