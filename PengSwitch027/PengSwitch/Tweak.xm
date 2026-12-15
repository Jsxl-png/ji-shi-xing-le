#import "PSTheme.h"
#import "PSRenderer.h"
#import "PSTransitionIntent.h"
#import <objc/runtime.h>

// All decoration is CALayer-only; never replace or reconfigure native visuals,
// state, subviews, targets, gestures, hit testing or accessibility.
static NSDictionary *PSPrefs;
static BOOL PSInactive=NO;
static NSHashTable<UISwitch *> *PSControls;
// Configuration state is main-queue-owned; file I/O and libSandy XPC are not.
static dispatch_queue_t PSLoadQueue;
static BOOL PSLoadInFlight=NO, PSLoadAgain=NO, PSLoadAttempted=NO;
static char PengSwitchCoreDecorationKey, PSGuardKey, PSNativeMutationKey;
@class PengSwitchCoreDecoration;
static void PSUpdate(UISwitch *control, BOOL animated);
static void PSRequestPreferences(BOOL force);
static PengSwitchCoreDecoration *PengSwitchCoreDecorationFor(UISwitch *control);

@interface PengSwitchCoreDecoration : NSObject {
@public
    PSTransitionIntent psIntent;
    BOOL hasRenderedOn;
    BOOL lastRenderedOn;
}
@property(nonatomic,weak) UISwitch *owner;
@property(nonatomic,strong) PengSwitchCoreRenderer *renderer;
@property(nonatomic) BOOL queued;
- (void)nativeValueChanged:(UISwitch *)sender;
- (void)scheduleRefresh;
@end

