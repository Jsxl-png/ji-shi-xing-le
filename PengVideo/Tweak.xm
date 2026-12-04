// SpringBoard runtime only. Build with ARC, UIKit, AVFoundation and Foundation.
// Rootless does not relocate /var/mobile data. No preferences/build files here.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <dispatch/dispatch.h>
#import <math.h>

static NSString *const PVPreferencesPath = @"/var/mobile/Library/Preferences/com.penggg.lockvideo.plist";
static const char *PVReloadNotification = "com.penggg.lockvideo/Reload";
static char PVSurfaceAssociationKey;
static char PVPlayerStatusContext;
static char PVLooperStatusContext;
static void PVReconcile(void);
static void PVRefreshSystemState(void);

@interface PVVideoSurface : UIView
@property(nonatomic, strong) AVQueuePlayer *queue;
@property(nonatomic, strong) AVPlayerLooper *looper;
@property(nonatomic, strong) AVPlayerLayer *videoLayer;
@property(nonatomic, copy) NSString *sourcePath;
@property(nonatomic, copy) NSDictionary *sourceFingerprint;
@property(nonatomic, strong) NSMutableArray *notificationTokens;
@property(nonatomic) BOOL failed;
@property(nonatomic) BOOL observingQueue;
@property(nonatomic) BOOL observingLooper;
@property(nonatomic) BOOL rootAppearanceSaved;
@property(nonatomic, weak) UIView *appearanceRoot;
@property(nonatomic, strong) UIColor *savedBackgroundColor;
@property(nonatomic) BOOL savedOpaque;
- (void)configurePath:(NSString *)path enabled:(BOOL)enabled volume:(float)volume force:(BOOL)force;
- (void)setPlaybackRequested:(BOOL)requested;
- (void)disposePlayer;
- (void)restoreRootAppearance;
@end

static __weak UIViewController *PVHomeController;
static __weak UIViewController *PVLockController;
static BOOL PVEnabled = YES, PVLockEnabled = YES, PVHomeEnabled = YES;
static float PVLockVolume = 0, PVHomeVolume = 0;
static NSString *PVLockPath, *PVHomePath;
static BOOL PVHomeVisible = NO, PVCoverVisible = NO;
static BOOL PVLocked = YES, PVScreenOn = NO;
static int PVDisplayToken = NOTIFY_TOKEN_INVALID;
static int PVBlankToken = NOTIFY_TOKEN_INVALID;
static int PVLockToken = NOTIFY_TOKEN_INVALID;
static int PVReloadToken = NOTIFY_TOKEN_INVALID;
static BOOL PVAudioConfigured = NO;
static BOOL PVAudioInterrupted = NO, PVAudioResumeAllowed = YES;
static int PVFrontmostToken = NOTIFY_TOKEN_INVALID;
static dispatch_source_t PVPlaybackWatchdog;
static NSMutableArray *PVProcessObservers;
static void PVUpdateWatchdog(BOOL active);

static float PVVolume(id value) {
    if (![value respondsToSelector:@selector(floatValue)]) return 0;
    float number = [value floatValue];
    return isfinite(number) ? fmaxf(0, fminf(1, number)) : 0;
}
static BOOL PVBool(NSDictionary *dictionary, NSString *key, BOOL fallback) {
    id value = dictionary[key];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}
