#import "PSTheme.h"
#import "PSRenderer.h"
#import <objc/runtime.h>

// All decoration is CALayer-only; never replace or reconfigure native visuals,
// state, subviews, targets, gestures, hit testing or accessibility.
static NSDictionary *PSPrefs;
static BOOL PSInactive=NO;
static NSHashTable<UISwitch *> *PSControls;
// Configuration state is main-queue-owned; file I/O and libSandy XPC are not.
static dispatch_queue_t PSLoadQueue;
static BOOL PSLoadInFlight=NO, PSLoadAgain=NO, PSLoadAttempted=NO;
static char PengSwitchCoreDecorationKey, PSGuardKey, PSNativeMutationKey, PSUserTrackingKey, PSUserCommitPendingKey;
static void PSUpdate(UISwitch *control, BOOL animated);
static void PSRequestPreferences(BOOL force);

@interface PengSwitchCoreDecoration : NSObject
@property(nonatomic,weak) UISwitch *owner;
@property(nonatomic,strong) PengSwitchCoreRenderer *renderer;
@property(nonatomic) BOOL queued;
- (void)nativeValueChanged:(UISwitch *)sender;
- (void)scheduleRefresh;
@end

@implementation PengSwitchCoreDecoration
- (instancetype)init {
    if ((self=[super init])) _renderer=[PengSwitchCoreRenderer new];
    return self;
}
- (void)scheduleRefresh {
    if (self.queued) return;
    self.queued=YES;
    __weak PengSwitchCoreDecoration *weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        PengSwitchCoreDecoration *decoration=weakSelf;
        if (!decoration) return;
        decoration.queued=NO;
        // A UISwitch can publish its tentative isOn during tracking. Hold the
        // decoration at the last committed state until UIKit finishes the touch.
        UISwitch *owner=decoration.owner;
        if (!owner) return;
        if (owner.isTracking || [objc_getAssociatedObject(owner,&PSUserTrackingKey) boolValue]) {
            __weak PengSwitchCoreDecoration *retry=decoration;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(NSEC_PER_MSEC*10)),dispatch_get_main_queue(),^{
                [retry scheduleRefresh];
            });
            return;
        }
        // Allow the app's ValueChanged targets and immediate main-queue
        // write-backs to finish before consuming the switch's committed state.
        NSTimeInterval deadline=[objc_getAssociatedObject(owner,&PSUserCommitPendingKey) doubleValue];
        NSTimeInterval remaining=deadline-CACurrentMediaTime();
        if (remaining>0) {
            __weak PengSwitchCoreDecoration *retry=decoration;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(remaining*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                [retry scheduleRefresh];
            });
            return;
        }
        // Native target callbacks may synchronously invoke setOn/layout. The
        // pending barrier protects this single final animated state commit.
        objc_setAssociatedObject(owner,&PSUserCommitPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(owner,&PSUserTrackingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PSUpdate(owner,YES);
    });
}
- (void)nativeValueChanged:(UISwitch *)sender {
    if (!PSPrefs) PSRequestPreferences(YES);
    [self scheduleRefresh];
}
@end

static BOOL PSIsPreview(UISwitch *control) {
    Class preview=NSClassFromString(@"PSPreviewSwitch");
    return preview && [control isKindOfClass:preview];
}

