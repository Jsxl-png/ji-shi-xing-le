// SpringBoard runtime only. Build with ARC, UIKit, AVFoundation and Foundation.
// Rootless does not relocate /var/mobile data. No preferences/build files here.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const PVPreferencesPath = @"/var/mobile/Library/Preferences/com.penggg.lockvideo.plist";
static const char *PVReloadNotification = "com.penggg.lockvideo/Reload";
static char PVHostSurfacesKey;
static char PVPlayerStatusContext;
static char PVLooperStatusContext;
static char PVLayerReadyContext;
@class PVVideoSurface;
static BOOL PVSettingsProcess = NO;
static void PVReconcileSettings(void);
static void PVReconcile(void);
static void PVRefreshSystemState(void);
static void PVStartRuntime(void);
static PVVideoSurface *PVReconcileCards(BOOL active, BOOL mount);
// Injection happens before UIApplication/UIScreen has finished initializing.
// Every UIKit/player entry point stays inert until a real launch/UI callback.
static BOOL PVLaunchObserved = NO;
static BOOL PVRuntimeInitializing = NO;
static BOOL PVRuntimeReady = NO;
static BOOL PVApplyingConfiguration = NO;
static id PVLaunchObserver;
static id PVActiveObserver;

// A cancellation token also guards background poster work after replacement.
@interface PVPosterRequest : NSObject
@property(atomic) BOOL cancelled;
@property(atomic, strong) AVAssetImageGenerator *generator;
@end
@implementation PVPosterRequest
@end

@interface PVVideoSurface : UIView
@property(nonatomic, strong) AVQueuePlayer *queue;
@property(nonatomic, strong) AVPlayerLooper *looper;
@property(nonatomic, strong) AVPlayerLayer *videoLayer;
@property(nonatomic, strong) UIImageView *posterView;
@property(nonatomic, strong) PVPosterRequest *posterRequest;
@property(nonatomic, copy) NSString *sourcePath;
@property(nonatomic, copy) NSDictionary *sourceFingerprint;
@property(nonatomic, strong) NSMutableArray *notificationTokens;
@property(nonatomic) NSUInteger sourceGeneration;
@property(nonatomic) BOOL failed;
@property(nonatomic) BOOL observingQueue;
@property(nonatomic) BOOL observingLooper;
@property(nonatomic) BOOL observingLayer;
@property(nonatomic) BOOL playbackRequested;
@property(nonatomic) NSUInteger appliedAudioRevision;
@property(nonatomic) BOOL hasDisplayedFrame;
@property(nonatomic) BOOL didPrewarm;
@property(nonatomic) BOOL priming;
@property(nonatomic) float requestedVolume;
@property(nonatomic, weak) UIView *mountRoot;
@property(nonatomic, weak) UIView *mountHost;
@property(nonatomic, weak) UIView *mountAnchor;
@property(nonatomic, weak) UIView *homeWallpaperBranch; // Preserve the verified wrapper independently of order.
@property(nonatomic) NSUInteger rootChildCount;
@property(nonatomic) NSUInteger mountChildCount;
@property(nonatomic) NSUInteger mountOrderSignature;
@property(nonatomic, weak) UIView *mountForeground;
@property(nonatomic) NSTimeInterval nextHostSearch;
@property(nonatomic) BOOL repairingOrder;
@property(nonatomic) BOOL mountInsideWallpaper;
@property(nonatomic) BOOL presentationAllowed;
- (void)configurePath:(NSString *)path enabled:(BOOL)enabled volume:(float)volume force:(BOOL)force;
- (void)setPlaybackRequested:(BOOL)requested;
- (void)updatePresentation;
- (void)prewarmIfReady;
- (void)disposePlayer;
@end

static PVVideoSurface *PVHomeSurface, *PVLockSurface, *PVControlSurface;
static void PVRepairMount(PVVideoSurface *surface);

static __weak UIViewController *PVHomeController;
static __weak UIViewController *PVLockController;
static __weak UIViewController *PVControlController;
static BOOL PVEnabled = YES, PVLockEnabled = YES, PVHomeEnabled = YES, PVControlEnabled = YES;
static float PVLockVolume = 0, PVHomeVolume = 0, PVControlVolume = 0;
static NSString *PVLockPath, *PVHomePath, *PVControlPath;
static BOOL PVHomeVisible = NO, PVCoverVisible = NO, PVControlVisible = NO;
static BOOL PVControlDisappearing = NO;
static NSUInteger PVControlDismissalGeneration;
static __weak id PVControlStateController;
static BOOL PVLocked = YES, PVScreenOn = NO;
static int PVDisplayToken = NOTIFY_TOKEN_INVALID;
static int PVBlankToken = NOTIFY_TOKEN_INVALID;
static int PVLockToken = NOTIFY_TOKEN_INVALID;
static int PVReloadToken = NOTIFY_TOKEN_INVALID;
static BOOL PVAudioConfigured = NO;
static CFTimeInterval PVNextAudioConfigurationAttempt = 0;
static NSUInteger PVAudioRevision = 1; // Only settings/route/interruption events invalidate audio.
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
static BOOL PVReadControlVisibility(BOOL *visible) {
    if (!PVRuntimeReady) return NO;
    id controller = PVControlStateController ?: PVSharedObject(@"SBControlCenterController");
    return PVReadBool(controller, @"isPresentedOrDismissing", visible) ||
           PVReadBool(controller, @"isPresented", visible) || PVReadBool(controller, @"isVisible", visible);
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
    if (!PVRuntimeReady) return NO;
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (PVAudioConfigured && [session.category isEqualToString:AVAudioSessionCategoryAmbient]) return YES;
    // A transient activation failure must recover, but never retry on every layout/KVO callback.
    CFTimeInterval now = CACurrentMediaTime();
    if (now < PVNextAudioConfigurationAttempt) return NO;
    PVNextAudioConfigurationAttempt = now + 1.0;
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
    if (ok) PVNextAudioConfigurationAttempt = 0;
    if (!ok) NSLog(@"[PengVideo] Ambient audio session unavailable: %@", error);
    // Never deactivate SpringBoard's process-wide audio session on pause.
    return ok;
}

