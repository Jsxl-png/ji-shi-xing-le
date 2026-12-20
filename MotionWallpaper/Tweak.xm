// Independent SpringBoard runtime, iOS 15 minimum. ARC; UIKit/AVFoundation/QuartzCore/ImageIO.
// Private adapters are capability + hierarchy checked, not an OS/device whitelist.
#import "PMShared.h"
#import "PMDiagnostics.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#import <notify.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <limits.h>
#import <errno.h>
#import <stdio.h>
#import <pwd.h>
#import <os/log.h>
#import <time.h>

// Fixed numeric-only v3 caches; the generic v2 ring below is unchanged.
static uint64_t PMSceneDiagnostics[PM_DIAG_SCENE_COUNT];
static int PMDiagnosticExtraTokens[PM_DIAG_EXTRA_COUNT];
static uint64_t PMDiagnosticExtras[PM_DIAG_EXTRA_COUNT];
static BOOL PMHomeFrontEventPending;
static uint32_t PMHomeHistorySequence;
static unsigned PMHomeHistoryCount, PMHomeHistoryNext;
static uint64_t PMHomeHistoryLastA, PMHomeHistoryLastB;
static BOOL PMHomeHistoryLastKnown;
// Pure numeric joint-ring packer. No admission state is changed or consulted.
static BOOL PMDiagnosticHomeRecord(uint64_t payload, uint64_t context, uint32_t seconds) {
    uint64_t key = (payload & UINT64_C(0xffffffff)) & ~(UINT64_C(31) << 3);
    context &= PM_DIAG_HOME_CONTEXT_MASK & ~PM_DIAG_HOME_CONTEXT_RESERVED_MASK;
    // Every observed actual front event is retained, even consecutive identical
    // callbacks; unchanged reconcile/safety observations alone are deduplicated.
    if (!(context & (UINT64_C(1) << 37)) && PMHomeHistoryLastKnown &&
        PMHomeHistoryLastA == key && PMHomeHistoryLastB == context) return NO;
    PMHomeHistoryLastKnown = YES; PMHomeHistoryLastA = key; PMHomeHistoryLastB = context;
    if (PMHomeHistorySequence != UINT32_MAX) ++PMHomeHistorySequence;
    uint64_t sequence = PMHomeHistorySequence & UINT64_C(65535);
    PMDiagnosticExtras[PM_DIAG_EXTRA_HOME_A_BASE + PMHomeHistoryNext] = (payload & UINT64_C(0xffffffff)) |
        (sequence << 32) | ((uint64_t)(seconds > 65535 ? 65535 : seconds) << 48);
    PMDiagnosticExtras[PM_DIAG_EXTRA_HOME_B_BASE + PMHomeHistoryNext] = context | (sequence << 48);
    PMHomeHistoryNext = (PMHomeHistoryNext + 1) % PM_DIAG_HOME_HISTORY_CAPACITY;
    if (PMHomeHistoryCount < PM_DIAG_HOME_HISTORY_CAPACITY) ++PMHomeHistoryCount;
    PMDiagnosticExtras[PM_DIAG_EXTRA_HOME_META] = PMHomeHistoryCount |
        ((uint64_t)PMHomeHistoryNext << 8) | ((uint64_t)PMHomeHistorySequence << 16);
    return YES;
}
static uint32_t PMHistorySequence;
static unsigned PMHistoryCount, PMHistoryNext;
// Polls share per-scene state keys; other records break that state run.
static uint64_t PMHistoryPollPayload[6], PMHistoryLastPayload;
static BOOL PMHistoryPollKnown[6], PMHistoryLastKnown;
// Layout is an observation, not an appearance/front/lock transition. Keep its
// last per-scene numeric observation across intervening reconcile records.
static uint64_t PMHistoryLayoutPayload[6];
static BOOL PMHistoryLayoutKnown[6];
static uint32_t PMLastReconcileSeconds;
static uint32_t PMDiagnosticSeconds(void) {
    static BOOL known;
    static uint64_t baseline;
    static uint32_t previous;
    struct timespec now;
    // Unavailable time is exported as saturated/indeterminate, never age zero.
    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0 || now.tv_sec < 0) return UINT32_MAX;
    uint64_t seconds = (uint64_t)now.tv_sec;
    if (!known) { baseline = seconds; known = YES; }
    uint64_t elapsed = seconds >= baseline ? seconds - baseline : 0;
    uint32_t value = elapsed > UINT32_MAX ? UINT32_MAX : (uint32_t)elapsed;
    if (value > previous) previous = value;
    return previous;
}
static void PMDiagnosticRecord(unsigned scene, unsigned event, unsigned flags) {
    if (scene > 6 || event == 0 || event >= 25) return;
    uint64_t state = scene < 6 ? PMSceneDiagnostics[scene] : 0;
    uint64_t payload = scene | ((uint64_t)event << 3) |
        (PM_DIAG_SCENE_GATE(state) << 8) | (PM_DIAG_SCENE_MOUNT(state) << 16) |
        ((uint64_t)(flags & 255) << 24);
    BOOL poll = scene < 6 && (event == PMDiagEventReconcile || event == PMDiagEventSafety);
    BOOL layout = scene < 6 && event == PMDiagEventLayout;
    if (layout) {
        if (PMHistoryLayoutKnown[scene] && PMHistoryLayoutPayload[scene] == payload) return;
        PMHistoryLayoutKnown[scene] = YES; PMHistoryLayoutPayload[scene] = payload;
        // A changed observation can be recorded, but unchanged six-scene poll
        // results must not be invalidated merely by a layout callback.
    } else if (poll) {
        // Reconcile/safety describe the same state, not a new event every second.
        uint64_t key = payload & ~(31ULL << 3);
        if (PMHistoryPollKnown[scene] && PMHistoryPollPayload[scene] == key) return;
        PMHistoryPollKnown[scene] = YES; PMHistoryPollPayload[scene] = key;
    } else {
        // Only adjacent identical records are duplicates. Any real event makes
        // the next reconcile observable again, including a return to old state.
        if (PMHistoryLastKnown && PMHistoryLastPayload == payload) return;
        for (unsigned i = 0; i < 6; ++i) {
            PMHistoryPollKnown[i] = NO;
            PMHistoryLayoutKnown[i] = NO;
        }
    }
    PMHistoryLastKnown = YES; PMHistoryLastPayload = payload;
    if (PMHistorySequence != UINT32_MAX) ++PMHistorySequence;
    uint32_t seconds = PMDiagnosticSeconds();
    PMDiagnosticExtras[PM_DIAG_EXTRA_HISTORY_BASE + PMHistoryNext] = payload |
        ((uint64_t)(PMHistorySequence & 65535) << 32) |
        ((uint64_t)(seconds > 65535 ? 65535 : seconds) << 48);
    PMHistoryNext = (PMHistoryNext + 1) % PM_DIAG_HISTORY_CAPACITY;
    if (PMHistoryCount < PM_DIAG_HISTORY_CAPACITY) ++PMHistoryCount;
    PMDiagnosticExtras[PM_DIAG_EXTRA_HISTORY_META] = PMHistoryCount |
        ((uint64_t)PMHistoryNext << 8) | ((uint64_t)PMHistorySequence << 16);
}

// Numeric-only diagnostics. Never publish paths, names, notification content,
// error descriptions, pointers or media. Snapshots are main-queue owned; dyld
// initialization publishes only C bootstrap state and never starts UIKit/AV.
static int PMDiagnosticRequestToken = NOTIFY_TOKEN_INVALID, PMDiagnosticResponseToken = NOTIFY_TOKEN_INVALID;
static int PMDiagnosticRuntimeToken = NOTIFY_TOKEN_INVALID;
static int PMDiagnosticSceneTokens[PM_DIAG_SCENE_COUNT];
static uint64_t PMRuntimeDiagnostic = PM_DIAG_VERSION;
static NSUInteger PMReloadGeneration;
static void PMPublishDiagnostics(BOOL respond) {
    // Reconciliation only updates memory. A request is the sole writer of the
    // Darwin snapshot; do not mutate a snapshot under an unchanged response nonce.
    if (!respond || PMDiagnosticRuntimeToken == NOTIFY_TOKEN_INVALID ||
        PMDiagnosticRequestToken == NOTIFY_TOKEN_INVALID || PMDiagnosticResponseToken == NOTIFY_TOKEN_INVALID) return;
    for (NSUInteger i = 0; i < PM_DIAG_SCENE_COUNT; ++i)
        if (PMDiagnosticSceneTokens[i] == NOTIFY_TOKEN_INVALID) return;
    for (NSUInteger i = 0; i < PM_DIAG_EXTRA_COUNT; ++i)
        if (PMDiagnosticExtraTokens[i] == NOTIFY_TOKEN_INVALID) return;
    uint64_t nonce = 0;
    if (notify_get_state(PMDiagnosticRequestToken, &nonce) != NOTIFY_STATUS_OK || !nonce) return;
    // Main-queue request callbacks are the sole writer. Claim each nonce BEFORE
    // any state write, even if a write later fails. Never evict: N -> M -> N must
    // not publish N again. At the hard limit only diagnostics stop responding;
    // reconciliation/playback still update memory and are never blocked here.
    static uint64_t consumed[1024];
    static NSUInteger consumedCount;
    for (NSUInteger i = 0; i < consumedCount; ++i)
        if (consumed[i] == nonce) return;
    if (consumedCount == sizeof(consumed) / sizeof(consumed[0])) return;
    consumed[consumedCount++] = nonce;
    // Invalidate the previous response before publishing. If invalidation fails,
    // no snapshot state changes; any later failure leaves response zero.
    PMDiagnosticExtras[PM_DIAG_EXTRA_AGE] = PMLastReconcileSeconds |
        ((uint64_t)PMDiagnosticSeconds() << 32);
    if (notify_set_state(PMDiagnosticResponseToken, 0) != NOTIFY_STATUS_OK) return;
    if (notify_set_state(PMDiagnosticRuntimeToken, PMRuntimeDiagnostic) != NOTIFY_STATUS_OK) return;
    for (NSUInteger i = 0; i < PM_DIAG_SCENE_COUNT; ++i)
        if (notify_set_state(PMDiagnosticSceneTokens[i], PMSceneDiagnostics[i]) != NOTIFY_STATUS_OK) return;
    for (NSUInteger i = 0; i < PM_DIAG_EXTRA_COUNT; ++i)
        if (notify_set_state(PMDiagnosticExtraTokens[i], PMDiagnosticExtras[i]) != NOTIFY_STATUS_OK) return;
    if (notify_set_state(PMDiagnosticResponseToken, nonce) == NOTIFY_STATUS_OK)
        notify_post(PM_DIAG_RESPONSE);
}
// Auxiliary logs are deduplicated and capped at 128 per process lifetime.
static void PMDiagnosticLog(unsigned stage, NSInteger scene, int64_t a, int64_t b, int64_t c) {
    static uint64_t previous[12][7];
    static unsigned count;
    if (stage >= 12) return;
    NSUInteger index = scene >= 0 && scene < 6 ? (NSUInteger)scene : 6;
    uint64_t fingerprint = ((uint64_t)a * 0x9e3779b1ULL) ^ ((uint64_t)b << 17) ^ ((uint64_t)c << 39) ^ 1;
    if (__atomic_exchange_n(&previous[stage][index], fingerprint, __ATOMIC_RELAXED) == fingerprint) return;
    if (__atomic_fetch_add(&count, 1, __ATOMIC_RELAXED) >= 128) return;
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT,
        "[PengMotionWallpaper] diagnostic stage=%{public}u scene=%{public}ld a=%{public}lld b=%{public}lld c=%{public}lld",
        stage, (long)scene, (long long)a, (long long)b, (long long)c);
}
#if defined(__cplusplus)
extern "C" int libSandy_applyProfile(const char *profileName);
#else
extern int libSandy_applyProfile(const char *profileName);
#endif