static void PSUpdate(UISwitch *control, BOOL animated) {
    if (!NSThread.isMainThread || PSIsPreview(control)) return;
    if ([objc_getAssociatedObject(control,&PSNativeMutationKey) unsignedIntegerValue]) return;
    if ([objc_getAssociatedObject(control,&PSGuardKey) boolValue]) return;
    PengSwitchCoreDecoration *decoration=objc_getAssociatedObject(control,&PengSwitchCoreDecorationKey);
    if (!control.window) {
        [decoration.renderer stop]; decoration.renderer.root.hidden=YES;
        return;
    }
    objc_setAssociatedObject(control,&PSGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
        if (!PSControls) PSControls=[NSHashTable weakObjectsHashTable];
        [PSControls addObject:control];
        if (!PSPrefs) PSRequestPreferences(NO);
        CGRect bounds=control.bounds;
        CGFloat ratio=bounds.size.height>0 ? bounds.size.width/bounds.size.height : 0;
        BOOL standard=isfinite(ratio) && fabs(ratio-(51.0/31.0))<.12 &&
            bounds.size.height>=20 && bounds.size.height<=62;
        // Observe events even after a failed initial load, without adding a
        // decoration layer until enabled. This is also the retry trigger.
        if (!decoration) {
            decoration=[PengSwitchCoreDecoration new]; decoration.owner=control;
            objc_setAssociatedObject(control,&PengSwitchCoreDecorationKey,decoration,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            // UIControl does not retain targets; the association owns this target.
            // Re-enabling/re-layout never adds a second target/action registration.
            [control addTarget:decoration action:@selector(nativeValueChanged:) forControlEvents:UIControlEventValueChanged];
        }
        // Opt-in only; removing our root completely restores the native control.
        if (!PSBool(PSPrefs,@"enabled",NO) || !standard) {
            [decoration.renderer stop]; [decoration.renderer.root removeFromSuperlayer];
            return;
        }
        CALayer *root=decoration.renderer.root;
        BOOL attaching=root.superlayer!=control.layer;
        if (attaching) [control.layer addSublayer:root];
        BOOL tracking=control.isTracking ||
            [objc_getAssociatedObject(control,&PSUserTrackingKey) boolValue];
        BOOL commitPending=objc_getAssociatedObject(control,&PSUserCommitPendingKey)!=nil;
        BOOL keepCustom=PSKeepsCustomAppearance(PSSelectedTheme(PSPrefs));
        root.hidden=(tracking && !keepCustom) || control.hidden || control.alpha<=0;
        BOOL appActive=!PSInactive &&
            UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
        // Do not consume UISwitch's provisional or just-committed state. A
        // private queued callback clears the barrier and renders the final value.
        if (tracking || commitPending) {
            if (!appActive || UIAccessibilityIsReduceMotionEnabled()) [decoration.renderer stop];
            return;
        }
        BOOL active=!root.hidden && appActive;
        BOOL rtl=control.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        [decoration.renderer applyPreferences:PSPrefs on:control.isOn bounds:bounds
                                          rtl:rtl enabled:control.enabled active:active
                                     animated:animated && !attaching];
    } @finally {
        [CATransaction commit];
        objc_setAssociatedObject(control,&PSGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void PSRefreshAll(void) {
    for (UISwitch *control in PSControls.allObjects) PSUpdate(control,NO);
}
static void PSRequestPreferences(BOOL force) {
    // Only callers on the main queue inspect lifecycle/load flags or PSPrefs.
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PSRequestPreferences(force); });
        return;
    }
    if (PSInactive || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    if (PSLoadInFlight) { if (force) PSLoadAgain=YES; return; }
    // A failed nil snapshot is retryable by an event/foreground notification,
    // never permanently cached as {}, and never retried on every layout.
    if (!force && (PSPrefs || PSLoadAttempted)) return;
    PSLoadAttempted=YES; PSLoadInFlight=YES;
    if (!PSLoadQueue) PSLoadQueue=dispatch_queue_create("com.penggg.dynamicswitch.preferences",DISPATCH_QUEUE_SERIAL);
    dispatch_async(PSLoadQueue, ^{
        @autoreleasepool {
            // Preflight BOTH fixed paths on this background queue. A successful
            // open, not libSandy's status, proves access; close every descriptor.
            int preferenceFile=PSOpenGlobalReadOnly(PSPreferencesPath,NO);
            if (preferenceFile>=0) close(preferenceFile);
            int directory=PSOpenGlobalReadOnly(PSResourceDirectory,YES);
            if (directory>=0) close(directory);
            NSDictionary *read=PSReadPreferences();
            NSDictionary *snapshot=[read isKindOfClass:NSDictionary.class] ? [read copy] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                PSLoadInFlight=NO;
                if (PSLoadAgain) {
                    PSLoadAgain=NO;
                    PSRequestPreferences(YES); // Do not publish a superseded read.
                    return;
                }
                // Settings publishes both local and Darwin signals. Never
                // interrupt a live toggle for an identical second delivery.
                if (!PSPrefs || ![PSPrefs isEqualToDictionary:snapshot]) {
                    BOOL themeChanged=![PSSelectedTheme(PSPrefs) isEqualToString:PSSelectedTheme(snapshot)];
                    PSPrefs=snapshot;
                    PSClearImageCache();
                    for (UISwitch *control in PSControls.allObjects) {
                        PengSwitchCoreDecoration *decoration=objc_getAssociatedObject(control,&PengSwitchCoreDecorationKey);
                        if (!decoration) continue;
                        if (themeChanged && decoration.renderer.root.superlayer) {
                            [decoration.renderer stop];
                            [decoration.renderer.root removeFromSuperlayer];
                            decoration.renderer=[PengSwitchCoreRenderer new];
                        } else [decoration.renderer invalidateImages];
                    }
                    PSRefreshAll();
                } else {
                    // A duplicate signal must not consume an event as a static write.
                    for (UISwitch *control in PSControls.allObjects) {
                        PengSwitchCoreDecoration *decoration=objc_getAssociatedObject(control,&PengSwitchCoreDecorationKey);
                        [decoration scheduleRefresh];
                    }
                }
                [[NSNotificationCenter defaultCenter] postNotificationName:@"PengSwitchCoreDidApply" object:nil];
            });
        }
    });
}
static void PSChanged(CFNotificationCenterRef center,void *observer,CFStringRef name,const void *object,CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{ PSRequestPreferences(YES); });
}

