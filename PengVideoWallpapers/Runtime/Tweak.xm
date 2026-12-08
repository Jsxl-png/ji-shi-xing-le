// SPDX-License-Identifier: GPL-3.0-only
// PengVideoWallpapers. Eneko-style root-layer mounting derived from the design of
// Alexandra (@Traurige), Eneko 9afd4f46, and NSSpiral/Eneko c4671991.
// New ARC implementation: no native view hiding, global player variables, or picker libraries.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <notify.h>
#import <math.h>
#include <string.h>
#import "../Shared/PVWShared.h"

// Canonical lock-state query prevents CSCoverSheet's unlocked notification-center
// presentation from becoming a third wallpaper scope. Missing API fails closed.
@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end

typedef NS_ENUM(NSUInteger, PVWSceneKind) { PVWLockScene, PVWHomeScene };
static void *PVWItemStatusContext = &PVWItemStatusContext;
static void *PVWLayerReadyContext = &PVWLayerReadyContext;
static char PVWOwnerLeaseKey;
static dispatch_queue_t PVWIOQueue(void) {
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.penggg.videowallpapers.runtime.io", DISPATCH_QUEUE_SERIAL); });
    return queue;
}
static void PVWOnMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}

@class PVWScene;
@interface PVWRuntime : NSObject
@property(nonatomic, strong) PVWScene *lockScene;
@property(nonatomic, strong) PVWScene *homeScene;
@property(nonatomic, copy) NSDictionary *preferences;
@property(nonatomic) NSUInteger reloadGeneration;
@property(nonatomic) NSUInteger wakeGeneration;
@property(nonatomic) BOOL displayOn;
@property(nonatomic) BOOL unblanked;
@property(nonatomic) BOOL interactive;
@property(nonatomic) BOOL audioInterrupted;
@property(nonatomic) BOOL audioReady;
@property(nonatomic) BOOL hasForegroundApplication;
@property(nonatomic) BOOL started;
@property(nonatomic) int displayToken;
@property(nonatomic) int blankToken;
@property(nonatomic, strong) NSMutableArray *notificationTokens;
+ (instancetype)shared;
- (void)start;
- (void)reloadLibrary:(BOOL)library;
- (void)loaded:(UIViewController *)owner kind:(PVWSceneKind)kind;
- (void)appeared:(UIViewController *)owner kind:(PVWSceneKind)kind;
- (void)disappeared:(UIViewController *)owner kind:(PVWSceneKind)kind;
- (void)layout:(UIViewController *)owner kind:(PVWSceneKind)kind;
- (void)ownerReleased:(PVWScene *)scene;
- (void)screenWillSleep;
- (void)screenDidWake;
- (void)reconcile;
@end

@interface PVWScene : NSObject
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) PVWRuntime *runtime;
@property(nonatomic) PVWSceneKind kind;
@property(nonatomic) BOOL visible;
@property(nonatomic) BOOL invalidated;
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL wantsSound;
@property(nonatomic) float volume;
@property(nonatomic, copy) NSString *videoID;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL running;
@property(nonatomic) BOOL preparing;
@property(nonatomic) BOOL failed;
@property(nonatomic, strong) AVURLAsset *loadingAsset;
@property(nonatomic, strong) AVPlayer *player;
@property(nonatomic, strong) AVPlayerItem *item;
@property(nonatomic, strong) AVPlayerLayer *playerLayer;
@property(nonatomic, strong) CALayer *posterLayer;
@property(nonatomic, strong) UIImage *poster;
@property(nonatomic, strong) NSMutableArray *observerTokens;
@property(nonatomic) BOOL observingItem;
@property(nonatomic) BOOL observingLayer;
- (void)configure:(NSDictionary *)preferences force:(BOOL)force;
- (void)setPlaybackAllowed:(BOOL)allowed audible:(BOOL)audible;
- (void)layout;
- (void)invalidate;
- (void)stopDecoder;
- (void)beginPreparing;
- (void)failGeneration:(NSUInteger)generation;
- (BOOL)isCurrent:(NSUInteger)generation;
- (void)installAsset:(AVURLAsset *)asset generation:(NSUInteger)generation;
@end

