#import "PSTheme.h"
#import <objc/runtime.h>

// Decoration is CALayer-only. Never insert/reorder UIView subviews of UISwitch:
// its private visual element and gesture recognizers remain entirely native.
static NSDictionary *PSPrefs;
static NSUInteger PSGeneration=1;
static BOOL PSInactive=NO;
static NSHashTable<UISwitch *> *PSControls;
static char PSDecorationKey, PSGuardKey;
static void PSUpdate(UISwitch *control);

@interface PSDecoration : NSObject
@property(nonatomic,weak) UISwitch *owner;
@property(nonatomic,strong) CALayer *root;
@property(nonatomic,strong) CALayer *track;
@property(nonatomic,strong) CALayer *thumb;
@property(nonatomic,strong) UIImage *trackImage;
@property(nonatomic,strong) UIImage *thumbImage;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL lastOn;
@property(nonatomic) BOOL loaded;
@property(nonatomic) BOOL queued;
@property(nonatomic,copy) NSString *motion;
- (void)nativeValueChanged:(UISwitch *)sender;
- (void)scheduleRefresh;
- (void)stop;
@end

@implementation PSDecoration
- (instancetype)init {
    if ((self=[super init])) {
        _root=[CALayer layer]; _track=[CALayer layer]; _thumb=[CALayer layer];
        _root.name=@"PengSwitch.Decoration"; _root.zPosition=1000;
        _root.bounds=CGRectMake(0,0,51,31);
        _track.frame=CGRectMake(0,0,51,31); _track.cornerRadius=15.5;
        _thumb.bounds=CGRectMake(0,0,27,27); _thumb.cornerRadius=13.5;
        for (CALayer *layer in @[_track,_thumb]) {
            layer.contentsGravity=kCAGravityResize; layer.masksToBounds=YES;
            layer.contentsScale=2; [_root addSublayer:layer];
        }
    }
    return self;
}
- (void)stop {
    [self.track removeAnimationForKey:@"ps.frames"];
    [self.thumb removeAnimationForKey:@"ps.frames"];
    [self.track removeAnimationForKey:@"ps.breathe"];
    [self.thumb removeAnimationForKey:@"ps.rotate"];
    self.motion=nil;
}
- (void)scheduleRefresh {
    if (self.queued) return; self.queued=YES;
    __weak PSDecoration *weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        PSDecoration *strongSelf=weakSelf; if (!strongSelf) return;
        strongSelf.queued=NO;
        UISwitch *owner=strongSelf.owner; if (owner) PSUpdate(owner);
    });
}
- (void)nativeValueChanged:(UISwitch *)sender {
    // User gestures need not call public setOn:. Observe the native event, and
    // resample after all original settings handlers (including rejected changes).
    [self scheduleRefresh];
}
@end

static void PSSetContents(CALayer *layer, UIImage *image) {
    UIImage *first=image.images.firstObject ?: image;
    layer.contents=first.CGImage ? (__bridge id)first.CGImage : nil;
}
static void PSAnimateFrames(CALayer *layer, UIImage *image, BOOL run) {
    [layer removeAnimationForKey:@"ps.frames"];
    if (!run || image.images.count<2) return;
    NSMutableArray *values=[NSMutableArray arrayWithCapacity:image.images.count];
    for (UIImage *frame in image.images) if (frame.CGImage) [values addObject:(__bridge id)frame.CGImage];
    if (values.count<2) return;
    CAKeyframeAnimation *animation=[CAKeyframeAnimation animationWithKeyPath:@"contents"];
    animation.values=values; animation.calculationMode=kCAAnimationDiscrete;
    animation.duration=MAX(.1,image.duration); animation.repeatCount=HUGE_VALF;
    [layer addAnimation:animation forKey:@"ps.frames"];
}