@implementation PengSwitchCoreDecoration
- (instancetype)init {
    if ((self=[super init])) { _renderer=[PengSwitchCoreRenderer new]; PSIntentInit(&psIntent); }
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
        // A newer drag owns its own end/cancel. Never consume its intent from
        // a queued callback left over from a prior touch.
        if (decoration->psIntent.trackingDepth) return;
        // Two bounded main-queue turns let native setters, synchronous targets,
        // and one queued app writeback settle before the authoritative isOn read.
        if (PSIntentAdvanceTurn(&decoration->psIntent)) {
            [decoration scheduleRefresh]; return;
        }
        BOOL animate=PSIntentTake(&decoration->psIntent);
        UISwitch *owner=decoration.owner;
        // Always reread and apply the settled state. Animation intent only
        // selects motion; it is never a prerequisite for renderer recovery.
        if (owner) PSUpdate(owner,animate);
    });
}
- (void)nativeValueChanged:(UISwitch *)sender {
    // Programmatic sendActions outside a touch gesture is not animation intent.
    if (PSIntentRecordUserEvent(&psIntent) && !psIntent.trackingDepth) [self scheduleRefresh];
    if (!PSPrefs) PSRequestPreferences(YES);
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
        if (decoration) PSIntentCancelTracking(&decoration->psIntent);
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
            PSIntentClear(&decoration->psIntent);
            [decoration.renderer stop]; [decoration.renderer.root removeFromSuperlayer];
            return;
        }
        CALayer *root=decoration.renderer.root;
        BOOL attaching=root.superlayer!=control.layer;
        // A new root starts hidden. Render the current configuration before it
        // can expose stale/empty contents on the native switch.
        if (attaching) {
            root.hidden=YES;
            // A co-resident legacy decoration used z=1000. Never edit its layers.
            root.zPosition=1001;
            [control.layer addSublayer:root];
        }
        BOOL tracking=control.isTracking;
        BOOL shouldHide=control.hidden || control.alpha<=0;
        BOOL appActive=!PSInactive &&
            UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
        BOOL active=!shouldHide && appActive;
        NSString *selectedTheme=PSSelectedTheme(PSPrefs);
        BOOL keepCustom=PSKeepsCustomAppearance(selectedTheme);
        BOOL trackingHide=PSIntentHideRootForTracking(&decoration->psIntent,keepCustom);
        BOOL renderActive=active && !trackingHide;
        BOOL reduce=UIAccessibilityIsReduceMotionEnabled();
        BOOL intentEligible=active && control.enabled && !attaching && !reduce;
        if (!intentEligible) PSIntentClear(&decoration->psIntent);
        BOOL applyAnimated=animated && !tracking && !attaching;
        BOOL renderOn=applyAnimated ? control.isOn :
            PSIntentStaticRefreshState(&decoration->psIntent,control.isOn,
                decoration->lastRenderedOn,decoration->hasRenderedOn,intentEligible);
        BOOL rtl=control.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        [decoration.renderer applyPreferences:PSPrefs on:renderOn bounds:bounds
                                          rtl:rtl enabled:control.enabled active:renderActive
                                     animated:applyAnimated];
        decoration->lastRenderedOn=renderOn;
        decoration->hasRenderedOn=YES;
        // Reveal after applying state. The hidden pass intentionally suppresses
        // artwork loops, so re-evaluate only those loops on a real reveal.
        BOOL wasHidden=root.hidden;
        root.hidden=shouldHide || trackingHide;
        if (wasHidden && !root.hidden && renderActive) [decoration.renderer updateLoops];
    } @finally {
        [CATransaction commit];
        objc_setAssociatedObject(control,&PSGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void PSRefreshAll(BOOL clearIntent) {
    for (UISwitch *control in PSControls.allObjects) {
        PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(control);
        if (decoration && PSInactive) PSIntentCancelTracking(&decoration->psIntent);
        else if (clearIntent && decoration) PSIntentClear(&decoration->psIntent);
        PSUpdate(control,NO);
    }
}
// Publish only the final read. A theme change is not a switch gesture: discard
// old theme layers/animations before the first frame of the newly selected ID.
static void PSApplySnapshot(NSDictionary *snapshot) {
    BOOL themeChanged=![PSSelectedTheme(PSPrefs) isEqualToString:PSSelectedTheme(snapshot)];
    PSPrefs=snapshot;
    PSClearImageCache();
    for (UISwitch *control in PSControls.allObjects) {
        PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(control);
        if (!decoration) continue;
        if (themeChanged && decoration.renderer.root.superlayer) {
            [decoration.renderer stop];
            [decoration.renderer.root removeFromSuperlayer];
            decoration.renderer=[PengSwitchCoreRenderer new];
            decoration->hasRenderedOn=NO;
        } else [decoration.renderer invalidateImages];
    }
    PSRefreshAll(themeChanged);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PengSwitchCoreDidApply" object:nil];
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
                PSApplySnapshot(snapshot);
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
+ (NSString *)runtimeBuild { return @"0.2.8 (11)"; }
+ (NSDictionary *)appliedToSwitch:(UISwitch *)control {
    if (!NSThread.isMainThread || !control || !control.window || PSIsPreview(control)) return nil;
    PengSwitchCoreRenderer *r=PengSwitchCoreDecorationFor(control).renderer;
    NSUInteger i=r.lastOn ? 1u : 0u;
    NSString *key=r.imageKeys.firstObject;
    if (!key || r.root.superlayer!=control.layer || r.root.hidden ||
        !r.tracks[i].contents || !r.thumbs[i].contents) return nil;
    BOOL custom=[r.trackCustomOrigins[i] boolValue] || [r.simpleThumbCustomOrigins[i] boolValue];
    return @{@"theme":key, @"custom":@(custom)};
}
@end

// Public setters own explicit programmatic intent; the tracked-touch wrappers
// suppress UIKit's internal setter/layout recursion until the final touch state.
static NSUInteger PSBeginNativeMutation(UISwitch *control) {
    NSUInteger depth=[objc_getAssociatedObject(control,&PSNativeMutationKey) unsignedIntegerValue];
    objc_setAssociatedObject(control,&PSNativeMutationKey,@(depth+1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return depth;
}
static void PSEndNativeMutation(UISwitch *control, NSUInteger depth) {
    objc_setAssociatedObject(control,&PSNativeMutationKey,depth ? @(depth) : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static PengSwitchCoreDecoration *PengSwitchCoreDecorationFor(UISwitch *control) {
    return objc_getAssociatedObject(control,&PengSwitchCoreDecorationKey);
}
static void PSObserveTrackedValue(UISwitch *control, BOOL before) {
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(control);
    if (decoration) PSIntentRecordObservedChange(&decoration->psIntent,before,control.isOn);
}

%group PSAppSwitch
%hook UISwitch
- (void)layoutSubviews { %orig; PSUpdate(self,NO); }
- (void)didMoveToWindow { %orig; PSUpdate(self,NO); }
- (void)setOn:(BOOL)on animated:(BOOL)animated {
    NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    if (!depth) {
        PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self);
        if (decoration) PSIntentProgrammaticSetter(&decoration->psIntent);
        PSUpdate(self,animated);
    }
}
- (void)setOn:(BOOL)on {
    NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    if (!depth) {
        PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self);
        if (decoration) PSIntentProgrammaticSetter(&decoration->psIntent);
        PSUpdate(self,NO);
    }
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self);
    if (decoration) PSIntentBeginTracking(&decoration->psIntent);
    BOOL before=self.isOn, result=NO; NSUInteger depth=PSBeginNativeMutation(self);
    @try { result=%orig; } @finally { PSEndNativeMutation(self,depth); }
    PSObserveTrackedValue(self,before);
    if (!result && decoration) PSIntentCancelTracking(&decoration->psIntent);
    // Install/restore the decoration on every tracking transition, even when
    // UIKit rejects the begin; this is a static sync, never a touch substitute.
    PSUpdate(self,NO);
    return result;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL before=self.isOn, result=NO; NSUInteger depth=PSBeginNativeMutation(self);
    @try { result=%orig; } @finally { PSEndNativeMutation(self,depth); }
    PSObserveTrackedValue(self,before);
    // A NO return terminates tracking. An end/cancel callback need not follow.
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self);
    if (!result && decoration) PSIntentCancelTracking(&decoration->psIntent);
    PSUpdate(self,NO);
    if (!result && decoration) [decoration scheduleRefresh];
    return result;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self); BOOL before=self.isOn;
    NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    PSObserveTrackedValue(self,before);
    if (decoration) PSIntentEndTracking(&decoration->psIntent);
    // Immediate static settle handles no-token endings. The queued read below
    // remains authoritative after synchronous targets/queued app writeback.
    PSUpdate(self,NO);
    if (decoration) [decoration scheduleRefresh];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self); NSUInteger depth=PSBeginNativeMutation(self);
    @try { %orig; } @finally { PSEndNativeMutation(self,depth); }
    if (decoration) PSIntentCancelTracking(&decoration->psIntent);
    PSUpdate(self,NO);
    if (decoration) [decoration scheduleRefresh];
}
- (void)setEnabled:(BOOL)enabled {
    PengSwitchCoreDecoration *decoration=PengSwitchCoreDecorationFor(self);
    if (decoration && !enabled) PSIntentCancelTracking(&decoration->psIntent);
    else if (decoration) PSIntentClear(&decoration->psIntent);
    %orig; PSUpdate(self,NO);
}
- (void)setHidden:(BOOL)hidden { %orig; PSUpdate(self,NO); }
- (void)setAlpha:(CGFloat)alpha { %orig; PSUpdate(self,NO); }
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
                PSRefreshAll(YES);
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