// The association does not retain its controller. A late old-owner deallocation
// can invalidate ONLY its old scene, never a newly installed replacement.
@interface PVWOwnerLease : NSObject
@property(nonatomic, weak) PVWScene *scene;
@end
@implementation PVWOwnerLease
- (void)dealloc {
    PVWScene *scene = _scene;
    if (scene) PVWOnMain(^{ [scene.runtime ownerReleased:scene]; [scene invalidate]; });
}
@end

@implementation PVWScene
- (instancetype)init {
    if ((self = [super init])) { _videoID = @""; _observerTokens = [NSMutableArray array]; }
    return self;
}
- (BOOL)isCurrent:(NSUInteger)generation {
    return !self.invalidated && self.owner && self.generation == generation;
}
- (void)mount {
    UIView *view = self.owner.viewIfLoaded;
    if (!view || self.invalidated || !self.enabled || !self.running || !self.visible || !view.window) return;
    if (!self.playerLayer) {
        self.playerLayer = [AVPlayerLayer layer];
        self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        self.playerLayer.masksToBounds = YES;
        self.posterLayer = [CALayer layer];
        self.posterLayer.contentsGravity = kCAGravityResizeAspectFill;
        self.posterLayer.masksToBounds = YES;
        [self.playerLayer addSublayer:self.posterLayer];
        [self.playerLayer addObserver:self forKeyPath:@"readyForDisplay" options:0 context:PVWLayerReadyContext];
        self.observingLayer = YES;
    }
    // Insert ONLY our layer; never hide, remove, or reorder any native layer/view.
    if (self.playerLayer.superlayer != view.layer) {
        [self.playerLayer removeFromSuperlayer];
        [view.layer insertSublayer:self.playerLayer atIndex:0];
    }
    [self layout];
}
- (void)layout {
    if (!self.playerLayer || !self.owner.viewIfLoaded) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.playerLayer.frame = self.owner.viewIfLoaded.layer.bounds;
    self.posterLayer.frame = self.playerLayer.bounds;
    [CATransaction commit];
}
- (void)updatePoster {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.posterLayer.contents = self.poster ? (__bridge id)self.poster.CGImage : nil;
    self.posterLayer.hidden = self.running && self.playerLayer.readyForDisplay;
    [CATransaction commit];
}
- (void)unmount {
    if (self.observingLayer) {
        [self.playerLayer removeObserver:self forKeyPath:@"readyForDisplay" context:PVWLayerReadyContext];
        self.observingLayer = NO;
    }
    self.playerLayer.player = nil;
    [self.playerLayer removeFromSuperlayer];
    self.playerLayer = nil; self.posterLayer = nil; self.poster = nil;
}
- (void)stopDecoder {
    ++self.generation;
    self.preparing = NO;
    [self.loadingAsset cancelLoading]; self.loadingAsset = nil;
    for (id token in self.observerTokens) [[NSNotificationCenter defaultCenter] removeObserver:token];
    [self.observerTokens removeAllObjects];
    if (self.observingItem) {
        [self.item removeObserver:self forKeyPath:@"status" context:PVWItemStatusContext];
        self.observingItem = NO;
    }
    [self.item cancelPendingSeeks];
    self.player.muted = YES;
    [self.player pause];
    self.playerLayer.player = nil;
    [self.player replaceCurrentItemWithPlayerItem:nil];
    self.player = nil; self.item = nil;
    [self updatePoster];
}
- (void)invalidate {
    if (self.invalidated) return;
    self.invalidated = YES; self.visible = NO; self.running = NO;
    [self stopDecoder]; [self unmount]; self.owner = nil;
}
- (void)configure:(NSDictionary *)p force:(BOOL)force {
    NSString *prefix = self.kind == PVWLockScene ? @"Lock" : @"Home";
    BOOL enabled = [p[@"Enabled"] boolValue] && [p[[prefix stringByAppendingString:@"Enabled"]] boolValue];
    NSString *identifier = p[[prefix stringByAppendingString:@"VideoID"]];
    if (!PVWIsValidVideoID(identifier)) identifier = @"";
    enabled = enabled && identifier.length > 0;
    BOOL changed = force || enabled != self.enabled || ![identifier isEqualToString:self.videoID];
    self.wantsSound = [p[[prefix stringByAppendingString:@"SoundEnabled"]] boolValue];
    self.volume = fminf(1, fmaxf(0, [p[[prefix stringByAppendingString:@"Volume"]] floatValue]));
    self.enabled = enabled; self.videoID = identifier;
    if (changed) {
        self.running = NO; self.failed = NO;
        [self stopDecoder]; [self unmount];
        if (enabled) [self mount];
    }
}
- (void)setPlaybackAllowed:(BOOL)allowed audible:(BOOL)audible {
    allowed = allowed && self.enabled && !self.invalidated && self.owner;
    BOOL wasRunning = self.running;
    self.running = allowed;
    if (!allowed) {
        if (wasRunning || self.player || self.preparing) [self stopDecoder];
        // Remove only our layer when out of scope, including unlocked NC reuse.
        [self.playerLayer removeFromSuperlayer];
        [self updatePoster]; return;
    }
    [self mount];
    if (!self.player && !self.preparing && !self.failed) [self beginPreparing];
    self.player.muted = !audible;
    self.player.volume = audible ? self.volume : 0;
    // Disable audio tracks, not merely their gain, during calls and silent mode.
    // A session interruption can pause AVPlayer; reconcile explicitly restarts
    // the visual timeline without waiting for an audio ShouldResume permission.
    for (AVPlayerItemTrack *track in self.item.tracks) {
        if ([track.assetTrack.mediaType isEqualToString:AVMediaTypeAudio]) track.enabled = audible;
    }
    if (self.item.status == AVPlayerItemStatusReadyToPlay) [self.player play];
    [self updatePoster];
}
- (void)beginPreparing {
    self.preparing = YES;
    NSUInteger generation = ++self.generation;
    NSString *identifier = [self.videoID copy];
    __weak PVWScene *weakScene = self;
    __weak UIViewController *weakOwner = self.owner;
    dispatch_async(PVWIOQueue(), ^{
        @autoreleasepool {
            NSURL *url = PVWVideoURLForID(identifier);
            NSURL *posterURL = PVWPosterURLForID(identifier);
            UIImage *poster = nil;
            if (posterURL) {
                CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)posterURL, NULL);
                if (source) {
                    NSDictionary *options = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                        (__bridge id)kCGImageSourceThumbnailMaxPixelSize:@2048,
                        (__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                        (__bridge id)kCGImageSourceShouldCacheImmediately:@YES};
                    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
                    if (image) { poster = [UIImage imageWithCGImage:image]; CGImageRelease(image); }
                    CFRelease(source);
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PVWScene *scene = weakScene;
                if (![scene isCurrent:generation] || scene.owner != weakOwner || !scene.running) return;
                scene.poster = poster; [scene updatePoster];
                if (!url.isFileURL) { [scene failGeneration:generation]; return; }
                AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{
                    AVURLAssetPreferPreciseDurationAndTimingKey:@NO,
                    AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll)}];
                scene.loadingAsset = asset;
                NSArray *keys = @[@"playable", @"tracks", @"duration", @"hasProtectedContent"];
                [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
                    BOOL valid = YES;
                    for (NSString *key in keys) {
                        if ([asset statusOfValueForKey:key error:NULL] != AVKeyValueStatusLoaded) valid = NO;
                    }
                    if (valid) {
                        NSTimeInterval duration = CMTimeGetSeconds(asset.duration);
                        valid = asset.playable && !asset.hasProtectedContent && isfinite(duration) &&
                            duration > 0 && duration <= PVWMaximumDuration;
                        NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
                        valid = valid && tracks.count > 0;
                        for (AVAssetTrack *track in tracks) {
                            CGSize size = track.naturalSize;
                            CGRect transformed = CGRectApplyAffineTransform((CGRect){CGPointZero, size}, track.preferredTransform);
                            CGFloat width = fabs(transformed.size.width), height = fabs(transformed.size.height);
                            if (!isfinite(width) || !isfinite(height) || width < 1 || height < 1 ||
                                width > PVWMaximumDimension || height > PVWMaximumDimension ||
                                fabs(size.width) > PVWMaximumDimension || fabs(size.height) > PVWMaximumDimension) valid = NO;
                        }
                    }
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PVWScene *current = weakScene;
                        if (![current isCurrent:generation] || current.owner != weakOwner ||
                            !current.running || current.loadingAsset != asset) return;
                        current.loadingAsset = nil; current.preparing = NO;
                        if (!valid) { [current failGeneration:generation]; return; }
                        [current installAsset:asset generation:generation];
                    });
                }];
                // A damaged container must not leave an indefinitely pending decoder request.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    PVWScene *current = weakScene;
                    if ([current isCurrent:generation] && current.preparing) [current failGeneration:generation];
                });
            });
        }
    });
}
- (void)installAsset:(AVURLAsset *)asset generation:(NSUInteger)generation {
    if (![self isCurrent:generation] || !self.running) return;
    self.preparing = YES;
    self.item = [AVPlayerItem playerItemWithAsset:asset];
    self.item.preferredForwardBufferDuration = 1;
    [self.item addObserver:self forKeyPath:@"status" options:0 context:PVWItemStatusContext];
    self.observingItem = YES;
    self.player = [AVPlayer playerWithPlayerItem:self.item];
    self.player.muted = YES;
    self.player.volume = 0;
    self.player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    self.player.preventsDisplaySleepDuringVideoPlayback = NO;
    self.player.allowsExternalPlayback = NO;
    self.player.automaticallyWaitsToMinimizeStalling = YES;
    self.playerLayer.player = self.player;
    __weak PVWScene *weakScene = self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id ended = [center addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:self.item
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        PVWScene *scene = weakScene;
        if (![scene isCurrent:generation] || !scene.running || note.object != scene.item) return;
        __weak AVPlayer *weakPlayer = scene.player;
        [scene.player seekToTime:kCMTimeZero toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL finished) {
            PVWOnMain(^{
                PVWScene *current = weakScene;
                if (finished && [current isCurrent:generation] && current.running && current.player == weakPlayer)
                    [current.player play];
            });
        }];
    }];
    [self.observerTokens addObject:ended];
    id failed = [center addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification object:self.item
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        PVWScene *scene = weakScene;
        if (note.object == scene.item) [scene failGeneration:generation];
    }];
    [self.observerTokens addObject:failed];
    // Stalls are allowed a bounded recovery window, then retain the saved poster.
    id stalled = [center addObserverForName:AVPlayerItemPlaybackStalledNotification object:self.item
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        PVWScene *scene = weakScene;
        if (![scene isCurrent:generation] || note.object != scene.item) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            PVWScene *current = weakScene;
            if ([current isCurrent:generation] && current.running &&
                current.player.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate)
                [current failGeneration:generation];
        });
    }];
    [self.observerTokens addObject:stalled];
    self.preparing = NO;
    // Separate from the asset-load deadline: a playable asset can still produce
    // an item stuck Unknown or a layer which never displays its first frame.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        PVWScene *current = weakScene;
        if ([current isCurrent:generation] && current.running &&
            (current.item.status != AVPlayerItemStatusReadyToPlay || !current.playerLayer.readyForDisplay))
            [current failGeneration:generation];
    });
    [self.runtime reconcile];
}
- (void)failGeneration:(NSUInteger)generation {
    if (![self isCurrent:generation]) return;
    self.failed = YES;
    [self stopDecoder];
    [self updatePoster];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != PVWItemStatusContext && context != PVWLayerReadyContext) {
        [super observeValueForKeyPath:key ofObject:object change:change context:context]; return;
    }
    __weak PVWScene *weakScene = self;
    PVWOnMain(^{
        PVWScene *scene = weakScene;
        if (!scene || scene.invalidated || !scene.owner) return;
        NSUInteger generation = scene.generation;
        if (context == PVWItemStatusContext && object == scene.item) {
            if (scene.item.status == AVPlayerItemStatusFailed) [scene failGeneration:generation];
            else if (scene.item.status == AVPlayerItemStatusReadyToPlay) [scene.runtime reconcile];
        } else if (context == PVWLayerReadyContext && object == scene.playerLayer) [scene updatePoster];
    });
}
- (void)dealloc {
    // Active scenes are explicitly invalidated before replacement. This is a final
    // defensive cleanup, not a callback into the coordinator or another owner.
    [self.loadingAsset cancelLoading];
    for (id token in self.observerTokens) [[NSNotificationCenter defaultCenter] removeObserver:token];
    if (_observingItem) [_item removeObserver:self forKeyPath:@"status" context:PVWItemStatusContext];
    if (_observingLayer) [_playerLayer removeObserver:self forKeyPath:@"readyForDisplay" context:PVWLayerReadyContext];
    [_player pause]; [_player replaceCurrentItemWithPlayerItem:nil];
    [_playerLayer removeFromSuperlayer];
}
@end

