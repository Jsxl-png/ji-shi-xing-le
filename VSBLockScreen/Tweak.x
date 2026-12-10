#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <fcntl.h>
#import <unistd.h>
#import <stdbool.h>
#import <string.h>
#import "VSBShared.h"

// All owner state, UIKit, AVFoundation mutations and registry access are main-queue only.
// Global registrations live for SpringBoard's process lifetime; owners are weakly indexed.
@class VSBLockOwner;
static NSHashTable<VSBLockOwner *> *VSBOwners;
static NSDictionary *VSBPrefs;
static int VSBDisplayToken = -1, VSBLockToken = -1, VSBReloadToken = -1;
static BOOL VSBSignalsReady;
static char VSBOwnerKey, VSBObservationContext;

// Kept pure C so the complete policy truth table can be exercised off-device.
static bool VSBShouldRun(bool enabled, bool visible, bool awake, bool locked,
                         bool sceneActive, bool blocked, bool fileValid) {
    return enabled && visible && awake && locked && sceneActive && !blocked && fileValid;
}

static bool VSBGeometryFits(double w, double h, double a, double b, double c,
                            double d, double tx, double ty) {
    if (!isfinite(w) || !isfinite(h) || w <= 0 || h <= 0 || w > 4096 || h > 4096 ||
        !isfinite(a) || !isfinite(b) || !isfinite(c) || !isfinite(d) ||
        !isfinite(tx) || !isfinite(ty)) return false;
    double xs[] = {tx, a*w+tx, c*h+tx, a*w+c*h+tx};
    double ys[] = {ty, b*w+ty, d*h+ty, b*w+d*h+ty};
    double minX = xs[0], maxX = xs[0], minY = ys[0], maxY = ys[0];
    for (unsigned i = 0; i < 4; ++i) {
        if (!isfinite(xs[i]) || !isfinite(ys[i]) || fabs(xs[i]) > 4096 || fabs(ys[i]) > 4096)
            return false;
        minX = fmin(minX, xs[i]); maxX = fmax(maxX, xs[i]);
        minY = fmin(minY, ys[i]); maxY = fmax(maxY, ys[i]);
    }
    return maxX > minX && maxY > minY && maxX-minX <= 4096 && maxY-minY <= 4096;
}

static const char *VSBSkipQualifiers(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) ++type;
    return type;
}
static BOOL VSBTypeIs(const char *type, const char *expected) {
    type = VSBSkipQualifiers(type);
    return type && !strcmp(type, expected);
}
static BOOL VSBSignature(Method method, const char *result, const char *argument) {
    if (!method) return NO;
    const char *encoding = method_getTypeEncoding(method);
    if (!encoding) return NO;
    @try {
        NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:encoding];
        if (!s || s.numberOfArguments != (argument ? 3u : 2u) ||
            !VSBTypeIs(s.methodReturnType, result) ||
            !(VSBTypeIs([s getArgumentTypeAtIndex:0], "@") ||
              VSBTypeIs([s getArgumentTypeAtIndex:0], "#")) ||
            !VSBTypeIs([s getArgumentTypeAtIndex:1], ":")) return NO;
        return !argument || VSBTypeIs([s getArgumentTypeAtIndex:2], argument);
    } @catch (__unused NSException *exception) { return NO; }
}

static BOOL VSBActuallyLocked(void) {
    // No guessed IMP, KVC or selector-only dispatch. Unknown API/encoding => unlocked.
    Class cls = NSClassFromString(@"SBLockScreenManager");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    SEL locked = NSSelectorFromString(@"isUILocked");
    if (!cls || !VSBSignature(class_getClassMethod(cls, shared), "@", NULL) ||
        !VSBSignature(class_getInstanceMethod(cls, locked), @encode(BOOL), NULL)) return NO;
    @try {
        id manager = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        if (!manager || ![manager isKindOfClass:cls] ||
            !VSBSignature(class_getInstanceMethod(object_getClass(manager), locked),
                          @encode(BOOL), NULL)) return NO;
        return ((BOOL (*)(id, SEL))objc_msgSend)(manager, locked);
    } @catch (__unused NSException *exception) { return NO; }
}
static BOOL VSBDisplayAwake(void) {
    uint64_t state = 0;
    return VSBSignalsReady && VSBDisplayToken >= 0 &&
        notify_get_state(VSBDisplayToken, &state) == NOTIFY_STATUS_OK && state == 1;
}
static NSString *VSBStatIdentity(const struct stat *s) {
    return [NSString stringWithFormat:@"%llu:%llu:%lld:%lld:%ld:%lld:%ld",
        (unsigned long long)s->st_dev, (unsigned long long)s->st_ino,
        (long long)s->st_size, (long long)s->st_mtimespec.tv_sec, s->st_mtimespec.tv_nsec,
        (long long)s->st_ctimespec.tv_sec, s->st_ctimespec.tv_nsec];
}
static NSString *VSBFileIdentity(NSString *path) {
    struct stat st;
    if (!path || lstat(path.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode)) return nil;
    return VSBStatIdentity(&st);
}