static NSDictionary *PVFileFingerprint(NSString *path) {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (!attributes || ![attributes[NSFileType] isEqual:NSFileTypeRegular] ||
        [attributes fileSize] == 0 || ![NSFileManager.defaultManager isReadableFileAtPath:path]) return nil;
    return @{@"size": attributes[NSFileSize] ?: @0,
             @"mtime": attributes[NSFileModificationDate] ?: NSDate.distantPast,
             @"inode": attributes[NSFileSystemFileNumber] ?: @0};
}
static dispatch_queue_t PVPosterQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.penggg.lockvideo.poster", DISPATCH_QUEUE_SERIAL); });
    return queue;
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
        _presentationAllowed = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _notificationTokens = [NSMutableArray new];
        _posterView = [[UIImageView alloc] initWithFrame:self.bounds];
        _posterView.contentMode = UIViewContentModeScaleAspectFill;
        _posterView.clipsToBounds = YES;
        _posterView.userInteractionEnabled = NO;
        [self addSubview:_posterView];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.posterView.frame = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.videoLayer.frame = self.bounds;
    [CATransaction commit];
    PVRepairMount(self);
}
- (void)updatePresentation {
    // A paused surface keeps its last frame/poster. It lives ONLY in its own
    // controller hierarchy, never a shared wallpaper/app window.
    BOOL frameReady = self.hasDisplayedFrame && self.videoLayer.readyForDisplay;
    self.hidden = !self.presentationAllowed || self.failed || !self.sourceFingerprint ||
                  (!self.posterView.image && !frameReady);
    self.videoLayer.hidden = self.hidden || !frameReady || self.failed;
}
- (void)disposePlayer {
    ++self.sourceGeneration;
    _playbackRequested = NO; // Teardown must not run the playback/prewarm setter.
    self.priming = NO;
    self.didPrewarm = NO;
    self.hasDisplayedFrame = NO;
    self.posterRequest.cancelled = YES;
    [self.posterRequest.generator cancelAllCGImageGeneration];
    self.posterRequest.generator = nil;
    self.posterRequest = nil;
    self.queue.muted = YES;
    [self.queue cancelPendingPrerolls];
    [self.queue.currentItem cancelPendingSeeks];
    [self.queue pause];
    self.hidden = YES;
    for (id token in self.notificationTokens) [NSNotificationCenter.defaultCenter removeObserver:token];
    [self.notificationTokens removeAllObjects];
    if (self.observingLayer) {
        [self.videoLayer removeObserver:self forKeyPath:@"readyForDisplay" context:&PVLayerReadyContext];
        self.observingLayer = NO;
    }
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
    self.posterView.image = nil;
    self.sourcePath = nil;
    self.sourceFingerprint = nil;
    self.failed = NO;
}
- (void)requestPosterForAsset:(AVURLAsset *)asset {
    PVPosterRequest *request = [PVPosterRequest new];
    self.posterRequest = request;
    NSString *path = self.sourcePath;
    NSDictionary *fingerprint = self.sourceFingerprint;
    NSString *posterPath = [path stringByAppendingString:@".poster.jpg"];
    __weak PVVideoSurface *weakSelf = self;
    void (^deliver)(UIImage *) = ^(UIImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PVVideoSurface *surface = weakSelf;
            if (!surface || request.cancelled || surface.posterRequest != request ||
                ![surface.sourcePath isEqualToString:path] ||
                ![surface.sourceFingerprint isEqualToDictionary:fingerprint] ||
                ![PVFileFingerprint(path) isEqualToDictionary:fingerprint]) return;
            surface.posterView.image = image;
            [surface updatePresentation];
            PVReconcile();
        });
    };
    dispatch_async(PVPosterQueue(), ^{
        @autoreleasepool {
            if (request.cancelled) return;
            NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:posterPath error:nil];
            NSDate *posterDate = attributes[NSFileModificationDate];
            NSDate *videoDate = fingerprint[@"mtime"];
            // New imports commit a unique movie path only AFTER this JPEG.
            // For legacy same-path replacements, reject an older cache.
            UIImage *image = nil;
            if (posterDate && [posterDate compare:videoDate] != NSOrderedAscending)
                image = [UIImage imageWithContentsOfFile:posterPath];
            if (image) { deliver(image); return; }
            AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
            generator.appliesPreferredTrackTransform = YES;
            generator.maximumSize = CGSizeMake(1080, 1920);
            request.generator = generator;
            if (request.cancelled) { [generator cancelAllCGImageGeneration]; request.generator = nil; return; }
            [generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:kCMTimeZero]]
                completionHandler:^(CMTime requestedTime, CGImageRef imageRef, CMTime actualTime,
                                    AVAssetImageGeneratorResult result, NSError *error) {
                (void)requestedTime; (void)actualTime; (void)error;
                if (!request.cancelled && result == AVAssetImageGeneratorSucceeded && imageRef) {
                    UIImage *poster = [UIImage imageWithCGImage:imageRef];
                    // JPEG encoding/cache I/O never blocks a UIKit lifecycle hook.
                    dispatch_async(PVPosterQueue(), ^{
                        @autoreleasepool {
                            if (request.cancelled) return;
                            if (![PVFileFingerprint(path) isEqualToDictionary:fingerprint]) return;
                            NSData *jpeg = UIImageJPEGRepresentation(poster, 0.85);
                            if (!request.cancelled) [jpeg writeToFile:posterPath atomically:YES];
                            if (!request.cancelled) deliver(poster);
                        }
                    });
                }
                request.generator = nil;
            }];
        }
    });
}
- (void)configurePath:(NSString *)path enabled:(BOOL)enabled volume:(float)volume force:(BOOL)force {
    if (!enabled || path.length == 0) {
        if (self.sourcePath || self.queue || self.posterRequest) [self disposePlayer];
        return;
    }
    NSDictionary *fingerprint = PVFileFingerprint(path);
    BOOL sameFingerprint = self.sourceFingerprint == fingerprint ||
                           [self.sourceFingerprint isEqualToDictionary:fingerprint];
    if (!force && [self.sourcePath isEqualToString:path] && sameFingerprint) {
        self.requestedVolume = volume; // Invalidates audio only when changed.
        return;
    }
    [self disposePlayer];
    self.sourcePath = path;
    self.sourceFingerprint = fingerprint;
    self.requestedVolume = volume;
    if (!fingerprint) {
        self.failed = YES;
        NSLog(@"[PengVideo] Video file missing, empty or unreadable");
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    [self requestPosterForAsset:asset];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    self.queue = [AVQueuePlayer queuePlayerWithItems:@[]];
    self.queue.volume = volume;
    self.queue.muted = YES; // Prewarm never activates an audio session.
    self.queue.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
    self.queue.automaticallyWaitsToMinimizeStalling = NO;
    self.videoLayer = [AVPlayerLayer playerLayerWithPlayer:self.queue];
    self.videoLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.videoLayer.frame = self.bounds;
    self.videoLayer.hidden = YES;
    [self.layer addSublayer:self.videoLayer];
    self.looper = [AVPlayerLooper playerLooperWithPlayer:self.queue templateItem:item];
    [self.videoLayer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:&PVLayerReadyContext];
    self.observingLayer = YES;
    [self.queue addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:&PVPlayerStatusContext];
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
        [surface setPlaybackRequested:NO];
        [surface updatePresentation];
        NSError *error = note.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
        NSLog(@"[PengVideo] Video playback failed (%@:%ld)", error.domain, (long)error.code);
    }];
    [self.notificationTokens addObject:token];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if (context == &PVPlayerStatusContext || context == &PVLooperStatusContext || context == &PVLayerReadyContext) {
        // Old KVO deliveries may already be enqueued when the source changes.
        __weak PVVideoSurface *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            PVVideoSurface *surface = weakSelf;
            if (!surface) return;
            if (context == &PVLayerReadyContext) {
                if (object != surface.videoLayer) return;
                if (surface.videoLayer.readyForDisplay) surface.hasDisplayedFrame = YES;
                [surface updatePresentation];
            } else if ((context == &PVPlayerStatusContext && object != surface.queue) ||
                       (context == &PVLooperStatusContext && object != surface.looper)) return;
            [surface prewarmIfReady];
            PVReconcile();
        });
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)prewarmIfReady {
    if (self.failed || self.playbackRequested || self.didPrewarm ||
        self.queue.status != AVPlayerStatusReadyToPlay || !self.queue) return;
    self.didPrewarm = YES;
    self.priming = YES;
    self.queue.muted = YES;
    NSUInteger generation = self.sourceGeneration;
    AVQueuePlayer *player = self.queue;
    __weak PVVideoSurface *weakSelf = self;
    // A new queue already starts at zero. Never seek a paused loop: Home may
    // have played before its first ready-status callback/prewarm opportunity.
    [player prerollAtRate:1.0 completionHandler:^(BOOL complete) {
        (void)complete;
        dispatch_async(dispatch_get_main_queue(), ^{
            PVVideoSurface *surface = weakSelf;
            if (!surface || generation != surface.sourceGeneration || surface.queue != player ||
                !surface.priming || surface.playbackRequested) return;
            surface.priming = NO;
            // Preroll buffers at the current time while rate remains zero.
            [surface updatePresentation];
        });
    }];
}
- (void)setRequestedVolume:(float)volume {
    if (_requestedVolume == volume) return;
    _requestedVolume = volume;
    self.appliedAudioRevision = 0;
}
- (void)updatePlaybackAudio {
    if (!self.playbackRequested || self.appliedAudioRevision == PVAudioRevision) return;
    if (self.queue.volume != self.requestedVolume) self.queue.volume = self.requestedVolume;
    BOOL needsAudio = self.requestedVolume > 0 && PVAudioResumeAllowed;
    BOOL audioReady = !needsAudio || PVConfigureAudio();
    // Cache only a successful/no-audio revision. Failed attempts retry through the 1s gate.
    self.appliedAudioRevision = audioReady ? PVAudioRevision : 0;
    BOOL muted = !needsAudio || !audioReady;
    if (self.queue.muted != muted) self.queue.muted = muted;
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
    if (_playbackRequested == play) {
        // Layout/KVO/watchdog callbacks are not playback transitions.
        if (play) [self updatePlaybackAudio];
        [self updatePresentation];
        return;
    }
    _playbackRequested = play; // Backing ivar: never recurse through this setter.
    if (play) {
        self.didPrewarm = YES; // A played source must never be primed on pause.
        if (self.priming) {
            self.priming = NO; // Cancel BEFORE callbacks can attempt a preroll.
            [self.queue cancelPendingPrerolls];
        }
        self.appliedAudioRevision = 0;
        [self updatePlaybackAudio];
        [self.queue playImmediatelyAtRate:1.0];
    } else {
        if (!self.queue.muted) self.queue.muted = YES; // Silence before transitions.
        [self.queue pause];
    }
    [self updatePresentation];
}
- (void)dealloc {
    [self disposePlayer];
}
@end