static BOOL PMReady, PMQueued, PMReconciling, PMInterrupted, PMAudioAllowed = YES;
static BOOL PMScreenKnown, PMScreenOn, PMAudioConfigured;
// Resume permission is independent of preferences/route permission: a reload
// must not undo an interruption End that withheld shouldResume.
static BOOL PMAudioResumeAllowed = YES;
static NSInteger PMInterruptionKind(BOOL numeric, double kind) {
    if (!numeric) return -1;
    if (kind == AVAudioSessionInterruptionTypeBegan) return AVAudioSessionInterruptionTypeBegan;
    if (kind == AVAudioSessionInterruptionTypeEnded) return AVAudioSessionInterruptionTypeEnded;
    return -1;
}
static BOOL PMInterruptionMayResume(BOOL numeric, double options) {
    // Only the defined old-OS option is accepted; missing/unknown values mute.
    return numeric && options == AVAudioSessionInterruptionOptionShouldResume;
}
static BOOL PMApplyInterruption(NSInteger kind, BOOL shouldResume) {
    if (kind != AVAudioSessionInterruptionTypeBegan && kind != AVAudioSessionInterruptionTypeEnded) return NO;
    PMInterrupted = kind == AVAudioSessionInterruptionTypeBegan;
    PMAudioResumeAllowed = !PMInterrupted && shouldResume;
    PMAudioConfigured = NO;
    return YES;
}
static BOOL PMMayPlay(BOOL failed, BOOL playerExists, BOOL rateZero) {
    // Even a muted audiovisual player may reactivate the shared audio session.
    return !PMInterrupted && !failed && playerExists && rateZero;
}
static BOOL PMMaySound(BOOL requested, BOOL volumePositive, BOOL ready) {
    return !PMInterrupted && PMAudioResumeAllowed && PMAudioAllowed && requested && volumePositive && ready;
}
static BOOL PMHidePoster(BOOL playerExists, BOOL layerReady) {
    return playerExists && !PMInterrupted && layerReady;
}
static BOOL PMPosterCurrent(NSUInteger currentGeneration, NSUInteger requestedGeneration, BOOL sameGenerator) {
    return currentGeneration == requestedGeneration && sameGenerator;
}
static NSDictionary *PMPreferences, *PMFileSignatures;
static dispatch_queue_t PMIO;
static dispatch_source_t PMSafetyTimer;
static NSMutableArray *PMObservers;
static void PMReconcile(void);
static void PMSchedule(void);
static void PMStart(void);

static BOOL PMBool(id value) { return [value isKindOfClass:NSNumber.class] && [value boolValue]; }
static BOOL PMEnabled(NSString *scene) {
    return PMBool(PMPreferences[@"Enabled"]) && PMBool(PMPreferences[PMKey(scene, @"Enabled")]);
}
static NSString *PMPath(NSString *scene) {
    id value = PMPreferences[PMKey(scene, @"VideoPath")];
    return [value isKindOfClass:NSString.class] && PMPathIsInMediaDirectory(value) ? value : nil;
}
static BOOL PMKind(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}
static id PMObject(id object, NSString *name) {
    if (!object) return nil;
    SEL sel = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), sel);
    char type[32] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}
static UIView *PMView(id object, NSString *name) {
    id result = PMObject(object, name);
    return [result isKindOfClass:UIView.class] ? result : nil;
}
static id PMShared(NSString *name) {
    Class cls = NSClassFromString(name);
    return PMObject(cls, class_getClassMethod(cls, NSSelectorFromString(@"sharedInstanceIfExists")) ?
        @"sharedInstanceIfExists" : @"sharedInstance");
}
static BOOL PMReadBool(id object, NSString *name, BOOL *out) {
    if (!object) return NO;
    SEL sel = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(object_getClass(object), sel);
    char type[16] = {0};
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    method_getReturnType(m, type, sizeof(type));
    if (type[0] != 'B' && type[0] != 'c') return NO;
    *out = ((BOOL (*)(id, SEL))objc_msgSend)(object, sel);
    return YES;
}
static UIView *PMAncestor(UIView *view, NSString *name) {
    for (NSUInteger i = 0; view && i < 32; ++i, view = view.superview)
        if (PMKind(view, name)) return view;
    return nil;
}
static UIView *PMBranch(UIView *view, UIView *parent) {
    for (NSUInteger i = 0; view && i < 32; ++i, view = view.superview)
        if (view.superview == parent) return view;
    return nil;
}
static BOOL PMVisible(UIView *view) {
    UIWindow *window = view.window;
    if (!window || CGRectIsEmpty(view.bounds)) return NO;
    CGRect rect = [view convertRect:view.bounds toView:window];
    if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
        !isfinite(rect.size.width) || !isfinite(rect.size.height)) return NO;
    for (NSUInteger i = 0; view && i < 48; ++i, view = view.superview) {
        if (view.hidden || view.alpha < 0.02) return NO;
        if (view.clipsToBounds || view == window) {
            rect = CGRectIntersection(rect, [view convertRect:view.bounds toView:window]);
            if (CGRectIsNull(rect) || CGRectIsEmpty(rect)) return NO;
        }
        if (view == window) return YES;
    }
    return NO;
}

// Off-main only. Ownership belongs to the mobile data principal, NOT to the
// caller's uid (which is not a portable ownership contract across bootstraps).
// Failure to resolve that principal remains fail-closed; never accept root or
// arbitrary callers' files as a fallback.
static BOOL PMMobileUID(uid_t *uid) {
    struct passwd entry, *found = NULL;
    char buffer[4096];
    if (getpwnam_r("mobile", &entry, buffer, sizeof(buffer), &found) != 0 || !found) return NO;
    *uid = found->pw_uid; return YES;
}
struct PMMediaCheck { unsigned reason; int error; };
static BOOL PMValidateFile(NSString *path, PMMediaCheck *check = NULL) {
    PMMediaCheck result = {0, 0};
    auto reject = [&](unsigned reason, int error = 0) -> BOOL {
        result.reason = reason; result.error = error; if (check) *check = result; return NO;
    };
    if (check) *check = result;
    if (!PMPathIsInMediaDirectory(path)) return reject(1);
    uid_t mobile;
    if (!PMMobileUID(&mobile)) return reject(2);
    char canonical[PATH_MAX], root[PATH_MAX];
    if (!realpath(PM_MEDIA_DIRECTORY.fileSystemRepresentation, root)) return reject(3, errno);
    // Only Apple's /var -> /private/var alias, never a jailbreak data rewrite.
    if (strcmp(root, "/var/mobile/Library/PengMotionWallpaper") != 0 &&
        strcmp(root, "/private/var/mobile/Library/PengMotionWallpaper") != 0) return reject(4);
    NSString *expected = [[NSString stringWithUTF8String:root] stringByAppendingString:
        [path substringFromIndex:PM_MEDIA_DIRECTORY.length]];
    if (!realpath(path.fileSystemRepresentation, canonical)) return reject(5, errno);
    if (strcmp(canonical, expected.fileSystemRepresentation) != 0) return reject(6);
    struct stat directory;
    if (lstat(root, &directory) != 0) return reject(7, errno);
    if (!S_ISDIR(directory.st_mode)) return reject(7);
    if (directory.st_uid != mobile) return reject(8);
    if (directory.st_mode & S_IWOTH) return reject(9);
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return reject(10, errno);
    struct stat info;
    int status = fstat(fd, &info), savedError = status == 0 ? 0 : errno;
    close(fd);
    if (status != 0) return reject(11, savedError);
    if (!S_ISREG(info.st_mode)) return reject(12);
    if (info.st_uid != mobile) return reject(13);
    if (info.st_size <= 0 || info.st_size > (off_t)1024 * 1024 * 1024) return reject(14);
    return YES;
}

@interface PMSurface : UIView
@property(nonatomic, strong) AVQueuePlayer *player;
@property(nonatomic, strong) AVPlayerLooper *looper;
@property(nonatomic, strong) AVPlayerLayer *videoLayer;
@property(nonatomic, strong) UIImageView *imageView;
@property(nonatomic, strong) AVURLAsset *asset;
@property(nonatomic, strong) AVAssetImageGenerator *posterGenerator;
@property(nonatomic) BOOL posterTimedOut;
@property(nonatomic, copy) NSString *path;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL failed;
@property(nonatomic) BOOL wanted;
- (void)loadPath:(NSString *)path;
- (void)dispose;
@end
@implementation PMSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO; // A transparent pass-through overlay, never an opaque replacement plane.
        self.clipsToBounds = YES;
        _videoLayer = [AVPlayerLayer playerLayerWithPlayer:nil];
        _videoLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        [self.layer addSublayer:_videoLayer];
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_imageView];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.videoLayer.frame = self.bounds;
    [CATransaction commit];
}
- (void)dispose {
    ++self.generation;
    self.wanted = NO;
    [self.asset cancelLoading]; self.asset = nil;
    [self.posterGenerator cancelAllCGImageGeneration]; self.posterGenerator = nil;
    self.posterTimedOut = NO;
    self.player.muted = YES; [self.player pause];
    [self.looper disableLooping]; self.looper = nil;
    [self.player removeAllItems]; self.videoLayer.player = nil; self.player = nil;
    self.imageView.image = nil; self.imageView.hidden = NO;
    self.path = nil; self.loading = NO; self.failed = NO;
}
- (void)dealloc {
    [_asset cancelLoading]; [_posterGenerator cancelAllCGImageGeneration];
    [_player pause]; [_looper disableLooping];
    _videoLayer.player = nil;
}
- (void)loadPath:(NSString *)path {
    if ([self.path isEqualToString:path]) return;
    [self dispose]; self.path = path; self.loading = YES;
    NSUInteger generation = self.generation;
    __weak PMSurface *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        PMSurface *s = weak;
        if (!s || s.generation != generation || !s.loading) return;
        ++s.generation; [s.asset cancelLoading]; s.asset = nil;
        [s.posterGenerator cancelAllCGImageGeneration]; s.posterGenerator = nil;
        s.loading = NO; s.failed = YES; PMSchedule();
    });
    dispatch_async(PMIO, ^{
        BOOL valid = PMValidateFile(path);
        NSString *ext = path.pathExtension.lowercaseString;
        BOOL image = [@[@"jpg", @"jpeg", @"png", @"heic", @"heif"] containsObject:ext];
        BOOL video = [@[@"mp4", @"mov", @"m4v"] containsObject:ext];
        if (!valid || (!image && !video)) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PMSurface *s = weak; if (!s || s.generation != generation) return;
                s.loading = NO; s.failed = YES; PMSchedule();
            });
            return;
        }
        if (image) {
            NSURL *url = [NSURL fileURLWithPath:path];
            CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
            CGImageRef thumbnail = source ? CGImageSourceCreateThumbnailAtIndex(source, 0,
                (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                  (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                  (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@1536}) : NULL;
            UIImage *result = thumbnail ? [UIImage imageWithCGImage:thumbnail] : nil;
            if (thumbnail) CGImageRelease(thumbnail);
            if (source) CFRelease(source);
            dispatch_async(dispatch_get_main_queue(), ^{
                PMSurface *s = weak; if (!s || s.generation != generation) return;
                s.loading = NO; s.failed = result == nil; s.imageView.image = result; PMSchedule();
            });
            return;
        }
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path]
            options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@NO}];
        dispatch_async(dispatch_get_main_queue(), ^{
            PMSurface *s = weak; if (!s || s.generation != generation) { [asset cancelLoading]; return; }
            s.asset = asset;
        });
        [asset loadValuesAsynchronouslyForKeys:@[@"playable", @"tracks", @"duration"] completionHandler:^{
            NSError *error = nil;
            BOOL ready = [asset statusOfValueForKey:@"playable" error:&error] == AVKeyValueStatusLoaded &&
                [asset statusOfValueForKey:@"tracks" error:&error] == AVKeyValueStatusLoaded &&
                [asset statusOfValueForKey:@"duration" error:&error] == AVKeyValueStatusLoaded &&
                asset.playable && !asset.hasProtectedContent && [asset tracksWithMediaType:AVMediaTypeVideo].count > 0 &&
                CMTIME_IS_NUMERIC(asset.duration) && CMTimeGetSeconds(asset.duration) > 0;
            // A generator object alone does not decode; dispatch the actual
            // request only on the main-queue interrupted path below.
            // Non-interrupted startup retains the original asset-ready timing.
            AVAssetImageGenerator *poster = ready ? [AVAssetImageGenerator assetImageGeneratorWithAsset:asset] : nil;
            poster.maximumSize = CGSizeMake(768, 768);
            poster.appliesPreferredTrackTransform = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                PMSurface *s = weak; if (!s || s.generation != generation) return;
                s.failed = !ready;
                if (!ready) { s.loading = NO; s.asset = nil; PMSchedule(); return; }
                void (^createPlayer)(void) = ^{
                    PMSurface *current = weak;
                    if (!current || current.generation != generation) return;
                    current.loading = NO; current.asset = nil;
                    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
                    item.preferredForwardBufferDuration = 1.0;
                    current.player = [AVQueuePlayer queuePlayerWithItems:@[]];
                    current.player.muted = YES;
                    current.player.automaticallyWaitsToMinimizeStalling = YES;
                    current.player.preventsDisplaySleepDuringVideoPlayback = NO;
                    current.looper = [AVPlayerLooper playerLooperWithPlayer:current.player templateItem:item];
                    current.videoLayer.player = current.player;
                    PMSchedule();
                };
                // Read interruption only on main. A normal asset must not wait
                // for a poster and lose the original 15-second loading budget.
                if (!PMInterrupted) { createPlayer(); return; }
                s.posterGenerator = poster; s.posterTimedOut = NO;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    PMSurface *current = weak;
                    if (!current || !PMPosterCurrent(current.generation, generation, current.posterGenerator == poster)) return;
                    current.posterTimedOut = YES;
                    [poster cancelAllCGImageGeneration];
                    // Wait for the cancellation callback before creating a
                    // player. The outer 15s deadline fails closed if it stalls.
                });
                // This API performs decoding asynchronously; no synchronous
                // image/file read or copyCGImageAtTime is allowed on main.
                [poster generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:kCMTimeZero]]
                    completionHandler:^(CMTime requested, CGImageRef image, CMTime actual,
                                        AVAssetImageGeneratorResult result, NSError *posterError) {
                    (void)requested; (void)actual; (void)posterError;
                    UIImage *frame = result == AVAssetImageGeneratorSucceeded && image ? [UIImage imageWithCGImage:image] : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PMSurface *current = weak;
                        if (!current || !PMPosterCurrent(current.generation, generation, current.posterGenerator == poster)) return;
                        if (!current.posterTimedOut) current.imageView.image = frame;
                        current.posterGenerator = nil;
                        createPlayer();
                    });
                }];
                PMSchedule();
            });
        }];
    });
}
@end