static void PVWSettingsNotification(CFNotificationCenterRef center, void *observer,
    CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)object; (void)userInfo;
    BOOL library = name && CFEqual(name, (__bridge CFStringRef)PVWLibraryChangedNotification);
    PVWOnMain(^{ [[PVWRuntime shared] reloadLibrary:library]; });
}

@implementation PVWRuntime {
    dispatch_source_t _eligibilityTimer;
}
+ (instancetype)shared {
    static PVWRuntime *runtime; static dispatch_once_t once;
    dispatch_once(&once, ^{ runtime = [PVWRuntime new]; }); return runtime;
}
- (instancetype)init {
    if ((self = [super init])) {
        _displayToken = -1; _blankToken = -1;
        _preferences = @{}; _notificationTokens = [NSMutableArray array];
    }
    return self;
}
- (void)start {
    if (self.started) return;
    self.started = YES;
    CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(darwin, (__bridge const void *)self, PVWSettingsNotification,
        (__bridge CFStringRef)PVWPreferencesChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(darwin, (__bridge const void *)self, PVWSettingsNotification,
        (__bridge CFStringRef)PVWLibraryChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    __weak PVWRuntime *weakSelf = self;
    int token = -1;
    if (notify_register_dispatch("com.apple.iokit.hid.displayStatus", &token, dispatch_get_main_queue(), ^(int t) {
        uint64_t state = 0;
        if (notify_get_state(t, &state) != NOTIFY_STATUS_OK) return;
        PVWRuntime *runtime = weakSelf;
        runtime.displayOn = state != 0;
        if (!runtime.displayOn) { runtime.interactive = NO; ++runtime.wakeGeneration; }
        [runtime reconcile];
    }) == NOTIFY_STATUS_OK) {
        self.displayToken = token; uint64_t state = 0;
        if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) self.displayOn = state != 0;
    }
    token = -1;
    if (notify_register_dispatch("com.apple.springboard.hasBlankedScreen", &token, dispatch_get_main_queue(), ^(int t) {
        uint64_t state = 1;
        if (notify_get_state(t, &state) != NOTIFY_STATUS_OK) return;
        PVWRuntime *runtime = weakSelf;
        runtime.unblanked = state == 0;
        if (!runtime.unblanked) { runtime.interactive = NO; ++runtime.wakeGeneration; }
        [runtime reconcile];
    }) == NOTIFY_STATUS_OK) {
        self.blankToken = token; uint64_t state = 1;
        if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) self.unblanked = state == 0;
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id interrupted = [center addObserverForName:AVAudioSessionInterruptionNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        PVWRuntime *runtime = weakSelf;
        runtime.audioInterrupted = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan;
        runtime.audioReady = NO;
        // Interruption gates SOUND only. Never latch a visual playback prohibition.
        [runtime reconcile];
    }];
    [self.notificationTokens addObject:interrupted];
    id reset = [center addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        PVWRuntime *runtime = weakSelf;
        runtime.audioInterrupted = NO; runtime.audioReady = NO;
        [runtime.lockScene stopDecoder]; [runtime.homeScene stopDecoder];
        [runtime reconcile];
    }];
    [self.notificationTokens addObject:reset];
    [self reloadLibrary:NO];
}
- (PVWScene *)sceneForKind:(PVWSceneKind)kind {
    return kind == PVWLockScene ? self.lockScene : self.homeScene;
}
- (PVWScene *)bind:(UIViewController *)owner kind:(PVWSceneKind)kind {
    PVWScene *scene = [self sceneForKind:kind];
    PVWOwnerLease *existingLease = objc_getAssociatedObject(owner, &PVWOwnerLeaseKey);
    if (existingLease && (existingLease.scene != scene || scene.invalidated)) return nil;
    if (scene.owner == owner && !scene.invalidated) return scene;
    // Invalidate BEFORE replacement, so there can never be a third player.
    [scene invalidate];
    scene = [PVWScene new]; scene.owner = owner; scene.kind = kind; scene.runtime = self;
    if (kind == PVWLockScene) self.lockScene = scene; else self.homeScene = scene;
    PVWOwnerLease *lease = [PVWOwnerLease new]; lease.scene = scene;
    objc_setAssociatedObject(owner, &PVWOwnerLeaseKey, lease, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [scene configure:self.preferences force:YES];
    return scene;
}
- (void)loaded:(UIViewController *)owner kind:(PVWSceneKind)kind {
    (void)owner; (void)kind;
    // A preloaded/offscreen controller must never steal a visible owner's slot.
    [self start];
}
- (void)appeared:(UIViewController *)owner kind:(PVWSceneKind)kind {
    UIView *view = owner.viewIfLoaded;
    if (!view.window || view.hidden || view.alpha <= 0.01 ||
        view.bounds.size.width <= 0 || view.bounds.size.height <= 0) return;
    PVWScene *scene = [self bind:owner kind:kind];
    if (!scene || scene.owner != owner || scene.invalidated) return;
    scene.visible = YES;
    // Home appearing is an interactive event; an AOD lock root appearing is NOT.
    if (kind == PVWHomeScene && self.displayOn && self.unblanked) self.interactive = YES;
    [self reconcile];
}
- (void)disappeared:(UIViewController *)owner kind:(PVWSceneKind)kind {
    PVWScene *scene = [self sceneForKind:kind];
    if (scene.owner != owner) return; // Ignore old owner callbacks after replacement.
    scene.visible = NO; [self reconcile];
}
- (void)layout:(UIViewController *)owner kind:(PVWSceneKind)kind {
    PVWScene *scene = [self sceneForKind:kind];
    if (scene.owner != owner) return;
    [scene layout]; [self reconcile];
}
- (void)ownerReleased:(PVWScene *)scene {
    if (self.lockScene != scene && self.homeScene != scene) return;
    [scene invalidate]; [self reconcile];
}
- (void)reloadLibrary:(BOOL)library {
    NSUInteger generation = ++self.reloadGeneration;
    // Fail closed immediately on a library mutation, before any asynchronous I/O.
    if (library) {
        [self.lockScene configure:@{} force:YES]; [self.homeScene configure:@{} force:YES];
    }
    __weak PVWRuntime *weakSelf = self;
    dispatch_async(PVWIOQueue(), ^{
        NSDictionary *preferences = PVWReadPreferences();
        dispatch_async(dispatch_get_main_queue(), ^{
            PVWRuntime *runtime = weakSelf;
            if (!runtime || runtime.reloadGeneration != generation) return;
            runtime.preferences = preferences ?: @{};
            [runtime.lockScene configure:runtime.preferences force:library];
            [runtime.homeScene configure:runtime.preferences force:library];
            [runtime reconcile];
        });
    });
}
- (void)screenWillSleep {
    self.interactive = NO; self.displayOn = NO; ++self.wakeGeneration;
    [self reconcile];
}
- (void)screenDidWake {
    self.displayOn = YES; self.unblanked = YES; self.interactive = YES;
    ++self.wakeGeneration;
    [self reconcile];
}
- (BOOL)isUsable:(PVWScene *)scene {
    UIViewController *owner = scene.owner;
    UIView *view = owner.viewIfLoaded;
    if (!scene || !scene.visible || scene.invalidated || !owner || !view.window ||
        view.bounds.size.width <= 0 || view.bounds.size.height <= 0) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0.01) return NO;
    }
    UIViewController *presented = owner.presentedViewController;
    if (presented && !presented.beingDismissed) return NO;
    return YES;
}
- (void)reconcile {
    NSAssert(NSThread.isMainThread, @"Runtime state is main-thread confined");
    BOOL coverVisible = self.lockScene.visible && self.lockScene.owner != nil;
    BOOL deviceLocked = NO;
    Class managerClass = NSClassFromString(@"SBLockScreenManager");
    if ([managerClass respondsToSelector:@selector(sharedInstance)]) {
        SBLockScreenManager *manager = [managerClass sharedInstance];
        if ([manager respondsToSelector:@selector(isUILocked)]) deviceLocked = [manager isUILocked];
    }
    BOOL lockVisible = coverVisible && deviceLocked;
    BOOL awake = self.displayOn && self.unblanked && self.interactive;
    BOOL lock = awake && lockVisible && [self isUsable:self.lockScene];
    // Any cover-sheet presentation blocks home. An unlocked notification center
    // never receives the lock wallpaper, even though iOS reuses the controller.
    BOOL home = awake && !coverVisible && !deviceLocked && !self.hasForegroundApplication && [self isUsable:self.homeScene];
    PVWScene *active = lock ? self.lockScene : (home ? self.homeScene : nil);
    BOOL wantsAudio = active.enabled && active.wantsSound && active.volume > 0 && !self.audioInterrupted;
    if (wantsAudio && !self.audioReady) {
        NSError *error = nil;
        AVAudioSession *session = AVAudioSession.sharedInstance;
        self.audioReady = [session setCategory:AVAudioSessionCategoryAmbient
            mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionMixWithOthers error:&error] &&
            [session setActive:YES error:&error];
    }
    // Stop the non-active slot first; no two scenes are ever audible together.
    if (lock) [self.homeScene setPlaybackAllowed:NO audible:NO];
    else [self.lockScene setPlaybackAllowed:NO audible:NO];
    [self.lockScene setPlaybackAllowed:lock audible:lock && wantsAudio && self.audioReady];
    [self.homeScene setPlaybackAllowed:home audible:home && wantsAudio && self.audioReady];
    BOOL running = self.lockScene.running || self.homeScene.running;
    if (running && !_eligibilityTimer) {
        _eligibilityTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(_eligibilityTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 5);
        __weak PVWRuntime *weakSelf = self;
        dispatch_source_set_event_handler(_eligibilityTimer, ^{ [weakSelf reconcile]; });
        dispatch_resume(_eligibilityTimer);
    } else if (!running && _eligibilityTimer) {
        dispatch_source_cancel(_eligibilityTimer); _eligibilityTimer = nil;
    }
}
- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self);
    if (_displayToken != -1) notify_cancel(_displayToken);
    if (_blankToken != -1) notify_cancel(_blankToken);
    for (id token in _notificationTokens) [[NSNotificationCenter defaultCenter] removeObserver:token];
    if (_eligibilityTimer) dispatch_source_cancel(_eligibilityTimer);
    [_lockScene invalidate]; [_homeScene invalidate];
    // Never deactivate SpringBoard's process-wide audio session on someone else's behalf.
}
@end