static NSString *PVPath(id value, NSString *fallback) {
    if ([value isKindOfClass:NSString.class] && [value length] == 0) return @"";
    return [value isKindOfClass:NSString.class] && [value isAbsolutePath] ? value : fallback;
}
static id PVSharedObject(NSString *className) {
    Class cls = NSClassFromString(className);
    SEL selector = NSSelectorFromString(@"sharedInstance");
    if (![cls respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(cls, selector);
}
static BOOL PVReadBool(id object, NSString *name, BOOL *result) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return NO;
    *result = ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
    return YES;
}
static id PVReadObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}
static BOOL PVFrontmostAllowsWallpaper(void) {
    UIApplication *application = UIApplication.sharedApplication;
    SEL frontSelector = NSSelectorFromString(@"_accessibilityFrontMostApplication");
    if ([application respondsToSelector:frontSelector]) {
        id front = ((id (*)(id, SEL))objc_msgSend)(application, frontSelector);
        if (!front) return YES; // Home/Cover Sheet has no foreground SBApplication.
        id identifier = PVReadObject(front, @"bundleIdentifier");
        return [identifier isKindOfClass:NSString.class] &&
               [identifier isEqualToString:@"com.apple.springboard"];
    }
    id workspace = PVSharedObject(@"SBMainWorkspace");
    if ([workspace respondsToSelector:NSSelectorFromString(@"currentApplication")]) {
        id front = PVReadObject(workspace, @"currentApplication");
        if (!front) return YES;
        id identifier = PVReadObject(front, @"bundleIdentifier");
        return [identifier isKindOfClass:NSString.class] &&
               [identifier isEqualToString:@"com.apple.springboard"];
    }
    // Fail closed when neither guarded private query exists. Appearance alone
    // is not sufficient: SpringBoard's icon hierarchy can stay mounted in apps.
    return NO;
}
static BOOL PVConfigureAudio(void) {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (PVAudioConfigured && [session.category isEqualToString:AVAudioSessionCategoryAmbient]) return YES;
    NSError *error = nil;
    BOOL ok = [session setCategory:AVAudioSessionCategoryAmbient
                              mode:AVAudioSessionModeDefault
                           options:AVAudioSessionCategoryOptionMixWithOthers
                             error:&error];
    // Ambient mixes inherently. Some builds reject an explicit mix flag for
    // an inherently mixing category; retry Ambient alone, never Playback.
    if (!ok) ok = [session setCategory:AVAudioSessionCategoryAmbient
                                 mode:AVAudioSessionModeDefault options:0 error:&error];
    if (ok) ok = [session setActive:YES error:&error];
    PVAudioConfigured = ok;
    if (!ok) NSLog(@"[PengVideo] Ambient audio session unavailable: %@", error);
    // Never deactivate SpringBoard's process-wide audio session on pause.
    return ok;
}