// In-process status only: inspect the actual control and its attached images,
// never the catalogue, live preview or the preferences file.
@interface PengSwitchCoreStatus : NSObject
+ (NSString *)runtimeBuild;
+ (NSDictionary *)appliedToSwitch:(UISwitch *)control;
@end
@implementation PengSwitchCoreStatus
+ (NSString *)runtimeBuild { return @"0.2.9 (14)"; }
+ (NSDictionary *)appliedToSwitch:(UISwitch *)control {
    if (!NSThread.isMainThread || !control || !control.window || PSIsPreview(control)) return nil;
    if (objc_getAssociatedObject(control,&PSUserTrackingKey) || objc_getAssociatedObject(control,&PSUserCommitPendingKey)) return nil;
    PengSwitchCoreRenderer *r=((PengSwitchCoreDecoration *)objc_getAssociatedObject(control,&PengSwitchCoreDecorationKey)).renderer;
    NSUInteger i=r.lastOn ? 1u : 0u;
    NSString *key=r.imageKeys.firstObject;
    if (!key || r.root.superlayer!=control.layer || r.root.hidden ||
        !r.tracks[i].contents || !r.thumbs[i].contents) return nil;
    BOOL custom=[r.trackCustomOrigins[i] boolValue] || [r.simpleThumbCustomOrigins[i] boolValue];
    return @{@"theme":key, @"custom":@(custom)};
}
@end

// Native setters can synchronously call one another or layoutSubviews. Suppress
// intermediate refreshes so only the outer public setter decides animation intent.
static NSUInteger PSBeginNativeMutation(UISwitch *control) {
    NSUInteger depth=[objc_getAssociatedObject(control,&PSNativeMutationKey) unsignedIntegerValue];
    objc_setAssociatedObject(control,&PSNativeMutationKey,@(depth+1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return depth;
}
static void PSEndNativeMutation(UISwitch *control, NSUInteger depth) {
    objc_setAssociatedObject(control,&PSNativeMutationKey,depth ? @(depth) : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%group PSAppSwitch
%hook UISwitch
- (void)layoutSubviews { %orig; PSUpdate(self,YES); }
- (void)didMoveToWindow { %orig; PSUpdate(self,NO); }
- (void)setOn:(BOOL)on animated:(BOOL)animated {
    NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    if (!depth) PSUpdate(self,animated);
}
- (void)setOn:(BOOL)on {
    NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    if (!depth) PSUpdate(self,NO);
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    objc_setAssociatedObject(self,&PSUserTrackingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL result=%orig;
    if (!result) objc_setAssociatedObject(self,&PSUserTrackingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    return %orig;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    // Set this BEFORE UIKit dispatches ValueChanged / target-action from %orig.
    objc_setAssociatedObject(self,&PSUserCommitPendingKey,@(CACurrentMediaTime()+.08),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    objc_setAssociatedObject(self,&PSUserTrackingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    PengSwitchCoreDecoration *decoration=objc_getAssociatedObject(self,&PengSwitchCoreDecorationKey);
    [decoration scheduleRefresh];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    objc_setAssociatedObject(self,&PSUserCommitPendingKey,@(CACurrentMediaTime()+.08),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    objc_setAssociatedObject(self,&PSUserTrackingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    PengSwitchCoreDecoration *decoration=objc_getAssociatedObject(self,&PengSwitchCoreDecorationKey);
    [decoration scheduleRefresh];
}
- (void)setEnabled:(BOOL)enabled { %orig; PSUpdate(self,NO); }
%end
%end

%ctor {
    @autoreleasepool {
        // UIKit-linked daemons and extension processes must not install hooks or
        // observers. SpringBoard and ordinary applications both have .app roots.
        if (![NSBundle.mainBundle.bundlePath.pathExtension.lowercaseString isEqualToString:@"app"]) return;
        %init(PSAppSwitch);
        // No decoding, screen access, UI construction or preference I/O in ctor.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PSChanged,PSPreferencesNotification,NULL,CFNotificationSuspensionBehaviorCoalesce);
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UIApplicationDidBecomeActiveNotification,UIAccessibilityReduceMotionStatusDidChangeNotification]) {
            [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if ([note.name isEqualToString:UIApplicationDidBecomeActiveNotification]) {
                    PSInactive=NO; PSRequestPreferences(YES);
                } else if (![note.name isEqualToString:UIAccessibilityReduceMotionStatusDidChangeNotification]) PSInactive=YES;
                PSRefreshAll();
            }];
        }
        // Settings can commit while the Darwin notification is coalesced.
        // Reuse the global file reader; never adopt a preview dictionary.
        [nc addObserverForName:@"PengSwitchCoreCommit" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            PSRequestPreferences(YES);
        }];
        // The queued callback, not ctor, checks UIKit activation and starts I/O.
        dispatch_async(dispatch_get_main_queue(), ^{ PSRequestPreferences(NO); });
    }
}