@interface VSBLockOwner : NSObject {
    __weak UIViewController *_controller;
    __weak UIScene *_blockedScene;
    BOOL _visible, _memoryBlocked;
    NSUInteger _generation;
    NSString *_path, *_identity, *_failedIdentity;
    AVURLAsset *_asset;
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    AVPlayerLayer *_layer;
    AVPlayerItem *_observedItem;
    id _failureObserver;
    dispatch_source_t _fileSource;
}
- (instancetype)initWithController:(UIViewController *)controller;
- (void)appear;
- (void)disappear;
- (void)reconcile;
- (void)layout;
- (void)tearDown;
- (void)reload;
- (void)memoryWarning;
- (void)sceneNotification:(NSNotification *)notification;
@end

@implementation VSBLockOwner
- (instancetype)initWithController:(UIViewController *)controller {
    if ((self = [super init])) {
        _controller = controller;
        if (!VSBOwners) VSBOwners = [NSHashTable weakObjectsHashTable];
        [VSBOwners addObject:self];
    }
    return self;
}
- (BOOL)canRunPath:(NSString *)path {
    UIView *root = _controller.viewIfLoaded;
    UIWindow *window = root.window;
    UIScene *scene = window.windowScene;
    BOOL visible = _visible && root && window && !root.hidden && !window.hidden && root.alpha > 0;
    BOOL sceneActive = scene && scene.activationState == UISceneActivationStateForegroundActive;
    return VSBShouldRun(VSBBool(VSBPrefs[@"enabled"], NO), visible,
        VSBDisplayAwake(), VSBActuallyLocked(), sceneActive,
        _memoryBlocked || (scene && _blockedScene == scene), path != nil);
}
- (void)appear {
    _visible = YES;
    _memoryBlocked = NO;
    _failedIdentity = nil; // One retry on a real appearance, not on every layout/KVO tick.
    [self reconcile];
}
- (void)disappear {
    _visible = NO;
    [self tearDown];
}
- (void)reload {
    _failedIdentity = nil;
    // Reload does not defeat a memory-warning suppression while this appearance persists.
    [self reconcile];
}
- (void)memoryWarning {
    _memoryBlocked = YES;
    [self tearDown];
}
- (void)sceneNotification:(NSNotification *)n {
    UIScene *scene = _controller.viewIfLoaded.window.windowScene;
    if (!scene || n.object != scene) return;
    if ([n.name isEqualToString:UISceneDidActivateNotification]) {
        _blockedScene = nil;
        [self reconcile];
    } else {
        // WillDeactivate may arrive before activationState has changed.
        _blockedScene = scene;
        [self tearDown];
    }
}
- (void)observeItem:(AVPlayerItem *)item {
    if (item == _observedItem) return;
    if (_observedItem) [_observedItem removeObserver:self forKeyPath:@"status" context:&VSBObservationContext];
    _observedItem = item;
    if (item) [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&VSBObservationContext];
}
- (void)tearDown {
    ++_generation; // Invalidates asset loads, startup deadline and enqueued KVO callbacks.
    [_player pause];
    if (_failureObserver) [[NSNotificationCenter defaultCenter] removeObserver:_failureObserver];
    _failureObserver = nil;
    [self observeItem:nil];
    if (_player) {
        [_player removeObserver:self forKeyPath:@"status" context:&VSBObservationContext];
        [_player removeObserver:self forKeyPath:@"currentItem" context:&VSBObservationContext];
    }
    if (_looper) [_looper removeObserver:self forKeyPath:@"status" context:&VSBObservationContext];
    if (_layer) [_layer removeObserver:self forKeyPath:@"readyForDisplay" context:&VSBObservationContext];
    [_looper disableLooping];
    _looper = nil;
    [_player removeAllItems];
    _layer.player = nil;
    [_layer removeFromSuperlayer];
    _layer = nil;
    _player = nil;
    [_asset cancelLoading];
    _asset = nil;
    if (_fileSource) dispatch_source_cancel(_fileSource);
    _fileSource = nil; // Cancellation handler owns and closes its descriptor, not this owner.
    _path = nil;
    _identity = nil;
}
- (void)failCurrentFile {
    _failedIdentity = [_identity copy];
    [self tearDown];
}
- (BOOL)watchFile:(NSString *)path identity:(NSString *)identity {
    int fd = open(path.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW);
    struct stat st;
    if (fd < 0) return NO;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || ![VSBStatIdentity(&st) isEqualToString:identity]) {
        close(fd);
        return NO;
    }
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME |
        DISPATCH_VNODE_REVOKE | DISPATCH_VNODE_ATTRIB | DISPATCH_VNODE_EXTEND,
        dispatch_get_main_queue());
    if (!source) { close(fd); return NO; }
    _fileSource = source;
    NSUInteger generation = _generation;
    __weak VSBLockOwner *weakSelf = self;
    dispatch_source_set_event_handler(source, ^{
        VSBLockOwner *owner = weakSelf;
        if (owner && owner->_generation == generation) [owner failCurrentFile];
    });
    dispatch_source_set_cancel_handler(source, ^{ close(fd); });
    dispatch_resume(source);
    return YES;
}
- (void)layout {
    if (!_layer) return;
    UIView *root = _controller.viewIfLoaded;
    if (!root || ![self canRunPath:VSBVideoPath(VSBPrefs[@"videoPath"])]) {
        [self tearDown];
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _layer.frame = root.bounds;
    // Only the known CoverSheet root: never search, hide or mutate system sublayers/views.
    if (_layer.superlayer != root.layer || root.layer.sublayers.firstObject != _layer)
        [root.layer insertSublayer:_layer atIndex:0];
    [CATransaction commit];
}
- (void)updatePlayback {
    if (!_player) return;
    NSString *path = VSBVideoPath(VSBPrefs[@"videoPath"]);
    if (![self canRunPath:path] || ![path isEqualToString:_path] ||
        ![VSBFileIdentity(path) isEqualToString:_identity]) {
        [self tearDown];
        return;
    }
    [self observeItem:_player.currentItem];
    if (_player.status == AVPlayerStatusFailed || _looper.status == AVPlayerLooperStatusFailed ||
        _observedItem.status == AVPlayerItemStatusFailed) {
        [self failCurrentFile];
        return;
    }
    BOOL sound = VSBBool(VSBPrefs[@"soundEnabled"], NO);
    _player.muted = !sound;
    _player.volume = sound ? VSBVolume(VSBPrefs[@"volume"]) : 0.0f;
    BOOL ready = _observedItem && _observedItem.status == AVPlayerItemStatusReadyToPlay &&
        _player.status == AVPlayerStatusReadyToPlay;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _layer.hidden = !(ready && _layer.readyForDisplay);
    [CATransaction commit];
    // Play can be requested before readyForDisplay; otherwise the first frame may never arrive.
    if (ready) [_player play];
    [self layout];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                      change:(NSDictionary *)change context:(void *)context {
    if (context != &VSBObservationContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    __weak VSBLockOwner *weakSelf = self;
    // KVO may run off-main. Never mutate UI/observer lists inside an AVFoundation callback.
    dispatch_async(dispatch_get_main_queue(), ^{
        VSBLockOwner *owner = weakSelf;
        if (owner && (object == owner->_player || object == owner->_looper ||
                      object == owner->_layer || object == owner->_observedItem))
            [owner updatePlayback];
    });
}
- (void)startPlayerForAsset:(AVURLAsset *)asset {
    // The queue MUST start empty: the looper makes and enqueues its own item replicas.
    _player = [[AVQueuePlayer alloc] initWithItems:@[]];
    if (!_player) { [self failCurrentFile]; return; }
    [_player addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&VSBObservationContext];
    [_player addObserver:self forKeyPath:@"currentItem" options:NSKeyValueObservingOptionNew context:&VSBObservationContext];
    _player.muted = YES;
    _player.volume = 0;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    _player.actionAtItemEnd = AVPlayerActionAtItemEndAdvance;
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:item];
    if (_looper) [_looper addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&VSBObservationContext];
    if (!_looper) { [self failCurrentFile]; return; }
    _layer = [AVPlayerLayer playerLayerWithPlayer:_player];
    if (_layer) [_layer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionNew context:&VSBObservationContext];
    if (!_layer) { [self failCurrentFile]; return; }
    _layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _layer.hidden = YES;
    __weak VSBLockOwner *weakSelf = self;
    _failureObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            VSBLockOwner *owner = weakSelf;
            if (owner && owner->_player &&
                (notification.object == owner->_observedItem ||
                 [owner->_player.items containsObject:notification.object])) [owner failCurrentFile];
        }];
    [self updatePlayback];
}
- (BOOL)acceptGeneration:(NSUInteger)generation asset:(AVURLAsset *)asset {
    if (_generation != generation || _asset != asset) return NO;
    NSString *current = VSBVideoPath(VSBPrefs[@"videoPath"]);
    if (![self canRunPath:current] || ![current isEqualToString:_path] ||
        ![VSBFileIdentity(current) isEqualToString:_identity]) {
        [self tearDown];
        return NO;
    }
    return YES;
}
- (void)reconcile {
    NSString *path = VSBVideoPath(VSBPrefs[@"videoPath"]);
    NSString *identity = VSBFileIdentity(path);
    if (![self canRunPath:path] || !identity) { [self tearDown]; return; }
    if ([_path isEqualToString:path] && [_identity isEqualToString:identity]) {
        [self updatePlayback]; // Also updates mute/volume without replacing a healthy player.
        return;
    }
    [self tearDown];
    if ([_failedIdentity isEqualToString:identity]) return;
    _path = [path copy];
    _identity = [identity copy];
    if (![self watchFile:path identity:identity]) { [self failCurrentFile]; return; }
    _asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    AVURLAsset *asset = _asset;
    NSUInteger generation = _generation;
    __weak VSBLockOwner *weakSelf = self;
    NSArray *keys = @[@"playable", @"tracks", @"duration"];
    [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            VSBLockOwner *owner = weakSelf;
            if (![owner acceptGeneration:generation asset:asset]) return;
            for (NSString *key in keys) {
                if ([asset statusOfValueForKey:key error:NULL] != AVKeyValueStatusLoaded) {
                    [owner failCurrentFile]; return;
                }
            }
            // Only read asset properties after every requested key is loaded.
            CMTime duration = asset.duration;
            NSArray<AVAssetTrack *> *videos = [asset tracksWithMediaType:AVMediaTypeVideo];
            if (!asset.playable || videos.count == 0 || asset.tracks.count > 16 ||
                !CMTIME_IS_NUMERIC(duration) || CMTimeGetSeconds(duration) <= 0 ||
                !isfinite(CMTimeGetSeconds(duration))) { [owner failCurrentFile]; return; }
            NSArray *trackKeys = @[@"naturalSize", @"preferredTransform"];
            dispatch_group_t group = dispatch_group_create();
            for (AVAssetTrack *track in videos) {
                dispatch_group_enter(group);
                [track loadValuesAsynchronouslyForKeys:trackKeys completionHandler:^{ dispatch_group_leave(group); }];
            }
            dispatch_group_notify(group, dispatch_get_main_queue(), ^{
                VSBLockOwner *readyOwner = weakSelf;
                if (![readyOwner acceptGeneration:generation asset:asset]) return;
                for (AVAssetTrack *track in videos) {
                    for (NSString *key in trackKeys) {
                        if ([track statusOfValueForKey:key error:NULL] != AVKeyValueStatusLoaded) {
                            [readyOwner failCurrentFile]; return;
                        }
                    }
                    CGSize size = track.naturalSize;
                    CGAffineTransform t = track.preferredTransform;
                    if (!VSBGeometryFits(size.width, size.height, t.a, t.b, t.c, t.d, t.tx, t.ty)) {
                        [readyOwner failCurrentFile]; return;
                    }
                }
                [readyOwner startPlayerForAsset:asset];
            });
        });
    }];
    // Bound startup failure; no infinite readiness polling or automatic failure/retry loop.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        VSBLockOwner *owner = weakSelf;
        if (owner && owner->_generation == generation &&
            (!owner->_layer || !owner->_layer.readyForDisplay)) [owner failCurrentFile];
    });
}
- (void)dealloc {
    // The association is explicitly drained on main by the controller dealloc hook.
    [self tearDown];
}
@end