@interface PMSlot : NSObject
@property(nonatomic, weak) UIView *owner;
@property(nonatomic, weak) UIView *background;
@property(nonatomic, weak) UIView *foreground;
@property(nonatomic, copy) NSString *scene;
@property(nonatomic, strong) PMSurface *surface;
@end
@implementation PMSlot
@end
static NSMutableArray<PMSlot *> *PMSlots;
static NSMapTable<UIView *, NSString *> *PMHosts;
static __weak UIViewController *PMHomeController, *PMLockController, *PMControlController;
static BOOL PMHomeVisible, PMLockVisible, PMControlVisible, PMControlCovered;
static __weak UIScene *PMHomeInactiveScene;

// No native alpha/hidden/blur/interaction property is ever changed. Disabling
// only removes our view, restoring the original composition without snapshots.
static void PMRetire(PMSlot *slot) {
    [slot.surface dispose]; [slot.surface removeFromSuperview];
    slot.surface = nil; slot.background = nil; slot.foreground = nil;
}
static void PMInvalidateHomeWallpaper(void) {
    PMDiagnosticRecord(4, PMDiagEventWallpaperInvalidated, 0);
    for (PMSlot *slot in PMSlots) if ([slot.scene isEqualToString:@"home"]) PMRetire(slot);
    PMSchedule();
}
static BOOL PMBackgroundOnly(UIView *root) {
    NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < pending.count; ++i) {
        if (i >= 100) return NO;
        UIView *v = pending[i];
        if ([v isKindOfClass:PMSurface.class]) continue;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIScrollView.class]) return NO;
        NSString *name = NSStringFromClass(v.class);
        for (NSString *word in @[@"Clock", @"Date", @"Widget", @"Complication", @"Notification", @"Icon", @"Module", @"Button", @"Label"])
            if ([name containsString:word]) return NO;
        if (pending.count + v.subviews.count > 100) return NO;
        [pending addObjectsFromArray:v.subviews];
    }
    return YES;
}
// Weak identity records are populated ONLY by native, semantically named clear
// factories. Never infer clear from default/destructive/localized button text.
static NSMapTable<UIAction *, id> *PMNativeClearOwners;
static id PMObjectArgument(id object, NSString *name, id value) {
    SEL sel = NSSelectorFromString(name);
    Method method = object ? class_getInstanceMethod(object_getClass(object), sel) : NULL;
    char result[16] = {0}, argument[16] = {0};
    if (!method || method_getNumberOfArguments(method) != 3) return nil;
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, argument, sizeof(argument));
    if (result[0] != '@' || argument[0] != '@') return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(object, sel, value);
}
static BOOL PMIsClearAction(UIView *owner) {
    if (![owner isKindOfClass:UIControl.class]) return NO;
    UIControl *button = (UIControl *)owner;
    UIView *cell = PMAncestor(owner, @"NCNotificationListCell");
    if (!cell) return NO;
    if ([button.allTargets containsObject:cell])
        for (NSNumber *event in @[@(UIControlEventTouchUpInside), @(UIControlEventPrimaryActionTriggered)])
            for (NSString *action in [button actionsForTarget:cell forControlEvent:(UIControlEvents)event.unsignedLongLongValue])
                if ([action isEqualToString:@"cellClearButtonPressed:"]) return YES;
    UIView *group = PMAncestor(owner.superview, @"PLPlatterActionButtonsView");
    UIAction *action = PMObject(group, @"defaultAction");
    id provider = PMObject(cell, @"actionProvider");
    if (!provider || ![action isKindOfClass:UIAction.class] || !action.identifier.length ||
        PMView(group, @"defaultActionButton") != owner ||
        PMObjectArgument(group, @"senderForActionWithIdentifier:", action.identifier) != owner ||
        PMObjectArgument(cell, @"senderForActionWithIdentifier:", action.identifier) != owner) return NO;
    // UIAction may be copied by native presentation. Match the live factory
    // result's identifier AND its exact native provider; identity alone is not
    // required, but no global identifier string or destructive flag is trusted.
    for (UIAction *native in PMNativeClearOwners)
        if ([PMNativeClearOwners objectForKey:native] == provider &&
            [native.identifier isEqualToString:action.identifier]) return YES;
    return NO;
}
static unsigned PMMountReason;
static BOOL PMRejectMount(unsigned reason) {
    if (PMMountReason == PMDiagMountNotAttempted) PMMountReason = reason;
    return NO;
}
static BOOL PMResolveCard(UIView *owner, NSString *scene, UIView **bg, UIView **fg) {
    UIView *background = nil, *foreground = nil;
    if ([scene isEqualToString:@"notification"] && PMKind(owner, @"NCNotificationShortLookView")) {
        BOOL prohibited = NO;
        if (PMReadBool(owner, @"screenCaptureProhibited", &prohibited) && prohibited) return PMRejectMount(PMDiagMountCardContract);
        background = PMView(owner, @"backgroundMaterialView");
        foreground = PMView(owner, @"notificationContentView") ?: PMView(owner, @"_notificationContentView");
    } else if (([scene isEqualToString:@"notificationOptions"] || [scene isEqualToString:@"notificationClear"]) &&
               (PMKind(owner, @"PLPlatterActionButton") || PMKind(owner, @"NCNotificationListCellActionButton")) &&
               PMAncestor(owner, @"NCNotificationListCell")) {
        UIView *group = PMAncestor(owner.superview, @"PLPlatterActionButtonsView") ?:
            PMAncestor(owner.superview, @"NCNotificationListCellActionButtonsView");
        UIStackView *stack = (UIStackView *)PMView(group, @"buttonsStackView");
        UIView *defaultButton = PMView(group, @"defaultActionButton");
        if (![stack isKindOfClass:UIStackView.class] || ![stack.arrangedSubviews containsObject:owner]) return PMRejectMount(PMDiagMountCardContract);
        BOOL clear = PMIsClearAction(owner);
        if ([scene isEqualToString:@"notificationClear"] ? !clear : (!defaultButton || owner == defaultButton || clear)) return PMRejectMount(PMDiagMountCardContract);
        background = PMView(owner, @"backgroundView"); foreground = PMView(owner, @"titleLabel");
    } else if ([scene isEqualToString:@"notificationClear"] && PMKind(owner, @"NCToggleControl")) {
        // Semantics from the native header's clearButton getter, NOT a localized
        // title, guessed destructive action, or any arbitrary default button.
        UIView *header = PMAncestor(owner.superview, @"NCNotificationListSectionHeaderView");
        if (!header || PMView(header, @"clearButton") != owner) return PMRejectMount(PMDiagMountCardContract);
        background = PMView(owner, @"_backgroundMaterialView");
        foreground = PMView(owner, @"_glyphView");
        UIView *title = PMView(owner, @"_titleLabel");
        if (title && !title.hidden && title.alpha > .02) foreground = title;
    } else return PMRejectMount(PMDiagMountUnsupported);
    UIView *parent = background.superview;
    if (!background) return PMRejectMount(PMDiagMountBackgroundGetter);
    if (!foreground) return PMRejectMount(PMDiagMountForegroundGetter);
    if (!parent) return PMRejectMount(PMDiagMountNoParent);
    if (background.hidden || background.alpha < .02) return PMRejectMount(PMDiagMountBackgroundInvisible);
    if (!(parent == owner || [parent isDescendantOfView:owner])) return PMRejectMount(PMDiagMountBackgroundOutside);
    UIView *branch = PMBranch(foreground, parent);
    NSUInteger b = [parent.subviews indexOfObjectIdenticalTo:background];
    NSUInteger f = [parent.subviews indexOfObjectIdenticalTo:branch];
    if (!branch || branch == background || b == NSNotFound || f == NSNotFound || b >= f) return PMRejectMount(PMDiagMountBranchOrder);
    // Every sibling after the material must stay above our z-plane, including
    // both the clear glyph and expanded confirmation text.
    for (NSUInteger i = b + 1; i < parent.subviews.count; ++i) {
        UIView *v = parent.subviews[i];
        if (![v isKindOfClass:PMSurface.class] && v.layer.zPosition < background.layer.zPosition) return PMRejectMount(PMDiagMountZPlane);
    }
    *bg = background; *fg = branch; return YES;
}
static UIViewController *PMController(NSString *scene) {
    if ([scene isEqualToString:@"home"]) return PMHomeController;
    if ([scene isEqualToString:@"lock"]) return PMLockController;
    if ([scene isEqualToString:@"control"]) return PMControlController;
    return nil;
}
static BOOL PMLifecycleFlag(NSString *scene) {
    return [scene isEqualToString:@"home"] ? PMHomeVisible :
        [scene isEqualToString:@"lock"] ? PMLockVisible :
        [scene isEqualToString:@"control"] ? PMControlVisible : NO;
}
static void PMRecordSceneEvent(unsigned event, NSString *scene, UIViewController *owner = nil, BOOL retired = NO) {
    // Observational only: do not replace the original global event or its flags.
    if (event == PMDiagEventFrontChanged) PMHomeFrontEventPending = YES;
    NSUInteger index = scene ? [PMScenes() indexOfObject:scene] : 6;
    if (index > 6) return;
    UIViewController *current = scene ? PMController(scene) : nil;
    BOOL isCurrent = owner ? owner == current : current != nil;
    UIView *view = owner ? owner.viewIfLoaded : current.viewIfLoaded;
    uint64_t state = index < 6 ? PMSceneDiagnostics[index] : 0;
    unsigned flags = (isCurrent ? 1 : 0) | (isCurrent && PMLifecycleFlag(scene) ? 2 : 0) |
        ((current || owner ? PMVisible(view) : (state & (1ULL << 4)) != 0) ? 4 : 0) | ((state & (1ULL << 5)) ? 8 : 0) |
        (PM_DIAG_SCENE_MOUNT(state) ? 16 : 0) | ((state & (1ULL << 6)) ? 32 : 0) |
        ((state & (1ULL << 7)) ? 64 : 0) | (retired ? 128 : 0);
    PMDiagnosticRecord((unsigned)index, event, flags);
}
static BOOL PMIsWallpaperScene(NSString *scene) {
    return [@[@"lock", @"home", @"control"] containsObject:scene];
}
// iOS 17 SpringBoard/SBWallpaperController.h: +sharedInstance, -_window,
// -windowScene. The controller owns a real, separate wallpaper UIWindow; no
// variant number, ivar, KVC, class-name tree search or Home index-zero guess.
static BOOL PMResolveHomeWallpaper(UIView *owner, UIView **bg, UIView **fg) {
    id controller = PMShared(@"SBWallpaperController");
    if (!PMKind(controller, @"SBWallpaperController")) return PMRejectMount(PMDiagMountWallpaperController);
    id candidate = PMObject(controller, @"_window");
    if (![candidate isKindOfClass:UIWindow.class]) return PMRejectMount(PMDiagMountWallpaperWindow);
    UIWindow *wallpaperWindow = candidate, *homeWindow = owner.window;
    UIWindowScene *scene = homeWindow.windowScene;
    if (!scene || scene == PMHomeInactiveScene || scene.activationState != UISceneActivationStateForegroundActive)
        return PMRejectMount(PMDiagMountSceneInactive);
    if (wallpaperWindow == homeWindow || wallpaperWindow.windowScene != scene || PMObject(controller, @"windowScene") != scene)
        return PMRejectMount(PMDiagMountSceneMismatch);
    if (wallpaperWindow.screen != homeWindow.screen) return PMRejectMount(PMDiagMountScreenMismatch);
    if (!isfinite(wallpaperWindow.windowLevel) || !isfinite(homeWindow.windowLevel)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
    if (wallpaperWindow.windowLevel >= homeWindow.windowLevel) return PMRejectMount(PMDiagMountWindowOrder);
    if (wallpaperWindow.layer.zPosition != homeWindow.layer.zPosition) return PMRejectMount(PMDiagMountZPlane);
    if (!PMVisible(wallpaperWindow)) return PMRejectMount(PMDiagMountBackgroundInvisible);
    if (!PMVisible(owner)) return PMRejectMount(PMDiagMountOwnerInvisible);
    // No unproven intervening/tied window may hide our wallpaper plane. This
    // is a bounded identity/level check, not a private class-name search.
    NSArray<UIWindow *> *windows = scene.windows;
    if (windows.count > 32 || ![windows containsObject:wallpaperWindow] || ![windows containsObject:homeWindow]) return PMRejectMount(PMDiagMountWindowSet);
    for (UIWindow *window in windows) {
        if (window == wallpaperWindow || window == homeWindow || !PMVisible(window)) continue;
        if (!isfinite(window.windowLevel)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
        if (window.windowLevel >= wallpaperWindow.windowLevel && window.windowLevel <= homeWindow.windowLevel)
            return PMRejectMount(PMDiagMountInterveningWindow);
    }
    // A separate lower window is safe only through a demonstrably transparent
    // Home ancestry. Opaque/colored/backed/transient Home hosts stay native.
    UIView *path = owner;
    for (NSUInteger i = 0; path && i < 48; ++i, path = path.superview) {
        CGColorRef color = path.layer.backgroundColor;
        if (path.opaque || path.alpha < .98 || path.layer.contents ||
            (color && CGColorGetAlpha(color) > .02)) return PMRejectMount(PMDiagMountOpaqueHomeAncestry);
        if (path == homeWindow) break;
    }
    if (path != homeWindow) return PMRejectMount(PMDiagMountOpaqueHomeAncestry);
    if (PMHomeController.presentedViewController) return PMRejectMount(PMDiagMountPresentedForeground);
    UIViewController *root = wallpaperWindow.rootViewController;
    UIView *native = root.viewIfLoaded;
    UIView *background = PMBranch(native, wallpaperWindow);
    if (!native || native.window != wallpaperWindow || !background) return PMRejectMount(PMDiagMountBackgroundBranch);
    if (root.presentedViewController) return PMRejectMount(PMDiagMountPresentedForeground);
    if (!PMVisible(background)) return PMRejectMount(PMDiagMountBackgroundInvisible);
    if (!PMBackgroundOnly(background)) return PMRejectMount(PMDiagMountBackgroundUnsafe);
    if (!isfinite(background.layer.zPosition)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
    NSUInteger b = [wallpaperWindow.subviews indexOfObjectIdenticalTo:background];
    if (b == NSNotFound) return PMRejectMount(PMDiagMountBackgroundBranch);
    for (NSUInteger i = 0; i < wallpaperWindow.subviews.count; ++i) {
        UIView *v = wallpaperWindow.subviews[i];
        if (v == background || [v isKindOfClass:PMSurface.class]) continue;
        if (i > b || !PMBackgroundOnly(v)) return PMRejectMount(PMDiagMountSiblingUnsafe);
        if (!isfinite(v.layer.zPosition)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
        if (v.layer.zPosition > background.layer.zPosition) return PMRejectMount(PMDiagMountZPlane);
    }
    CGRect rect = [background convertRect:background.bounds toView:wallpaperWindow];
    rect = [wallpaperWindow convertRect:rect toWindow:homeWindow];
    CGRect target = [owner convertRect:owner.bounds toView:homeWindow];
    CGRect coverage = CGRectIntersection(rect, target);
    if (!isfinite(coverage.size.width) || !isfinite(coverage.size.height)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
    if (CGRectIsNull(coverage) || coverage.size.width < target.size.width * .98 || coverage.size.height < target.size.height * .98)
        return PMRejectMount(PMDiagMountCoverage);
    *bg = background; *fg = owner; return YES;
}
// Concrete getter pairs for in-root Lock/CC; Home uses the controller-owned
// wallpaper window above its native root branch, strictly below Home's window.
static BOOL PMResolveWallpaper(UIView *owner, NSString *scene, UIView **bg, UIView **fg) {
    UIViewController *controller = PMController(scene);
    if (!controller || controller.viewIfLoaded != owner) return PMRejectMount(PMDiagMountOwnerMismatch);
    if ([scene isEqualToString:@"home"]) return PMResolveHomeWallpaper(owner, bg, fg);
    UIView *background = nil, *foreground = nil;
    if ([scene isEqualToString:@"lock"] && PMKind(owner, @"CSCoverSheetView")) {
        background = PMView(owner, @"wallpaperEffectView");
        foreground = PMView(owner, @"contentView");
        // iOS 15 CSCoverSheetView exposes slideableContentView instead. The
        // concrete candidate still passes the same branch/order/coverage gate.
        if (!foreground) foreground = PMView(owner, @"slideableContentView");
    } else if ([scene isEqualToString:@"control"] &&
               PMKind(controller, @"CCUIModularControlCenterOverlayViewController")) {
        background = PMView(controller, @"overlayBackgroundView");
        foreground = PMView(controller, @"overlayContainerView");
    } else return PMRejectMount(PMDiagMountUnsupported); // Unknown Lock/CC composition stays native.
    UIView *parent = background.superview;
    if (!background) return PMRejectMount(PMDiagMountBackgroundGetter);
    if (!foreground) return PMRejectMount(PMDiagMountForegroundGetter);
    if (!parent) return PMRejectMount(PMDiagMountNoParent);
    if (background == owner || ![background isDescendantOfView:owner]) return PMRejectMount(PMDiagMountBackgroundOutside);
    if (!PMBackgroundOnly(background)) return PMRejectMount(PMDiagMountBackgroundUnsafe);
    if (!PMVisible(background)) return PMRejectMount(PMDiagMountBackgroundInvisible);
    UIView *branch = PMBranch(foreground, parent);
    NSUInteger b = [parent.subviews indexOfObjectIdenticalTo:background];
    NSUInteger f = [parent.subviews indexOfObjectIdenticalTo:branch];
    if (!branch || branch == background || b == NSNotFound || f == NSNotFound || b >= f) return PMRejectMount(PMDiagMountBranchOrder);
    CGRect rect = [background convertRect:background.bounds toView:owner];
    CGRect coverage = CGRectIntersection(rect, owner.bounds);
    if (!isfinite(coverage.size.width) || !isfinite(coverage.size.height)) return PMRejectMount(PMDiagMountNonfiniteGeometry);
    if (CGRectIsNull(coverage) || coverage.size.width < owner.bounds.size.width * .85 ||
        coverage.size.height < owner.bounds.size.height * .85) return PMRejectMount(PMDiagMountCoverage);
    for (NSUInteger i = 0; i < parent.subviews.count; ++i) {
        UIView *v = parent.subviews[i];
        if (v == background || [v isKindOfClass:PMSurface.class]) continue;
        if (i < b && !PMBackgroundOnly(v)) return PMRejectMount(PMDiagMountSiblingUnsafe);
        if (i > b && v.layer.zPosition < background.layer.zPosition) return PMRejectMount(PMDiagMountZPlane);
    }
    *bg = background; *fg = branch; return YES;
}
static BOOL PMMount(PMSlot *slot) {
    PMMountReason = PMDiagMountNotAttempted;
    UIView *owner = slot.owner, *background = nil, *foreground = nil, *parent = nil;
    PMSurface *surface = slot.surface;
    if (!PMIsWallpaperScene(slot.scene)) {
        if (!PMResolveCard(owner, slot.scene, &background, &foreground)) return NO;
        parent = background.superview;
    } else {
        if (!PMResolveWallpaper(owner, slot.scene, &background, &foreground)) return NO;
        parent = background.superview;
    }
    if (!parent) return PMRejectMount(PMDiagMountNoParent);
    if (!PMVisible(owner)) return PMRejectMount(PMDiagMountOwnerInvisible);
    slot.background = background; slot.foreground = foreground;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    surface.frame = [background convertRect:background.bounds toView:parent];
    CGFloat radius = background.layer.cornerRadius;
    if (!PMIsWallpaperScene(slot.scene) && radius < 1) radius = MIN(20, surface.bounds.size.height / 2);
    surface.layer.cornerRadius = radius;
    surface.layer.zPosition = background.layer.zPosition;
    NSArray *siblings = parent.subviews;
    NSUInteger b = [siblings indexOfObjectIdenticalTo:background], s = [siblings indexOfObjectIdenticalTo:surface];
    if (surface.superview != parent || s != b + 1) [parent insertSubview:surface aboveSubview:background];
    [CATransaction commit];
    PMMountReason = PMDiagMountValidated;
    return YES;
}

static BOOL PMSafeMounted(PMSlot *slot) {
    PMMountReason = PMDiagMountNotAttempted;
    if (!slot.surface) return PMRejectMount(PMDiagMountSafetyNoSurface);
    UIView *parent = slot.surface.superview;
    if (!parent) return PMRejectMount(PMDiagMountSurfaceDetached);
    if (!PMVisible(slot.owner)) return PMRejectMount(PMDiagMountOwnerInvisible);
    UIView *background = slot.background;
    if (!PMIsWallpaperScene(slot.scene)) {
        UIView *bg = nil, *fg = nil;
        if (!PMResolveCard(slot.owner, slot.scene, &bg, &fg)) return NO;
        if (bg != background || fg != slot.foreground) return PMRejectMount(PMDiagMountSurfaceBranchChanged);
    } else {
        UIView *bg = nil, *fg = nil;
        if (!PMResolveWallpaper(slot.owner, slot.scene, &bg, &fg)) return NO;
        if (bg != background || fg != slot.foreground) return PMRejectMount(PMDiagMountSurfaceBranchChanged);
    }
    if (!background) return PMRejectMount(PMDiagMountBackgroundGetter);
    if (slot.surface.layer.zPosition != background.layer.zPosition) return PMRejectMount(PMDiagMountSurfaceZChanged);
    if (background) {
        if (background.superview != parent) return PMRejectMount(PMDiagMountSurfaceBranchChanged);
        NSArray *siblings = parent.subviews;
        NSUInteger b = [siblings indexOfObjectIdenticalTo:background], s = [siblings indexOfObjectIdenticalTo:slot.surface];
        if (b == NSNotFound || s != b + 1) return PMRejectMount(PMDiagMountSurfaceOrderChanged);
        for (NSUInteger i = s + 1; i < siblings.count; ++i)
            if (((UIView *)siblings[i]).layer.zPosition < slot.surface.layer.zPosition) return PMRejectMount(PMDiagMountZPlane);
    }
    // Only the evidence-backed Home adapter may mount outside its owner tree;
    // re-resolution above already re-proved scene, window identity and levels.
    BOOL inside = [slot.scene isEqualToString:@"home"] ?
        (parent == background.window && parent != slot.owner.window) :
        (parent == slot.owner || [parent isDescendantOfView:slot.owner]);
    if (!inside) return PMRejectMount(PMDiagMountOutsideOwner);
    PMMountReason = PMDiagMountValidated;
    return YES;
}
static int PMDisplayToken = NOTIFY_TOKEN_INVALID, PMBlankToken = NOTIFY_TOKEN_INVALID;
static BOOL PMSafetyPass;
static BOOL PMHasObjectGetter(id object, NSString *name) {
    Method method = class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name));
    char type[16] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    method_getReturnType(method, type, sizeof(type)); return type[0] == '@';
}
static BOOL PMHomeIsFrontmost(void) {
    id app = UIApplication.sharedApplication;
    id workspace = PMShared(@"SBMainWorkspace"), front = nil;
    uint64_t context = PMDiagnosticExtras[PM_DIAG_EXTRA_CONTEXT] & ~((63ULL) | (1ULL << 12));
    unsigned source = 0, result = 0;
    BOOL available = NO, bundleAvailable = NO, home = NO;
    if (PMHasObjectGetter(app, @"_accessibilityFrontMostApplication")) {
        source = 1; available = YES; front = PMObject(app, @"_accessibilityFrontMostApplication");
    } else if (PMHasObjectGetter(workspace, @"currentApplication")) {
        source = 2; available = YES; front = PMObject(workspace, @"currentApplication");
    }
    if (available) {
        if (!front) { result = 1; home = YES; }
        else {
            bundleAvailable = PMHasObjectGetter(front, @"bundleIdentifier");
            home = [PMObject(front, @"bundleIdentifier") isEqual:@"com.apple.springboard"];
            result = home ? 2 : 3;
        }
    }
    PMDiagnosticExtras[PM_DIAG_EXTRA_CONTEXT] = context | source | ((uint64_t)result << 2) |
        (available ? 1ULL << 4 : 0) | (bundleAvailable ? 1ULL << 5 : 0) | (home ? 1ULL << 12 : 0);
    return home;
}
static void PMRefreshScreen(void) {
    uint64_t display = 0, blank = 0;
    BOOL on = NO, dim = NO, digitizerOff = NO;
    id backlight = PMShared(@"SBBacklightController");
    BOOL getter = PMReadBool(backlight, @"screenIsOn", &on) || PMReadBool(backlight, @"isScreenOn", &on);
    BOOL displayRead = PMDisplayToken != NOTIFY_TOKEN_INVALID &&
        notify_get_state(PMDisplayToken, &display) == NOTIFY_STATUS_OK;
    if (getter) { PMScreenKnown = YES; PMScreenOn = on; }
    else if (displayRead && display <= 1) {
        // 0 remains conservative OFF, not proof that a producer has published.
        // Unknown non-boolean states must never be promoted to screen-on.
        PMScreenKnown = YES; PMScreenOn = display == 1;
    } else { PMScreenKnown = NO; PMScreenOn = NO; }
    PMReadBool(backlight, @"screenIsDim", &dim);
    PMReadBool(backlight, @"isDigitizerDisabled", &digitizerOff);
    BOOL blankRead = PMBlankToken != NOTIFY_TOKEN_INVALID &&
        notify_get_state(PMBlankToken, &blank) == NOTIFY_STATUS_OK;
    if (dim || digitizerOff || (blankRead && blank == 1)) PMScreenOn = NO;
    PMRuntimeDiagnostic &= ~((31ULL << 16) | (1ULL << 21) | (31ULL << 52));
    PMRuntimeDiagnostic |= (getter ? 1ULL << 52 : 0) | (displayRead ? 1ULL << 53 : 0) |
        (blankRead ? 1ULL << 54 : 0) | (getter && on ? 1ULL << 55 : 0) |
        (displayRead && display > 1 ? 1ULL << 56 : 0);
    PMRuntimeDiagnostic |= (PMScreenKnown ? 1ULL << 16 : 0) | (PMScreenOn ? 1ULL << 17 : 0) |
        (dim ? 1ULL << 18 : 0) | (digitizerOff ? 1ULL << 19 : 0) |
        (blankRead && blank == 1 ? 1ULL << 20 : 0) | (PMInterrupted ? 1ULL << 21 : 0);
    PMDiagnosticLog(5, -1, (getter ? 1 : 0) | (on ? 2 : 0) | (dim ? 4 : 0) |
        (digitizerOff ? 8 : 0) | (displayRead ? 16 : 0) | (blankRead ? 32 : 0), display, blank);
}
static NSInteger PMPriority(NSString *scene) {
    return [@[@"home", @"lock", @"notification", @"notificationOptions", @"notificationClear", @"control"] indexOfObject:scene];
}
static void PMSetTimer(BOOL needed) {
    if (!needed && PMSafetyTimer) { dispatch_source_cancel(PMSafetyTimer); PMSafetyTimer = nil; }
    if (!needed || PMSafetyTimer) return;
    PMSafetyTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(PMSafetyTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
        NSEC_PER_SEC, NSEC_PER_MSEC * 150);
    dispatch_source_set_event_handler(PMSafetyTimer, ^{
        PMSafetyPass = YES; PMReconcile(); PMSafetyPass = NO;
    });
    dispatch_resume(PMSafetyTimer);
}
static BOOL PMConfigureAudio(void) {
    if (PMAudioConfigured) return YES;
    NSError *error = nil;
    PMAudioConfigured = [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryAmbient
        mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionMixWithOthers error:&error];
    // Do not setActive/deactivate the shared SpringBoard audio session.
    return PMAudioConfigured;
}
static unsigned PMCommonGate(void) {
    if (!PMReady) return PMDiagGateNotReady;
    if (!PMBool(PMPreferences[@"Enabled"])) return PMDiagGateGlobalOff;
    if (!PMScreenKnown) return PMDiagGateScreenUnknown;
    if (!PMScreenOn) return PMDiagGateScreenOff;
    // Interruption blocks AV playback/audio, not visual host admission.
    return PMDiagGateAccepted;
}
static unsigned PMSceneBaseGate(NSString *scene) {
    unsigned gate = PMCommonGate();
    if (gate) return gate;
    if (!PMEnabled(scene)) return PMDiagGateSceneOff;
    if (!PMPath(scene).length) return PMDiagGateNoSelection;
    if (!PMFileSignatures[scene]) return PMDiagGateFileUnchecked;
    return PMDiagGateNoHost;
}
static unsigned PMOwnerGate(UIView *owner, NSString *scene, BOOL visible, BOOL locked,
    BOOL front, BOOL cover, BOOL controlCover) {
    unsigned gate = PMSceneBaseGate(scene);
    if (gate != PMDiagGateNoHost) return gate;
    if (!visible) return PMDiagGateHostInvisible;
    if (PMIsWallpaperScene(scene)) {
        UIViewController *controller = PMController(scene);
        if (!controller) return PMDiagGateNoController;
        if (controller.viewIfLoaded != owner) return PMDiagGateWrongOwner;
        if (!PMLifecycleFlag(scene)) return PMDiagGateLifecycleInactive;
    }
    if ([scene isEqualToString:@"control"]) return PMDiagGateAccepted;
    if (controlCover) return PMDiagGateControlCover;
    if ([scene isEqualToString:@"home"]) {
        if (cover) return PMDiagGateLockCover;
        if (locked) return PMDiagGateLockedOrUnknown;
        if (!front) return PMDiagGateFrontNotHome;
    }
    return PMDiagGateAccepted;
}
static void PMMergeMount(NSUInteger index, unsigned reason) {
    unsigned previous = (unsigned)PM_DIAG_SCENE_MOUNT(PMSceneDiagnostics[index]);
    // A validated visible owner wins. Otherwise deterministic minimum reason,
    // never a hash-table iteration's last invisible owner's result.
    if (!previous || reason == PMDiagMountValidated || (previous != PMDiagMountValidated && reason < previous)) {
        PMSceneDiagnostics[index] &= ~(255ULL << 48);
        PMSceneDiagnostics[index] |= (uint64_t)reason << 48;
    }
}
// Diagnostic-only, typed canonical probe: no owner adoption, view loading or
// hierarchy discovery. Availability describes the selected singleton getter,
// not the existence of either the singleton or its canonical Home controller.
static unsigned PMDiagnosticHomeKind(UIViewController *controller) {
    if (!controller) return 0;
    if (PMKind(controller, @"SBHomeScreenViewController")) return 1;
    if (PMKind(controller, @"SBIconController")) return 2;
    return 3;
}
static void PMCaptureHomeDiagnostic(uint64_t reconcileContext, BOOL controlCover, BOOL cover, BOOL home, BOOL retired) {
    Class iconsClass = NSClassFromString(@"SBIconController");
    NSString *singleton = class_getClassMethod(iconsClass, NSSelectorFromString(@"sharedInstanceIfExists")) ?
        @"sharedInstanceIfExists" : @"sharedInstance";
    BOOL singletonGetter = PMHasObjectGetter(iconsClass, singleton);
    id icons = singletonGetter ? PMObject(iconsClass, singleton) : nil;
    id candidate = PMHasObjectGetter(icons, @"homeScreenViewController") ? PMObject(icons, @"homeScreenViewController") : nil;
    UIViewController *canonical = [candidate isKindOfClass:UIViewController.class] ? candidate : nil;
    UIViewController *current = PMHomeController;
    UIView *view = current.viewIfLoaded;
    UIScene *scene = view.window.windowScene;
    BOOL visible = PMVisible(view);
    BOOL registered = view && [[PMHosts objectForKey:view] isEqualToString:@"home"];
    uint64_t state = PMSceneDiagnostics[4];
    uint64_t context = (reconcileContext & UINT64_C(8191)) |
        (singletonGetter ? 1ULL << 13 : 0) | (canonical ? 1ULL << 14 : 0) |
        (current ? 1ULL << 15 : 0) | (canonical && current && canonical == current ? 1ULL << 16 : 0) |
        (view ? 1ULL << 17 : 0) | (registered ? 1ULL << 18 : 0) | (visible ? 1ULL << 19 : 0) |
        (PMHomeVisible ? 1ULL << 20 : 0) | (scene ? 1ULL << 21 : 0) |
        (scene && scene.activationState == UISceneActivationStateForegroundActive ? 1ULL << 22 : 0) |
        (scene && scene == PMHomeInactiveScene ? 1ULL << 23 : 0) |
        (PMScreenKnown ? 1ULL << 24 : 0) | (PMScreenOn ? 1ULL << 25 : 0) |
        (controlCover ? 1ULL << 26 : 0) | (cover ? 1ULL << 27 : 0) | (home ? 1ULL << 28 : 0) |
        ((state & 1) ? 1ULL << 29 : 0) | ((state & 2) ? 1ULL << 30 : 0) | ((state & 4) ? 1ULL << 31 : 0) |
        ((uint64_t)PMDiagnosticHomeKind(current) << 32) | ((uint64_t)PMDiagnosticHomeKind(canonical) << 34) |
        (1ULL << 36) | (PMHomeFrontEventPending ? 1ULL << 37 : 0);
    unsigned flags = (current ? 1 : 0) | (current && PMHomeVisible ? 2 : 0) | (visible ? 4 : 0) |
        ((state & (1ULL << 5)) ? 8 : 0) | (PM_DIAG_SCENE_MOUNT(state) ? 16 : 0) |
        ((state & (1ULL << 6)) ? 32 : 0) | ((state & (1ULL << 7)) ? 64 : 0) | (retired ? 128 : 0);
    unsigned event = PMSafetyPass ? PMDiagEventSafety : PMDiagEventReconcile;
    uint64_t payload = 4 | ((uint64_t)event << 3) | (PM_DIAG_SCENE_GATE(state) << 8) |
        (PM_DIAG_SCENE_MOUNT(state) << 16) | ((uint64_t)flags << 24);
    if (PMDiagnosticHomeRecord(payload, context, PMLastReconcileSeconds)) PMHomeFrontEventPending = NO;
}
static void PMReconcile(void) {
    if (!PMReady || PMReconciling || !NSThread.isMainThread) return;
    PMReconciling = YES;
    PMRefreshScreen();
    PMRuntimeDiagnostic = (PMRuntimeDiagnostic & ~(1ULL << 14)) | (PMBool(PMPreferences[@"Enabled"]) ? 1ULL << 14 : 0);
    for (NSUInteger i = 0; i < 6; ++i) PMSceneDiagnostics[i] &= (0xffffULL << 24) | 7ULL;
    BOOL active = PMBool(PMPreferences[@"Enabled"]) && PMScreenKnown && PMScreenOn;
    BOOL locked = YES; // Unknown lock manager must never start Home.
    BOOL lockGetter = PMReadBool(PMShared(@"SBLockScreenManager"), @"isUILocked", &locked);
    BOOL front = PMHomeIsFrontmost();
    BOOL presented = YES;
    BOOL ccGetter = PMReadBool(PMShared(@"SBControlCenterController"), @"isPresented", &presented);
    BOOL control = PMControlVisible && PMVisible(PMControlController.viewIfLoaded);
    BOOL controlCover = PMControlCovered || control;
    BOOL cover = PMLockVisible && PMVisible(PMLockController.viewIfLoaded);
    BOOL home = !controlCover && !cover && !locked && PMHomeVisible && front;
    uint64_t context = PMDiagnosticExtras[PM_DIAG_EXTRA_CONTEXT] & ((63ULL) | (1ULL << 12));
    context |= (lockGetter ? 1ULL << 6 : 0) | (locked ? 1ULL << 7 : 0) |
        (ccGetter ? 1ULL << 8 : 0) | (presented ? 1ULL << 9 : 0) |
        (PMControlCovered ? 1ULL << 10 : 0) | (PMVisible(PMControlController.viewIfLoaded) ? 1ULL << 11 : 0);
    unsigned ownerRanks[6] = {0};
    BOOL safetyRetired[6] = {NO};
    NSMutableArray<PMSlot *> *candidates = [NSMutableArray new];
    for (NSUInteger i = 0; i < 6; ++i) {
        NSString *scene = PMScenes()[i];
        UIViewController *controller = PMController(scene);
        if (controller) { PMSceneDiagnostics[i] |= 1ULL << 19; context |= 1ULL << (32 + i); }
        if (PMVisible(controller.viewIfLoaded)) context |= 1ULL << (24 + i);
        if (PMLifecycleFlag(scene)) context |= 1ULL << (40 + i);
        PMSceneDiagnostics[i] |= (uint64_t)PMSceneBaseGate(scene) << 40;
        if (([scene isEqualToString:@"home"] && PMHomeVisible) ||
            ([scene isEqualToString:@"lock"] && PMLockVisible) ||
            ([scene isEqualToString:@"control"] && PMControlVisible)) PMSceneDiagnostics[i] |= 1ULL << 20;
        if (home) PMSceneDiagnostics[i] |= 1ULL << 21;
        if (locked) PMSceneDiagnostics[i] |= 1ULL << 22;
        if (controlCover) PMSceneDiagnostics[i] |= 1ULL << 23;
    }
    PMDiagnosticExtras[PM_DIAG_EXTRA_CONTEXT] = context;
    for (UIView *owner in PMHosts.keyEnumerator.allObjects) {
        NSString *scene = [PMHosts objectForKey:owner];
        NSUInteger index = [PMScenes() indexOfObject:scene];
        if (index >= 6) continue;
        PMSceneDiagnostics[index] |= 1ULL << 3;
        BOOL visible = PMVisible(owner);
        if (visible) PMSceneDiagnostics[index] |= 1ULL << 4;
        unsigned gate = PMOwnerGate(owner, scene, visible, locked, front, cover, controlCover);
        unsigned rank = (visible ? 4 : 0) + (owner == PMController(scene).viewIfLoaded ? 2 : 0) + 1;
        unsigned previousGate = (unsigned)PM_DIAG_SCENE_GATE(PMSceneDiagnostics[index]);
        if (rank > ownerRanks[index] || (rank == ownerRanks[index] && gate < previousGate)) {
            ownerRanks[index] = rank;
            PMSceneDiagnostics[index] &= ~(255ULL << 40);
            PMSceneDiagnostics[index] |= (uint64_t)gate << 40;
        }
        if (gate != PMDiagGateAccepted) continue;
        PMSceneDiagnostics[index] |= 1ULL << 5;
        PMSlot *slot = nil;
        for (PMSlot *existing in PMSlots) if (existing.owner == owner && [existing.scene isEqualToString:scene]) { slot = existing; break; }
        if (!slot) {
            if (PMSafetyPass) continue; // Polls may retire/pause, never discover or mount.
            slot = [PMSlot new]; slot.owner = owner; slot.scene = scene;
        }
        [candidates addObject:slot];
    }
    // A stable admission order: high scene priority first, retain admitted
    // owners within a priority. No layer/player is shared across card owners.
    [candidates sortUsingComparator:^NSComparisonResult(PMSlot *a, PMSlot *b) {
        BOOL aw = PMIsWallpaperScene(a.scene), bw = PMIsWallpaperScene(b.scene);
        if (aw != bw) return aw ? NSOrderedAscending : NSOrderedDescending; // Reserve one full-scene backdrop.
        NSInteger pa = PMPriority(a.scene), pb = PMPriority(b.scene);
        if (pa != pb) return pa > pb ? NSOrderedAscending : NSOrderedDescending;
        if (!!a.surface != !!b.surface) return a.surface ? NSOrderedAscending : NSOrderedDescending;
        uintptr_t aa = (uintptr_t)(__bridge void *)a.owner, bb = (uintptr_t)(__bridge void *)b.owner;
        return aa < bb ? NSOrderedAscending : aa > bb ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray<PMSlot *> *admitted = [NSMutableArray new];
    for (PMSlot *slot in candidates) {
        NSUInteger index = [PMScenes() indexOfObject:slot.scene];
        if (admitted.count >= 4) { PMSceneDiagnostics[index] |= 1ULL << 16; continue; } // Four decoders total.
        if (!slot.surface) {
            if (PMSafetyPass) continue;
            slot.surface = [[PMSurface alloc] initWithFrame:CGRectZero];
            slot.surface.alpha = PMIsWallpaperScene(slot.scene) ? 1.0 : .60;
        }
        BOOL mounted = PMSafetyPass ? PMSafeMounted(slot) : PMMount(slot);
        PMMergeMount(index, PMMountReason);
        if (!mounted) {
            PMSceneDiagnostics[index] |= 1ULL << 15;
            PMDiagnosticLog(7, index, 0, PMSafetyPass, 0);
            if (PMSafetyPass && slot.surface && index < 6) safetyRetired[index] = YES;
            PMRetire(slot); continue;
        }
        PMSceneDiagnostics[index] |= 1ULL << 6;
        [admitted addObject:slot];
    }
    // Retired owners are muted by dispose before admitting successors.
    for (PMSlot *slot in PMSlots) if (![admitted containsObject:slot]) {
        NSUInteger index = [PMScenes() indexOfObject:slot.scene];
        if (PMSafetyPass && slot.surface && index < 6) safetyRetired[index] = YES;
        PMRetire(slot);
    }
    PMSlots = admitted;
    PMSlot *audioWinner = nil;
    for (PMSlot *slot in PMSlots) {
        PMSurface *surface = slot.surface;
        NSString *path = PMPath(slot.scene);
        [surface loadPath:path];
        surface.wanted = YES;
        if (surface.player.status == AVPlayerStatusFailed || surface.looper.status == AVPlayerLooperStatusFailed) {
            // No tight retry loop for corrupt/unsupported media. A preference
            // edit (or leaving/re-entering the scene) permits a new attempt.
            [surface.player pause]; surface.failed = YES;
        }
        if (surface.failed) { surface.hidden = YES; continue; }
        surface.hidden = NO;
        // The still is a fallback only; ready video must not stay covered after
        // a valid End. Static image selections have no player and stay visible.
        surface.imageView.hidden = PMHidePoster(surface.player != nil, surface.videoLayer.readyForDisplay);
        if ((!audioWinner || PMPriority(slot.scene) > PMPriority(audioWinner.scene)) &&
            PMMaySound(PMBool(PMPreferences[PMKey(slot.scene, @"SoundEnabled")]),
                PMClampedVolume(PMPreferences[PMKey(slot.scene, @"Volume")]) > 0,
                surface.player && surface.player.status == AVPlayerStatusReadyToPlay)) audioWinner = slot;
    }
    // Silence every loser first; an unchanged winner is never mute-toggled.
    for (PMSlot *slot in PMSlots) if (slot != audioWinner && !slot.surface.player.muted) slot.surface.player.muted = YES;
    if (audioWinner && !PMConfigureAudio()) audioWinner = nil;
    BOOL needsSafety = NO;
    for (PMSlot *slot in PMSlots) {
        AVQueuePlayer *player = slot.surface.player;
        player.volume = (float)PMClampedVolume(PMPreferences[PMKey(slot.scene, @"Volume")]);
        if (player.muted != (slot != audioWinner)) player.muted = slot != audioWinner;
        if (PMInterrupted) [player pause];
        else if (PMMayPlay(slot.surface.failed, player != nil, player.rate == 0)) [player play];
        if (!slot.surface.failed && (player || slot.surface.loading)) needsSafety = YES;
    }
    PMSetTimer(active && needsSafety);
    for (PMSlot *slot in PMSlots) {
        NSUInteger index = [PMScenes() indexOfObject:slot.scene];
        PMSurface *surface = slot.surface;
        AVQueuePlayer *player = surface.player;
        PMSceneDiagnostics[index] |= (player ? 1ULL << 7 : 0) |
            (player && player.status == AVPlayerStatusReadyToPlay ? 1ULL << 8 : 0) |
            (surface.videoLayer.readyForDisplay ? 1ULL << 9 : 0) |
            (surface.imageView.image ? 1ULL << 10 : 0) | (surface.loading ? 1ULL << 11 : 0) |
            (surface.failed ? 1ULL << 12 : 0) | (player.rate > 0 ? 1ULL << 13 : 0) |
            (slot == audioWinner ? 1ULL << 14 : 0) |
            (player && player.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate ? 1ULL << 17 : 0) |
            (player && player.timeControlStatus == AVPlayerTimeControlStatusPaused ? 1ULL << 18 : 0);
        PMDiagnosticLog(8, index, player ? player.status : -1, surface.looper ? surface.looper.status : -1,
            (surface.failed ? 1 : 0) | (surface.loading ? 2 : 0) | (surface.videoLayer.readyForDisplay ? 4 : 0) | (player.rate > 0 ? 8 : 0));
    }
    PMLastReconcileSeconds = PMDiagnosticSeconds();
    for (NSUInteger i = 0; i < 6; ++i)
        PMRecordSceneEvent(PMSafetyPass ? PMDiagEventSafety : PMDiagEventReconcile, PMScenes()[i], nil, safetyRetired[i]);
    PMDiagnosticLog(6, -1, PMRuntimeDiagnostic & 0x3fffff, PMHosts.count, PMSlots.count);
    // One fresh, sequential main-thread context; never classify front again.
    PMCaptureHomeDiagnostic(context, controlCover, cover, home, safetyRetired[4]);
    PMPublishDiagnostics(NO);
    PMReconciling = NO;
}
static void PMSchedule(void) {
    if (!PMReady || PMQueued) return;
    PMQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ PMQueued = NO; PMReconcile(); });
}
static void PMRegister(UIView *owner, NSString *scene) {
    if (!PMReady || !NSThread.isMainThread || !owner || !PMIsScene(scene) || PMReconciling) return;
    if (!owner.window) [PMHosts removeObjectForKey:owner];
    else {
        if (PMHosts.count >= 96) for (UIView *old in PMHosts.keyEnumerator.allObjects)
            if (!PMVisible(old)) [PMHosts removeObjectForKey:old];
        if (PMHosts.count < 96 || [PMHosts objectForKey:owner]) [PMHosts setObject:scene forKey:owner];
    }
    // Synchronous reconcile on disappearance prevents background audio leaking
    // through the rest of the transition. Normal layout callbacks coalesce.
    if (!PMVisible(owner)) PMReconcile(); else PMSchedule();
}
static void PMForget(UIView *owner) {
    [PMHosts removeObjectForKey:owner];
    for (PMSlot *slot in PMSlots) if (slot.owner == owner) PMRetire(slot);
    PMSchedule();
}
static void PMReloadAttempt(NSUInteger attempt, NSUInteger generation) {
    dispatch_async(PMIO, ^{
        // libSandy's pinned API is synchronous inside this OFF-MAIN block.
        // A return of zero only proves tokens were returned, not consumed or
        // usable. Real opens below remain the authority. A transient daemon /
        // file-protection failure gets at most four attempts, never a hot poll.
        static BOOL profileReturnedSuccess;
        static int profileResult = -1;
        if (!profileReturnedSuccess || attempt > 0) {
            profileResult = libSandy_applyProfile("PengMotionWallpaper_ReadOnly");
            profileReturnedSuccess = profileResult == 0;
        }
        int sandyResult = profileResult;
        uid_t mobile = 0;
        BOOL mobileCaller = PMMobileUID(&mobile) && mobile == getuid();
        BOOL synchronized = CFPreferencesSynchronize((__bridge CFStringRef)PMPreferenceDomain,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        NSDictionary *raw = synchronized ? CFBridgingRelease(CFPreferencesCopyMultiple(NULL,
            (__bridge CFStringRef)PMPreferenceDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) : nil;
        BOOL dictionary = [raw isKindOfClass:NSDictionary.class];
        NSUInteger readError = !synchronized ? 1 : !dictionary ? 2 : 0;
        NSMutableDictionary *result = [PMDefaultPreferences() mutableCopy];
        if (dictionary) for (NSString *key in result.allKeys) {
            id value = raw[key];
            if ([key hasSuffix:@"Enabled"] && [value isKindOfClass:NSNumber.class]) result[key] = @(PMBool(value));
            else if ([key hasSuffix:@"Volume"]) result[key] = @(PMClampedVolume(value));
            else if ([key hasSuffix:@"VideoPath"] && PMPathIsInMediaDirectory(value)) result[key] = value;
        }
        NSMutableDictionary *signatures = [NSMutableDictionary new];
        uint64_t sceneStates[6] = {0};
        BOOL inaccessible = NO;
        NSUInteger index = 0;
        for (NSString *scene in PMScenes()) {
            NSString *path = result[PMKey(scene, @"VideoPath")];
            PMMediaCheck check = {0, 0};
            struct stat info;
            BOOL valid = path.length && PMValidateFile(path, &check);
            if (valid && stat(path.fileSystemRepresentation, &info) == 0)
                signatures[scene] = [NSString stringWithFormat:@"%llu:%llu:%llu:%lld:%ld:%lld:%ld",
                    (unsigned long long)info.st_dev, (unsigned long long)info.st_ino, (unsigned long long)info.st_size,
                    (long long)info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec,
                    (long long)info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec];
            else if (valid) { check.reason = 11; check.error = errno; valid = NO; }
            // Preserve the chosen path in memory; a failed open is NOT a user
            // deselection. Admission still requires a validated signature.
            sceneStates[index] = (PMBool(result[PMKey(scene, @"Enabled")]) ? 1ULL : 0) |
                (path.length ? 2ULL : 0) | (valid ? 4ULL : 0) |
                ((uint64_t)check.reason << 24) | ((uint64_t)(check.error & 255) << 32);
            if (path.length && !valid) inaccessible = YES;
            PMDiagnosticLog(4, index, check.reason, check.error, valid);
            ++index;
        }
        NSArray *states = @[@(sceneStates[0]), @(sceneStates[1]), @(sceneStates[2]),
                            @(sceneStates[3]), @(sceneStates[4]), @(sceneStates[5])];
        BOOL retry = readError != 0 || (dictionary && raw.count == 0) || inaccessible;
        PMDiagnosticLog(2, -1, sandyResult, getuid(), mobileCaller);
        PMDiagnosticLog(3, -1, readError, dictionary ? raw.count : -1, attempt + 1);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != PMReloadGeneration) return; // Never publish a stale read.
            uint64_t clear = (3ULL << 12) | (1ULL << 15) | (1ULL << 22) | (1ULL << 23) | (255ULL << 24);
            PMRuntimeDiagnostic &= ~clear;
            PMRuntimeDiagnostic |= (synchronized ? 1ULL << 12 : 0) | (dictionary ? 1ULL << 13 : 0) |
                (dictionary && raw.count == 0 ? 1ULL << 15 : 0) |
                (sandyResult == 0 ? 1ULL << 22 : 0) | (mobileCaller ? 1ULL << 23 : 0) |
                ((uint64_t)(attempt + 1) << 24) | ((uint64_t)readError << 28);
            if (!readError) {
                for (PMSlot *slot in PMSlots)
                    if (slot.surface.failed || ![PMFileSignatures[slot.scene] isEqual:signatures[slot.scene]]) [slot.surface dispose];
                PMFileSignatures = [signatures copy];
                PMPreferences = [result copy]; PMAudioAllowed = YES;
                PMRuntimeDiagnostic &= ~((63ULL << 32) | (63ULL << 40) | (63ULL << 46));
                for (NSUInteger i = 0; i < 6; ++i) {
                    PMSceneDiagnostics[i] = [states[i] unsignedLongLongValue];
                    if (PMSceneDiagnostics[i] & 1) PMRuntimeDiagnostic |= 1ULL << (32 + i);
                    if (PMSceneDiagnostics[i] & 2) PMRuntimeDiagnostic |= 1ULL << (40 + i);
                    if (PMSceneDiagnostics[i] & 4) PMRuntimeDiagnostic |= 1ULL << (46 + i);
                }
                PMReconcile();
            }
            PMPublishDiagnostics(NO);
            if (retry && attempt < 3) {
                const unsigned delays[] = {1, 3, 8};
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[attempt] * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    if (generation == PMReloadGeneration) PMReloadAttempt(attempt + 1, generation);
                });
            }
        });
    });
}
static void PMReload(void) {
    if (!PMReady || !NSThread.isMainThread) return;
    PMRecordSceneEvent(PMDiagEventReload, nil);
    PMReloadAttempt(0, ++PMReloadGeneration);
}