// Only these two controllers are wallpaper hosts. No CC, notification-center,
// Settings, wallpaper-controller lookup tree, or native backdrop hooks.
@interface SBIconController : UIViewController @end
@interface CSCoverSheetViewController : UIViewController @end
@interface SBBacklightController : NSObject @end

%group PVWWallpaperControllers
%hook SBIconController
- (void)viewDidLoad { %orig; [[PVWRuntime shared] loaded:self kind:PVWHomeScene]; }
- (void)viewWillAppear:(BOOL)animated { %orig; [[PVWRuntime shared] appeared:self kind:PVWHomeScene]; }
- (void)viewDidAppear:(BOOL)animated { %orig; [[PVWRuntime shared] appeared:self kind:PVWHomeScene]; }
- (void)viewWillDisappear:(BOOL)animated { [[PVWRuntime shared] disappeared:self kind:PVWHomeScene]; %orig; }
- (void)viewDidDisappear:(BOOL)animated { %orig; [[PVWRuntime shared] disappeared:self kind:PVWHomeScene]; }
- (void)viewDidLayoutSubviews { %orig; [[PVWRuntime shared] layout:self kind:PVWHomeScene]; }
%end
%hook CSCoverSheetViewController
- (void)viewDidLoad { %orig; [[PVWRuntime shared] loaded:self kind:PVWLockScene]; }
- (void)viewWillAppear:(BOOL)animated { %orig; [[PVWRuntime shared] appeared:self kind:PVWLockScene]; }
- (void)viewDidAppear:(BOOL)animated { %orig; [[PVWRuntime shared] appeared:self kind:PVWLockScene]; }
- (void)viewWillDisappear:(BOOL)animated { [[PVWRuntime shared] disappeared:self kind:PVWLockScene]; %orig; }
- (void)viewDidDisappear:(BOOL)animated { %orig; [[PVWRuntime shared] disappeared:self kind:PVWLockScene]; }
- (void)viewDidLayoutSubviews { %orig; [[PVWRuntime shared] layout:self kind:PVWLockScene]; }
%end
%end