static VSBLockOwner *VSBOwner(UIViewController *controller, BOOL create) {
    if (![NSThread isMainThread]) return nil;
    VSBLockOwner *owner = objc_getAssociatedObject(controller, &VSBOwnerKey);
    if (!owner && create) {
        owner = [[VSBLockOwner alloc] initWithController:controller];
        objc_setAssociatedObject(controller, &VSBOwnerKey, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return owner;
}
static void VSBRefreshOwners(void) {
    for (VSBLockOwner *owner in VSBOwners.allObjects) [owner reconcile];
}

%group VSBLockScreenHooks
%hook CSCoverSheetViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [VSBOwner((UIViewController *)self, YES) appear];
}
- (void)viewWillDisappear:(BOOL)animated {
    [VSBOwner((UIViewController *)self, NO) disappear];
    %orig;
}
- (void)viewDidDisappear:(BOOL)animated {
    [VSBOwner((UIViewController *)self, NO) disappear];
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    [VSBOwner((UIViewController *)self, NO) reconcile];
}
- (void)dealloc {
    VSBLockOwner *owner = objc_getAssociatedObject(self, &VSBOwnerKey);
    objc_setAssociatedObject(self, &VSBOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([NSThread isMainThread]) [owner disappear];
    else if (owner) dispatch_async(dispatch_get_main_queue(), ^{ [owner disappear]; });
    %orig;
}
%end
%end

%ctor {
    @autoreleasepool {
        Class cls = NSClassFromString(@"CSCoverSheetViewController");
        if (!cls || ![cls isSubclassOfClass:UIViewController.class]) return;
        // Standard Logos/Substrate hooks support inherited %orig; never synthesize an IMP.
        if (!VSBSignature(class_getInstanceMethod(cls, @selector(viewDidAppear:)), "v", @encode(BOOL)) ||
            !VSBSignature(class_getInstanceMethod(cls, @selector(viewWillDisappear:)), "v", @encode(BOOL)) ||
            !VSBSignature(class_getInstanceMethod(cls, @selector(viewDidDisappear:)), "v", @encode(BOOL)) ||
            !VSBSignature(class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews)), "v", NULL) ||
            !VSBSignature(class_getInstanceMethod(cls, NSSelectorFromString(@"dealloc")), "v", NULL)) return;
        %init(VSBLockScreenHooks);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!VSBOwners) VSBOwners = [NSHashTable weakObjectsHashTable];
            VSBPrefs = VSBReadPrefs();
            uint32_t display = notify_register_dispatch("com.apple.iokit.hid.displayStatus", &VSBDisplayToken,
                dispatch_get_main_queue(), ^(int __unused token) { VSBRefreshOwners(); });
            uint32_t lock = notify_register_dispatch("com.apple.springboard.lockstate", &VSBLockToken,
                dispatch_get_main_queue(), ^(int __unused token) { VSBRefreshOwners(); });
            uint32_t reload = notify_register_dispatch(VSBReloadNotification.UTF8String, &VSBReloadToken,
                dispatch_get_main_queue(), ^(int __unused token) {
                    VSBPrefs = VSBReadPrefs();
                    for (VSBLockOwner *owner in VSBOwners.allObjects) [owner reload];
                });
            VSBSignalsReady = display == NOTIFY_STATUS_OK && lock == NOTIFY_STATUS_OK && reload == NOTIFY_STATUS_OK;
            if (!VSBSignalsReady) {
                if (display == NOTIFY_STATUS_OK) notify_cancel(VSBDisplayToken);
                if (lock == NOTIFY_STATUS_OK) notify_cancel(VSBLockToken);
                if (reload == NOTIFY_STATUS_OK) notify_cancel(VSBReloadToken);
                VSBDisplayToken = VSBLockToken = VSBReloadToken = -1;
            }
            NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
            // NotificationCenter retains these process-lifetime registrations; blocks own no controller.
            [nc addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * __unused n) {
                    for (VSBLockOwner *owner in VSBOwners.allObjects) [owner memoryWarning];
                }];
            for (NSString *name in @[UISceneDidActivateNotification, UISceneWillDeactivateNotification,
                                    UISceneDidEnterBackgroundNotification, UISceneDidDisconnectNotification]) {
                [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
                    for (VSBLockOwner *owner in VSBOwners.allObjects) [owner sceneNotification:n];
                }];
            }
            VSBRefreshOwners(); // Initial display state comes from notify_get_state, not a guessed YES.
        });
    }
}