// Search ONLY inside the owning controller; Home/Lock must never compete for
// the same shared wallpaper window. Runtime hosts are ranked by coverage, not
// simply the first class name containing Wallpaper.
static BOOL PVForegroundView(UIView *view) {
    if ([view isKindOfClass:UIControl.class] || [view isKindOfClass:UIScrollView.class]) return YES;
    NSString *name = NSStringFromClass(view.class);
    for (NSString *word in @[@"Clock", @"Date", @"Widget", @"Complication", @"Notification",
                             @"Icon", @"QuickAction", @"Module", @"Slider", @"Button"])
        if ([name rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    return NO;
}
static BOOL PVBackgroundOnly(UIView *root) {
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < pending.count; ++i) {
        if (i >= 120) return NO; // Unknown/large foreground branches fail safe.
        UIView *view = pending[i];
        if ([view isKindOfClass:PVVideoSurface.class]) continue;
        if (PVForegroundView(view)) return NO;
        if (pending.count + view.subviews.count > 120) return NO;
        [pending addObjectsFromArray:view.subviews];
    }
    return YES;
}
static BOOL PVIsWallpaperHost(UIView *view, BOOL control) {
    if ([view isKindOfClass:PVVideoSurface.class]) return NO;
    NSString *name = NSStringFromClass(view.class);
    if (control) {
        // CC background is deliberately below all modules/interactive content.
        return [name rangeOfString:@"Backdrop"].location != NSNotFound ||
               [name rangeOfString:@"Background"].location != NSNotFound;
    }
    if ([name rangeOfString:@"Wallpaper"].location == NSNotFound) return NO;
    for (NSString *word in @[@"Effect", @"Blur", @"Gradient", @"Overlay", @"Preview", @"Snapshot"])
        if ([name rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound) return NO;
    return [name hasSuffix:@"WallpaperView"] || [name hasSuffix:@"WallpaperContentView"] ||
           [name hasSuffix:@"WallpaperContainerView"] || [name hasSuffix:@"WallpaperBackgroundView"];
}
static UIView *PVFindWallpaper(UIView *root, BOOL control) {
    if (CGRectIsEmpty(root.bounds)) return nil;
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    UIView *best = nil;
    CGFloat bestScore = 0;
    for (NSUInteger i = 0; i < pending.count && i < 180; ++i) {
        UIView *view = pending[i];
        if ([view isKindOfClass:PVVideoSurface.class]) continue;
        if (view != root && (view == PVHomeController.viewIfLoaded || view == PVLockController.viewIfLoaded ||
                             view == PVControlController.viewIfLoaded)) continue;
        if (view != root && !view.hidden && view.alpha > 0.01 && PVIsWallpaperHost(view, control)) {
            CGRect rect = [view convertRect:view.bounds toView:root];
            CGRect overlap = CGRectIntersection(rect, root.bounds);
            CGFloat coverage = CGRectIsNull(overlap) ? 0 :
                (overlap.size.width * overlap.size.height) / (root.bounds.size.width * root.bounds.size.height);
            if (coverage >= 0.72 && rect.size.width >= root.bounds.size.width * 0.85 &&
                rect.size.height >= root.bounds.size.height * 0.85 && PVBackgroundOnly(view)) {
                // Prefer the enclosing container above all static/remote layers.
                CGFloat score = coverage + ([NSStringFromClass(view.class) containsString:@"Container"] ? 0.4 : 0);
                if (score > bestScore) { best = view; bestScore = score; }
            }
        }
        if (view != root && PVForegroundView(view)) continue;
        for (UIView *child in view.subviews) {
            if (pending.count >= 240) break;
            [pending addObject:child];
        }
    }
    return best;
}
static void PVRepairMount(PVVideoSurface *surface) {
    if (PVSettingsProcess || !PVRuntimeReady || PVApplyingConfiguration) return;
    UIView *host = surface.mountHost;
    if (!host || surface.superview != host || surface.repairingOrder) return;
    surface.repairingOrder = YES;
    if (!CGRectEqualToRect(surface.frame, host.bounds)) surface.frame = host.bounds;
    if (surface == PVHomeSurface) {
        NSArray<UIView *> *siblings = host.subviews;
        UIView *verifiedBranch = surface.homeWallpaperBranch;
        BOOL verifiedSafe = verifiedBranch && verifiedBranch.superview == host && PVBackgroundOnly(verifiedBranch);
        BOOL lostVerifiedBranch = verifiedBranch && !verifiedSafe;
        if (lostVerifiedBranch) {
            surface.homeWallpaperBranch = nil;
            surface.nextHostSearch = 0;
        }
        NSUInteger signature = siblings.count;
        for (UIView *child in siblings) {
            if (child != surface) signature = (signature * 33u) ^ (NSUInteger)(__bridge void *)child;
        }
        if (lostVerifiedBranch || surface.mountChildCount != siblings.count || surface.mountOrderSignature != signature ||
            (surface.mountForeground && surface.mountForeground.superview != host)) {
            surface.mountChildCount = siblings.count;
            surface.mountOrderSignature = signature;
            surface.mountForeground = nil;
            surface.mountAnchor = nil;
            for (UIView *child in siblings) {
                if (child == surface) continue;
                // Unknown/empty containers remain foreground boundaries. The ONE
                // independently verified wallpaper wrapper is allowed through,
                // and is rechecked above in case it later gains foreground UI.
                BOOL background = (child == verifiedBranch && verifiedSafe) || PVIsWallpaperHost(child, NO);
                if (!background || !PVBackgroundOnly(child)) {
                    surface.mountForeground = child;
                    break;
                }
                surface.mountAnchor = child; // Highest known wallpaper branch.
            }
        }
        UIView *foreground = surface.mountForeground;
        NSUInteger own = [siblings indexOfObjectIdenticalTo:surface];
        NSUInteger first = foreground ? [siblings indexOfObjectIdenticalTo:foreground] : NSNotFound;
        if (first != NSNotFound) {
            if (own + 1 != first) [host insertSubview:surface belowSubview:foreground];
            // UIView order alone loses to private nonzero layer priorities.
            // Tie the lowest foreground priority; insertion keeps icons above
            // us while ordinary wallpaper/background priorities stay below.
            CGFloat priority = foreground.layer.zPosition;
            for (NSUInteger i = first; i < siblings.count; ++i) {
                UIView *child = siblings[i];
                if (child != surface) priority = MIN(priority, child.layer.zPosition);
            }
            if (surface.layer.zPosition != priority) surface.layer.zPosition = priority;
        } else {
            CGFloat priority = 0;
            for (UIView *child in siblings)
                if (child != surface) priority = MAX(priority, child.layer.zPosition);
            if (surface.layer.zPosition != priority) surface.layer.zPosition = priority;
            if (siblings.lastObject != surface) [host bringSubviewToFront:surface];
        }
    } else if (surface.mountInsideWallpaper) {
        // The host was checked to contain background only. New static/remote
        // sibling insertion must not silently cover the selected video.
        NSArray<UIView *> *siblings = host.subviews;
        NSUInteger index = [siblings indexOfObjectIdenticalTo:surface];
        if (surface.mountChildCount != siblings.count) {
            surface.mountChildCount = siblings.count;
            surface.mountForeground = nil;
            for (UIView *child in siblings) {
                if (child != surface && !PVBackgroundOnly(child)) { surface.mountForeground = child; break; }
            }
        }
        UIView *foreground = surface.mountForeground;
        NSUInteger foregroundIndex = foreground ? [siblings indexOfObjectIdenticalTo:foreground] : NSNotFound;
        if (foreground && foregroundIndex != NSNotFound) {
            if (index + 1 != foregroundIndex) [host insertSubview:surface belowSubview:foreground];
        } else if (siblings.lastObject != surface) [host bringSubviewToFront:surface];
    } else if (surface.mountAnchor.superview == host) {
        NSArray<UIView *> *siblings = host.subviews;
        NSUInteger own = [siblings indexOfObjectIdenticalTo:surface];
        NSUInteger anchor = [siblings indexOfObjectIdenticalTo:surface.mountAnchor];
        if (own != anchor + 1) [host insertSubview:surface aboveSubview:surface.mountAnchor];
    } else if (host.subviews.firstObject != surface) {
        [host sendSubviewToBack:surface]; // Unknown roots never cover controls.
    }
    surface.repairingOrder = NO;
}
static void PVRepairHost(UIView *host) {
    if (!PVRuntimeReady || PVApplyingConfiguration) return;
    NSHashTable<PVVideoSurface *> *surfaces = objc_getAssociatedObject(host, &PVHostSurfacesKey);
    for (PVVideoSurface *surface in surfaces.allObjects) PVRepairMount(surface);
}
static void PVMount(UIViewController *controller, PVVideoSurface *surface) {
    if (!PVRuntimeReady || PVApplyingConfiguration || !controller.isViewLoaded || !surface) return;
    UIView *root = controller.view;
    CFTimeInterval now = CACurrentMediaTime();
    UIView *host = surface.mountHost;
    BOOL invalidHost = surface.mountRoot != root || !host || surface.superview != host ||
                       (host != root && ![host isDescendantOfView:root]);
    // Stable hosts do not need a periodic whole-tree search. Retry unresolved
    // fallbacks slowly, only when a real lifecycle/layout callback mounts us.
    BOOL search = invalidHost || (now >= surface.nextHostSearch &&
                  (surface.rootChildCount != root.subviews.count ||
                   (host == root && !surface.mountAnchor && !surface.mountInsideWallpaper)));
    if (search) {
        UIView *wallpaper = PVFindWallpaper(root, surface == PVControlSurface);
        host = wallpaper ?: root;
        surface.mountInsideWallpaper = wallpaper != nil;
        surface.mountAnchor = nil;
        if (surface == PVHomeSurface) {
            surface.homeWallpaperBranch = nil;
            surface.mountChildCount = NSUIntegerMax; // A changed verified branch invalidates frontier caches.
            // Home must be a SIBLING of the entire wallpaper-only branch, not
            // its child (wallpaper/parallax hosts apply their own zoom/crop).
            host = root;
            surface.mountInsideWallpaper = NO;
            UIView *branch = wallpaper;
            for (NSUInteger depth = 0; branch && branch.superview != root && depth < 32; ++depth) {
                UIView *parent = branch.superview;
                if (!parent || !PVBackgroundOnly(parent)) break;
                branch = parent;
            }
            UIView *parent = branch.superview;
            if (parent && (parent == root || [parent isDescendantOfView:root])) {
                CGRect rect = [parent convertRect:parent.bounds toView:root];
                BOOL safe = rect.size.width >= root.bounds.size.width * 0.85 &&
                            rect.size.height >= root.bounds.size.height * 0.85;
                for (UIView *child in parent.subviews) {
                    if (child == branch) break;
                    if (child != surface && !PVBackgroundOnly(child)) { safe = NO; break; }
                }
                if (safe) {
                    host = parent;
                    surface.mountAnchor = branch;
                    surface.homeWallpaperBranch = branch;
                }
            }
        }
        if (surface == PVControlSurface) {
            // Optional getter is type/hierarchy checked. Mount ABOVE the
            // backdrop branch, not inside a blur effect's filtered contents.
            id candidate = PVReadObject(controller, @"overlayBackgroundView");
            if ([candidate isKindOfClass:UIView.class]) {
                UIView *background = candidate;
                UIView *parent = background.superview;
                if (parent && [background isDescendantOfView:root] &&
                    (parent == root || [parent isDescendantOfView:root])) {
                    CGRect rect = [parent convertRect:parent.bounds toView:root];
                    BOOL safe = rect.size.width >= root.bounds.size.width * 0.85 &&
                                rect.size.height >= root.bounds.size.height * 0.85;
                    for (UIView *child in parent.subviews) {
                        if (child == background) break;
                        if (child != surface && !PVBackgroundOnly(child)) { safe = NO; break; }
                    }
                    if (safe) {
                        host = parent;
                        surface.mountInsideWallpaper = NO;
                        surface.mountAnchor = background;
                    }
                }
            }
        }
        // If an appropriate wallpaper has foreground descendants, do not add
        // above its root branch. The safe fallback is still behind all UI.
        if ((!wallpaper || surface == PVHomeSurface) && !surface.mountAnchor) {
            for (UIView *child in root.subviews) {
                if ([child isKindOfClass:PVVideoSurface.class]) continue;
                if (!PVBackgroundOnly(child)) break; // Never cross a foreground branch.
                if (PVIsWallpaperHost(child, surface == PVControlSurface)) surface.mountAnchor = child;
            }
        }
        if (surface.mountHost != host || surface.superview != host) {
            NSHashTable *old = objc_getAssociatedObject(surface.mountHost, &PVHostSurfacesKey);
            [old removeObject:surface];
            [surface removeFromSuperview];
            surface.mountHost = host;
            surface.mountChildCount = NSUIntegerMax;
            surface.mountForeground = nil;
            NSHashTable *surfaces = objc_getAssociatedObject(host, &PVHostSurfacesKey);
            if (!surfaces) {
                surfaces = [NSHashTable weakObjectsHashTable];
                objc_setAssociatedObject(host, &PVHostSurfacesKey, surfaces, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [surfaces addObject:surface];
            [host insertSubview:surface atIndex:0];
        }
        surface.mountRoot = root;
        surface.rootChildCount = root.subviews.count;
        surface.nextHostSearch = now + 2.0;
    }
    PVRepairMount(surface);
}
// 0.3.0 notification-card adapters. Evidence (not an OS compatibility promise):
// MTACS/iOS-17-Runtime-Headers: UserNotificationsUIKit/NCNotificationShortLookView,
// NCNotificationListCell; PlatterKit/PLPlatterActionButton, PLPlatterActionButtonsView.
// 0xkuj/NotificationsGroupCount/main/Tweak.xm also uses ShortLook on iOS 16.
// iOS 15/16 private layouts are NOT assumed identical: metadata, getter types,
// ancestry and foreground ordering must all pass on the actual device.
// No generic UIView hook, KVC, localized-title matching or system blur mutation.
typedef NS_ENUM(NSUInteger, PVCardScene) {
    PVCardNotification, PVCardOptions, PVCardClear, PVCardSceneCount
};
static const NSUInteger PVCardDecoderLimit = 4;
static const NSUInteger PVCardHostLimit = 64;
static BOOL PVCardEnabled[PVCardSceneCount];
static float PVCardVolumes[PVCardSceneCount];
static NSString *PVCardPaths[PVCardSceneCount];
static NSUInteger PVCardConfigurationRevision = 1;
static char PVCardSceneKey;
static NSHashTable<UIView *> *PVCardHosts;
static BOOL PVUpdatingCards;
static BOOL PVAnyCardPlaying;
@interface PVCardSlot : NSObject
@property(nonatomic, strong) PVVideoSurface *surface;
@property(nonatomic, weak) UIView *owner;
@property(nonatomic, weak) UIView *background;
@property(nonatomic, weak) UIView *foreground;
@property(nonatomic) PVCardScene scene;
@property(nonatomic) NSUInteger revision;
@end
@implementation PVCardSlot
@end
static NSMutableArray<PVCardSlot *> *PVCardSlots;

static NSString *PVCardPrefix(PVCardScene scene) {
    switch (scene) {
        case PVCardNotification: return @"notification";
        case PVCardOptions: return @"notificationOptions";
        case PVCardClear: return @"notificationClear";
        default: return nil;
    }
}
static BOOL PVCardIsClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}
static id PVCardObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return nil; // Never cast a scalar/struct getter as id.
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}
static UIView *PVCardView(id object, NSString *name) {
    id result = PVCardObject(object, name);
    return [result isKindOfClass:UIView.class] ? result : nil;
}
static UIView *PVCardAncestor(UIView *view, NSString *name) {
    for (NSUInteger depth = 0; view && depth < 24; ++depth, view = view.superview)
        if (PVCardIsClass(view, name)) return view;
    return nil;
}
static BOOL PVCardVisible(UIView *owner) {
    if (!owner.window || CGRectIsEmpty(owner.bounds)) return NO;
    CGRect visible = [owner convertRect:owner.bounds toView:owner.window];
    if (CGRectIsNull(visible) || CGRectIsEmpty(visible) ||
        !isfinite(visible.origin.x) || !isfinite(visible.origin.y) ||
        !isfinite(visible.size.width) || !isfinite(visible.size.height)) return NO;
    UIView *view = owner;
    for (NSUInteger depth = 0; view && depth < 40; ++depth, view = view.superview) {
        if (view.hidden || view.alpha < 0.02) return NO;
        if (view.clipsToBounds || view == owner.window) {
            visible = CGRectIntersection(visible, [view convertRect:view.bounds toView:owner.window]);
            if (CGRectIsNull(visible) || CGRectIsEmpty(visible)) return NO;
        }
        if (view == owner.window) return YES;
    }
    return NO; // Unknown/deep/offscreen owners fail closed.
}
// Return a direct sibling boundary, never walk descendants looking for labels.
static UIView *PVCardBranch(UIView *view, UIView *parent) {
    for (NSUInteger depth = 0; view && depth < 16; ++depth, view = view.superview)
        if (view.superview == parent) return view;
    return nil;
}
static BOOL PVCardResolve(UIView *owner, PVCardScene scene, UIView **backgroundOut, UIView **foregroundOut) {
    UIView *background = nil, *foreground = nil;
    if (scene == PVCardNotification && PVCardIsClass(owner, @"NCNotificationShortLookView")) {
        BOOL prohibited = NO;
        if (PVReadBool(owner, @"screenCaptureProhibited", &prohibited) && prohibited) return NO;
        background = PVCardView(owner, @"backgroundMaterialView");
        foreground = PVCardView(owner, @"notificationContentView") ?: PVCardView(owner, @"_notificationContentView");
    } else if (PVCardIsClass(owner, @"PLPlatterActionButton") &&
               PVCardAncestor(owner, @"NCNotificationListCell")) {
        background = PVCardView(owner, @"backgroundView");
        foreground = PVCardView(owner, @"titleLabel");
    }
    UIView *parent = background.superview;
    if (!background || !parent || !foreground || background.hidden || foreground.hidden ||
        background.alpha < 0.02 || parent == background ||
        !(parent == owner || [parent isDescendantOfView:owner])) return NO;
    UIView *branch = PVCardBranch(foreground, parent);
    if (!branch || branch == background) return NO;
    NSUInteger bg = [parent.subviews indexOfObjectIdenticalTo:background];
    NSUInteger fg = [parent.subviews indexOfObjectIdenticalTo:branch];
    // Only insert immediately above the known background, strictly below the
    // verified content branch. A negative foreground zPosition is unsupported.
    if (bg == NSNotFound || fg == NSNotFound || bg >= fg ||
        background.layer.zPosition > branch.layer.zPosition) return NO;
    for (NSUInteger index = bg + 1; index < parent.subviews.count; ++index) {
        UIView *sibling = parent.subviews[index];
        if (![sibling isKindOfClass:PVVideoSurface.class] &&
            sibling.layer.zPosition < background.layer.zPosition) return NO;
    }
    *backgroundOut = background;
    *foregroundOut = branch;
    return YES;
}
static void PVRetireCardSlot(PVCardSlot *slot) {
    [slot.surface setPlaybackRequested:NO];
    [slot.surface disposePlayer];
    [slot.surface removeFromSuperview];
    slot.owner = nil;
    slot.background = nil;
    slot.foreground = nil;
    slot.revision = 0;
}
static void PVForgetCard(UIView *owner) {
    if (!PVRuntimeReady || !NSThread.isMainThread) return;
    [PVCardHosts removeObject:owner];
    objc_setAssociatedObject(owner, &PVCardSceneKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (PVCardSlot *slot in PVCardSlots)
        if (slot.owner == owner) PVRetireCardSlot(slot);
}
static void PVRegisterCard(UIView *owner, PVCardScene scene) {
    if (!PVRuntimeReady || PVApplyingConfiguration || !NSThread.isMainThread || PVUpdatingCards) return;
    if (!PVEnabled || !PVCardEnabled[scene] || PVCardPaths[scene].length == 0 || !PVCardVisible(owner)) {
        PVForgetCard(owner);
        PVReconcile();
        return;
    }
    if (!PVCardHosts) PVCardHosts = [NSHashTable weakObjectsHashTable];
    if (PVCardHosts.count >= PVCardHostLimit) {
        for (UIView *old in PVCardHosts.allObjects) if (!PVCardVisible(old)) PVForgetCard(old);
    }
    if (![PVCardHosts containsObject:owner] && PVCardHosts.count >= PVCardHostLimit) return;
    objc_setAssociatedObject(owner, &PVCardSceneKey, @(scene), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [PVCardHosts addObject:owner];
    PVReconcile();
}

// Returns the sole card audio winner. Each slot owns its own layer/player;
// a layer is NEVER shared/reparented between two simultaneous card owners.
static PVVideoSurface *PVReconcileCards(BOOL active, BOOL mount) {
    if (!PVRuntimeReady || PVApplyingConfiguration || PVUpdatingCards) return nil;
    PVUpdatingCards = YES;
    PVAnyCardPlaying = NO;
    if (!PVCardSlots) PVCardSlots = [NSMutableArray new];
    for (PVCardSlot *slot in PVCardSlots) {
        UIView *owner = slot.owner, *background = nil, *foreground = nil;
        NSNumber *scene = objc_getAssociatedObject(owner, &PVCardSceneKey);
        BOOL valid = active && PVEnabled && owner && scene && scene.unsignedIntegerValue == slot.scene &&
            PVCardEnabled[slot.scene] && PVCardPaths[slot.scene].length && PVCardVisible(owner) &&
            PVCardResolve(owner, slot.scene, &background, &foreground);
        if (!valid) { if (slot.owner || slot.surface.queue) PVRetireCardSlot(slot); continue; }
        slot.background = background;
        slot.foreground = foreground;
    }
    if (active && PVEnabled && mount) {
        // Weak, bounded, event-fed registry; never enumerate windows or a global
        // UIView tree. Existing visible owners retain their slots (no thrashing).
        for (UIView *owner in PVCardHosts.allObjects) {
            NSNumber *number = objc_getAssociatedObject(owner, &PVCardSceneKey);
            if (!number || number.unsignedIntegerValue >= PVCardSceneCount) continue;
            PVCardScene scene = (PVCardScene)number.unsignedIntegerValue;
            if (!PVCardEnabled[scene] || !PVCardPaths[scene].length || !PVCardVisible(owner)) continue;
            PVCardSlot *assigned = nil;
            for (PVCardSlot *slot in PVCardSlots) if (slot.owner == owner) { assigned = slot; break; }
            if (assigned) continue;
            UIView *background = nil, *foreground = nil;
            if (!PVCardResolve(owner, scene, &background, &foreground)) continue;
            for (PVCardSlot *slot in PVCardSlots) if (!slot.owner) { assigned = slot; break; }
            if (!assigned && PVCardSlots.count < PVCardDecoderLimit) {
                assigned = [PVCardSlot new];
                assigned.surface = [[PVVideoSurface alloc] initWithFrame:CGRectZero];
                assigned.surface.alpha = 0.55; // Native material remains for text contrast.
                [PVCardSlots addObject:assigned];
            }
            if (!assigned && scene != PVCardNotification) {
                // A visible swipe option may preempt one message slot instead
                // of disappearing behind four already admitted notifications.
                for (PVCardSlot *slot in PVCardSlots) if (slot.scene == PVCardNotification && slot.owner) {
                    PVRetireCardSlot(slot); assigned = slot; break;
                }
            }
            if (!assigned) continue; // Excess cards retain Apple's original background.
            assigned.owner = owner;
            assigned.scene = scene;
            assigned.background = background;
            assigned.foreground = foreground;
            assigned.revision = 0;
        }
    }
    for (PVCardSlot *slot in PVCardSlots) {
        if (!slot.owner) continue;
        PVVideoSurface *surface = slot.surface;
        if (slot.revision != PVCardConfigurationRevision) {
            [surface configurePath:PVCardPaths[slot.scene] enabled:YES volume:0 force:NO];
            slot.revision = PVCardConfigurationRevision;
        }
        if (!mount) continue; // Safety poll may pause/retire, never mount/repair.
        UIView *background = slot.background, *parent = background.superview;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        surface.frame = [background convertRect:background.bounds toView:parent];
        surface.layer.cornerRadius = MAX(background.layer.cornerRadius, slot.owner.layer.cornerRadius);
        if (surface.layer.cornerRadius <= 0) surface.layer.cornerRadius = MIN(20, surface.bounds.size.height / 2);
        surface.layer.zPosition = background.layer.zPosition;
        NSArray *siblings = parent.subviews;
        NSUInteger bg = [siblings indexOfObjectIdenticalTo:background];
        NSUInteger own = [siblings indexOfObjectIdenticalTo:surface];
        if (surface.superview != parent || own != bg + 1) [parent insertSubview:surface aboveSubview:background];
        [CATransaction commit];
    }
    // Stable preference: clear > options > message, at most ONE audible card.
    PVCardSlot *audioWinner = nil;
    for (PVCardSlot *slot in PVCardSlots) {
        if (!slot.owner || !slot.surface.queue || slot.surface.failed ||
            slot.surface.queue.status != AVPlayerStatusReadyToPlay || PVCardVolumes[slot.scene] <= 0) continue;
        if (!audioWinner || slot.scene > audioWinner.scene) audioWinner = slot;
    }
    // Silence previous winners BEFORE unmuting the next. Ambient never steals
    // the system media session, and volume=0 does not configure an audio session.
    for (PVCardSlot *slot in PVCardSlots) if (slot.owner && slot != audioWinner) {
        slot.surface.requestedVolume = 0;
        if (!slot.surface.queue.muted) slot.surface.queue.muted = YES;
    }
    // Wallpaper losers must be muted synchronously, not after the card starts.
    if (audioWinner) for (PVVideoSurface *wallpaper in @[PVHomeSurface, PVLockSurface, PVControlSurface]) {
        wallpaper.requestedVolume = 0;
        wallpaper.queue.muted = YES;
    }
    for (PVCardSlot *slot in PVCardSlots) if (slot.owner) {
        slot.surface.requestedVolume = slot == audioWinner ? PVCardVolumes[slot.scene] : 0;
        [slot.surface setPlaybackRequested:YES];
        if (slot.surface.playbackRequested) PVAnyCardPlaying = YES;
    }
    PVUpdatingCards = NO;
    return audioWinner.surface;
}

static void PVApplyConfiguration(BOOL force) {
    if (!PVLaunchObserved || (!PVRuntimeReady && !PVRuntimeInitializing) || PVApplyingConfiguration) return;
    PVApplyingConfiguration = YES;
    // Host bounds are supplied by PVMount. Never query UIScreen during injection.
    if (!PVHomeSurface) PVHomeSurface = [[PVVideoSurface alloc] initWithFrame:CGRectZero];
    if (!PVLockSurface) PVLockSurface = [[PVVideoSurface alloc] initWithFrame:CGRectZero];
    if (!PVControlSurface) PVControlSurface = [[PVVideoSurface alloc] initWithFrame:CGRectZero];
    // Desktop video/poster share an uncropped fit and an opaque black matte.
    PVHomeSurface.backgroundColor = UIColor.blackColor;
    PVHomeSurface.opaque = YES;
    PVHomeSurface.posterView.contentMode = UIViewContentModeScaleAspectFit;
    [PVHomeSurface configurePath:PVHomePath enabled:(PVEnabled && PVHomeEnabled) volume:PVHomeVolume force:force];
    PVHomeSurface.videoLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    [PVLockSurface configurePath:PVLockPath enabled:(PVEnabled && PVLockEnabled) volume:PVLockVolume force:force];
    [PVControlSurface configurePath:PVControlPath enabled:(PVEnabled && PVControlEnabled) volume:PVControlVolume force:force];
    PVApplyingConfiguration = NO;
}
static void PVReconcileWithMounting(BOOL mount) {
    if (!PVRuntimeReady || PVApplyingConfiguration || PVUpdatingCards) return;
    NSCAssert(NSThread.isMainThread, @"PengVideo must run on the main thread");
    BOOL active = PVScreenOn && !PVAudioInterrupted;
    BOOL playControl = PVEnabled && PVControlEnabled && active && PVControlVisible && !PVControlDisappearing;
    BOOL playLock = PVEnabled && PVLockEnabled && active && PVCoverVisible && !PVControlVisible;
    BOOL playHome = PVEnabled && PVHomeEnabled && active && !PVControlVisible &&
                    !PVLocked && !PVCoverVisible && PVHomeVisible && PVFrontmostAllowsWallpaper();
    // Presentation is independent of screen/audio playback. An inactive poster
    // stays in its OWN root; nested/shared roots may never expose another slot.
    UIView *homeRoot = PVHomeController.viewIfLoaded;
    UIView *lockRoot = PVLockController.viewIfLoaded;
    UIView *controlRoot = PVControlController.viewIfLoaded;
    PVHomeSurface.presentationAllowed = !(PVCoverVisible && homeRoot && lockRoot &&
        (homeRoot == lockRoot || [homeRoot isDescendantOfView:lockRoot]));
    PVLockSurface.presentationAllowed = !(!PVCoverVisible && homeRoot && lockRoot &&
        (homeRoot == lockRoot || [lockRoot isDescendantOfView:homeRoot]));
    if (PVControlVisible && controlRoot) {
        if (homeRoot == controlRoot || [homeRoot isDescendantOfView:controlRoot]) PVHomeSurface.presentationAllowed = NO;
        if (lockRoot == controlRoot || [lockRoot isDescendantOfView:controlRoot]) PVLockSurface.presentationAllowed = NO;
    }
    PVControlSurface.presentationAllowed = PVControlVisible && !PVControlDisappearing;
    // Stop ALL losers before starting the winner, even if CC has no video.
    if (!playHome) [PVHomeSurface setPlaybackRequested:NO];
    if (!playLock) [PVLockSurface setPlaybackRequested:NO];
    if (!playControl) [PVControlSurface setPlaybackRequested:NO];
    PVVideoSurface *cardAudio = PVReconcileCards(active && !PVControlVisible, mount);
    PVHomeSurface.requestedVolume = cardAudio ? 0 : PVHomeVolume;
    PVLockSurface.requestedVolume = cardAudio ? 0 : PVLockVolume;
    PVControlSurface.requestedVolume = PVControlVolume;
    if (playControl) [PVControlSurface setPlaybackRequested:YES];
    else if (playLock) [PVLockSurface setPlaybackRequested:YES];
    else if (playHome) [PVHomeSurface setPlaybackRequested:YES];
    if (mount) {
        // Do not walk inactive owners during another surface's transition.
        if (PVHomeVisible && !PVLocked && !PVCoverVisible && !PVControlVisible)
            PVMount(PVHomeController, PVHomeSurface);
        if (PVCoverVisible && !PVControlVisible) PVMount(PVLockController, PVLockSurface);
        if (PVControlVisible && !PVControlDisappearing) PVMount(PVControlController, PVControlSurface);
    }
    PVUpdateWatchdog(PVScreenOn && (PVHomeSurface.playbackRequested || PVLockSurface.playbackRequested ||
                     PVControlSurface.playbackRequested || PVAnyCardPlaying));
}
static void PVReconcile(void) {
    if (PVSettingsProcess) { PVReconcileSettings(); return; }
    PVReconcileWithMounting(YES);
}
static void PVBeginControlDismissal(void) {
    if (!PVControlDisappearing) ++PVControlDismissalGeneration;
    PVControlDisappearing = YES;
    if (!PVRuntimeReady || PVApplyingConfiguration) return;
    // Hide BEFORE %orig can take a dismissal snapshot or animate the view.
    // The latch survives stale isPresentedOrDismissing queries and KVO/posters.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    PVControlSurface.presentationAllowed = NO;
    PVControlSurface.hidden = YES;
    PVControlSurface.videoLayer.hidden = YES;
    PVReconcileWithMounting(NO); // Dismissal must not trigger a hierarchy scan.
    [CATransaction commit];
}
static void PVUpdateWatchdog(BOOL active) {
    if (!active) {
        if (PVPlaybackWatchdog) dispatch_source_cancel(PVPlaybackWatchdog);
        PVPlaybackWatchdog = nil;
        return;
    }
    if (PVPlaybackWatchdog) return;
    // Lifecycle + Darwin callbacks are primary. The safety poll only checks
    // playback/system gates: never walk or repair any view hierarchy here.
    PVPlaybackWatchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(PVPlaybackWatchdog, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                              NSEC_PER_SEC, NSEC_PER_MSEC * 250);
    dispatch_source_set_event_handler(PVPlaybackWatchdog, ^{
        PVRefreshSystemState();
        PVReconcileWithMounting(NO);
    });
    dispatch_resume(PVPlaybackWatchdog);
}
static void PVReadPreferences(void) {
    NSDictionary *preferences = [NSDictionary dictionaryWithContentsOfFile:PVPreferencesPath];
    if (![preferences isKindOfClass:NSDictionary.class]) preferences = @{};
    PVEnabled = PVBool(preferences, @"enabled", YES);
    PVLockEnabled = PVBool(preferences, @"lockEnabled", YES);
    PVHomeEnabled = PVBool(preferences, @"homeEnabled", YES);
    PVControlEnabled = PVBool(preferences, @"controlEnabled", YES);
    PVLockVolume = PVVolume(preferences[@"lockVolume"]);
    PVHomeVolume = PVVolume(preferences[@"homeVolume"]);
    PVControlVolume = PVVolume(preferences[@"controlVolume"]);
    // Six-scene sound contract: preserve old installations without a sound
    // toggle, but honor an explicit NO even if their saved slider is nonzero.
    if (!PVBool(preferences, @"lockSoundEnabled", PVLockVolume > 0)) PVLockVolume = 0;
    if (!PVBool(preferences, @"homeSoundEnabled", PVHomeVolume > 0)) PVHomeVolume = 0;
    if (!PVBool(preferences, @"controlSoundEnabled", PVControlVolume > 0)) PVControlVolume = 0;
    PVLockPath = [PVPath(preferences[@"lockPath"], @"/var/mobile/Library/PengLockVideo/lock.mp4") copy];
    PVHomePath = [PVPath(preferences[@"homePath"], @"/var/mobile/Library/PengLockVideo/home.mp4") copy];
    PVControlPath = [PVPath(preferences[@"controlPath"], @"/var/mobile/Library/PengLockVideo/control.mp4") copy];
    // Libraries remain prefs-owned (<prefix>Library); only the atomically
    // selected <prefix>VideoPath is consumed here. Existing three keys unchanged.
    for (NSUInteger scene = 0; scene < PVCardSceneCount; ++scene) {
        NSString *prefix = PVCardPrefix((PVCardScene)scene);
        PVCardEnabled[scene] = PVBool(preferences, [prefix stringByAppendingString:@"Enabled"], NO);
        PVCardPaths[scene] = [PVPath(preferences[[prefix stringByAppendingString:@"VideoPath"]], @"") copy];
        BOOL sound = PVBool(preferences, [prefix stringByAppendingString:@"SoundEnabled"], NO);
        PVCardVolumes[scene] = sound ? PVVolume(preferences[[prefix stringByAppendingString:@"Volume"]]) : 0;
    }
    ++PVCardConfigurationRevision;
    // widget was a misreading of the reference's option/clear backgrounds.
    // No widget hook. media is deliberately unsupported: no verified lock-only
    // background/foreground adapter yet; never hook every MRU view (includes CC).
}
static void PVRefreshSystemState(void) {
    if (PVSettingsProcess || !PVRuntimeReady || PVApplyingConfiguration) return;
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
    BOOL visible = NO;
    if (PVReadControlVisibility(&visible)) {
        // A negative query may release Home's cover gate. A positive/stale
        // query may NEVER reopen a surface after dismissal has begun.
        if (!visible || !PVControlDisappearing) PVControlVisible = visible;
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
    if (!PVRuntimeReady || PVApplyingConfiguration) {
        // Record early owners, without touching UIKit/AV state while launching.
        if (lock) PVLockController = controller;
        else PVHomeController = controller;
        return;
    }
    UIViewController *previous = lock ? PVLockController : PVHomeController;
    PVVideoSurface *surface = lock ? PVLockSurface : PVHomeSurface;
    if (previous != controller) {
        [surface setPlaybackRequested:NO];
        [surface removeFromSuperview];
        surface.mountRoot = nil;
        surface.nextHostSearch = 0;
        if (lock) PVLockController = controller;
        else PVHomeController = controller;
    }
    // Launch/reload alone own file validation and player configuration.
    // Adopting an owner must not stat all three videos on each transition.
}

// Only called AFTER a real viewDidAppear callback; never from a constructor.
static void PVStartFromVisibleController(void) {
    if (!PVRuntimeReady && !PVRuntimeInitializing && NSThread.isMainThread &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive) PVStartRuntime();
}
static void PVAdoptControlController(UIViewController *controller) {
    if (!PVRuntimeReady || PVApplyingConfiguration) {
        PVControlController = controller;
        return;
    }
    if (PVControlController != controller) {
        [PVControlSurface setPlaybackRequested:NO];
        [PVControlSurface removeFromSuperview];
        PVControlSurface.mountRoot = nil;
        PVControlSurface.nextHostSearch = 0;
        PVControlController = controller;
    }
    // Configuration is already prepared by runtime startup/preferences reload.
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
- (void)viewWillAppear:(BOOL)animated {
    PVAdoptController((UIViewController *)self, NO);
    PVHomeVisible = YES;
    PVRefreshSystemState();
    PVReconcile(); // Mount the prepared poster BEFORE the entrance transition.
    %orig;
    PVReconcile();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    PVStartFromVisibleController();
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
    if (PVHomeController == (UIViewController *)self) PVMount(PVHomeController, PVHomeSurface);
}
%end

%hook CSCoverSheetViewController
- (void)viewDidLoad {
    %orig;
    PVAdoptController((UIViewController *)self, YES);
    PVRefreshSystemState();
    PVReconcile();
}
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
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    PVStartFromVisibleController();
    PVAdoptController((UIViewController *)self, YES);
    PVCoverVisible = YES;
    PVRefreshSystemState();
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
    if (PVLockController == (UIViewController *)self) PVMount(PVLockController, PVLockSurface);
}
%end

%group PVLaunchHooks
%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    // The original SpringBoard launch callback must finish before startup.
    PVStartRuntime();
}
%end
%end

%group PVFrontDisplayHooks
%hook SpringBoard
- (void)frontDisplayDidChange:(id)display {
    // Do not force-pause every player on a workspace notification: many are
    // same-owner updates. The synchronous reconcile stops only actual losers.
    %orig;
    // Home must reconcile in this same main-thread transition, not one frame
    // later. Keep a second pass for asynchronous workspace state propagation.
    if (NSThread.isMainThread) {
        PVRefreshSystemState();
        PVReconcile();
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        PVRefreshSystemState();
        PVReconcile();
    });
}
%end
%end

// Hook just ONE CC owner (overlay preferred; module controller fallback).
// These are ordinary UIViewController lifecycle methods, not guessed ivars.
@interface PVControlCenterController : UIViewController
@end
%group PVControlCenterHooks
%hook PVControlCenterController
- (void)viewDidLoad {
    %orig;
    PVAdoptControlController((UIViewController *)self);
    PVMount(PVControlController, PVControlSurface);
}
- (void)viewWillAppear:(BOOL)animated {
    PVAdoptControlController((UIViewController *)self);
    PVRefreshSystemState();
    PVControlVisible = YES;
    PVControlDisappearing = NO;
    ++PVControlDismissalGeneration;
    PVReconcile();
    %orig;
    PVReconcile();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    PVStartFromVisibleController();
    PVAdoptControlController((UIViewController *)self);
    if (PVControlController == (UIViewController *)self) {
        PVRefreshSystemState();
        PVControlVisible = YES;
        PVControlDisappearing = NO; // Also handles a cancelled dismissal.
        ++PVControlDismissalGeneration;
        PVReconcile();
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    if (PVControlController == (UIViewController *)self) PVBeginControlDismissal();
    %orig;
    if (PVControlController == (UIViewController *)self) {
        // Interactive cancellation is an explicit re-presentation, not a raw
        // visibility query. Ignore completions belonging to an older gesture.
        NSUInteger generation = PVControlDismissalGeneration;
        __weak UIViewController *owner = (UIViewController *)self;
        id<UIViewControllerTransitionCoordinator> coordinator = [(UIViewController *)self transitionCoordinator];
        [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            if (!context.isCancelled || !owner || owner != PVControlController ||
                generation != PVControlDismissalGeneration || !PVControlDisappearing) return;
            ++PVControlDismissalGeneration;
            PVControlDisappearing = NO;
            PVControlVisible = YES;
            PVReconcile();
        }];
    }
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (PVControlController == (UIViewController *)self) {
        // Keep the surface latch closed even if the private query lags. Module
        // expansion may keep the cover gate set until the overlay reappears.
        BOOL visible = NO;
        if (!PVReadControlVisibility(&visible) || !visible) PVControlVisible = NO;
        PVRefreshSystemState();
        PVReconcile();
    }
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (PVControlController == (UIViewController *)self) PVMount(PVControlController, PVControlSurface);
}
%end
%end

// Runtime-guarded state callbacks keep the CC cover gate across expansion and
// interactive dismissal; never hook a callback absent from this OS build.
@interface SBControlCenterController : NSObject
@end
%group PVControlStateHooks
%hook SBControlCenterController
- (void)_willPresent {
    PVControlStateController = self;
    PVControlVisible = YES;
    PVControlDisappearing = NO;
    ++PVControlDismissalGeneration;
    PVReconcile();
    %orig;
}
- (void)_didPresent {
    %orig;
    PVControlStateController = self;
    PVRefreshSystemState();
    PVControlVisible = YES;
    PVControlDisappearing = NO;
    ++PVControlDismissalGeneration;
    PVReconcile();
}
- (void)_willDismiss {
    PVControlStateController = self;
    PVBeginControlDismissal();
    %orig;
}
- (void)_didDismiss {
    %orig;
    PVControlStateController = self;
    PVControlDisappearing = YES; // Reopen ONLY on a presentation/cancellation.
    ++PVControlDismissalGeneration;
    PVRefreshSystemState();
    PVControlVisible = NO; // Completion wins over a lagging visibility query.
    PVReconcile();
}
%end
%end

// Optional, class-guarded background-only hooks. No blanket UIView hook.
@interface SBFWallpaperView : UIView
@end
@interface SBFWallpaperContainerView : UIView
@end
%group PVWallpaperViewHooks
%hook SBFWallpaperView
- (void)didAddSubview:(UIView *)subview {
    %orig;
    PVRepairHost((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    PVRepairHost((UIView *)self);
}
%end
%end
%group PVWallpaperContainerHooks
%hook SBFWallpaperContainerView
- (void)didAddSubview:(UIView *)subview {
    %orig;
    PVRepairHost((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    PVRepairHost((UIView *)self);
}
%end
%end

// Only two evidence-backed view classes are hooked. Both retain Apple's
// gesture/action handlers and labels; PVVideoSurface is noninteractive.
@interface PVNotificationShortLookView : UIView
@end
@interface PVNotificationActionButton : UIControl
@end
static void PVUpdateActionCard(UIView *button) {
    if (!PVRuntimeReady || !NSThread.isMainThread || PVUpdatingCards) return;
    UIView *group = PVCardAncestor(button.superview, @"PLPlatterActionButtonsView");
    UIView *cell = PVCardAncestor(button.superview, @"NCNotificationListCell");
    UIStackView *stack = (UIStackView *)PVCardView(group, @"buttonsStackView");
    if (!group || !cell || ![stack isKindOfClass:UIStackView.class] ||
        ![stack.arrangedSubviews containsObject:button]) {
        PVForgetCard(button);
        PVReconcile();
        return;
    }
    UIView *defaultButton = PVCardView(group, @"defaultActionButton");
    if (button == defaultButton) {
        // The iOS 17 header declares UIAction*, but that does not establish
        // iOS 16.3's Clear identifier. Destructive/default is NOT sufficient
        // proof of Clear. Leave this button native until its semantic adapter
        // is verified; notificationClear preferences are reserved, not support.
        PVForgetCard(button);
        PVReconcile();
    } else if (defaultButton) {
        PVRegisterCard(button, PVCardOptions);
    } else { PVForgetCard(button); PVReconcile(); }
}
%group PVNotificationShortLookHooks
%hook PVNotificationShortLookView
- (void)layoutSubviews {
    %orig;
    PVRegisterCard((UIView *)self, PVCardNotification);
}
- (void)didMoveToWindow {
    %orig;
    PVRegisterCard((UIView *)self, PVCardNotification);
}
- (void)willMoveToSuperview:(UIView *)parent {
    if (!parent) { PVForgetCard((UIView *)self); PVReconcile(); }
    %orig;
}
- (void)setHidden:(BOOL)hidden {
    %orig;
    PVRegisterCard((UIView *)self, PVCardNotification);
}
%end
%end
%group PVNotificationActionHooks
%hook PVNotificationActionButton
- (void)layoutSubviews {
    %orig;
    PVUpdateActionCard((UIView *)self);
}
- (void)didMoveToWindow {
    %orig;
    PVUpdateActionCard((UIView *)self);
}
- (void)willMoveToSuperview:(UIView *)parent {
    if (!parent) { PVForgetCard((UIView *)self); PVReconcile(); }
    %orig;
}
- (void)setHidden:(BOOL)hidden {
    %orig;
    PVUpdateActionCard((UIView *)self);
}
%end
%end
static BOOL PVCardClassHasViewAPI(Class cls, NSArray<NSString *> *getters) {
    Class viewClass = NSClassFromString(@"UIView");
    Class ancestor = cls;
    while (ancestor && ancestor != viewClass) ancestor = class_getSuperclass(ancestor);
    if (!cls || !ancestor) return NO;
    for (NSString *name in getters) {
        Method method = class_getInstanceMethod(cls, NSSelectorFromString(name));
        char type[16] = {0};
        if (!method || method_getNumberOfArguments(method) != 2) return NO;
        method_getReturnType(method, type, sizeof(type));
        if (type[0] != '@') return NO;
    }
    for (NSString *name in @[@"layoutSubviews", @"didMoveToWindow", @"willMoveToSuperview:", @"setHidden:"])
        if (!class_getInstanceMethod(cls, NSSelectorFromString(name))) return NO;
    return YES;
}
static void PVInstallCardHooks(void) {
    // Called only AFTER launch, never in ctor. Classes absent from this build
    // are optional; do not fabricate NCNotificationListCellActionButtonsView.
    Class shortLook = NSClassFromString(@"NCNotificationShortLookView");
    if (PVCardClassHasViewAPI(shortLook, @[@"backgroundMaterialView"]) &&
        (class_getInstanceMethod(shortLook, NSSelectorFromString(@"notificationContentView")) ||
         class_getInstanceMethod(shortLook, NSSelectorFromString(@"_notificationContentView")))) {
        %init(PVNotificationShortLookHooks, PVNotificationShortLookView = shortLook);
        NSLog(@"[PengVideo] Optional notification adapter installed; unknown hierarchies remain native");
    } else NSLog(@"[PengVideo] Notification adapter unavailable on this build");
    Class button = NSClassFromString(@"PLPlatterActionButton");
    Class group = NSClassFromString(@"PLPlatterActionButtonsView");
    if (PVCardClassHasViewAPI(button, @[@"backgroundView", @"titleLabel"]) &&
        PVCardClassHasViewAPI(group, @[@"buttonsStackView", @"defaultActionButton", @"defaultAction"]) &&
        NSClassFromString(@"NCNotificationListCell")) {
        %init(PVNotificationActionHooks, PVNotificationActionButton = button);
        NSLog(@"[PengVideo] Optional notification options adapter installed; Clear remains native (semantic identifier unverified)");
    } else NSLog(@"[PengVideo] Notification options/clear adapters unavailable on this build");
}

static void PVInstallAudioObservers(void) {
    if (PVProcessObservers) return;
    PVProcessObservers = [NSMutableArray new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id interruption = [center addObserverForName:AVAudioSessionInterruptionNotification
        object:AVAudioSession.sharedInstance queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
            PVAudioInterrupted = type == AVAudioSessionInterruptionTypeBegan;
            ++PVAudioRevision;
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
            ++PVAudioRevision;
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
            ++PVAudioRevision;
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

static void PVStartRuntime(void) {
    // This function has only verified lifecycle callers: didFinishLaunching,
    // didBecomeActive, or an active controller AFTER viewDidAppear.
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PVStartRuntime(); });
        return;
    }
    if (PVRuntimeReady || PVRuntimeInitializing) return;
    PVLaunchObserved = YES;
    PVRuntimeInitializing = YES;
    // Leave the system callback before constructing any UIKit/AV objects.
    dispatch_async(dispatch_get_main_queue(), ^{
        PVReadPreferences();
        PVInstallAudioObservers();
        PVRegisterNotification("com.apple.iokit.hid.displayStatus", &PVDisplayToken, NO);
        PVRegisterNotification("com.apple.springboard.hasBlankedScreen", &PVBlankToken, NO);
        PVRegisterNotification("com.apple.springboard.lockstate", &PVLockToken, NO);
        PVRegisterNotification("com.apple.springboard.frontmostapplicationchanged", &PVFrontmostToken, NO);
        PVRegisterNotification(PVReloadNotification, &PVReloadToken, YES);
        PVApplyConfiguration(NO);
        PVRuntimeInitializing = NO;
        PVRuntimeReady = YES;
        PVInstallCardHooks();
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        if (PVLaunchObserver) { [center removeObserver:PVLaunchObserver]; PVLaunchObserver = nil; }
        if (PVActiveObserver) { [center removeObserver:PVActiveObserver]; PVActiveObserver = nil; }
        NSLog(@"[PengVideo] Launch-safe runtime ready (0.3.0)");
        PVRefreshSystemState();
        PVReconcile();
    });
}

// Preferences is a separate process/runtime: no SpringBoard controllers,
// display Darwin tokens, wallpaper surfaces or lock/CC queries are initialized.
static BOOL PVSettingsEnabled, PVSettingsVisible, PVSettingsApplicationActive;
static float PVSettingsVolume;
static NSString *PVSettingsPath;
static PVVideoSurface *PVSettingsSurface;
static __weak UIViewController *PVSettingsController;
static __weak UITableView *PVSettingsTable;
static UIView *PVSettingsOriginalBackground;
static UIColor *PVSettingsOriginalColor;
static NSMutableArray *PVSettingsObservers;
static void PVRestoreSettingsTable(void) {
    UITableView *table = PVSettingsTable;
    if (table.backgroundView == PVSettingsSurface) table.backgroundView = PVSettingsOriginalBackground;
    if ([table.backgroundColor isEqual:UIColor.clearColor]) table.backgroundColor = PVSettingsOriginalColor;
    [PVSettingsSurface removeFromSuperview];
    PVSettingsTable = nil;
    PVSettingsOriginalBackground = nil;
    PVSettingsOriginalColor = nil;
}
static void PVConfigureSettings(void) {
    if (!PVRuntimeReady && !PVRuntimeInitializing) return;
    NSDictionary *preferences = [NSDictionary dictionaryWithContentsOfFile:PVPreferencesPath];
    if (![preferences isKindOfClass:NSDictionary.class]) preferences = @{};
    PVEnabled = PVBool(preferences, @"enabled", YES);
    PVSettingsEnabled = PVBool(preferences, @"settingsEnabled", NO);
    PVSettingsPath = [PVPath(preferences[@"settingsVideoPath"], @"") copy];
    PVSettingsVolume = PVBool(preferences, @"settingsSoundEnabled", NO) ? PVVolume(preferences[@"settingsVolume"]) : 0;
    if (!PVSettingsSurface) {
        PVSettingsSurface = [[PVVideoSurface alloc] initWithFrame:CGRectZero];
        PVSettingsSurface.alpha = 0.55;
    }
    [PVSettingsSurface configurePath:PVSettingsPath enabled:(PVEnabled && PVSettingsEnabled)
                             volume:PVSettingsVolume force:NO];
}
static void PVReconcileSettings(void) {
    if (!PVSettingsProcess || !PVRuntimeReady || PVApplyingConfiguration || !NSThread.isMainThread) return;
    BOOL active = PVSettingsApplicationActive && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                  !PVAudioInterrupted && PVSettingsVisible;
    UIViewController *controller = PVSettingsController;
    UITableView *table = (UITableView *)PVCardView(controller, @"table");
    BOOL usable = PVEnabled && PVSettingsEnabled && PVSettingsPath.length &&
        [table isKindOfClass:UITableView.class] && PVCardVisible(table) &&
        [table isDescendantOfView:controller.viewIfLoaded] &&
        (!table.backgroundView || table.backgroundView == PVSettingsSurface) &&
        PVSettingsSurface.sourceFingerprint && !PVSettingsSurface.failed;
    [PVSettingsSurface setPlaybackRequested:(active && usable)];
    BOOL frame = PVSettingsSurface.posterView.image ||
        (PVSettingsSurface.hasDisplayedFrame && PVSettingsSurface.videoLayer.readyForDisplay);
    if (!usable || !frame) { PVRestoreSettingsTable(); return; }
    // UITableView's public backgroundView contract puts this behind cells,
    // headers and scroll indicators. Never clear cell/label/navigation colors.
    // An existing custom background may carry empty-state text: leave it native.
    if (table.backgroundView && table.backgroundView != PVSettingsSurface) return;
    if (PVSettingsTable != table) {
        PVRestoreSettingsTable();
        PVSettingsTable = table;
        PVSettingsOriginalBackground = table.backgroundView;
        PVSettingsOriginalColor = table.backgroundColor;
        table.backgroundColor = UIColor.clearColor;
        table.backgroundView = PVSettingsSurface;
    }
    [PVSettingsSurface updatePresentation];
}
static void PVStartSettingsRuntime(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ PVStartSettingsRuntime(); }); return; }
    PVSettingsApplicationActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (PVRuntimeReady) { PVConfigureSettings(); PVReconcileSettings(); return; }
    if (PVRuntimeInitializing) return;
    PVLaunchObserved = YES;
    PVRuntimeInitializing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        PVConfigureSettings();
        PVInstallAudioObservers();
        notify_register_dispatch(PVReloadNotification, &PVReloadToken, dispatch_get_main_queue(), ^(int token) {
            (void)token;
            PVAudioResumeAllowed = YES;
            ++PVAudioRevision;
            PVConfigureSettings();
            PVReconcileSettings();
        });
        PVRuntimeInitializing = NO;
        PVRuntimeReady = YES;
        NSLog(@"[PengVideo] Launch-safe Preferences runtime ready (0.3.0); PSListController tables only");
        PVReconcileSettings();
    });
}
@interface PVSettingsListController : UIViewController
@end
%group PVSettingsListHooks
%hook PVSettingsListController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    PVSettingsController = (UIViewController *)self;
    PVSettingsVisible = YES;
    PVReconcileSettings();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    PVSettingsController = (UIViewController *)self;
    PVSettingsVisible = YES;
    PVStartSettingsRuntime();
}
- (void)viewWillDisappear:(BOOL)animated {
    if (PVSettingsController == (UIViewController *)self) {
        PVSettingsVisible = NO;
        [PVSettingsSurface setPlaybackRequested:NO];
    }
    %orig;
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (PVSettingsController == (UIViewController *)self) PVRestoreSettingsTable();
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (PVSettingsController == (UIViewController *)self) PVReconcileSettings();
}
%end
%end
static void PVInstallSettingsHooks(void) {
    Class controller = NSClassFromString(@"PSListController");
    Class ancestor = controller, base = NSClassFromString(@"UIViewController");
    while (ancestor && ancestor != base) ancestor = class_getSuperclass(ancestor);
    Method table = class_getInstanceMethod(controller, NSSelectorFromString(@"table"));
    char type[16] = {0};
    if (table) method_getReturnType(table, type, sizeof(type));
    if (!ancestor || !table || type[0] != '@' || method_getNumberOfArguments(table) != 2) return;
    %init(PVSettingsListHooks, PVSettingsListController = controller);
    // Foundation observers only during injection. UIKit/player creation happens
    // after the real application launch/active notification or viewDidAppear.
    PVSettingsObservers = [NSMutableArray new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationDidFinishLaunchingNotification, UIApplicationDidBecomeActiveNotification]) {
        id token = [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note; PVStartSettingsRuntime();
        }];
        [PVSettingsObservers addObject:token];
    }
    id inactive = [center addObserverForName:UIApplicationWillResignActiveNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note; PVSettingsApplicationActive = NO; [PVSettingsSurface setPlaybackRequested:NO];
        }];
    [PVSettingsObservers addObject:inactive];
    id background = [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note; [PVSettingsSurface disposePlayer]; PVRestoreSettingsTable();
        }];
    [PVSettingsObservers addObject:background];
}

