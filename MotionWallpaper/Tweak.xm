// Independent SpringBoard runtime, iOS 15 minimum. ARC; UIKit/AVFoundation/QuartzCore/ImageIO.
// Private adapters are capability + hierarchy checked, not an OS/device whitelist.
#import "PMShared.h"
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
#if defined(__cplusplus)
extern "C" int libSandy_applyProfile(const char *profileName);
#else
extern int libSandy_applyProfile(const char *profileName);
#endif

static BOOL PMReady, PMQueued, PMReconciling, PMInterrupted, PMAudioAllowed = YES;
static BOOL PMScreenKnown, PMScreenOn, PMAudioConfigured;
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

// Off-main only. Reject traversal, all symlink components (including root),
// directories/devices, non-mobile-owned files and oversized untrusted files.
static BOOL PMValidateFile(NSString *path) {
    if (!PMPathIsInMediaDirectory(path)) return NO;
    char canonical[PATH_MAX], root[PATH_MAX];
    if (!realpath(PM_MEDIA_DIRECTORY.fileSystemRepresentation, root)) return NO;
    // /var -> /private/var is Apple's system alias, not an imported-media
    // symlink. No arbitrary redirected media root is accepted.
    if (strcmp(root, "/var/mobile/Library/PengMotionWallpaper") != 0 &&
        strcmp(root, "/private/var/mobile/Library/PengMotionWallpaper") != 0) return NO;
    NSString *expected = [[NSString stringWithUTF8String:root] stringByAppendingString:
        [path substringFromIndex:PM_MEDIA_DIRECTORY.length]];
    if (!realpath(path.fileSystemRepresentation, canonical) ||
        strcmp(canonical, expected.fileSystemRepresentation) != 0) return NO;
    struct stat directory;
    if (lstat(root, &directory) != 0 || !S_ISDIR(directory.st_mode) || directory.st_uid != getuid() ||
        (directory.st_mode & S_IWOTH)) return NO;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return NO;
    struct stat info;
    BOOL valid = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && info.st_uid == getuid() &&
        info.st_size > 0 && info.st_size <= (off_t)1024 * 1024 * 1024;
    close(fd);
    return valid;
}

