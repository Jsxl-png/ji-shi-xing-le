#import "PSTheme.h"
#import <objc/runtime.h>

static NSDictionary *PSPrefs;
static NSUInteger PSGeneration=1;
static BOOL PSInactive=NO;
static NSHashTable *PSLive;
static char PSOverlayKey, PSGuardKey;

@interface PSOverlay : UIView
@property(nonatomic,strong) UIImageView *track;
@property(nonatomic,strong) UIImageView *thumb;
@property(nonatomic,weak) UISwitch *owner;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL lastOn;
@property(nonatomic) BOOL loaded;
@property(nonatomic,copy) NSString *motion;
- (void)refresh;
@end

static void PSUpdate(UISwitch *control);
@implementation PSOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO;
        self.isAccessibilityElement=NO;
        self.accessibilityElementsHidden=YES;
        _track=[UIImageView new]; _thumb=[UIImageView new];
        for (UIImageView *v in @[_track,_thumb]) {
            v.userInteractionEnabled=NO;
            v.contentMode=UIViewContentModeScaleToFill;
            [self addSubview:v];
        }
        _track.clipsToBounds=YES; _thumb.clipsToBounds=YES;
        self.bounds=CGRectMake(0,0,51,31);
    }
    return self;
}
- (void)refresh { if (self.owner) PSUpdate(self.owner); }
@end

static void PSSetPicture(UIImageView *view, UIImage *image, BOOL run) {
    NSArray *frames=image.images;
    if (frames.count>1) {
        if (view.animationImages!=frames) {
            [view stopAnimating]; view.animationImages=frames;
            view.animationDuration=image.duration; view.animationRepeatCount=0;
        }
        view.image=frames.firstObject;
        if (run && !view.isAnimating) [view startAnimating];
        if (!run && view.isAnimating) [view stopAnimating];
    } else {
        [view stopAnimating]; view.animationImages=nil; view.image=image;
    }
}

static void PSUpdate(UISwitch *control) {
    // Constructor-time setters must not trigger preferences, decoding or drawing.
    if (!control.window && !objc_getAssociatedObject(control,&PSOverlayKey)) return;
    if ([objc_getAssociatedObject(control,&PSGuardKey) boolValue]) return;
    objc_setAssociatedObject(control,&PSGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        // First preference read and all UIKit artwork are deferred to real UI work.
        if (!PSPrefs) PSPrefs=PSReadPreferences();
        PSOverlay *overlay=objc_getAssociatedObject(control,&PSOverlayKey);
        CGRect bounds=control.bounds;
        CGFloat ratio=bounds.size.height>0 ? bounds.size.width/bounds.size.height : 0;
        BOOL standard=isfinite(ratio) && fabs(ratio-(51.0/31.0))<.12 && bounds.size.height>=20 && bounds.size.height<=62;
        if (!standard || !PSBool(PSPrefs,@"enabled",YES)) {
            [overlay.track stopAnimating]; [overlay.thumb stopAnimating];
            [overlay.track.layer removeAllAnimations]; [overlay.thumb.layer removeAllAnimations];
            overlay.motion=nil; [overlay removeFromSuperview]; return;
        }
        if (!overlay) {
            overlay=[[PSOverlay alloc] initWithFrame:CGRectZero]; overlay.owner=control;
            objc_setAssociatedObject(control,&PSOverlayKey,overlay,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!PSLive) PSLive=[NSHashTable weakObjectsHashTable];
            [PSLive addObject:overlay];
        }
        if (overlay.superview!=control) [control addSubview:overlay];
        [control bringSubviewToFront:overlay];
        CGRect b=control.bounds;
        CGFloat scale=MIN(b.size.width/51.0,b.size.height/31.0);
        if (!isfinite(scale) || scale<=0) scale=1;
        overlay.transform=CGAffineTransformMakeScale(scale,scale);
        overlay.center=CGPointMake(CGRectGetMidX(b),CGRectGetMidY(b));
        overlay.track.frame=CGRectMake(0,0,51,31); overlay.track.layer.cornerRadius=15.5;
        BOOL right=control.on != (control.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft);
        overlay.thumb.bounds=CGRectMake(0,0,27,27);
        overlay.thumb.center=CGPointMake(right ? 35.5 : 15.5,15.5);
        overlay.thumb.layer.cornerRadius=13.5;
        BOOL run=control.window && control.enabled && !control.hidden && control.alpha>0 && !PSInactive &&
            UIApplication.sharedApplication.applicationState==UIApplicationStateActive && !UIAccessibilityIsReduceMotionEnabled();
        run=run && PSBool(PSPrefs,@"continuous",YES);
        overlay.alpha=control.enabled ? 1 : .45;
        if (!overlay.loaded || overlay.generation!=PSGeneration || overlay.lastOn!=control.on) {
            PSSetPicture(overlay.track,PSResolvedImage(PSPrefs,control.on,NO),run);
            PSSetPicture(overlay.thumb,PSResolvedImage(PSPrefs,control.on,YES),run);
            overlay.loaded=YES; overlay.generation=PSGeneration; overlay.lastOn=control.on;
        } else {
            for (UIImageView *v in @[overlay.track,overlay.thumb]) {
                if (run && v.animationImages.count && !v.isAnimating) [v startAnimating];
                if (!run && v.isAnimating) [v stopAnimating];
            }
        }
        BOOL rotate=PSBool(PSPrefs,@"rotate",YES);
        CGFloat speed=PSSpeed(PSPrefs);
        NSString *motion=[NSString stringWithFormat:@"%d:%d:%.3f",run,rotate,speed];
        if (![overlay.motion isEqualToString:motion]) {
            overlay.motion=motion;
            [overlay.thumb.layer removeAnimationForKey:@"ps.rotate"];
            [overlay.track.layer removeAnimationForKey:@"ps.breathe"];
            if (run) {
                CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
                pulse.fromValue=@1; pulse.toValue=@.72; pulse.duration=speed;
                pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
                [overlay.track.layer addAnimation:pulse forKey:@"ps.breathe"];
                if (rotate) {
                    CABasicAnimation *spin=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                    spin.fromValue=@0; spin.toValue=@(M_PI*2); spin.duration=speed;
                    spin.repeatCount=HUGE_VALF;
                    [overlay.thumb.layer addAnimation:spin forKey:@"ps.rotate"];
                }
            }
        }
    } @finally {
        objc_setAssociatedObject(control,&PSGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void PSRefreshAll(void) {
    for (PSOverlay *overlay in PSLive.allObjects) [overlay refresh];
}
static void PSChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        PSPrefs=nil; PSGeneration++; PSClearImageCache();
        if (PSLive.count) PSRefreshAll();
    });
}

%hook UISwitch
- (void)layoutSubviews { %orig; PSUpdate(self); }
- (void)didMoveToWindow { %orig; PSUpdate(self); }
- (void)setOn:(BOOL)on animated:(BOOL)animated { %orig; PSUpdate(self); }
- (void)setOn:(BOOL)on { %orig; PSUpdate(self); }
- (void)setEnabled:(BOOL)enabled { %orig; PSUpdate(self); }
%end

%ctor {
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PSChanged,PSPreferencesNotification,NULL,CFNotificationSuspensionBehaviorCoalesce);
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UIApplicationDidBecomeActiveNotification,UIAccessibilityReduceMotionStatusDidChangeNotification]) {
            [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if ([note.name isEqualToString:UIApplicationDidBecomeActiveNotification]) PSInactive=NO;
                else if (![note.name isEqualToString:UIAccessibilityReduceMotionStatusDidChangeNotification]) PSInactive=YES;
                PSRefreshAll();
            }];
        }
    }
}