@implementation PVVideoSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.clipsToBounds = YES;
        self.hidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _notificationTokens = [NSMutableArray new];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.videoLayer.frame = self.bounds;
    [CATransaction commit];
}
- (void)restoreRootAppearance {
    if (!self.rootAppearanceSaved) return;
    UIView *root = self.appearanceRoot;
    // Do not overwrite a background another component changed in the meantime.
    if (root && [root.backgroundColor isEqual:UIColor.clearColor]) {
        root.backgroundColor = self.savedBackgroundColor;
        root.opaque = self.savedOpaque;
    }
    self.appearanceRoot = nil;
    self.savedBackgroundColor = nil;
    self.rootAppearanceSaved = NO;
}
- (void)disposePlayer {
    [self.queue pause];
    self.hidden = YES;
    [self restoreRootAppearance];
    for (id token in self.notificationTokens) {
        [NSNotificationCenter.defaultCenter removeObserver:token];
    }
    [self.notificationTokens removeAllObjects];
    if (self.observingQueue) {
        [self.queue removeObserver:self forKeyPath:@"status" context:&PVPlayerStatusContext];
        self.observingQueue = NO;
    }
    if (self.observingLooper) {
        [self.looper removeObserver:self forKeyPath:@"status" context:&PVLooperStatusContext];
        self.observingLooper = NO;
    }
    [self.looper disableLooping];
    self.looper = nil;
    self.videoLayer.player = nil;
    [self.videoLayer removeFromSuperlayer];
    self.videoLayer = nil;
    [self.queue removeAllItems];
    self.queue = nil;
    self.sourcePath = nil;
    self.sourceFingerprint = nil;
    self.failed = NO;
}
- (void)configurePath:(NSString *)path enabled:(BOOL)enabled volume:(float)volume force:(BOOL)force {
    if (!enabled || path.length == 0) {
        [self disposePlayer];
        return;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attributes = [fm attributesOfItemAtPath:path error:nil];
    NSDictionary *fingerprint = attributes ? @{
        @"size": attributes[NSFileSize] ?: @0,
        @"mtime": attributes[NSFileModificationDate] ?: NSDate.distantPast,
        @"inode": attributes[NSFileSystemFileNumber] ?: @0
    } : nil;
    BOOL sameFingerprint = self.sourceFingerprint == fingerprint ||
                           [self.sourceFingerprint isEqualToDictionary:fingerprint];
    if (!force && [self.sourcePath isEqualToString:path] && sameFingerprint) {
        self.queue.volume = volume; // Live slider update; preserve loop/time.
        return;
    }
    [self disposePlayer];
    self.sourcePath = path;
    self.sourceFingerprint = fingerprint;
    BOOL directory = NO;
    if (![fm fileExistsAtPath:path isDirectory:&directory] || directory ||
        ![fm isReadableFileAtPath:path] || [attributes fileSize] == 0) {
        self.failed = YES;
        NSLog(@"[PengVideo] Video file missing, empty or unreadable");
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    self.queue = [AVQueuePlayer queuePlayerWithItems:@[]];
    self.queue.volume = volume;
    self.queue.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
    self.queue.automaticallyWaitsToMinimizeStalling = YES;
    self.videoLayer = [AVPlayerLayer playerLayerWithPlayer:self.queue];
    self.videoLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.videoLayer.frame = self.bounds;
    [self.layer addSublayer:self.videoLayer];
    self.looper = [AVPlayerLooper playerLooperWithPlayer:self.queue templateItem:item];
    [self.queue addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&PVPlayerStatusContext];
    self.observingQueue = YES;
    [self.looper addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&PVLooperStatusContext];
    self.observingLooper = YES;

    // A looper creates copies of its template. Filter global item notifications
    // by queue membership instead of observing only the (never played) template.
    __weak PVVideoSurface *weakSelf = self;
    id token = [NSNotificationCenter.defaultCenter
        addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification
                   object:nil queue:NSOperationQueue.mainQueue
               usingBlock:^(NSNotification *note) {
        PVVideoSurface *surface = weakSelf;
        if (!surface || ![surface.queue.items containsObject:note.object]) return;
        surface.failed = YES;
        [surface.queue pause];
        surface.hidden = YES;
        [surface restoreRootAppearance];
        NSError *error = note.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
        NSLog(@"[PengVideo] Video playback failed (%@:%ld)", error.domain, (long)error.code);
    }];
    [self.notificationTokens addObject:token];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if (context == &PVPlayerStatusContext || context == &PVLooperStatusContext) {
        // AVFoundation may issue KVO on a worker queue. Never modify UIKit or
        // player ownership there. Queued callbacks only inspect current state.
        __weak PVVideoSurface *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            PVVideoSurface *surface = weakSelf;
            if (!surface) return;
            PVReconcile();
        });
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)setPlaybackRequested:(BOOL)requested {
    if (self.queue.status == AVPlayerStatusFailed ||
        self.queue.currentItem.status == AVPlayerItemStatusFailed ||
        self.looper.status == AVPlayerLooperStatusFailed) {
        if (!self.failed) {
            NSError *error = self.queue.error ?: self.queue.currentItem.error ?: self.looper.error;
            NSLog(@"[PengVideo] Video cannot play (%@:%ld)", error.domain, (long)error.code);
        }
        self.failed = YES;
    }
    BOOL play = requested && self.queue && !self.failed;
    self.hidden = !play;
    if (play) {
        // Muted wallpapers need no session activation. If ambient setup fails,
        // keep the video silent rather than risk a non-mixing audio category.
        self.queue.muted = self.queue.volume <= 0 || !PVAudioResumeAllowed || !PVConfigureAudio();
        if (self.queue.rate == 0) [self.queue play];
    } else {
        [self.queue pause];
        [self restoreRootAppearance];
    }
}
- (void)dealloc {
    [self disposePlayer];
}
@end

// Prefer an actual wallpaper view when it is inside this controller. Adding the
// video on top of that view's image avoids an opaque static wallpaper covering
// our index-zero fallback. Never hide/alpha-out Apple's wallpaper globally:
// those hosts may be shared by Home, Cover Sheet, transitions and AOD.
static BOOL PVIsWallpaperHost(UIView *view) {
    if ([view isKindOfClass:PVVideoSurface.class]) return NO;
    NSString *name = NSStringFromClass(view.class);
    if ([name rangeOfString:@"Wallpaper"].location == NSNotFound) return NO;
    for (NSString *excluded in @[@"Effect", @"Blur", @"Gradient", @"Overlay", @"Preview", @"Snapshot"]) {
        if ([name rangeOfString:excluded options:NSCaseInsensitiveSearch].location != NSNotFound) return NO;
    }
    return [name hasSuffix:@"WallpaperView"] ||
           [name hasSuffix:@"WallpaperContentView"] ||
           [name hasSuffix:@"WallpaperContainerView"];
}
static UIView *PVFindWallpaper(UIView *root) {
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    NSUInteger cursor = 0;
    while (cursor < pending.count && cursor < 180) {
        UIView *view = pending[cursor++];
        if (PVIsWallpaperHost(view)) return view;
        if ([view isKindOfClass:PVVideoSurface.class]) continue;
        // Bounded breadth-first search: do not walk thousands of icon subviews.
        for (UIView *child in view.subviews) {
            if (pending.count >= 240) break;
            [pending addObject:child];
        }
    }
    return nil;
}
static PVVideoSurface *PVSurface(UIViewController *controller, BOOL create) {
    if (!controller || !controller.isViewLoaded) return nil;
    PVVideoSurface *surface = objc_getAssociatedObject(controller, &PVSurfaceAssociationKey);
    if (!surface && create) {
        surface = [[PVVideoSurface alloc] initWithFrame:controller.view.bounds];
        objc_setAssociatedObject(controller, &PVSurfaceAssociationKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return surface;
}
static void PVMount(UIViewController *controller, PVVideoSurface *surface) {
    if (!controller.isViewLoaded || !surface) return;
    UIView *root = controller.view;
    UIView *host = PVFindWallpaper(root) ?: root;
    if (surface.superview != host) {
        [surface restoreRootAppearance];
        [surface removeFromSuperview];
        if (host == root) [host insertSubview:surface atIndex:0];
        else [host addSubview:surface]; // Above the static image, inside wallpaper only.
    } else if (host == root && root.subviews.firstObject != surface) {
        [root sendSubviewToBack:surface];
    }
    surface.frame = host.bounds;
    [surface setNeedsLayout];
    if (!surface.hidden && host == root && !surface.rootAppearanceSaved) {
        surface.appearanceRoot = root;
        surface.savedBackgroundColor = root.backgroundColor;
        surface.savedOpaque = root.opaque;
        surface.rootAppearanceSaved = YES;
        root.backgroundColor = UIColor.clearColor;
        root.opaque = NO;
    }
}
static void PVApplyConfiguration(BOOL force) {
    PVVideoSurface *home = PVSurface(PVHomeController, YES);
    PVVideoSurface *lock = PVSurface(PVLockController, YES);
    [home configurePath:PVHomePath enabled:(PVEnabled && PVHomeEnabled) volume:PVHomeVolume force:force];
    [lock configurePath:PVLockPath enabled:(PVEnabled && PVLockEnabled) volume:PVLockVolume force:force];
}
static void PVReconcile(void) {
    NSCAssert(NSThread.isMainThread, @"PengVideo must run on the main thread");
    PVVideoSurface *home = PVSurface(PVHomeController, NO);
    PVVideoSurface *lock = PVSurface(PVLockController, NO);
    BOOL showLock = PVEnabled && PVLockEnabled && PVScreenOn && PVCoverVisible && !PVAudioInterrupted;
    BOOL showHome = PVEnabled && PVHomeEnabled && PVScreenOn && !PVAudioInterrupted &&
                    !PVLocked && !PVCoverVisible && PVHomeVisible && PVFrontmostAllowsWallpaper();
    // Pause the losing player FIRST, including its audio, before resuming the
    // winner. A disabled lock wallpaper must not allow Home audio while locked.
    if (!showHome) [home setPlaybackRequested:NO];
    if (!showLock) [lock setPlaybackRequested:NO];
    if (showLock) [lock setPlaybackRequested:YES];
    else if (showHome) [home setPlaybackRequested:YES];
    PVMount(PVHomeController, home);
    PVMount(PVLockController, lock);
    PVUpdateWatchdog((home.queue && !home.hidden) || (lock.queue && !lock.hidden));
}
static void PVUpdateWatchdog(BOOL active) {
    if (!active) {
        if (PVPlaybackWatchdog) dispatch_source_cancel(PVPlaybackWatchdog);
        PVPlaybackWatchdog = nil;
        return;
    }
    if (PVPlaybackWatchdog) return;
    // Lifecycle + Darwin callbacks are primary. This active-playback-only
    // watchdog catches missed front-app/blank notifications; it never runs
    // while both players are paused, so screen-off has no polling wakeups.
    PVPlaybackWatchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(PVPlaybackWatchdog, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2),
                              NSEC_PER_SEC / 2, NSEC_PER_MSEC * 100);
    dispatch_source_set_event_handler(PVPlaybackWatchdog, ^{
        PVRefreshSystemState();
        PVReconcile();
    });
    dispatch_resume(PVPlaybackWatchdog);
}
static void PVReadPreferences(void) {
    NSDictionary *preferences = [NSDictionary dictionaryWithContentsOfFile:PVPreferencesPath];
    if (![preferences isKindOfClass:NSDictionary.class]) preferences = @{};
    PVEnabled = PVBool(preferences, @"enabled", YES);
    PVLockEnabled = PVBool(preferences, @"lockEnabled", YES);
    PVHomeEnabled = PVBool(preferences, @"homeEnabled", YES);
    PVLockVolume = PVVolume(preferences[@"lockVolume"]);
    PVHomeVolume = PVVolume(preferences[@"homeVolume"]);
    PVLockPath = [PVPath(preferences[@"lockPath"], @"/var/mobile/Library/PengLockVideo/lock.mp4") copy];
    PVHomePath = [PVPath(preferences[@"homePath"], @"/var/mobile/Library/PengLockVideo/home.mp4") copy];
}
static void PVRefreshSystemState(void) {
    // Querying the lock manager is preferable to interpreting undocumented
    // numeric states from the lockstate Darwin notification.
    BOOL locked = PVLocked;
    if (PVReadBool(PVSharedObject(@"SBLockScreenManager"), @"isUILocked", &locked)) {
        PVLocked = locked;
    } else {
        // Fail closed: without a supported lock query, Home only starts after
        // Cover Sheet has actually disappeared during this process lifetime.
        if (PVCoverVisible) PVLocked = YES;
    }
    uint64_t state = 0;
    BOOL hasDisplayState = PVDisplayToken != NOTIFY_TOKEN_INVALID &&
                          notify_get_state(PVDisplayToken, &state) == NOTIFY_STATUS_OK;
    if (hasDisplayState) PVScreenOn = state != 0;
    // Backlight API is a guarded fallback when Darwin registration fails.
    if (!hasDisplayState) {
        BOOL on = NO;
        id backlight = PVSharedObject(@"SBBacklightController");
        if (PVReadBool(backlight, @"screenIsOn", &on) || PVReadBool(backlight, @"isScreenOn", &on)) {
            PVScreenOn = on;
        }
    }
    // This supplementary signal catches ordinary blanking independently of
    // display power. No assumptions are made about AOD-specific private APIs.
    uint64_t blank = 0;
    if (PVBlankToken != NOTIFY_TOKEN_INVALID &&
        notify_get_state(PVBlankToken, &blank) == NOTIFY_STATUS_OK && blank == 1) {
        PVScreenOn = NO;
    }
}
static void PVAdoptController(UIViewController *controller, BOOL lock) {
    UIViewController *previous = lock ? PVLockController : PVHomeController;
    if (previous != controller) {
        PVVideoSurface *old = PVSurface(previous, NO);
        [old disposePlayer];
        [old removeFromSuperview];
        if (previous) objc_setAssociatedObject(previous, &PVSurfaceAssociationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (lock) PVLockController = controller;
        else PVHomeController = controller;
    }
    PVApplyConfiguration(NO);
}

// These declarations intentionally contain no private ivars or method layouts.
// Runtime classes/selectors are resolved by Logos, using iOS 16's UIKit hooks.
@interface SBIconController : UIViewController
@end
@interface CSCoverSheetViewController : UIViewController
@end
@interface SpringBoard : UIApplication
@end

%hook SBIconController
- (void)viewDidLoad {
    %orig;
    PVAdoptController((UIViewController *)self, NO);
    PVRefreshSystemState();
    PVReconcile();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    PVAdoptController((UIViewController *)self, NO);
    PVHomeVisible = YES;
    PVRefreshSystemState();
    PVReconcile();
}
- (void)viewWillDisappear:(BOOL)animated {
    // Stop before the transition, not after it (important for Home audio).
    if (PVHomeController == (UIViewController *)self) {
        PVHomeVisible = NO;
        PVReconcile();
    }
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (PVHomeController == (UIViewController *)self) PVReconcile();
}
%end

%hook CSCoverSheetViewController
- (void)viewWillAppear:(BOOL)animated {
    // Set the Cover Sheet gate before %orig can start an animated transition.
    PVAdoptController((UIViewController *)self, YES);
    PVCoverVisible = YES;
    PVLocked = YES;
    PVRefreshSystemState();
    PVReconcile();
    %orig;
    PVReconcile();
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (PVLockController == (UIViewController *)self) {
        PVCoverVisible = NO;
        // If the private lock query is absent, an actual disappearance is our
        // conservative fallback unlock indication; display-off still gates it.
        PVLocked = NO;
        PVRefreshSystemState();
        PVReconcile();
    }
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (PVLockController == (UIViewController *)self) PVReconcile();
}
%end

%group PVFrontDisplayHooks
%hook SpringBoard
- (void)frontDisplayDidChange:(id)display {
    // This selector is hooked only when present on the actual runtime class.
    if (NSThread.isMainThread) [PVSurface(PVHomeController, NO) setPlaybackRequested:NO];
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        PVRefreshSystemState();
        PVReconcile();
    });
}
%end
%end

static void PVInstallAudioObservers(void) {
    if (PVProcessObservers) return;
    PVProcessObservers = [NSMutableArray new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id interruption = [center addObserverForName:AVAudioSessionInterruptionNotification
        object:AVAudioSession.sharedInstance queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
            PVAudioInterrupted = type == AVAudioSessionInterruptionTypeBegan;
            if (!PVAudioInterrupted) {
                PVAudioConfigured = NO;
                NSUInteger options = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
                PVAudioResumeAllowed = (options & AVAudioSessionInterruptionOptionShouldResume) != 0;
            }
            PVRefreshSystemState();
            PVReconcile();
        }];
    [PVProcessObservers addObject:interruption];
    id route = [center addObserverForName:AVAudioSessionRouteChangeNotification
        object:AVAudioSession.sharedInstance queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            if ([note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] ==
                AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
                // Unplugging headphones must not unexpectedly move wallpaper
                // audio to the speaker. A user preferences change can rearm it.
                PVAudioResumeAllowed = NO;
            }
            PVRefreshSystemState();
            PVReconcile();
        }];
    [PVProcessObservers addObject:route];
}