%ctor {
    @autoreleasepool {
        // Foundation-only target guard: iOS 15.x / 16.x / 17.0.x. No model
        // whitelist, no UIKit version/screen access at injection time.
        NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
        if (version.majorVersion < 15 || version.majorVersion > 17 ||
            (version.majorVersion == 17 && version.minorVersion > 0)) return;
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) {
            PVSettingsProcess = YES;
            PVInstallSettingsHooks();
            return;
        }
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        PVReadPreferences(); // Ready before any newly hooked lifecycle method.
        %init;
        Class springBoard = NSClassFromString(@"SpringBoard");
        if (class_getInstanceMethod(springBoard, NSSelectorFromString(@"applicationDidFinishLaunching:"))) {
            %init(PVLaunchHooks);
        }
        if (class_getInstanceMethod(springBoard, NSSelectorFromString(@"frontDisplayDidChange:"))) {
            %init(PVFrontDisplayHooks);
        }
        Class controlCenter = NSClassFromString(@"CCUIModularControlCenterOverlayViewController");
        if (!controlCenter) controlCenter = NSClassFromString(@"CCUIModularControlCenterViewController");
        // Inspect class metadata without messaging UIKit classes (+initialize).
        Class controllerBase = NSClassFromString(@"UIViewController");
        Class ancestor = controlCenter;
        while (ancestor && ancestor != controllerBase) ancestor = class_getSuperclass(ancestor);
        if (controlCenter && ancestor) {
            %init(PVControlCenterHooks, PVControlCenterController = controlCenter);
        }
        Class controlState = NSClassFromString(@"SBControlCenterController");
        if (class_getInstanceMethod(controlState, NSSelectorFromString(@"_willPresent")) &&
            class_getInstanceMethod(controlState, NSSelectorFromString(@"_didPresent")) &&
            class_getInstanceMethod(controlState, NSSelectorFromString(@"_willDismiss")) &&
            class_getInstanceMethod(controlState, NSSelectorFromString(@"_didDismiss"))) {
            %init(PVControlStateHooks);
        }
        if (NSClassFromString(@"SBFWallpaperView")) {
            %init(PVWallpaperViewHooks);
        }
        if (NSClassFromString(@"SBFWallpaperContainerView")) {
            %init(PVWallpaperContainerHooks);
        }
        // No UIKit/player/audio/private-singleton work at dyld initialization.
        // A main-queue dispatch alone is NOT proof that UIKit has launched.
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        PVLaunchObserver = [center addObserverForName:UIApplicationDidFinishLaunchingNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                (void)note;
                PVStartRuntime();
            }];
        PVActiveObserver = [center addObserverForName:UIApplicationDidBecomeActiveNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                (void)note;
                PVStartRuntime();
            }];
    }
}