@interface PMSurface : UIView
@property(nonatomic, strong) AVQueuePlayer *player;
@property(nonatomic, strong) AVPlayerLooper *looper;
@property(nonatomic, strong) AVPlayerLayer *videoLayer;
@property(nonatomic, strong) UIImageView *imageView;
@property(nonatomic, strong) AVURLAsset *asset;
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
    self.player.muted = YES; [self.player pause];
    [self.looper disableLooping]; self.looper = nil;
    [self.player removeAllItems]; self.videoLayer.player = nil; self.player = nil;
    self.imageView.image = nil; self.path = nil; self.loading = NO; self.failed = NO;
}
- (void)dealloc {
    [_asset cancelLoading]; [_player pause]; [_looper disableLooping];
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
            dispatch_async(dispatch_get_main_queue(), ^{
                PMSurface *s = weak; if (!s || s.generation != generation) return;
                s.loading = NO; s.asset = nil; s.failed = !ready;
                if (ready) {
                    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
                    item.preferredForwardBufferDuration = 1.0;
                    s.player = [AVQueuePlayer queuePlayerWithItems:@[]];
                    s.player.muted = YES;
                    s.player.automaticallyWaitsToMinimizeStalling = YES;
                    s.player.preventsDisplaySleepDuringVideoPlayback = NO;
                    s.looper = [AVPlayerLooper playerLooperWithPlayer:s.player templateItem:item];
                    s.videoLayer.player = s.player;
                }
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
static BOOL PMResolveCard(UIView *owner, NSString *scene, UIView **bg, UIView **fg) {
    UIView *background = nil, *foreground = nil;
    if ([scene isEqualToString:@"notification"] && PMKind(owner, @"NCNotificationShortLookView")) {
        BOOL prohibited = NO;
        if (PMReadBool(owner, @"screenCaptureProhibited", &prohibited) && prohibited) return NO;
        background = PMView(owner, @"backgroundMaterialView");
        foreground = PMView(owner, @"notificationContentView") ?: PMView(owner, @"_notificationContentView");
    } else if (([scene isEqualToString:@"notificationOptions"] || [scene isEqualToString:@"notificationClear"]) &&
               (PMKind(owner, @"PLPlatterActionButton") || PMKind(owner, @"NCNotificationListCellActionButton")) &&
               PMAncestor(owner, @"NCNotificationListCell")) {
        UIView *group = PMAncestor(owner.superview, @"PLPlatterActionButtonsView") ?:
            PMAncestor(owner.superview, @"NCNotificationListCellActionButtonsView");
        UIStackView *stack = (UIStackView *)PMView(group, @"buttonsStackView");
        UIView *defaultButton = PMView(group, @"defaultActionButton");
        if (![stack isKindOfClass:UIStackView.class] || ![stack.arrangedSubviews containsObject:owner]) return NO;
        BOOL clear = PMIsClearAction(owner);
        if ([scene isEqualToString:@"notificationClear"] ? !clear : (!defaultButton || owner == defaultButton || clear)) return NO;
        background = PMView(owner, @"backgroundView"); foreground = PMView(owner, @"titleLabel");
    } else if ([scene isEqualToString:@"notificationClear"] && PMKind(owner, @"NCToggleControl")) {
        // Semantics from the native header's clearButton getter, NOT a localized
        // title, guessed destructive action, or any arbitrary default button.
        UIView *header = PMAncestor(owner.superview, @"NCNotificationListSectionHeaderView");
        if (!header || PMView(header, @"clearButton") != owner) return NO;
        background = PMView(owner, @"_backgroundMaterialView");
        foreground = PMView(owner, @"_glyphView");
        UIView *title = PMView(owner, @"_titleLabel");
        if (title && !title.hidden && title.alpha > .02) foreground = title;
    }
    UIView *parent = background.superview;
    if (!background || !foreground || !parent || background.hidden || background.alpha < .02 ||
        !(parent == owner || [parent isDescendantOfView:owner])) return NO;
    UIView *branch = PMBranch(foreground, parent);
    NSUInteger b = [parent.subviews indexOfObjectIdenticalTo:background];
    NSUInteger f = [parent.subviews indexOfObjectIdenticalTo:branch];
    if (!branch || branch == background || b == NSNotFound || f == NSNotFound || b >= f) return NO;
    // Every sibling after the material must stay above our z-plane, including
    // both the clear glyph and expanded confirmation text.
    for (NSUInteger i = b + 1; i < parent.subviews.count; ++i) {
        UIView *v = parent.subviews[i];
        if (![v isKindOfClass:PMSurface.class] && v.layer.zPosition < background.layer.zPosition) return NO;
    }
    *bg = background; *fg = branch; return YES;
}
static UIViewController *PMController(NSString *scene) {
    if ([scene isEqualToString:@"home"]) return PMHomeController;
    if ([scene isEqualToString:@"lock"]) return PMLockController;
    if ([scene isEqualToString:@"control"]) return PMControlController;
    return nil;
}
static BOOL PMIsWallpaperScene(NSString *scene) {
    return [@[@"lock", @"home", @"control"] containsObject:scene];
}
// iOS 17 SpringBoard/SBWallpaperController.h: +sharedInstance, -_window,
// -windowScene. The controller owns a real, separate wallpaper UIWindow; no
// variant number, ivar, KVC, class-name tree search or Home index-zero guess.
static BOOL PMResolveHomeWallpaper(UIView *owner, UIView **bg, UIView **fg) {
    id controller = PMShared(@"SBWallpaperController");
    if (!PMKind(controller, @"SBWallpaperController")) return NO;
    id candidate = PMObject(controller, @"_window");
    if (![candidate isKindOfClass:UIWindow.class]) return NO;
    UIWindow *wallpaperWindow = candidate, *homeWindow = owner.window;
    UIWindowScene *scene = homeWindow.windowScene;
    if (!scene || scene == PMHomeInactiveScene ||
        scene.activationState != UISceneActivationStateForegroundActive ||
        wallpaperWindow == homeWindow || wallpaperWindow.windowScene != scene ||
        PMObject(controller, @"windowScene") != scene || wallpaperWindow.screen != homeWindow.screen ||
        !isfinite(wallpaperWindow.windowLevel) || !isfinite(homeWindow.windowLevel) ||
        wallpaperWindow.windowLevel >= homeWindow.windowLevel ||
        wallpaperWindow.layer.zPosition != homeWindow.layer.zPosition ||
        !PMVisible(wallpaperWindow) || !PMVisible(owner)) return NO;
    // No unproven intervening/tied window may hide our wallpaper plane. This
    // is a bounded identity/level check, not a private class-name search.
    NSArray<UIWindow *> *windows = scene.windows;
    if (windows.count > 32 || ![windows containsObject:wallpaperWindow] || ![windows containsObject:homeWindow]) return NO;
    for (UIWindow *window in windows) {
        if (window == wallpaperWindow || window == homeWindow || !PMVisible(window)) continue;
        if (!isfinite(window.windowLevel) ||
            (window.windowLevel >= wallpaperWindow.windowLevel && window.windowLevel <= homeWindow.windowLevel)) return NO;
    }
    // A separate lower window is safe only through a demonstrably transparent
    // Home ancestry. Opaque/colored/backed/transient Home hosts stay native.
    UIView *path = owner;
    for (NSUInteger i = 0; path && i < 48; ++i, path = path.superview) {
        CGColorRef color = path.layer.backgroundColor;
        if (path.opaque || path.alpha < .98 || path.layer.contents ||
            (color && CGColorGetAlpha(color) > .02)) return NO;
        if (path == homeWindow) break;
    }
    if (path != homeWindow || PMHomeController.presentedViewController) return NO;
    UIViewController *root = wallpaperWindow.rootViewController;
    UIView *native = root.viewIfLoaded;
    UIView *background = PMBranch(native, wallpaperWindow);
    if (!native || native.window != wallpaperWindow || root.presentedViewController ||
        !background || !PMVisible(background) || !PMBackgroundOnly(background) ||
        !isfinite(background.layer.zPosition)) return NO;
    NSUInteger b = [wallpaperWindow.subviews indexOfObjectIdenticalTo:background];
    if (b == NSNotFound) return NO;
    for (NSUInteger i = 0; i < wallpaperWindow.subviews.count; ++i) {
        UIView *v = wallpaperWindow.subviews[i];
        if (v == background || [v isKindOfClass:PMSurface.class]) continue;
        if (i > b || !PMBackgroundOnly(v) || !isfinite(v.layer.zPosition) ||
            v.layer.zPosition > background.layer.zPosition) return NO;
    }
    CGRect rect = [background convertRect:background.bounds toView:wallpaperWindow];
    rect = [wallpaperWindow convertRect:rect toWindow:homeWindow];
    CGRect target = [owner convertRect:owner.bounds toView:homeWindow];
    CGRect coverage = CGRectIntersection(rect, target);
    if (CGRectIsNull(coverage) || !isfinite(coverage.size.width) || !isfinite(coverage.size.height) ||
        coverage.size.width < target.size.width * .98 || coverage.size.height < target.size.height * .98) return NO;
    *bg = background; *fg = owner; return YES;
}
// Concrete getter pairs for in-root Lock/CC; Home uses the controller-owned
// wallpaper window above its native root branch, strictly below Home's window.
static BOOL PMResolveWallpaper(UIView *owner, NSString *scene, UIView **bg, UIView **fg) {
    UIViewController *controller = PMController(scene);
    if (!controller || controller.viewIfLoaded != owner) return NO;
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
    } else return NO; // Unknown Lock/CC composition stays native.
    UIView *parent = background.superview;
    if (!background || !foreground || !parent || background == owner ||
        ![background isDescendantOfView:owner] || !PMBackgroundOnly(background) ||
        !PMVisible(background)) return NO;
    UIView *branch = PMBranch(foreground, parent);
    NSUInteger b = [parent.subviews indexOfObjectIdenticalTo:background];
    NSUInteger f = [parent.subviews indexOfObjectIdenticalTo:branch];
    if (!branch || branch == background || b == NSNotFound || f == NSNotFound || b >= f) return NO;
    CGRect rect = [background convertRect:background.bounds toView:owner];
    CGRect coverage = CGRectIntersection(rect, owner.bounds);
    if (CGRectIsNull(coverage) || coverage.size.width < owner.bounds.size.width * .85 ||
        coverage.size.height < owner.bounds.size.height * .85) return NO;
    for (NSUInteger i = 0; i < parent.subviews.count; ++i) {
        UIView *v = parent.subviews[i];
        if (v == background || [v isKindOfClass:PMSurface.class]) continue;
        if (i < b && !PMBackgroundOnly(v)) return NO;
        if (i > b && v.layer.zPosition < background.layer.zPosition) return NO;
    }
    *bg = background; *fg = branch; return YES;
}
static BOOL PMMount(PMSlot *slot) {
    UIView *owner = slot.owner, *background = nil, *foreground = nil, *parent = nil;
    PMSurface *surface = slot.surface;
    if (!PMIsWallpaperScene(slot.scene)) {
        if (!PMResolveCard(owner, slot.scene, &background, &foreground)) return NO;
        parent = background.superview;
    } else {
        if (!PMResolveWallpaper(owner, slot.scene, &background, &foreground)) return NO;
        parent = background.superview;
    }
    if (!parent || !PMVisible(owner)) return NO;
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
    return YES;
}

static BOOL PMSafeMounted(PMSlot *slot) {
    UIView *parent = slot.surface.superview;
    if (!parent || !PMVisible(slot.owner)) return NO;
    UIView *background = slot.background;
    if (!PMIsWallpaperScene(slot.scene)) {
        UIView *bg = nil, *fg = nil;
        if (!PMResolveCard(slot.owner, slot.scene, &bg, &fg) || bg != background || fg != slot.foreground) return NO;
    } else {
        UIView *bg = nil, *fg = nil;
        if (!PMResolveWallpaper(slot.owner, slot.scene, &bg, &fg) || bg != background || fg != slot.foreground) return NO;
    }
    if (!background || slot.surface.layer.zPosition != background.layer.zPosition) return NO;
    if (background) {
        if (background.superview != parent) return NO;
        NSArray *siblings = parent.subviews;
        NSUInteger b = [siblings indexOfObjectIdenticalTo:background], s = [siblings indexOfObjectIdenticalTo:slot.surface];
        if (b == NSNotFound || s != b + 1) return NO;
        for (NSUInteger i = s + 1; i < siblings.count; ++i)
            if (((UIView *)siblings[i]).layer.zPosition < slot.surface.layer.zPosition) return NO;
    }
    // Only the evidence-backed Home adapter may mount outside its owner tree;
    // re-resolution above already re-proved scene, window identity and levels.
    if ([slot.scene isEqualToString:@"home"])
        return parent == background.window && parent != slot.owner.window;
    return parent == slot.owner || [parent isDescendantOfView:slot.owner];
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
    if (PMHasObjectGetter(app, @"_accessibilityFrontMostApplication")) front = PMObject(app, @"_accessibilityFrontMostApplication");
    else if (PMHasObjectGetter(workspace, @"currentApplication")) front = PMObject(workspace, @"currentApplication");
    else return NO;
    if (!front) return YES;
    return [PMObject(front, @"bundleIdentifier") isEqual:@"com.apple.springboard"];
}
static void PMRefreshScreen(void) {
    uint64_t state = 0;
    BOOL on = NO;
    id backlight = PMShared(@"SBBacklightController");
    if (PMReadBool(backlight, @"screenIsOn", &on) || PMReadBool(backlight, @"isScreenOn", &on)) {
        PMScreenKnown = YES; PMScreenOn = on;
    } else if (PMDisplayToken != NOTIFY_TOKEN_INVALID && notify_get_state(PMDisplayToken, &state) == NOTIFY_STATUS_OK) {
        PMScreenKnown = YES; PMScreenOn = state != 0;
    } else { PMScreenKnown = NO; PMScreenOn = NO; }
    BOOL dim = NO, digitizerOff = NO;
    if ((PMReadBool(backlight, @"screenIsDim", &dim) && dim) ||
        (PMReadBool(backlight, @"isDigitizerDisabled", &digitizerOff) && digitizerOff)) PMScreenOn = NO;
    if (PMBlankToken != NOTIFY_TOKEN_INVALID && notify_get_state(PMBlankToken, &state) == NOTIFY_STATUS_OK && state == 1) PMScreenOn = NO;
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
static void PMReconcile(void) {
    if (!PMReady || PMReconciling || !NSThread.isMainThread) return;
    PMReconciling = YES;
    PMRefreshScreen();
    BOOL active = PMBool(PMPreferences[@"Enabled"]) && PMScreenKnown && PMScreenOn && !PMInterrupted;
    BOOL locked = YES; // Unknown lock manager must never start Home.
    PMReadBool(PMShared(@"SBLockScreenManager"), @"isUILocked", &locked);
    BOOL control = PMControlVisible && PMVisible(PMControlController.viewIfLoaded);
    BOOL controlCover = PMControlCovered || control;
    BOOL cover = PMLockVisible && PMVisible(PMLockController.viewIfLoaded);
    BOOL home = !controlCover && !cover && !locked && PMHomeVisible && PMHomeIsFrontmost();
    NSMutableArray<PMSlot *> *candidates = [NSMutableArray new];
    for (UIView *owner in PMHosts.keyEnumerator.allObjects) {
        NSString *scene = [PMHosts objectForKey:owner];
        if (!active || !PMEnabled(scene) || !PMPath(scene).length || !PMVisible(owner)) continue;
        if ([scene isEqualToString:@"home"] && (!home || owner != PMHomeController.viewIfLoaded)) continue;
        if ([scene isEqualToString:@"lock"] && (!cover || controlCover || owner != PMLockController.viewIfLoaded)) continue;
        if ([scene isEqualToString:@"control"] && (!control || owner != PMControlController.viewIfLoaded)) continue;
        if (!PMIsWallpaperScene(scene) && controlCover) continue;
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
        if (admitted.count >= 4) break; // At most four simultaneous decoders total.
        if (!slot.surface) {
            if (PMSafetyPass) continue;
            slot.surface = [[PMSurface alloc] initWithFrame:CGRectZero];
            slot.surface.alpha = PMIsWallpaperScene(slot.scene) ? 1.0 : .60;
        }
        BOOL mounted = PMSafetyPass ? PMSafeMounted(slot) : PMMount(slot);
        if (!mounted) { PMRetire(slot); continue; }
        [admitted addObject:slot];
    }
    // Retired owners are muted by dispose before admitting successors.
    for (PMSlot *slot in PMSlots) if (![admitted containsObject:slot]) PMRetire(slot);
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
        if ((!audioWinner || PMPriority(slot.scene) > PMPriority(audioWinner.scene)) && PMAudioAllowed && PMBool(PMPreferences[PMKey(slot.scene, @"SoundEnabled")]) &&
            PMClampedVolume(PMPreferences[PMKey(slot.scene, @"Volume")]) > 0 &&
            surface.player.status == AVPlayerStatusReadyToPlay) audioWinner = slot;
    }
    // Silence every loser first; an unchanged winner is never mute-toggled.
    for (PMSlot *slot in PMSlots) if (slot != audioWinner && !slot.surface.player.muted) slot.surface.player.muted = YES;
    if (audioWinner && !PMConfigureAudio()) audioWinner = nil;
    BOOL needsSafety = NO;
    for (PMSlot *slot in PMSlots) {
        AVQueuePlayer *player = slot.surface.player;
        player.volume = (float)PMClampedVolume(PMPreferences[PMKey(slot.scene, @"Volume")]);
        if (player.muted != (slot != audioWinner)) player.muted = slot != audioWinner;
        if (!slot.surface.failed && player && player.rate == 0) [player play];
        if (!slot.surface.failed && (player || slot.surface.loading)) needsSafety = YES;
    }
    PMSetTimer(active && needsSafety);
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
static void PMReload(void) {
    dispatch_async(PMIO, ^{
        static dispatch_once_t sandboxOnce;
        dispatch_once(&sandboxOnce, ^{
            if (libSandy_applyProfile("PengMotionWallpaper_ReadOnly") != 0)
                NSLog(@"[PengMotionWallpaper] Read-only sandbox profile unavailable; inaccessible media stays native");
        });
        if (!CFPreferencesSynchronize((__bridge CFStringRef)PMPreferenceDomain,
                                      kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) {
            NSLog(@"[PengMotionWallpaper] Preference sync failed; retaining last confirmed configuration");
            return;
        }
        NSDictionary *raw = CFBridgingRelease(CFPreferencesCopyMultiple(NULL,
            (__bridge CFStringRef)PMPreferenceDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        if (![raw isKindOfClass:NSDictionary.class]) {
            NSLog(@"[PengMotionWallpaper] Preference read failed; retaining last confirmed configuration");
            return;
        }
        NSMutableDictionary *result = [PMDefaultPreferences() mutableCopy];
        if ([raw isKindOfClass:NSDictionary.class]) for (NSString *key in result.allKeys) {
            id value = raw[key];
            if ([key hasSuffix:@"Enabled"] && [value isKindOfClass:NSNumber.class]) result[key] = @(PMBool(value));
            else if ([key hasSuffix:@"Volume"]) result[key] = @(PMClampedVolume(value));
            else if ([key hasSuffix:@"VideoPath"] && PMPathIsInMediaDirectory(value)) result[key] = value;
        }
        NSMutableDictionary *signatures = [NSMutableDictionary new];
        for (NSString *scene in PMScenes()) {
            NSString *path = result[PMKey(scene, @"VideoPath")];
            struct stat info;
            if (path.length && PMValidateFile(path) && stat(path.fileSystemRepresentation, &info) == 0)
                signatures[scene] = [NSString stringWithFormat:@"%llu:%llu:%llu:%lld:%ld:%lld:%ld",
                    (unsigned long long)info.st_dev, (unsigned long long)info.st_ino, (unsigned long long)info.st_size,
                    (long long)info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec,
                    (long long)info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec];
            else if (path.length) result[PMKey(scene, @"VideoPath")] = @"";
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            for (PMSlot *slot in PMSlots)
                if (slot.surface.failed || ![PMFileSignatures[slot.scene] isEqual:signatures[slot.scene]]) [slot.surface dispose];
            PMFileSignatures = [signatures copy];
            PMPreferences = [result copy]; PMAudioAllowed = YES;
            // Same path + unchanged inode/timestamps retain the existing player.
            PMReconcile();
        });
    });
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
static void PMHookVoid(Class cls, NSString *name, void (^after)(id)) {
    SEL sel = NSSelectorFromString(name);
    if (!PMVoidMethod(cls, sel, 2)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner) {
        ((void (*)(id, SEL))original)(owner, sel);
        if (NSThread.isMainThread) after(owner);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void PMHookBool(Class cls, NSString *name, void (^before)(id, BOOL), void (^after)(id, BOOL)) {
    SEL sel = NSSelectorFromString(name);
    if (!PMVoidMethod(cls, sel, 3)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, BOOL value) {
        if (NSThread.isMainThread && before) before(owner, value);
        ((void (*)(id, SEL, BOOL))original)(owner, sel, value);
        if (NSThread.isMainThread && after) after(owner, value);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void PMHookObject(Class cls, NSString *name, void (^after)(id)) {
    SEL sel = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    char result[16] = {0}, argument[16] = {0};
    if (!method || method_getNumberOfArguments(method) != 3) return;
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, argument, sizeof(argument));
    if (result[0] != 'v' || argument[0] != '@') return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, id value) {
        ((void (*)(id, SEL, id))original)(owner, sel, value);
        if (NSThread.isMainThread) after(owner);
    });
    MSHookMessageEx(cls, sel, replacement, &original);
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
    if (![controller isKindOfClass:UIViewController.class]) return;
    if ([scene isEqualToString:@"home"]) { PMHomeController = controller; if (visible >= 0) PMHomeVisible = visible != 0; }
    if ([scene isEqualToString:@"lock"]) { PMLockController = controller; if (visible >= 0) PMLockVisible = visible != 0; }
    if ([scene isEqualToString:@"control"]) {
        PMControlController = controller;
        if (visible >= 0) PMControlVisible = visible != 0;
        if (visible > 0) PMControlCovered = YES;
    }
    if (controller.viewIfLoaded) PMRegister(controller.viewIfLoaded, scene);
}
static void PMInstallController(NSString *className, NSString *scene) {
    Class cls = NSClassFromString(className);
    if (!cls || ![cls isSubclassOfClass:UIViewController.class]) return;
    PMHookVoid(cls, @"viewDidLoad", ^(id owner) { PMAdopt(owner, scene, -1); });
    PMHookVoid(cls, @"viewDidLayoutSubviews", ^(id owner) { PMAdopt(owner, scene, -1); });
    PMHookBool(cls, @"viewWillAppear:", ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 1); PMReconcile();
    }, nil);
    PMHookBool(cls, @"viewDidAppear:", nil, ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 1); PMReconcile();
    });
    PMHookBool(cls, @"viewWillDisappear:", ^(id owner, BOOL animated) {
        (void)animated; PMAdopt(owner, scene, 0); PMReconcile();
        __weak UIViewController *weak = owner;
        id<UIViewControllerTransitionCoordinator> coordinator = [owner transitionCoordinator];
        [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            UIViewController *controller = weak;
            if (context.isCancelled && controller && PMController(scene) == controller) {
                PMAdopt(controller, scene, 1); PMReconcile();
            }
        }];
    }, nil);
    PMHookBool(cls, @"viewDidDisappear:", nil, ^(id owner, BOOL animated) {
        (void)animated;
        if (PMController(scene) == owner) {
            PMAdopt(owner, scene, 0);
            if ([scene isEqualToString:@"control"]) {
                // A completed disappearance can repair a missed private
                // _didDismiss callback; never release cover in willDisappear.
                BOOL shown = YES;
                if (PMReadBool(PMShared(@"SBControlCenterController"), @"isPresented", &shown) && !shown) PMControlCovered = NO;
            }
            PMReconcile();
        }
    });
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
static void PMNotify(const char *name, int *token, BOOL reload) {
    if (notify_register_dispatch(name, token, dispatch_get_main_queue(), ^(int unused) {
        (void)unused;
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
                PMSchedule();
            } else {
                PMHomeInactiveScene = scene;
                PMInvalidateHomeWallpaper();
            }
        }];
        [PMObservers addObject:observer];
    }
    id interruption = [center addObserverForName:AVAudioSessionInterruptionNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            PMInterrupted = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan;
            if (!PMInterrupted) {
                PMAudioConfigured = NO;
                PMAudioAllowed = ([note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue] & AVAudioSessionInterruptionOptionShouldResume) != 0;
            }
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
            // Reload only on the next real scene/layout/preference event.
        }];
    [PMObservers addObject:memory];
}
static void PMStart(void) {
    // Invoked only from the completed real SpringBoard launch/active callback.
    // Do not read UIKit state or allocate AV players in a dyld constructor.
    static BOOL starting;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ PMStart(); }); return; }
    if (starting || PMReady) return;
    starting = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        PMIO = dispatch_queue_create("com.penggg.motionwallpaper.media", DISPATCH_QUEUE_SERIAL);
        PMPreferences = PMDefaultPreferences();
        PMSlots = [NSMutableArray new];
        PMHosts = [NSMapTable weakToStrongObjectsMapTable];
        PMReady = YES;
        PMHookObject(NSClassFromString(@"SpringBoard"), @"frontDisplayDidChange:", ^(id owner) {
            (void)owner; PMReconcile(); PMSchedule();
        });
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
            (void)owner; PMReconcile();
        });
        PMInstallController(@"CSCoverSheetViewController", @"lock");
        NSString *cc = NSClassFromString(@"CCUIModularControlCenterOverlayViewController") ?
            @"CCUIModularControlCenterOverlayViewController" : @"CCUIModularControlCenterViewController";
        PMInstallController(cc, @"control");
        Class controlState = NSClassFromString(@"SBControlCenterController");
        PMHookVoid(controlState, @"_willPresent", ^(id owner) {
            (void)owner; PMControlCovered = YES; PMReconcile();
        });
        PMHookVoid(controlState, @"_didPresent", ^(id owner) {
            (void)owner; PMControlCovered = YES; PMSchedule();
        });
        PMHookVoid(controlState, @"_willDismiss", ^(id owner) {
            (void)owner; PMControlVisible = NO; PMReconcile();
        });
        PMHookVoid(controlState, @"_didDismiss", ^(id owner) {
            (void)owner; PMControlVisible = NO; PMControlCovered = NO; PMReconcile();
        });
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
        if ([homeOwner isKindOfClass:UIViewController.class]) PMAdopt(homeOwner, @"home", PMVisible(homeOwner.viewIfLoaded));
        id manager = PMShared(@"SBLockScreenManager");
        UIViewController *lockOwner = PMObject(manager, @"coverSheetViewController");
        BOOL locked = YES; PMReadBool(manager, @"isUILocked", &locked);
        if ([lockOwner isKindOfClass:UIViewController.class]) PMAdopt(lockOwner, @"lock", locked && PMVisible(lockOwner.viewIfLoaded));
        id ccState = PMShared(@"SBControlCenterController");
        UIViewController *controlOwner = PMObject(ccState, @"viewController");
        BOOL shown = NO; PMReadBool(ccState, @"isPresented", &shown);
        if ([controlOwner isKindOfClass:UIViewController.class]) PMAdopt(controlOwner, @"control", shown && PMVisible(controlOwner.viewIfLoaded));
        PMInstallObservers();
        PMNotify("com.apple.iokit.hid.displayStatus", &PMDisplayToken, NO);
        PMNotify("com.apple.springboard.hasBlankedScreen", &PMBlankToken, NO);
        static int lockToken, frontToken, prefsToken;
        PMNotify("com.apple.springboard.lockstate", &lockToken, NO);
        PMNotify("com.apple.springboard.frontmostapplicationchanged", &frontToken, NO);
        PMNotify(PM_PREFS_NOTIFICATION, &prefsToken, YES);
        PMReload();
    });
}

// Constructor does ONLY C/ObjC-runtime hook setup. No UIApplication/UIView,
// UIScreen, AVAudioSession, file I/O or dispatch-to-main startup from dyld.
__attribute__((constructor)) static void PMInitialize(void) {
    const char *process = getprogname();
    if (!process || strcmp(process, "SpringBoard") != 0) return;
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
        }
    }
}