static void PVRegisterNotification(const char *name, int *token, BOOL reload) {
    uint32_t result = notify_register_dispatch(name, token, dispatch_get_main_queue(), ^(int unusedToken) {
        (void)unusedToken;
        if (reload) {
            PVReadPreferences();
            PVAudioResumeAllowed = YES; // Explicit user settings change.
            // Atomic same-path replacements change the inode fingerprint;
            // ordinary slider notifications update volume without restarting.
            PVApplyConfiguration(NO);
        }
        PVRefreshSystemState();
        PVReconcile();
    });
    if (result != NOTIFY_STATUS_OK) {
        *token = NOTIFY_TOKEN_INVALID;
        NSLog(@"[PengVideo] Could not register %s (%u)", name, result);
    }
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        PVReadPreferences(); // Ready before any newly hooked lifecycle method.
        %init;
        Class springBoard = NSClassFromString(@"SpringBoard");
        if (class_getInstanceMethod(springBoard, NSSelectorFromString(@"frontDisplayDidChange:"))) {
            %init(PVFrontDisplayHooks);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            PVInstallAudioObservers();
            PVRegisterNotification("com.apple.iokit.hid.displayStatus", &PVDisplayToken, NO);
            PVRegisterNotification("com.apple.springboard.hasBlankedScreen", &PVBlankToken, NO);
            PVRegisterNotification("com.apple.springboard.lockstate", &PVLockToken, NO);
            PVRegisterNotification("com.apple.springboard.frontmostapplicationchanged", &PVFrontmostToken, NO);
            PVRegisterNotification(PVReloadNotification, &PVReloadToken, YES);
            PVRefreshSystemState();
            PVApplyConfiguration(NO);
            PVReconcile();
        });
    }
}