static void PSUpdate(UISwitch *control) {
    if (![NSThread isMainThread]) return;
    PSDecoration *decoration=objc_getAssociatedObject(control,&PSDecorationKey);
    if (!control.window) {
        if (decoration) { [decoration stop]; decoration.root.hidden=YES; }
        return;
    }
    if ([objc_getAssociatedObject(control,&PSGuardKey) boolValue]) return;
    objc_setAssociatedObject(control,&PSGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
        if (!PSControls) PSControls=[NSHashTable weakObjectsHashTable];
        [PSControls addObject:control];
        if (!PSPrefs) PSPrefs=PSReadPreferences();
        CGRect bounds=control.bounds;
        CGFloat ratio=bounds.size.height>0 ? bounds.size.width/bounds.size.height : 0;
        BOOL standard=isfinite(ratio) && fabs(ratio-(51.0/31.0))<.12 && bounds.size.height>=20 && bounds.size.height<=62;
        // Opt in only: no settings saved means the native control stays untouched.
        BOOL enabled=PSBool(PSPrefs,@"enabled",NO);
        if (!enabled || !standard) {
            [decoration stop]; [decoration.root removeFromSuperlayer]; return;
        }
        if (!decoration) {
            decoration=[PSDecoration new]; decoration.owner=control;
            objc_setAssociatedObject(control,&PSDecorationKey,decoration,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control addTarget:decoration action:@selector(nativeValueChanged:) forControlEvents:UIControlEventValueChanged];
        }
        if (decoration.root.superlayer!=control.layer) [control.layer addSublayer:decoration.root];
        CGFloat scale=MIN(bounds.size.width/51.0,bounds.size.height/31.0);
        decoration.root.transform=CATransform3DMakeScale(scale,scale,1);
        decoration.root.position=CGPointMake(CGRectGetMidX(bounds),CGRectGetMidY(bounds));
        BOOL on=control.isOn;
        BOOL right=on != (control.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft);
        decoration.thumb.position=CGPointMake(right ? 35.5 : 15.5,15.5);
        // Reveal the native visual during dragging; never alter its on/enabled,
        // interaction, gesture recognizers, target/action, or accessibility state.
        BOOL tracking=control.isTracking;
        decoration.root.hidden=tracking || control.hidden || control.alpha<=0;
        decoration.root.opacity=control.enabled ? 1 : .45;
        BOOL run=!decoration.root.hidden && control.enabled && !PSInactive &&
            UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
            !UIAccessibilityIsReduceMotionEnabled() && PSBool(PSPrefs,@"continuous",YES);
        BOOL changed=!decoration.loaded || decoration.generation!=PSGeneration || decoration.lastOn!=on;
        if (changed) {
            decoration.trackImage=PSResolvedImage(PSPrefs,on,NO);
            decoration.thumbImage=PSResolvedImage(PSPrefs,on,YES);
            PSSetContents(decoration.track,decoration.trackImage);
            PSSetContents(decoration.thumb,decoration.thumbImage);
            decoration.loaded=YES; decoration.generation=PSGeneration; decoration.lastOn=on;
        }
        BOOL rotate=PSBool(PSPrefs,@"rotate",YES); CGFloat speed=PSSpeed(PSPrefs);
        NSString *motion=[NSString stringWithFormat:@"%d:%d:%.3f",run,rotate,speed];
        if (changed || ![decoration.motion isEqualToString:motion]) {
            [decoration stop]; decoration.motion=motion;
            PSAnimateFrames(decoration.track,decoration.trackImage,run);
            PSAnimateFrames(decoration.thumb,decoration.thumbImage,run);
            if (run) {
                CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
                pulse.fromValue=@1; pulse.toValue=@.72; pulse.duration=speed;
                pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
                [decoration.track addAnimation:pulse forKey:@"ps.breathe"];
                if (rotate) {
                    CABasicAnimation *spin=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                    spin.fromValue=@0; spin.toValue=@(M_PI*2); spin.duration=speed;
                    spin.repeatCount=HUGE_VALF;
                    [decoration.thumb addAnimation:spin forKey:@"ps.rotate"];
                }
            }
        }
    } @finally {
        [CATransaction commit];
        objc_setAssociatedObject(control,&PSGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void PSRefreshAll(void) {
    for (UISwitch *control in PSControls.allObjects) PSUpdate(control);
}
static void PSChanged(CFNotificationCenterRef center,void *observer,CFStringRef name,const void *object,CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        PSPrefs=nil; PSGeneration++; PSClearImageCache(); PSRefreshAll();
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
        // No screen access, decoding, view construction, or UIKit initialization.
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