// Hooks are installed only on evidence-backed concrete classes, after launch.
// Validate signatures before MSHookMessageEx; never invent missing selectors.
static BOOL PMVoidMethod(Class cls, SEL sel, NSUInteger arguments) {
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    char type[16] = {0};
    if (!method || method_getNumberOfArguments(method) != arguments) return NO;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v') return NO;
    if (arguments == 3) {
        method_getArgumentType(method, 2, type, sizeof(type));
        if (type[0] != 'B' && type[0] != 'c') return NO;
    }
    return YES;
}
static BOOL PMHookVoid(Class cls, NSString *name, void (^after)(id)) {
    SEL sel = NSSelectorFromString(name);
    if (!PMVoidMethod(cls, sel, 2)) return NO;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner) {
        ((void (*)(id, SEL))original)(owner, sel);
        if (NSThread.isMainThread) after(owner);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
    return original != NULL;
}
static BOOL PMHookBool(Class cls, NSString *name, void (^before)(id, BOOL), void (^after)(id, BOOL)) {
    SEL sel = NSSelectorFromString(name);
    if (!PMVoidMethod(cls, sel, 3)) return NO;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, BOOL value) {
        if (NSThread.isMainThread && before) before(owner, value);
        ((void (*)(id, SEL, BOOL))original)(owner, sel, value);
        if (NSThread.isMainThread && after) after(owner, value);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
    return original != NULL;
}
static BOOL PMHookObject(Class cls, NSString *name, void (^after)(id)) {
    SEL sel = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    char result[16] = {0}, argument[16] = {0};
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, argument, sizeof(argument));
    if (result[0] != 'v' || argument[0] != '@') return NO;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, id value) {
        ((void (*)(id, SEL, id))original)(owner, sel, value);
        if (NSThread.isMainThread) after(owner);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
    return original != NULL;
}
// Observe original factory results without synthesizing or invoking actions.
// iOS 17 UserNotificationsUIKit: NCNotificationGroupList and
// NCNotificationListSupplementaryViewsGroup expose these exact clear factories.
static void PMRecordNativeClear(id provider, id result) {
    if (!NSThread.isMainThread || ![result isKindOfClass:UIAction.class]) return;
    UIAction *action = result;
    if (!action.identifier.length) return;
    if (PMNativeClearOwners.count >= 96) [PMNativeClearOwners removeAllObjects];
    [PMNativeClearOwners setObject:provider forKey:action];
    PMSchedule();
}
static void PMInstallClearFactory(NSString *className, NSString *name, BOOL hasClearAll) {
    Class cls = NSClassFromString(className);
    SEL sel = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    char type[16] = {0};
    if (!method || method_getNumberOfArguments(method) != (hasClearAll ? 4u : 3u)) return;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return;
    method_getArgumentType(method, 2, type, sizeof(type));
    if (type[0] != '@') return;
    if (hasClearAll) {
        method_getArgumentType(method, 3, type, sizeof(type));
        if (type[0] != 'B' && type[0] != 'c') return;
    }
    __block IMP original = NULL;
    IMP replacement;
    if (hasClearAll) replacement = imp_implementationWithBlock(^id(id provider, id request, BOOL clearAll) {
        id result = ((id (*)(id, SEL, id, BOOL))original)(provider, sel, request, clearAll);
        PMRecordNativeClear(provider, result); return result;
    });
    else replacement = imp_implementationWithBlock(^id(id provider, id cell) {
        id result = ((id (*)(id, SEL, id))original)(provider, sel, cell);
        PMRecordNativeClear(provider, result); return result;
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void PMAdopt(UIViewController *controller, NSString *scene, NSInteger visible) {
    if (!NSThread.isMainThread || ![controller isKindOfClass:UIViewController.class]) return;
    UIViewController *current = PMController(scene);
    if (controller != current && ((current && visible <= 0) || visible == 0)) {
        PMRecordSceneEvent(PMDiagEventNoncurrentIgnored, scene, controller);
        return;
    }
    BOOL changed = controller != current;
    if ([scene isEqualToString:@"home"]) {
        PMHomeController = controller;
        if (changed) PMHomeVisible = NO;
        if (visible >= 0) PMHomeVisible = visible != 0;
    }
    if ([scene isEqualToString:@"lock"]) {
        PMLockController = controller;
        if (changed) PMLockVisible = NO;
        if (visible >= 0) PMLockVisible = visible != 0;
    }
    if ([scene isEqualToString:@"control"]) {
        PMControlController = controller;
        if (changed) PMControlVisible = NO;
        if (visible >= 0) PMControlVisible = visible != 0;
        if (visible > 0) PMControlCovered = YES;
    }
    if (controller.viewIfLoaded) PMRegister(controller.viewIfLoaded, scene);
}
static void PMInstallController(NSString *className, NSString *scene) {
    Class cls = NSClassFromString(className);
    NSUInteger index = [PMScenes() indexOfObject:scene];
    if (index >= 6 || !cls || ![cls isSubclassOfClass:UIViewController.class]) return;
    uint64_t capability = 1;
    if (PMHookVoid(cls, @"viewDidLoad", ^(id owner) {
        PMAdopt(owner, scene, -1); PMRecordSceneEvent(PMDiagEventLoad, scene, owner);
    })) capability |= 1ULL << 1;
    if (PMHookVoid(cls, @"viewDidLayoutSubviews", ^(id owner) {
        PMAdopt(owner, scene, -1); PMRecordSceneEvent(PMDiagEventLayout, scene, owner);
    })) capability |= 1ULL << 2;
    if (PMHookBool(cls, @"viewWillAppear:", ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 1); PMRecordSceneEvent(PMDiagEventWillAppear, scene, owner); PMReconcile();
    }, nil)) capability |= 1ULL << 3;
    if (PMHookBool(cls, @"viewDidAppear:", nil, ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 1); PMRecordSceneEvent(PMDiagEventDidAppear, scene, owner); PMReconcile();
    })) capability |= 1ULL << 4;
    if (PMHookBool(cls, @"viewWillDisappear:", ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 0); PMRecordSceneEvent(PMDiagEventWillDisappear, scene, owner); PMReconcile();
        __weak UIViewController *weak = owner;
        id<UIViewControllerTransitionCoordinator> coordinator = [owner transitionCoordinator];
        [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            UIViewController *controller = weak;
            if (context.isCancelled && controller && PMController(scene) == controller) {
                PMAdopt(controller, scene, 1); PMRecordSceneEvent(PMDiagEventTransitionCancelled, scene, controller); PMReconcile();
            }
        }];
    }, nil)) capability |= 1ULL << 5;
    if (PMHookBool(cls, @"viewDidDisappear:", nil, ^(id owner, BOOL animated) {
        (void)animated;
        if (PMController(scene) == owner) {
            PMAdopt(owner, scene, 0);
            if ([scene isEqualToString:@"control"]) {
                BOOL shown = YES;
                if (PMReadBool(PMShared(@"SBControlCenterController"), @"isPresented", &shown) && !shown) PMControlCovered = NO;
            }
            PMRecordSceneEvent(PMDiagEventDidDisappear, scene, owner); PMReconcile();
        } else PMRecordSceneEvent(PMDiagEventDidDisappear, scene, owner);
    })) capability |= 1ULL << 6;
    PMDiagnosticExtras[PM_DIAG_EXTRA_CAPABILITIES] |= capability << (index * 8);
}
static void PMInstallCard(NSString *className, NSString *scene) {
    Class cls = NSClassFromString(className);
    if (!cls || ![cls isSubclassOfClass:UIView.class]) return;
    void (^update)(id) = ^(id owner) {
        NSString *resolved = [scene isEqualToString:@"notificationOptions"] && PMIsClearAction(owner) ? @"notificationClear" : scene;
        PMRegister(owner, resolved);
    };
    PMHookVoid(cls, @"layoutSubviews", update);
    PMHookVoid(cls, @"didMoveToWindow", update);
    PMHookVoid(cls, @"didMoveToSuperview", update);
    PMHookBool(cls, @"setHidden:", nil, ^(id owner, BOOL hidden) {
        if (hidden) PMForget(owner); else update(owner);
    });
}
static void PMNotify(const char *name, int *token, BOOL reload, unsigned event = PMDiagEventNone) {
    if (notify_register_dispatch(name, token, dispatch_get_main_queue(), ^(int unused) {
        (void)unused;
        PMRecordSceneEvent(event, nil);
        if (reload) PMReload(); else PMReconcile();
    }) != NOTIFY_STATUS_OK) *token = NOTIFY_TOKEN_INVALID;
}
static void PMInstallObservers(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    PMObservers = [NSMutableArray new];
    // Scene notifications cover wallpaper windows outside Home's view tree,
    // including static images (which intentionally have no polling timer).
    for (NSNotificationName name in @[UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                                     UISceneDidDisconnectNotification, UISceneDidActivateNotification]) {
        id observer = [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            UIScene *scene = note.object;
            if (scene != PMHomeController.viewIfLoaded.window.windowScene && scene != PMHomeInactiveScene) return;
            if ([note.name isEqualToString:UISceneDidActivateNotification]) {
                if (scene == PMHomeInactiveScene) PMHomeInactiveScene = nil;
                PMRecordSceneEvent(PMDiagEventSceneActivate, @"home");
                PMSchedule();
            } else {
                PMHomeInactiveScene = scene;
                PMRecordSceneEvent(PMDiagEventSceneDeactivate, @"home");
                PMInvalidateHomeWallpaper();
            }
        }];
        [PMObservers addObject:observer];
    }
    id interruption = [center addObserverForName:AVAudioSessionInterruptionNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            id type = note.userInfo[AVAudioSessionInterruptionTypeKey];
            BOOL numeric = [type isKindOfClass:NSNumber.class];
            NSInteger kind = PMInterruptionKind(numeric, numeric ? [type doubleValue] : 0);
            id option = note.userInfo[AVAudioSessionInterruptionOptionKey];
            BOOL optionNumeric = [option isKindOfClass:NSNumber.class];
            BOOL shouldResume = PMInterruptionMayResume(optionNumeric, optionNumeric ? [option doubleValue] : 0);
            // Unknown/missing/fractional types cannot synthesize End, clear the
            // raw interrupted flag, or grant audio. No timeout clears it either.
            if (!PMApplyInterruption(kind, shouldResume)) return;
            PMRecordSceneEvent(PMDiagEventAudioInterruption, nil);
            PMReconcile();
        }];
    [PMObservers addObject:interruption];
    id route = [center addObserverForName:AVAudioSessionRouteChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if ([note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable)
                PMAudioAllowed = NO; // Never unexpectedly move headphone audio to speaker.
            PMAudioConfigured = NO; PMReconcile();
        }];
    [PMObservers addObject:route];
    id reset = [center addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note; PMAudioConfigured = NO;
            for (PMSlot *slot in PMSlots) [slot.surface dispose];
            PMReconcile();
        }];
    [PMObservers addObject:reset];
    id memory = [center addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            for (PMSlot *slot in PMSlots) PMRetire(slot);
            [PMSlots removeAllObjects]; PMSetTimer(NO);
            PMRecordSceneEvent(PMDiagEventMemory, nil);
            // Reload only on the next real scene/layout/preference event.
        }];
    [PMObservers addObject:memory];
}
static void PMStart(void) {
    // Invoked only from the completed real SpringBoard launch/active callback.
    // Do not read UIKit state or allocate AV players in a dyld constructor.
    static BOOL starting;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ PMStart(); }); return; }
    PMRuntimeDiagnostic |= 1ULL << 10;
    PMPublishDiagnostics(NO);
    if (starting || PMReady) return;
    starting = YES;
    PMDiagnosticLog(1, -1, 1, 0, 0);
    dispatch_async(dispatch_get_main_queue(), ^{
        (void)PMDiagnosticSeconds();
        PMIO = dispatch_queue_create("com.penggg.motionwallpaper.media", DISPATCH_QUEUE_SERIAL);
        PMPreferences = PMDefaultPreferences();
        PMSlots = [NSMutableArray new];
        PMHosts = [NSMapTable weakToStrongObjectsMapTable];
        PMReady = YES;
        PMRuntimeDiagnostic |= 1ULL << 11;
        PMDiagnosticLog(1, -1, 2, 0, 0);
        PMPublishDiagnostics(NO);
        if (PMHookObject(NSClassFromString(@"SpringBoard"), @"frontDisplayDidChange:", ^(id owner) {
            (void)owner; PMRecordSceneEvent(PMDiagEventFrontChanged, nil); PMReconcile(); PMSchedule();
        })) PMDiagnosticExtras[PM_DIAG_EXTRA_CAPABILITIES] |= 1ULL << 51;
        NSString *homeClass = NSClassFromString(@"SBHomeScreenViewController") ? @"SBHomeScreenViewController" : @"SBIconController";
        PMInstallController(homeClass, @"home");
        Class wallpaperClass = NSClassFromString(@"SBWallpaperController");
        PMHookObject(wallpaperClass, @"setWindowScene:", ^(id owner) {
            (void)owner; PMInvalidateHomeWallpaper();
        });
        PMHookObject(wallpaperClass, @"wallpaperPresenterDidCompleteWallpaperChange:", ^(id owner) {
            (void)owner; PMInvalidateHomeWallpaper();
        });
        PMHookVoid(wallpaperClass, @"_updateScreenBlanked", ^(id owner) {
            (void)owner; PMRecordSceneEvent(PMDiagEventScreenState, nil); PMReconcile();
        });
        PMInstallController(@"CSCoverSheetViewController", @"lock");
        NSString *cc = NSClassFromString(@"CCUIModularControlCenterOverlayViewController") ?
            @"CCUIModularControlCenterOverlayViewController" : @"CCUIModularControlCenterViewController";
        PMInstallController(cc, @"control");
        Class controlState = NSClassFromString(@"SBControlCenterController");
        if (PMHookVoid(controlState, @"_willPresent", ^(id owner) {
            (void)owner; PMControlCovered = YES; PMRecordSceneEvent(PMDiagEventCCWillPresent, @"control"); PMReconcile();
        })) PMDiagnosticExtras[PM_DIAG_EXTRA_CAPABILITIES] |= 1ULL << 49;
        PMHookVoid(controlState, @"_didPresent", ^(id owner) {
            (void)owner; PMControlCovered = YES; PMRecordSceneEvent(PMDiagEventCCDidPresent, @"control"); PMSchedule();
        });
        PMHookVoid(controlState, @"_willDismiss", ^(id owner) {
            (void)owner; PMControlVisible = NO; PMRecordSceneEvent(PMDiagEventCCWillDismiss, @"control"); PMReconcile();
        });
        if (PMHookVoid(controlState, @"_didDismiss", ^(id owner) {
            (void)owner; PMControlVisible = NO; PMControlCovered = NO; PMRecordSceneEvent(PMDiagEventCCDidDismiss, @"control"); PMReconcile();
        })) PMDiagnosticExtras[PM_DIAG_EXTRA_CAPABILITIES] |= 1ULL << 50;
        PMNativeClearOwners = [NSMapTable weakToWeakObjectsMapTable];
        PMInstallClearFactory(@"NCNotificationGroupList", @"_clearActionForRequest:clearAll:", YES);
        PMInstallClearFactory(@"NCNotificationListSupplementaryViewsGroup", @"_clearActionForCell:", NO);
        PMInstallCard(@"NCNotificationShortLookView", @"notification");
        PMInstallCard(@"PLPlatterActionButton", @"notificationOptions");
        PMInstallCard(@"NCNotificationListCellActionButton", @"notificationOptions");
        PMInstallCard(@"NCToggleControl", @"notificationClear");
        // Startup may occur after controller creation; discover only typed,
        // already-loaded owners, without loading views or walking all windows.
        id icons = PMShared(@"SBIconController");
        UIViewController *homeOwner = PMObject(icons, @"homeScreenViewController");
        if (![homeOwner isKindOfClass:UIViewController.class] && [icons isKindOfClass:UIViewController.class]) homeOwner = icons;
        if ([homeOwner isKindOfClass:UIViewController.class]) { PMAdopt(homeOwner, @"home", PMVisible(homeOwner.viewIfLoaded)); PMRecordSceneEvent(PMDiagEventStartupAdopt, @"home", homeOwner); }
        id manager = PMShared(@"SBLockScreenManager");
        UIViewController *lockOwner = PMObject(manager, @"coverSheetViewController");
        BOOL locked = YES; PMReadBool(manager, @"isUILocked", &locked);
        if ([lockOwner isKindOfClass:UIViewController.class]) { PMAdopt(lockOwner, @"lock", locked && PMVisible(lockOwner.viewIfLoaded)); PMRecordSceneEvent(PMDiagEventStartupAdopt, @"lock", lockOwner); }
        id ccState = PMShared(@"SBControlCenterController");
        UIViewController *controlOwner = PMObject(ccState, @"viewController");
        BOOL shown = NO; PMReadBool(ccState, @"isPresented", &shown);
        if ([controlOwner isKindOfClass:UIViewController.class]) { PMAdopt(controlOwner, @"control", shown && PMVisible(controlOwner.viewIfLoaded)); PMRecordSceneEvent(PMDiagEventStartupAdopt, @"control", controlOwner); }
        PMInstallObservers();
        PMNotify("com.apple.iokit.hid.displayStatus", &PMDisplayToken, NO, PMDiagEventScreenState);
        PMNotify("com.apple.springboard.hasBlankedScreen", &PMBlankToken, NO, PMDiagEventScreenState);
        static int lockToken, frontToken, prefsToken;
        PMNotify("com.apple.springboard.lockstate", &lockToken, NO, PMDiagEventLockState);
        PMNotify("com.apple.springboard.frontmostapplicationchanged", &frontToken, NO, PMDiagEventFrontChanged);
        PMNotify(PM_PREFS_NOTIFICATION, &prefsToken, YES);
        PMReload();
    });
}