%group PVWFullWake64
%hook SBBacklightController
- (void)turnOnScreenFullyWithBacklightSource:(long long)source {
    %orig;
    PVWOnMain(^{ [[PVWRuntime shared] screenDidWake]; });
}
%end
%end
%group PVWFullWake32
%hook SBBacklightController
- (void)turnOnScreenFullyWithBacklightSource:(int)source {
    %orig;
    PVWOnMain(^{ [[PVWRuntime shared] screenDidWake]; });
}
%end
%end

%group PVWLockSleep
%hook SBLockScreenManager
- (void)lockUIFromSource:(int)source withOptions:(id)options {
    PVWOnMain(^{ [[PVWRuntime shared] screenWillSleep]; });
    %orig;
}
%end
%end

static void PVWBacklightChanged(double factor) {
    PVWOnMain(^{
        // Ordinary dimming is NOT proof of AOD. Only an exact zero is off;
        // only turnOnScreenFully... establishes a full-wake event.
        if (isfinite(factor) && factor == 0.0) [[PVWRuntime shared] screenWillSleep];
    });
}
// Optional dim/AOD accelerator. Only install when runtime ABI inspection matches.
// Unknown signatures remain untouched; no arbitrary playback lease is applied.
%group PVWBacklightFloat
%hook SBBacklightController
- (void)setBacklightFactor:(float)factor source:(long long)source {
    PVWBacklightChanged(factor);
    %orig;
}
%end
%end
%group PVWBacklightDouble
%hook SBBacklightController
- (void)setBacklightFactor:(double)factor source:(long long)source {
    PVWBacklightChanged(factor);
    %orig;
}
%end
%end

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        PVWOnMain(^{ [[PVWRuntime shared] start]; });
        %init(PVWWallpaperControllers);
        Class backlight = NSClassFromString(@"SBBacklightController");
        Method wake = class_getInstanceMethod(backlight, @selector(turnOnScreenFullyWithBacklightSource:));
        if (wake && method_getNumberOfArguments(wake) == 3) {
            char sourceType[16] = {0}, returnType[16] = {0};
            method_getArgumentType(wake, 2, sourceType, sizeof(sourceType));
            method_getReturnType(wake, returnType, sizeof(returnType));
            if (strcmp(returnType, "v") == 0) {
                if (strcmp(sourceType, "q") == 0) { %init(PVWFullWake64); }
                else if (strcmp(sourceType, "i") == 0) { %init(PVWFullWake32); }
            }
        }
        Method sleep = class_getInstanceMethod(NSClassFromString(@"SBLockScreenManager"), @selector(lockUIFromSource:withOptions:));
        if (sleep && method_getNumberOfArguments(sleep) == 4) {
            char sourceType[16] = {0}, optionsType[32] = {0}, returnType[16] = {0};
            method_getArgumentType(sleep, 2, sourceType, sizeof(sourceType));
            method_getArgumentType(sleep, 3, optionsType, sizeof(optionsType));
            method_getReturnType(sleep, returnType, sizeof(returnType));
            if (strcmp(returnType, "v") == 0 && strcmp(sourceType, "i") == 0 && optionsType[0] == '@' && optionsType[1] != '?') { %init(PVWLockSleep); }
        }
        Method factor = class_getInstanceMethod(backlight, @selector(setBacklightFactor:source:));
        if (factor && method_getNumberOfArguments(factor) == 4) {
            char valueType[16] = {0}, sourceType[16] = {0}, returnType[16] = {0};
            method_getArgumentType(factor, 2, valueType, sizeof(valueType));
            method_getArgumentType(factor, 3, sourceType, sizeof(sourceType));
            method_getReturnType(factor, returnType, sizeof(returnType));
            if (returnType[0] == 'v' && (sourceType[0] == 'q' || sourceType[0] == 'Q')) {
                if (valueType[0] == 'f') { %init(PVWBacklightFloat); }
                else if (valueType[0] == 'd') { %init(PVWBacklightDouble); }
            }
        }
    }
}