// C local-notification callback: startup still requires a real UIKit lifecycle
// notification; registration itself neither messages UIKit nor queues startup.
static void PMLaunchNotification(CFNotificationCenterRef center, void *observer,
    CFStringRef name, const void *object, CFDictionaryRef info) {
    (void)center; (void)observer; (void)name; (void)object; (void)info;
    PMStart();
}
// Constructor installs C/runtime hooks and C notification observers only.
// No ObjC messages, UIKit/AV calls, file reads or queued startup from dyld.
__attribute__((constructor)) static void PMInitialize(void) {
    const char *process = getprogname();
    if (!process || strcmp(process, "SpringBoard") != 0) return;
    PMRuntimeDiagnostic |= 1ULL << 8;
    if (notify_register_check(PM_DIAG_RUNTIME, &PMDiagnosticRuntimeToken) != NOTIFY_STATUS_OK)
        PMDiagnosticRuntimeToken = NOTIFY_TOKEN_INVALID;
    if (notify_register_check(PM_DIAG_RESPONSE, &PMDiagnosticResponseToken) != NOTIFY_STATUS_OK)
        PMDiagnosticResponseToken = NOTIFY_TOKEN_INVALID;
    for (unsigned i = 0; i < PM_DIAG_SCENE_COUNT; ++i) {
        PMSceneDiagnostics[i] = (uint64_t)PMDiagGateNotReady << 40;
        char name[96];
        snprintf(name, sizeof(name), PM_DIAG_SCENE_PREFIX "%u", i);
        PMDiagnosticSceneTokens[i] = NOTIFY_TOKEN_INVALID;
        if (notify_register_check(name, &PMDiagnosticSceneTokens[i]) != NOTIFY_STATUS_OK)
            PMDiagnosticSceneTokens[i] = NOTIFY_TOKEN_INVALID;
    }
    for (unsigned i = 0; i < PM_DIAG_EXTRA_COUNT; ++i) {
        char name[96];
        snprintf(name, sizeof(name), PM_DIAG_EXTRA_PREFIX "%u", i);
        PMDiagnosticExtraTokens[i] = NOTIFY_TOKEN_INVALID;
        if (notify_register_check(name, &PMDiagnosticExtraTokens[i]) != NOTIFY_STATUS_OK)
            PMDiagnosticExtraTokens[i] = NOTIFY_TOKEN_INVALID;
    }
    if (notify_register_dispatch(PM_DIAG_REQUEST, &PMDiagnosticRequestToken, dispatch_get_main_queue(), ^(int token) {
        (void)token; PMPublishDiagnostics(YES); // Cached state only, never start/load/reconcile.
    }) != NOTIFY_STATUS_OK) PMDiagnosticRequestToken = NOTIFY_TOKEN_INVALID;
    // Public lifecycle fallback, registered via the C local notification center.
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), NULL, PMLaunchNotification,
        CFSTR("UIApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), NULL, PMLaunchNotification,
        CFSTR("UIApplicationDidBecomeActiveNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    Class cls = objc_getClass("SpringBoard");
    SEL launch = sel_registerName("applicationDidFinishLaunching:");
    Method method = cls ? class_getInstanceMethod(cls, launch) : NULL;
    char type[16] = {0};
    if (method && method_getNumberOfArguments(method) == 3) {
        method_getReturnType(method, type, sizeof(type));
        method_getArgumentType(method, 2, type + 4, sizeof(type) - 4);
        if (type[0] == 'v' && type[4] == '@') {
            static IMP originalLaunch;
            IMP replacement = imp_implementationWithBlock(^(id owner, id application) {
                ((void (*)(id, SEL, id))originalLaunch)(owner, launch, application); PMStart();
            });
            MSHookMessageEx(cls, launch, replacement, &originalLaunch);
            if (originalLaunch) {
                PMRuntimeDiagnostic |= 1ULL << 9;
                PMDiagnosticExtras[PM_DIAG_EXTRA_CAPABILITIES] |= 1ULL << 48;
            }
        }
    }
    SEL active = sel_registerName("applicationDidBecomeActive:");
    method = cls ? class_getInstanceMethod(cls, active) : NULL;
    memset(type, 0, sizeof(type));
    if (method && method_getNumberOfArguments(method) == 3) {
        method_getReturnType(method, type, sizeof(type));
        method_getArgumentType(method, 2, type + 4, sizeof(type) - 4);
        if (type[0] == 'v' && type[4] == '@') {
            static IMP originalActive;
            IMP replacement = imp_implementationWithBlock(^(id owner, id application) {
                ((void (*)(id, SEL, id))originalActive)(owner, active, application); PMStart();
            });
            MSHookMessageEx(cls, active, replacement, &originalActive);
            if (originalActive) PMRuntimeDiagnostic |= 1ULL << 9;
        }
    }
    PMDiagnosticLog(0, -1, (PMRuntimeDiagnostic >> 9) & 1, 1, 0);
    PMPublishDiagnostics(NO);
}
