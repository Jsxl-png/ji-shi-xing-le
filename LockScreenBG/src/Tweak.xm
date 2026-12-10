/**
 * 锁屏背景通知·合集 2.0 (LockScreenBG) —— com.wxk.lockscreenbg
 *
 * 一个插件 = 五处背景，全部进同一个设置面板，每处独立开关/素材/声音：
 *   ① 消息背景      —— 锁屏/横幅通知卡片（iOS 16 实测类名 NCNotificationListCell）
 *   ② 选项按钮背景  —— 通知左滑「选项」按钮（按按钮标题匹配）
 *   ③ 清除按钮背景  —— 通知左滑「清除」按钮 + 列表清除按钮（按标题匹配）
 *   ④ 锁屏整体背景  —— 挂进 CSCoverSheetView（紧贴系统壁纸层上、内容层下）
 *   ⑤ 桌面背景      —— 自建独立窗口夹在「系统壁纸之上、图标之下」
 *
 * 关键技术决策（全部有本机实测背书）：
 *   - 桌面背景沿用 DesktopWallpaper 2.3.6 的自建窗口架构：0.3s GCD 主队列轮询
 *     （NSTimer 挂错 run loop 会永不触发——2.3.6 已根治）、窗口层级每跳重探测、
 *     显示/播放/声音三层分离、Ambient+混音音频会话、五路前台信号。
 *   - 锁屏整体背景沿用 LockBGCollection 1.0.1 的 CSCoverSheetView 挂载法 +
 *     宿主 layoutSubviews 即时重排 + 只搬家不重建。
 *   - 通知卡片背景沿用 LockNCBackground 的「垫在系统毛玻璃上面、文字下面」插入法。
 *   - 钩子一律走「运行时安全挂钩」：类不存在 / 类没有自己声明 layoutSubviews
 *     都不装钩子（Logos %hook 对不存在的类会传 NULL 给 MSHookMessageEx，
 *     对继承来的方法会污染整个继承链——两个坑都绕开），由 0.3s 轮询兜底。
 *   - 选项/清除按钮：优先 hook NCNotificationListCellActionButton /
 *     NCNotificationListClearButton（iOS 16 类名，TheAppleWiki + 多方插件实证），
 *     同时在通知卡片里按标题兜底遍历 UIButton，类名漂移也能命中。
 *   - 素材库与 DesktopWallpaper 2.3.x 共用同一目录/索引（/var/mobile/Documents/桌面壁纸），
 *     老用户的素材与「当前桌面背景」自动迁移进来。
 *   - rootless（Dopamine / ElleKit），arm64 + arm64e 双架构。
 */
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <unistd.h>   // getpid()（BKS 进程状态查询）

#import "LSBGShared.h"
#import "LSBGRepairSupport.h"

static NSString * const kFolder    = @"/var/mobile/Documents/桌面壁纸";
static NSString * const kPrefsID   = @"com.wxk.lockscreenbg";
static NSString * const kPlistPath = @"/var/mobile/Library/Preferences/com.wxk.lockscreenbg.plist";
static NSString * const kDiagFile  = @"/var/mobile/Documents/桌面壁纸/diag.plist";
static NSString * const kVersion   = @"2.6.2~repair1";
static const char      *kChangedNotify = "com.wxk.lockscreenbg/changed";
static const char      *kRebuildNotify = "com.wxk.lockscreenbg/rebuild";

// 旧 DesktopWallpaper 域名与素材目录（迁移用）
static NSString * const kOldPrefsID   = @"com.yourname.desktopwallpaper";
static NSString * const kOldPlistPath = @"/var/mobile/Library/Preferences/com.yourname.desktopwallpaper.plist";

#pragma mark - 配置（五处位置，每处：启用 / 声音 / 当前素材路径）

typedef struct {
    BOOL        enabled;
    BOOL        sound;
    NSString   *path;      // 当前素材绝对路径（空 = 未选）
} LSBGLocation;

static LSBGLocation gMsg  = {YES, NO, nil};   // 消息背景
static LSBGLocation gOpt  = {YES, NO, nil};   // 选项按钮背景
static LSBGLocation gClr  = {YES, NO, nil};   // 清除按钮背景
static LSBGLocation gLock = {YES, NO, nil};   // 锁屏整体背景
static LSBGLocation gCC   = {YES, NO, nil};   // 控制中心：新增第六处
static BOOL gScreenBlanked = NO;
@class LSBGVideoView;
static NSHashTable<LSBGVideoView *> *gVideoViews;
static LSBGLocation gHome = {YES, NO, nil};   // 桌面背景
static BOOL        gMasterEnabled = YES;     // 2.6.0：总开关（关 = 五处 enabled 全强制失效）
static float       gHomeVolume = 1.0;
static float       gLockOpacity = 1.0;        // 锁屏整体背景不透明度（2.0.2：直射 alpha，0~1 默认 1）
static BOOL        gDebug      = NO;

static NSString *LSBGLocationPath(LSBGLocation *loc) {
    if (loc->path.length && [[NSFileManager defaultManager] fileExistsAtPath:loc->path]) return loc->path;
    return nil;
}
static BOOL LSBGIsVideoPath(NSString *p) {
    if (!p.length) return NO;
    NSString *e = p.pathExtension.lowercaseString;
    return [e isEqualToString:@"mp4"] || [e isEqualToString:@"mov"] || [e isEqualToString:@"m4v"];
}

#pragma mark - 诊断

static NSString *LSBGNow(void) {
    return [NSDateFormatter localizedStringFromDate:[NSDate date]
                                          dateStyle:NSDateFormatterShortStyle
                                          timeStyle:NSDateFormatterMediumStyle];
}

static void LSBGHB(NSDictionary *kv) {
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:[kDiagFile stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES attributes:nil error:nil];
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithContentsOfFile:kDiagFile];
        if (!d) d = [NSMutableDictionary dictionary];
        [d addEntriesFromDictionary:kv];
        [d setObject:kVersion forKey:@"version"];
        [d setObject:LSBGNow() forKey:@"updatedAt"];
        [d writeToFile:kDiagFile atomically:YES];
    } @catch (NSException *e) {}
}

static void LSBGDiagLine(NSString *line) {
    if (!gDebug) return;
    @try {
        NSString *f = [kFolder stringByAppendingPathComponent:@"debug.txt"];
        NSString *cur = [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSString *out = [NSString stringWithFormat:@"%@[%@] %@\n", cur, [NSDate date], line];
        if (out.length > 120000) out = [out substringFromIndex:out.length - 60000];
        [out writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } @catch (NSException *e) {}
}

#pragma mark - 配置读取（真实文件优先，CFPreferences 兜底——rootless 下两个进程视图可能不一致）

static NSDictionary *gPreferenceSnapshot;
static id LSBGPref(NSString *key) { return gPreferenceSnapshot[key]; }
static void LSBGSnapshotPreferences(void) {
    // Runtime and Settings use the SAME domain/current-user/any-host tuple.
    CFPreferencesSynchronize((__bridge CFStringRef)kPrefsID,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
    id values=CFBridgingRelease(CFPreferencesCopyMultiple(NULL,(__bridge CFStringRef)kPrefsID,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
    if (![values isKindOfClass:NSDictionary.class]) values=[NSDictionary dictionaryWithContentsOfFile:kPlistPath];
    gPreferenceSnapshot=[values isKindOfClass:NSDictionary.class] ? [values copy] : @{};
}

static void LSBGLoadLocation(LSBGLocation *loc, NSString *prefix, BOOL defEnabled) {
    id v = LSBGPref([prefix stringByAppendingString:@"Enabled"]);
    loc->enabled = LSBGBoolValue(v,defEnabled);
    v = LSBGPref([prefix stringByAppendingString:@"Sound"]);
    loc->sound = LSBGBoolValue(v,NO);
    v = LSBGPref([prefix stringByAppendingString:@"Path"]);
    loc->path = [v isKindOfClass:[NSString class]] ? v : nil;
}

static NSString *gCfgSig = nil;   // 配置指纹：变了就立即刷新已显示的界面

static void LSBGLoadConfig(BOOL force) {
    @autoreleasepool {
        static NSTimeInterval last = 0;
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (!force && now - last < 0.25) return;
        last = now;

        LSBGSnapshotPreferences();
        LSBGLoadLocation(&gCC, @"control", YES);
        LSBGLoadLocation(&gMsg,  @"msg",  YES);
        LSBGLoadLocation(&gOpt,  @"opt",  YES);
        LSBGLoadLocation(&gClr,  @"clr",  YES);
        LSBGLoadLocation(&gLock, @"lock", YES);
        LSBGLoadLocation(&gHome, @"home", YES);

        // 2.6.0：总开关——默认开。关闭时把五处 enabled 强制为 NO，
        // 让所有下游「gXxx.enabled」判断（挂载/显示/播放/声音会话）一次性全部失效。
        // 用户的各处独立开关原值保留在偏好里，重开总开关即原样恢复。
        id mv = LSBGPref(LSBG_KEY_MASTER_ENABLED);
        gMasterEnabled = LSBGBoolValue(mv,YES);
        if (!gMasterEnabled) {
            gCC.enabled = NO;
            gMsg.enabled  = NO;
            gOpt.enabled  = NO;
            gClr.enabled  = NO;
            gLock.enabled = NO;
            gHome.enabled = NO;
        }

        // 2.6.1：桌面音量滑杆功能已移除——固定满音量，忽略旧滑杆残留值。
        // 声音开关仍有效（gHome.sound 控制静音与否），只是音量不再可调。
        gHomeVolume = 1.0f;
        // 2.1.1：锁屏背景透明度功能已移除——固定 100% 完全显示，
        // 忽略旧滑杆残留值（升级上来可能还是 0.45/0.06），换好素材即正常显示。
        gLockOpacity = 1.0f;
        id v = LSBGPref(@"debug");
        gDebug = LSBGBoolValue(v,NO);

        NSString *sig = [NSString stringWithFormat:@"%d|%d%d%@|%d%d%@|%d%d%@|%d%d%@|%.2f|%d%d%@|%.2f",
                         gMasterEnabled ? 1 : 0,
                         gMsg.enabled, gMsg.sound, gMsg.path ?: @"-",
                         gOpt.enabled, gOpt.sound, gOpt.path ?: @"-",
                         gClr.enabled, gClr.sound, gClr.path ?: @"-",
                         gLock.enabled, gLock.sound, gLock.path ?: @"-", gLockOpacity,
                         gHome.enabled, gHome.sound, gHome.path ?: @"-", gHomeVolume];
        sig=[sig stringByAppendingFormat:@"|control:%d%d%@",gCC.enabled,gCC.sound,gCC.path ?: @"-"];
        if (![sig isEqualToString:gCfgSig]) {
            gCfgSig = [sig copy];
            LSBGHB(@{@"config": sig, @"lastStage": @"config-loaded"});
            LSBGDiagLine([NSString stringWithFormat:@"配置变化 %@", sig]);
        }
    }
}

#pragma mark - 锁屏 / 前台判断（DesktopWallpaper 2.3.6 同款，本机验证过）

static BOOL LSBGIsLocked(void) {
    @try {
        Class cls = objc_getClass("SBLockScreenManager");
        if (!cls) return NO;
        id inst = ((id(*)(Class, SEL))objc_msgSend)(cls, @selector(sharedInstance));
        if (!inst) return NO;
        return ((BOOL(*)(id, SEL))objc_msgSend)(inst, @selector(isUILocked));
    } @catch (NSException *e) { return NO; }
}

static NSInteger LSBGSBAppState(void) {
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        if (!app || ![app respondsToSelector:@selector(applicationState)]) return -1;
        return ((NSInteger(*)(id, SEL))objc_msgSend)(app, @selector(applicationState));
    } @catch (NSException *e) { return -1; }
}

static BOOL LSBGSpringBoardActive(void) {
    NSInteger st = LSBGSBAppState();
    return (st < 0) ? YES : (st == 0);
}

static NSString *LSBGFrontMostBundle(void) {
    @try {
        id app = nil;
        id sbApp = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        SEL a11y = @selector(_accessibilityFrontMostApplication);
        if (sbApp && [sbApp respondsToSelector:a11y])
            app = ((id(*)(id, SEL))objc_msgSend)(sbApp, a11y);
        if (!app) {
            Class cls = objc_getClass("SBApplicationController");
            if (cls) {
                id ctrl = ((id(*)(Class, SEL))objc_msgSend)(cls, @selector(sharedInstance));
                if (ctrl) {
                    if ([ctrl respondsToSelector:a11y])
                        app = ((id(*)(id, SEL))objc_msgSend)(ctrl, a11y);
                    if (!app && [ctrl respondsToSelector:@selector(frontMostApplication)])
                        app = ((id(*)(id, SEL))objc_msgSend)(ctrl, @selector(frontMostApplication));
                    if (!app) @try { app = [ctrl valueForKey:@"_accessibilityFrontMostApplication"]; } @catch (NSException *e) {}
                    if (!app) @try { app = [ctrl valueForKey:@"frontMostApplication"]; } @catch (NSException *e) {}
                }
            }
        }
        if (!app) return nil;
        SEL bsel = @selector(bundleIdentifier);
        if (![app respondsToSelector:bsel]) return nil;
        id bid = ((id(*)(id, SEL))objc_msgSend)(app, bsel);
        return [bid isKindOfClass:[NSString class]] ? bid : nil;
    } @catch (NSException *e) { return nil; }
}

static NSInteger LSBGBKSState(void) {
    @try {
        Class cls = objc_getClass("BKSApplicationStateMonitor");
        if (!cls) return -1;
        id mon = [[cls alloc] init];
        if (!mon || ![mon respondsToSelector:@selector(mostElevatedApplicationStateForPID:)]) return -1;
        pid_t pid = getpid();
        return ((NSInteger(*)(id, SEL, pid_t))objc_msgSend)(mon, @selector(mostElevatedApplicationStateForPID:), pid);
    } @catch (NSException *e) { return -1; }
}

static BOOL LSBGAnySceneActive(void) {
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        if (!app || ![app respondsToSelector:@selector(connectedScenes)]) return YES;
        id scenes = ((id(*)(id, SEL))objc_msgSend)(app, @selector(connectedScenes));
        if (!scenes) return YES;
        if ([scenes respondsToSelector:@selector(count)]) {
            NSInteger n = ((NSInteger(*)(id, SEL))objc_msgSend)(scenes, @selector(count));
            if (n <= 0) return YES;
        }
        if (![scenes conformsToProtocol:@protocol(NSFastEnumeration)]) return YES;
        for (id s in scenes) {
            if (![s respondsToSelector:@selector(activationState)]) continue;
            NSInteger st = ((NSInteger(*)(id, SEL))objc_msgSend)(s, @selector(activationState));
            if (st == 0) return YES;
        }
        return NO;
    } @catch (NSException *e) { return YES; }
}

static BOOL LSBGFrontmostIsDesktop(void) {
    @try {
        Class wsCls = objc_getClass("SBMainWorkspace");
        if (!wsCls) return YES;
        id ws = ((id(*)(Class, SEL))objc_msgSend)(wsCls, @selector(sharedInstance));
        if (!ws) return YES;
        id state = nil;
        SEL sel = @selector(currentLayoutState);
        if ([ws respondsToSelector:sel]) state = ((id(*)(id, SEL))objc_msgSend)(ws, sel);
        if (!state) @try { state = [ws valueForKey:@"currentLayoutState"]; } @catch (NSException *e) {}
        if (!state) @try { state = [ws valueForKey:@"_currentLayoutState"]; } @catch (NSException *e) {}
        if (!state) return YES;
        id elements = nil;
        @try { elements = [state valueForKey:@"elements"]; } @catch (NSException *e) {}
        if (!elements) @try { elements = [state valueForKey:@"_elements"]; } @catch (NSException *e) {}
        if (!elements) @try { elements = [state valueForKey:@"layoutElements"]; } @catch (NSException *e) {}
        if (!elements) return YES;
        if (![elements conformsToProtocol:@protocol(NSFastEnumeration)]) return YES;
        for (id el in elements) {
            @try {
                id ent = [el valueForKey:@"workspaceEntity"];
                NSString *cn = ent ? NSStringFromClass([ent class]) : @"";
                if (![cn isEqualToString:@"SBApplication"]) continue;
                NSString *bid = nil;
                if ([ent respondsToSelector:@selector(bundleIdentifier)])
                    bid = ((id(*)(id, SEL))objc_msgSend)(ent, @selector(bundleIdentifier));
                if ([bid isKindOfClass:[NSString class]] && [bid isEqualToString:@"com.apple.springboard"]) continue;
                return NO;
            } @catch (NSException *e) {}
        }
        return YES;
    } @catch (NSException *e) { return YES; }
}

static BOOL gSBLifecycleInactive = NO;

static BOOL LSBGAppIsFront(void) {
    NSString *bid = LSBGFrontMostBundle();
    if (bid.length > 0 && ![bid isEqualToString:@"com.apple.springboard"]) return YES;
    if (!LSBGFrontmostIsDesktop()) return YES;
    if (gSBLifecycleInactive) return YES;
    if (!LSBGAnySceneActive()) return YES;
    NSInteger bks = LSBGBKSState();
    // ★ 2.0.1 关键修复：原来这里是 `if (bks == 4 || bks == 8) return YES;`，
    //   把「SpringBoard 自己在前台」误判成「有 App 盖住桌面」——桌面背景永远不显示。
    //   symptomsd 实证：SBApplicationStateKey = 8 = ForegroundRunning（最前 App 就是 8），
    //   桌面上 SpringBoard 自己就是最前 → bks 恒等于 8 → visible 恒为 NO。
    //   4 = 后台挂起才真是被 App 盖住（且另有四路信号兜底，这路只当双保险）。
    if (bks == 4) return YES;
    return NO;
}

#pragma mark - 音频会话（Ambient + 混音；出不出声以会话能否真实激活为唯一真相）

static BOOL      gSessionOn       = NO;
static BOOL      gInterrupted     = NO;   // 仅诊断记录，不参与门控（2.3.5 修复的锁死根因）
static NSTimeInterval gSessionRetryAt = 0;

static void LSBGKillAudioSession(void) {
    if (!gSessionOn) return;
    gSessionOn = NO;
    gSessionRetryAt = 0;
    @try { [[AVAudioSession sharedInstance] setActive:NO error:nil]; } @catch (NSException *e) {}
}

static void LSBGRestoreAudioSession(void) {
    if (gSessionOn) return;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    if (now < gSessionRetryAt) return;
    gSessionRetryAt = now + 1.0;
    @try {
        NSError *e1 = nil, *e2 = nil;
        AVAudioSession *s = [AVAudioSession sharedInstance];
        [s setCategory:AVAudioSessionCategoryAmbient withOptions:AVAudioSessionCategoryOptionMixWithOthers error:&e1];
        [s setActive:YES error:&e2];
        gSessionOn = (e2 == nil);
        if (e2 == nil) gInterrupted = NO;
        if (e2) LSBGHB(@{@"lastError": [e2 localizedDescription] ?: @"session-active-failed",
                         @"lastStage": @"session-restore-failed"});
    } @catch (NSException *e) { gSessionOn = NO; }
}

#pragma mark - 素材加载（视频 / GIF / 静态图）

static UIImage *LSBGGIFImage(NSString *path) {
    @try {
        NSURL *url = [NSURL fileURLWithPath:path];
        CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
        if (!src) return nil;
        size_t n = CGImageSourceGetCount(src);
        if (n == 0) { CFRelease(src); return nil; }
        if (n == 1) {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(src, 0, NULL);
            CFRelease(src);
            return cg ? [UIImage imageWithCGImage:cg] : nil;
        }
        NSMutableArray<UIImage *> *frames = [NSMutableArray array];
        NSTimeInterval total = 0;
        for (size_t i = 0; i < n; i++) {
            CGImageRef cg = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (!cg) continue;
            [frames addObject:[UIImage imageWithCGImage:cg]];
            CFRelease(cg);
            NSTimeInterval d = 0.1;
            CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(src, i, NULL);
            if (props) {
                CFDictionaryRef gifDict = (CFDictionaryRef)CFDictionaryGetValue(props, kCGImagePropertyGIFDictionary);
                if (gifDict) {
                    CFNumberRef num = (CFNumberRef)CFDictionaryGetValue(gifDict, kCGImagePropertyGIFDelayTime);
                    if (num) {
                        double dd = 0;
                        if (CFNumberGetValue(num, kCFNumberDoubleType, &dd) && dd > 0.011) d = dd;
                    }
                }
                CFRelease(props);
            }
            total += d;
        }
        CFRelease(src);
        if (!frames.count) return nil;
        return [UIImage animatedImageWithImages:frames duration:total];
    } @catch (NSException *e) { return nil; }
}

// 视频背景视图：AVPlayerLayer + 循环 + 声音/音量可控 + 可见性播放控制
@interface LSBGVideoView : UIView
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) id loopObserver;
@property (nonatomic, assign) BOOL  soundOn;
@property (nonatomic, assign) float volume;
@property (nonatomic, assign) BOOL wantsActive;
- (void)invalidateMedia;
- (void)installLoopForPlayer:(AVPlayer *)player;
- (void)loadMedia:(NSString *)path sound:(BOOL)sound volume:(float)volume;
- (void)updateSound:(BOOL)sound volume:(float)volume;
- (void)setActive:(BOOL)active;
@end

@implementation LSBGVideoView
+ (Class)layerClass { return [AVPlayerLayer class]; }
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        if ([self.layer isKindOfClass:AVPlayerLayer.class]) {
            ((AVPlayerLayer *)self.layer).videoGravity = AVLayerVideoGravityResizeAspectFill;
        }
        self.opaque = YES; self.userInteractionEnabled = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        if (!gVideoViews) gVideoViews = [NSHashTable weakObjectsHashTable];
        [gVideoViews addObject:self];
    }
    return self;
}
- (void)invalidateMedia {
    self.wantsActive = NO;
    [self.player pause];
    if (self.loopObserver) [[NSNotificationCenter defaultCenter] removeObserver:self.loopObserver];
    self.loopObserver = nil;
    if ([self.layer isKindOfClass:AVPlayerLayer.class]) ((AVPlayerLayer *)self.layer).player = nil;
    [self.player replaceCurrentItemWithPlayerItem:nil];
    self.player = nil;
}
- (void)installLoopForPlayer:(AVPlayer *)p {
    __weak __typeof(self) weakSelf = self;
    self.loopObserver = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:p.currentItem queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        LSBGVideoView *s = weakSelf;
        AVPlayer *current = s.player;
        if (!s || !current || note.object != current.currentItem) return;
        [current seekToTime:kCMTimeZero completionHandler:^(BOOL finished) {
            dispatch_async(dispatch_get_main_queue(), ^{
                LSBGVideoView *live = weakSelf;
                if (finished && live.player == current && note.object == current.currentItem && live.wantsActive && !gScreenBlanked && LSBGViewVisible(live)) [current play];
            });
        }];
    }];
}
- (void)loadMedia:(NSString *)path sound:(BOOL)sound volume:(float)volume {
    [self invalidateMedia];
    if (!path.length) return;
    AVPlayer *p = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    self.player = p;
    p.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    ((AVPlayerLayer *)self.layer).player = p;
    [self updateSound:sound volume:volume];
    [self installLoopForPlayer:p];
    // Loading/prewarming never implies visibility or permission to play.
}
- (void)updateSound:(BOOL)sound volume:(float)volume {
    self.soundOn = sound;
    self.volume = isfinite(volume) ? MIN(1.0f, MAX(0.0f, volume)) : 0;
    self.player.volume = self.volume;
    self.player.muted = !(sound && self.wantsActive && gSessionOn && !gInterrupted && !gScreenBlanked);
}
- (void)setActive:(BOOL)active {
    self.wantsActive = active && !gScreenBlanked && LSBGViewVisible(self);
    [self updateSound:self.soundOn volume:self.volume];
    if (self.wantsActive) { if (self.player.rate == 0) [self.player play]; }
    else [self.player pause];
}
- (void)dealloc {
    [self.player pause];
    if (self.loopObserver) [[NSNotificationCenter defaultCenter] removeObserver:self.loopObserver];
}
@end


// ===== 2.1.5：锁屏专用「帧渲染」视频视图 =====
// 根因：AVPlayerLayer 是硬件视频合成层，画面脱离普通 layer 树的 z-order，
// 无论 zPosition 设多少都浮在最上面 → 100% 不透明时盖住 iOS18 时间（2.1.2~2.1.4 三次失败实证）。
// 方案：AVPlayer 只负责解码+声音，用 AVPlayerItemVideoOutput 逐帧取出 CVPixelBuffer，
// 绘制到「普通 CALayer」的 contents。普通 layer 的 zPosition 完全生效 → 沉到时间 hosted layer 之下。
// 仅锁屏背景用本类；桌面/通知背景仍用 LSBGVideoView（AVPlayerLayer），行为不变。
@protocol LSBGFrameTarget <NSObject>
- (void)drawFrame:(CADisplayLink *)link;
@end
@interface LSBGFrameProxy : NSObject
@property (nonatomic, weak) id<LSBGFrameTarget> target;
- (void)drawFrame:(CADisplayLink *)link;
@end
@implementation LSBGFrameProxy
- (void)drawFrame:(CADisplayLink *)link { [self.target drawFrame:link]; }
@end
@interface LSBGLockFrameVideoView : LSBGVideoView <LSBGFrameTarget>
@property (nonatomic, strong) AVPlayerItemVideoOutput *videoOutput;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, strong) LSBGFrameProxy *frameProxy;
@property (nonatomic, strong) CIContext *ciContext;
@end
@implementation LSBGLockFrameVideoView
+ (Class)layerClass { return CALayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.contentsGravity = kCAGravityResizeAspectFill;
        self.layer.masksToBounds = YES;
        _ciContext = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer:@NO}];
    }
    return self;
}
- (void)invalidateMedia {
    [self stopDisplay];
    if (self.videoOutput && self.player.currentItem) [self.player.currentItem removeOutput:self.videoOutput];
    self.videoOutput = nil;
    self.layer.contents = nil;
    [super invalidateMedia];
}
- (void)loadMedia:(NSString *)path sound:(BOOL)sound volume:(float)volume {
    [self invalidateMedia];
    if (!path.length) return;
    AVPlayerItemVideoOutput *out = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{(__bridge id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA)}];
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
    [item addOutput:out]; self.videoOutput = out;
    AVPlayer *p = [AVPlayer playerWithPlayerItem:item];
    self.player = p; p.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    [self updateSound:sound volume:volume];
    [self installLoopForPlayer:p];
}
- (void)startDisplay {
    if (self.displayLink) return;
    LSBGFrameProxy *proxy = [LSBGFrameProxy new]; proxy.target = self;
    self.frameProxy = proxy;
    self.displayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(drawFrame:)];
    self.displayLink.preferredFramesPerSecond = 30;
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stopDisplay {
    [self.displayLink invalidate]; self.displayLink = nil; self.frameProxy = nil;
}
- (void)drawFrame:(CADisplayLink *)link {
    if (!self.wantsActive || !self.player || !self.videoOutput) return;
    CMTime t = [self.videoOutput itemTimeForHostTime:CACurrentMediaTime()];
    if (![self.videoOutput hasNewPixelBufferForItemTime:t]) return;
    CVPixelBufferRef px = [self.videoOutput copyPixelBufferForItemTime:t itemTimeForDisplay:NULL];
    if (!px) return;
    @autoreleasepool {
        CIImage *ci = [CIImage imageWithCVPixelBuffer:px];
        CGRect r = ci.extent;
        if (LSBGRectOK(r) && r.size.width <= 4096 && r.size.height <= 4096) {
            CGImageRef cg = [self.ciContext createCGImage:ci fromRect:r];
            if (cg) { self.layer.contents = (__bridge id)cg; CGImageRelease(cg); }
        }
    }
    CVPixelBufferRelease(px);
}
- (void)setActive:(BOOL)active {
    [super setActive:active];
    if (self.wantsActive) [self startDisplay]; else [self stopDisplay];
}
- (void)dealloc { [self.displayLink invalidate]; }
@end


// dim: 黑色遮罩浓度（卡片/按钮用，保证文字看得清；锁屏/桌面传 0）
static UIView *LSBGMakeBackground(NSString *path, BOOL sound, float volume, CGFloat dim) {
    if (!path.length) return nil;
    UIView *bg = nil;
    if (LSBGIsVideoPath(path)) {
        LSBGVideoView *v = [[LSBGVideoView alloc] initWithFrame:CGRectZero];
        [v loadMedia:path sound:sound volume:volume];
        bg = v;
    } else {
        UIImage *img = nil;
        if ([path.pathExtension.lowercaseString isEqualToString:@"gif"]) img = LSBGGIFImage(path);
        else img = [UIImage imageWithContentsOfFile:path];
        if (!img) return nil;
        bg = [[UIImageView alloc] initWithImage:img];
    }
    bg.contentMode = UIViewContentModeScaleAspectFill;
    bg.clipsToBounds = YES;
    bg.backgroundColor = [UIColor blackColor];
    bg.userInteractionEnabled = NO;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (dim > 0.001f) {
        UIView *dimv = [[UIView alloc] initWithFrame:bg.bounds];
        dimv.backgroundColor = [UIColor colorWithWhite:0 alpha:dim];
        dimv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        dimv.userInteractionEnabled = NO;
        [bg addSubview:dimv];
    }
    return bg;
}

// 2.1.5：锁屏背景专用构造——视频走「帧渲染类」（普通 CALayer，z 可控，能被时间盖住），
// 图片仍用 UIImageView（本来就是普通 layer，z 可控）。桌面/通知背景继续用 LSBGMakeBackground。
#pragma mark - 2.2.0 自绘锁屏时钟
// 系统锁屏时间是 CALayerHost（独立合成层），本地 z/顺序/mask 都无法让它叠在素材之上
// （2.1.2~2.1.7 六版已证）。故素材完整铺满，自绘一个仿系统样式的镂空描边时间。
static NSString *LSBGCNDay(NSInteger d) {
    if (d < 1 || d > 30) return @"";
    static NSArray *dg = nil;
    if (!dg) dg = @[@"零",@"一",@"二",@"三",@"四",@"五",@"六",@"七",@"八",@"九"];
    if (d == 10) return @"初十";
    if (d == 20) return @"二十";
    if (d == 30) return @"三十";
    if (d < 10) return [@"初" stringByAppendingString:dg[(NSUInteger)d]];
    if (d < 20) return [@"十" stringByAppendingString:dg[(NSUInteger)(d % 10)]];
    return [@"廿" stringByAppendingString:dg[(NSUInteger)(d % 10)]];
}

@interface LSBGClockView : UIView
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) NSTimer *tickTimer;
@end

@implementation LSBGClockView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _dateLabel.textAlignment = NSTextAlignmentCenter;
        _dateLabel.textColor = [UIColor whiteColor];
        _dateLabel.numberOfLines = 1;
        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.textAlignment = NSTextAlignmentCenter;
        _timeLabel.numberOfLines = 1;
        [self addSubview:_dateLabel];
        [self addSubview:_timeLabel];
        [self refresh];
        _tickTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
                                                    selector:@selector(refresh) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_tickTimer forMode:NSRunLoopCommonModes];
    }
    return self;
}
- (void)dealloc {
    [_tickTimer invalidate];
    _tickTimer = nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    if (W <= 0 || H <= 0) return;
    CGFloat dateSize = MAX(13.0, H * 0.019);
    CGFloat dateY = H * 0.085;
    CGFloat timeY = H * 0.112;
    _dateLabel.frame = CGRectMake(0, dateY, W, dateSize * 1.6);
    _dateLabel.font = [UIFont systemFontOfSize:dateSize weight:UIFontWeightSemibold];
    _timeLabel.frame = CGRectMake(0, timeY, W, H * 0.135);
    [self refresh];
}
- (void)refresh {
    NSDate *now = [NSDate date];
    NSLocale *zh = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    NSDateFormatter *tf = [[NSDateFormatter alloc] init];
    tf.locale = zh;
    tf.dateFormat = @"HH:mm";
    NSString *timeStr = [tf stringFromDate:now] ?: @"00:00";

    NSDateFormatter *gf = [[NSDateFormatter alloc] init];
    gf.locale = zh;
    gf.dateFormat = @"M月d日EEE";
    NSString *solar = [gf stringFromDate:now] ?: @"";

    NSString *lunar = @"";
    @try {
        NSCalendar *chCal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierChinese];
        NSDateComponents *c = [chCal components:NSCalendarUnitDay fromDate:now];
        NSDateFormatter *cf = [[NSDateFormatter alloc] init];
        cf.calendar = chCal;
        cf.locale = zh;
        cf.dateFormat = @"GGGG年MMMM";
        lunar = [NSString stringWithFormat:@"%@%@", [cf stringFromDate:now] ?: @"", LSBGCNDay(c.day)];
    } @catch (NSException *e) { lunar = @""; }
    _dateLabel.text = lunar.length ? [NSString stringWithFormat:@"%@ · %@", solar, lunar] : solar;

    CGFloat H = self.bounds.size.height;
    CGFloat size = MAX(60.0, H * 0.115);
    UIFont *f = [UIFont systemFontOfSize:size weight:UIFontWeightBold];
    // 镂空描边：白色描边 + 透明填充，数字内部透出素材（system 锁屏同款）
    NSDictionary *attrs = @{NSFontAttributeName: f,
                            NSStrokeColorAttributeName: [UIColor whiteColor],
                            NSStrokeWidthAttributeName: @(5.0),
                            NSForegroundColorAttributeName: [UIColor clearColor],
                            NSKernAttributeName: @(1.0)};
    _timeLabel.attributedText = [[NSAttributedString alloc] initWithString:timeStr attributes:attrs];
}
@end

static UIView *LSBGMakeLockBackground(NSString *path, BOOL sound, float volume) {
    if (!path.length) return nil;
    UIView *bg = nil;
    if (LSBGIsVideoPath(path)) {
        LSBGLockFrameVideoView *v = [[LSBGLockFrameVideoView alloc] initWithFrame:CGRectZero];
        [v loadMedia:path sound:sound volume:volume];
        bg = v;
        LSBGDiagLine(@"锁屏视频=帧渲染模式(普通CALayer)");
    } else {
        UIImage *img = nil;
        if ([path.pathExtension.lowercaseString isEqualToString:@"gif"]) img = LSBGGIFImage(path);
        else img = [UIImage imageWithContentsOfFile:path];
        if (!img) return nil;
        bg = [[UIImageView alloc] initWithImage:img];
    }
    bg.contentMode = UIViewContentModeScaleAspectFill;
    bg.clipsToBounds = YES;
    bg.backgroundColor = [UIColor blackColor];
    bg.userInteractionEnabled = NO;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // 2.3.0：不再自绘时间——素材作为系统壁纸，原生镂空时间自然透出素材
    return bg;
}

#pragma mark - 运行时安全挂钩（2.0.2 重写：影子钩，未自声明方法的类也能装）
// 旧版 1.0.8（Logos/MSHookMessageEx）实证可钩：PLPlatterView /
// NCNotificationListCell / PLPlatterActionButtonsView 的 layoutSubviews
// ——其中 NCNotificationListCell 并不自己声明 layoutSubviews，是靠
// MSHookMessageEx 挂到继承方法上的。运行时等价做法（影子钩）：
//   ① orig 先取（类自己没有就取父类的 IMP）
//   ② class_addMethod 把我们的 IMP 加进「类自己」——之后调用进我们的 IMP，
//      我们手动转调 orig；类自己已声明过就换实现。
// 这样既不会像 Logos 那样对不存在的类传 NULL，也不会漏钩继承方法。

typedef struct { Class cls; SEL sel; IMP orig; } LSBGHookEntry;
static LSBGHookEntry gHooks[64];
static int gHookCount = 0;

// 卡片/内容类（iOS 16 实测 + 旧版兜底）
static Class gCellClasses[10];
static int   gCellClassCount = 0;
static Class gPlatterClass       = NULL;   // PLPlatterView（旧版核心：卡片内容在这）
static Class gPlatterBtnViewClass = NULL;  // PLPlatterActionButtonsView
// 动作按钮类（选项/清除）
static Class gOptBtnClass  = NULL;   // NCNotificationListCellActionButton
static Class gClrBtnClass  = NULL;   // NCNotificationListClearButton
// 锁屏宿主
static Class gCSVCClass    = NULL;   // CSCoverSheetViewController（出现/消失钩子）
static Class gPosterClass  = NULL;   // PBUIPosterFloatingView（iOS 18 锁屏海报壁纸层，2.1.1 即时挂载）

static BOOL LSBGMountInCover(BOOL verbose);

static void LSBGRegisterCellClass(Class c) {
    if (!c || gCellClassCount >= 10) return;
    for (int i = 0; i < gCellClassCount; i++) if (gCellClasses[i] == c) return;
    gCellClasses[gCellClassCount++] = c;
}

static LSBGHookEntry *LSBGHookFind(Class cls, SEL sel) {
    for (int i = 0; i < gHookCount; i++)
        if (gHooks[i].cls == cls && gHooks[i].sel == sel) return &gHooks[i];
    return NULL;
}

// 动作按钮类是否真的挂钩成功（供诊断与窗口兜底判断）
static BOOL gBtnHooked = NO;

// 影子钩：任何存在该方法的类都能装（含从父类继承来的），等价 MSHookMessageEx
static Method LSBGOwnMethod(Class cls, SEL sel) {
    unsigned count=0; Method result=NULL;
    Method *methods = class_copyMethodList(cls, &count);
    for (unsigned i=0;i<count;i++) if (method_getName(methods[i]) == sel) { result=methods[i]; break; }
    free(methods); return result;
}
// Each wrapper closes over THAT CLASS's saved IMP. Dynamic receiver lookup is
// invalid here: a superclass call still has the most-derived receiver class.
static void LSBGArmMethod(Class cls, SEL sel, IMP newImp, const char *types) {
    if (!cls || !newImp || LSBGHookFind(cls,sel) || gHookCount >= 64) return;
    Method method = class_getInstanceMethod(cls,sel);
    if (!method) return;
    BOOL flag = strchr(types,'B') != NULL;
    char *ret = method_copyReturnType(method);
    BOOL valid = *LSBGType(ret) == 'v' && method_getNumberOfArguments(method) == (flag ? 3u : 2u);
    free(ret);
    char argType=0;
    if (valid && flag) { char *arg = method_copyArgumentType(method,2); argType=*LSBGType(arg); free(arg); valid=argType=='B'||argType=='c'; }
    if (!valid) return;
    IMP orig = method_getImplementation(method);
    IMP wrapper = NULL;
    if (!flag) wrapper = imp_implementationWithBlock(^(__unsafe_unretained id object) {
        ((void(*)(id,SEL))orig)(object,sel);
        ((void(*)(id,SEL))newImp)(object,sel);
    });
    else if (argType=='B') wrapper = imp_implementationWithBlock(^(__unsafe_unretained id object, bool animated) {
        ((void(*)(id,SEL,bool))orig)(object,sel,animated);
        ((void(*)(id,SEL,BOOL))newImp)(object,sel,(BOOL)animated);
    });
    else wrapper = imp_implementationWithBlock(^(__unsafe_unretained id object, signed char animated) {
        ((void(*)(id,SEL,signed char))orig)(object,sel,animated);
        ((void(*)(id,SEL,BOOL))newImp)(object,sel,(BOOL)animated);
    });
    if (!wrapper) return;
    BOOL installed = class_addMethod(cls,sel,wrapper,method_getTypeEncoding(method));
    if (!installed) {
        Method own = LSBGOwnMethod(cls,sel);
        if (own) { method_setImplementation(own,wrapper); installed=YES; }
    }
    if (!installed) { imp_removeBlock(wrapper); return; } // Never overwrite an inherited Method on add failure.
    gHooks[gHookCount++] = (LSBGHookEntry){cls,sel,orig};
    if (sel == @selector(layoutSubviews) && (cls == gOptBtnClass || cls == gClrBtnClass)) gBtnHooked=YES;
}


static void LSBGApplyCard(UIView *target);
static void LSBGApplyActionButton(UIView *btn, BOOL isClear);
static void LSBGApplyCellActions(UIView *root);
static void LSBGApplyLock(BOOL locked);
// 2.1.1：锁屏背景视图状态前移定义（原在模块④，因海报层即时挂载 hook 需提前引用）
static UIView *gLockView          = nil;
static BOOL   gLockPosterMounted  = NO;
static BOOL   gLockWallMounted    = NO;   // 2.3.0：素材是否挂在系统壁纸窗口
static BOOL   gLockCoverMounted   = NO;   // 2.5.0：素材是否挂在 iOS16 锁屏封面 CSCoverSheetView
static Class  gCoverClass         = NULL; // CSCoverSheetView（iOS16 锁屏封面主视图，时间/通知都在这）
// gScreenBlanked is declared with the shared scene state above.
//   // 2.5.2：屏幕真熄灭→停播（背光查询判定；默认 NO，绝不误停素材）
static BOOL   gLockActive         = NO;   // 2.5.4：封面生命周期驱动的「锁屏进行中」边沿信号（上锁最早/解锁最早）
static BOOL LSBGScreenIsOn(void);          // 前置声明：心跳在定义之前调用
static void LSBGScreenDidBlank(BOOL blanked);

// 2.5.4：综合锁屏态。iOS16 上 isUILocked 解锁时早翻转、上锁时晚翻转（晚一整个下滑动画）。
// 单靠它：上锁显示慢、解锁声音残留，二选一。改用封面 viewWillAppear/Disappear 驱动的
// gLockActive 补上「上锁的最早信号」：下拉一开始 viewWillAppear 就把 gLockActive 置 YES，
// 素材立刻挂载+播放；上滑一开始 viewWillDisappear 置 NO 立即停播摘除。
// 两者取或：既拿到上锁早信号，又保留 isUILocked 兜底（防止生命周期钩子偶发漏触发）。
static BOOL LSBGLockState(BOOL uiLocked) {
    return gLockActive || uiLocked;
}

// layoutSubviews 分派（旧版 1.0.8 实证的五个类）
static void lsbg_layoutSubviews(id self, SEL _cmd) {
    @try {
        if (gPlatterClass && [(id)self isKindOfClass:gPlatterClass]) { LSBGApplyCard((UIView *)self); return; }
        if (gPlatterBtnViewClass && [(id)self isKindOfClass:gPlatterBtnViewClass]) { LSBGApplyCellActions((UIView *)self); return; }
        for (int i = 0; i < gCellClassCount; i++)
            if (gCellClasses[i] && [(id)self isKindOfClass:gCellClasses[i]]) { LSBGApplyCard((UIView *)self); LSBGApplyCellActions((UIView *)self); return; }
        if (gOptBtnClass && [(id)self isKindOfClass:gOptBtnClass]) { LSBGApplyActionButton((UIView *)self, NO); return; }
        if (gClrBtnClass && [(id)self isKindOfClass:gClrBtnClass]) { LSBGApplyActionButton((UIView *)self, YES); return; }
        // 2.5.1：封面布局时机——治「下滑锁屏慢半拍」。
        // 2.5.0 只在「已挂载」时重排，首次挂载（时间分支刚进树）要等 0.3s 心跳才挂上。
        // 现在封面首次布局、时间分支一就绪就立即挂载；LSBGApplyLock 幂等，重复布局安全。
        Class csCls = gCoverClass ?: objc_getClass("CSCoverSheetView");
        if (csCls && [(id)self isKindOfClass:csCls]) {
            if (!gLock.enabled) return;
            // 2.5.4：用综合锁屏态（gLockActive 边沿 || isUILocked）。
            // 上锁时 gLockActive 由 viewWillAppear 最早置 YES → 首次布局立即挂载，治「显示慢」；
            // 解锁时 gLockActive 由 viewWillDisappear 最早置 NO 且 isUILocked 也早 NO → 不挂不播，治声音残留。
            if (!LSBGLockState(LSBGIsLocked())) {
                if (gLockCoverMounted && gLockView.superview) {
                    if ([gLockView isKindOfClass:[LSBGVideoView class]])
                        [(LSBGVideoView *)gLockView setActive:NO];
                    [gLockView removeFromSuperview];
                    gLockCoverMounted = NO;
                }
                return;
            }
            UIView *cover = (UIView *)self;
            if (!cover.window || cover.window.hidden) return;   // 封面不在前台窗口就不挂
            if (gLockCoverMounted && gLockView.superview == cover) {
                LSBGMountInCover(NO);   // 已挂：重排 frame + 强制时间分支在素材之上
            } else if (!gScreenBlanked) {
                LSBGApplyLock(YES);     // 未挂：首次布局即挂，不等心跳
            }
            return;
        }
    } @catch (NSException *e) {}
}

// 封面出现 → 立即挂锁屏背景（不等 0.3s 轮询）
static void lsbg_viewWillAppear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (gCSVCClass && [(id)self isKindOfClass:gCSVCClass]) {
            // 2.5.4：上锁最早信号——下拉一开始封面就 appear，立刻置 active 并挂载播放，
            // 不等 isUILocked 翻转（那要等下滑动画快结束，就是「显示慢半拍」的根因）。
            gLockActive = YES;
            LSBGApplyLock(YES);
        }
    } @catch (NSException *e) {}
}

// 封面消失（解锁/进 App）→ 立即摘除锁屏背景。2.0.2 修「收回慢」的关键：
// 旧版只有 viewWillAppear/viewDidLayoutSubviews 钩子 + 通知驱动的 0.4/1.2/3s
// 延迟 rescan，离开锁屏后素材要慢半拍才收回；这里即时摘。
static void lsbg_viewWillDisappear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (gCSVCClass && [(id)self isKindOfClass:gCSVCClass]) {
            // 2.5.4：解锁最早信号——上滑一开始封面就 disappear，立刻停播摘除。
            gLockActive = NO;
            LSBGApplyLock(NO);
        }
    } @catch (NSException *e) {}
}

// 2.1.1：iOS 18 海报层一出现就即时挂素材——解决「滑动锁屏素材慢一步」。
// PBUIPosterFloatingView 是懒创建的，viewWillAppear 时可能还没有它；
// 钩它的 layoutSubviews，海报层首次布局、尺寸变化、缩放上滑都立刻重挂/重排。
static Class gCCVCClass, gHomeVCClass;
static __weak UIViewController *gCCController, *gHomeController;
static BOOL gCCPresented, gHomePresented;
static void LSBGApplyControl(void);
static BOOL LSBGHomeEvidenceVisible(void);
static void lsbg_sceneAppear(id object, SEL cmd, BOOL animated);
static void lsbg_sceneDisappear(id object, SEL cmd, BOOL animated);
static void lsbg_sceneLayout(id object, SEL cmd);
static void LSBGArmAll(void) {
    // 卡片类（存在才挂钩；iOS 16 实测 NCNotificationListCell，其余为旧版兜底）
    { // Retry EACH known class on every arm pass; classes load independently.
        LSBGRegisterCellClass(objc_getClass("NCNotificationShortLookView"));
        LSBGRegisterCellClass(objc_getClass("NCNotificationSeamlessContentView"));
        LSBGRegisterCellClass(objc_getClass("NCNotificationLongLookView"));
        LSBGRegisterCellClass(objc_getClass("NCNotificationListCell"));
        LSBGRegisterCellClass(objc_getClass("SBUIBulletinCell"));
        LSBGRegisterCellClass(objc_getClass("SBUICompactBaseView"));
        LSBGRegisterCellClass(objc_getClass("SBUIFullBaseView"));
        LSBGRegisterCellClass(objc_getClass("SBUIBannerBaseView"));
    }
    if (!gPlatterClass)        gPlatterClass        = objc_getClass("PLPlatterView");
    if (!gPlatterBtnViewClass) gPlatterBtnViewClass = objc_getClass("PLPlatterActionButtonsView");
    if (!gOptBtnClass) gOptBtnClass = objc_getClass("NCNotificationListCellActionButton");
    if (!gClrBtnClass) gClrBtnClass = objc_getClass("NCNotificationListClearButton");
    if (!gCSVCClass)   gCSVCClass   = objc_getClass("CSCoverSheetViewController");
    if (!gPosterClass) gPosterClass = objc_getClass("PBUIPosterFloatingView");
    if (!gCoverClass)  gCoverClass  = objc_getClass("CSCoverSheetView");

    if (!gCCVCClass) gCCVCClass=objc_getClass("CCUIModularControlCenterOverlayViewController");
    if (!gHomeVCClass) gHomeVCClass=objc_getClass("SBHomeScreenViewController");
    Class scenes[]={gCCVCClass,gHomeVCClass};
    for (int i=0;i<2;i++) if (scenes[i]) {
        LSBGArmMethod(scenes[i],@selector(viewWillAppear:),(IMP)lsbg_sceneAppear,"v@:B");
        LSBGArmMethod(scenes[i],@selector(viewDidAppear:),(IMP)lsbg_sceneAppear,"v@:B");
        LSBGArmMethod(scenes[i],@selector(viewWillDisappear:),(IMP)lsbg_sceneDisappear,"v@:B");
        LSBGArmMethod(scenes[i],@selector(viewDidDisappear:),(IMP)lsbg_sceneDisappear,"v@:B");
        LSBGArmMethod(scenes[i],@selector(viewDidLayoutSubviews),(IMP)lsbg_sceneLayout,"v@:");
    }
    // Existing CoverSheet callbacks remain typed and per-class bound.
    if (gCoverClass)
        LSBGArmMethod(gCoverClass, @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    // 旧版实证的五个 layoutSubviews 钩子
    for (int i = 0; i < gCellClassCount; i++)
        LSBGArmMethod(gCellClasses[i], @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    if (gPlatterClass)        LSBGArmMethod(gPlatterClass, @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    if (gPlatterBtnViewClass) LSBGArmMethod(gPlatterBtnViewClass, @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    if (gOptBtnClass)         LSBGArmMethod(gOptBtnClass, @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    if (gClrBtnClass)         LSBGArmMethod(gClrBtnClass, @selector(layoutSubviews), (IMP)lsbg_layoutSubviews, "v@:");
    // 2.0.6：不再钩 CSCoverSheetView/layoutSubviews（锁屏背景独立窗口，无需封面对齐）
    // 2.0.2：封面出现/消失（离开锁屏即时收回）
    if (gCSVCClass) {
        LSBGArmMethod(gCSVCClass, @selector(viewWillAppear:),    (IMP)lsbg_viewWillAppear,    "v@:B");
        LSBGArmMethod(gCSVCClass, @selector(viewWillDisappear:), (IMP)lsbg_viewWillDisappear, "v@:B");
    }
}

#pragma mark - 模块①②③：通知三件套（2.0.2 按旧版 1.0.8 实证设计重写）
// 旧版实证要点：
//  - 卡片目标 = DFS 找 NCNotificationShortLookView / NCNotificationSeamlessContentView /
//    NCNotificationLongLookView（找不到才退回 PLPlatterView/cell 本身兜底）
//  - 背景插在「系统材质视图」正上方——iOS 16 是 MTMaterialView，类名含
//    Material/VisualEffect/Blur（2.0.x 只认 UIVisualEffectView 正是三件套
//    不显示的根因之一）；兜底路径才 atIndex:0
//  - 动态遮罩：系统材质 hidden+alpha0，目标 layer 圆角取系统材质最大值
//    + continuous 曲线 + masksToBounds——圆角不跳变、不露馅
//  - 选项/清除按钮：标题含「选项/option」走 opt，「清除/删除/clear/delete」
//    走 clr；圆角 13；无标题的列表清除按钮按 clr

static const void *kCardBGKey = (const void *)"lsbg.card.bg";
static const void *kBtnBGKey  = (const void *)"lsbg.btn.bg";

static NSHashTable *gCells = nil;   // 弱引用活着的卡片，配置变化时统一刷新

static void LSBGWalkSubviews(UIView *v, void (^block)(UIView *));

// iOS 16 的系统材质是 MTMaterialView（不是 UIVisualEffectView）——按类名子串匹配
static BOOL LSBGIsSystemMaterial(UIView *v) {
    if (!v) return NO;
    NSString *n = NSStringFromClass(v.class);
    return [n containsString:@"Material"] || [n containsString:@"VisualEffect"] || [n containsString:@"Blur"];
}

// DFS 找通知内容视图（限深 30，防异常层级爆栈）
static UIView *LSBGFindContentView(UIView *root, NSInteger depth) {
    if (!root || depth > 30) return nil;
    NSString *n = NSStringFromClass(root.class);
    if ([n isEqualToString:@"NCNotificationShortLookView"] ||
        [n isEqualToString:@"NCNotificationSeamlessContentView"] ||
        [n isEqualToString:@"NCNotificationLongLookView"]) return root;
    for (UIView *s in root.subviews) {
        UIView *r = LSBGFindContentView(s, depth + 1);
        if (r) return r;
    }
    return nil;
}

static const void *kBGPathKey = (const void *)"lsbg.bg.path";   // 记实例当前素材路径

// 统一背景应用（三件套共用；2.0.9 复刻三件套 deb 模式并修两处实证 bug）
//  修复 A「看不到字」：插入位置默认 atIndex:0 垫最底，找到系统材质才插其上方。
//    2.0.2 重写时默认值误写为最上层（subviews.count），iOS 16 的内容视图里
//    没有 MTMaterialView 子视图时背景直接盖住标题正文
//  修复 B「素材卡住」：实例只认「素材路径」不认宿主——路径没变就跨 target
//    重挂而不销毁重建（AVPlayer 不冷启动）；已在宿主上则只刷 frame，
//    绝不摘插（insertSubview: 对已挂载视图 = 摘下重插 = 渲染链路重建）
static const void *kBGRecordKey = &kBGRecordKey;
@interface LSBGSurfaceRecord : NSObject
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) UIView *surface;
@property (nonatomic, assign) LSBGLocation *location;
@property (nonatomic, assign) const void *key;
@end
@implementation LSBGSurfaceRecord
@end
static NSHashTable<LSBGSurfaceRecord *> *gBackgroundRecords;
static void LSBGRetireView(UIView *view) {
    if ([view isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)view invalidateMedia];
    [view removeFromSuperview];
}
static void LSBGClearBackground(UIView *target, const void *key) {
    UIView *old = objc_getAssociatedObject(target,key);
    LSBGRetireView(old);
    objc_setAssociatedObject(target,key,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LSBGRefreshBackgroundActivity(void) {
    for (LSBGSurfaceRecord *r in gBackgroundRecords.allObjects) {
        UIView *surface=r.surface, *host=r.host;
        NSString *wanted = r.location->enabled ? LSBGLocationPath(r.location) : nil;
        NSString *loaded = objc_getAssociatedObject(surface,kBGPathKey);
        if (!surface || !host || !wanted || ![loaded isEqualToString:wanted]) {
            if (surface && objc_getAssociatedObject(host,r.key)==surface) LSBGClearBackground(host,r.key);
            else LSBGRetireView(surface);
            continue;
        }
        if ([surface isKindOfClass:LSBGVideoView.class]) {
            LSBGVideoView *video=(LSBGVideoView *)surface;
            [video updateSound:r.location->sound volume:1];
            [video setActive:!gScreenBlanked && LSBGViewVisible(surface)];
        }
    }
}
static void LSBGApplyBg(UIView *target, NSString *path, LSBGLocation *loc,
                        const void *key, CGFloat radius, BOOL isCell, CGFloat dim) {
    if (!target) return;
    UIView *mv = objc_getAssociatedObject(target,key);
    if (!path || !loc || !loc->enabled) { LSBGClearBackground(target,key); return; }
    if (!LSBGViewVisible(target) || !LSBGRectOK(target.bounds)) {
        if ([mv isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)mv setActive:NO];
        return;
    }
    UIView *material = LSBGViewGetter(target,@"backgroundMaterialView");
    if (!material) material=LSBGViewGetter(target,@"backgroundView");
    if (material.superview != target || !LSBGIsSystemMaterial(material)) material=nil;
    if (!material) for (UIView *v in target.subviews) if (v!=mv && LSBGIsSystemMaterial(v)) material=v;
    // An unknown cell's content can be opaque. Do not pretend index0 is visible.
    if (!material && isCell) { LSBGClearBackground(target,key); return; }
    if (material) {
        NSUInteger b=[target.subviews indexOfObjectIdenticalTo:material];
        NSMutableArray *lower=[NSMutableArray array];
        for (NSUInteger i=0;i<b;i++) if (target.subviews[i]!=mv) [lower addObject:target.subviews[i]];
        if (!LSBGLowerBackgroundSafe(lower) || !LSBGLowerBackgroundSafe(@[material])) { LSBGClearBackground(target,key); return; }
        for (NSUInteger i=0;i<target.subviews.count;i++) {
            UIView *v=target.subviews[i]; if (v==mv || v==material || v.hidden || v.alpha<.02) continue;
            if (!isfinite(v.layer.zPosition) || (i>b && v.layer.zPosition<material.layer.zPosition) ||
                (i<b && ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class]))) {
                LSBGClearBackground(target,key); return;
            }
        }
    }
    NSString *oldPath=objc_getAssociatedObject(mv,kBGPathKey);
    if (mv && ![oldPath isEqualToString:path]) { LSBGClearBackground(target,key); mv=nil; }
    if (!mv) {
        mv=LSBGMakeBackground(path,loc->sound,1,dim); if (!mv) return;
        objc_setAssociatedObject(target,key,mv,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(mv,kBGPathKey,[path copy],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        LSBGSurfaceRecord *record=[LSBGSurfaceRecord new];
        record.host=target; record.surface=mv; record.location=loc; record.key=key;
        objc_setAssociatedObject(mv,kBGRecordKey,record,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gBackgroundRecords) gBackgroundRecords=[NSHashTable weakObjectsHashTable];
        [gBackgroundRecords addObject:record];
    }
    // Set dimensions ON FIRST INSERT, not on the next layout pass.
    mv.frame=target.bounds;
    mv.userInteractionEnabled=NO; mv.hidden=NO; mv.alpha=1;
    mv.layer.cornerRadius=material.layer.cornerRadius>.5 ? material.layer.cornerRadius : radius;
    mv.layer.cornerCurve=kCACornerCurveContinuous; mv.layer.masksToBounds=YES;
    mv.layer.zPosition=material ? material.layer.zPosition : 0;
    if (material) {
        NSUInteger b=[target.subviews indexOfObjectIdenticalTo:material];
        NSUInteger s=[target.subviews indexOfObjectIdenticalTo:mv];
        if (mv.superview!=target || s!=b+1) [target insertSubview:mv aboveSubview:material];
    } else if (mv.superview!=target) [target insertSubview:mv atIndex:0];
    if ([mv isKindOfClass:LSBGVideoView.class]) {
        [(LSBGVideoView *)mv updateSound:loc->sound volume:1];
        [(LSBGVideoView *)mv setActive:!gScreenBlanked];
    }
}


// 模块①：消息卡片背景（PLPlatterView layoutSubviews 驱动）
static void LSBGApplyCard(UIView *target) {
    if (!target) return;
    if (!gCells) gCells = [NSHashTable weakObjectsHashTable];
    [gCells addObject:target];

    LSBGLoadConfig(NO);
    UIView *content = LSBGFindContentView(target, 0);
    UIView *host = content ?: target;
    BOOL isCell = (content == nil);
    NSString *path = gMsg.enabled ? LSBGLocationPath(&gMsg) : nil;
    LSBGApplyBg(host, path, &gMsg, kCardBGKey, 20.0, isCell, 0.35f);
}

// BFS 全树（旧版 LSMVApplyCellActions 实证）：按钮 → 按钮背景，卡片 → 卡片背景
static void LSBGApplyCellActions(UIView *root) {
    if (!root) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    NSInteger guard = 0;
    while (stack.count && guard++ < 4000) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        NSString *cn = NSStringFromClass(v.class);
        if ([cn isEqualToString:@"PLPlatterActionButton"]) {
            LSBGApplyActionButton(v, NO);
        } else if ([cn isEqualToString:@"PLPlatterView"]) {
            LSBGApplyCard(v);
        }
        [stack addObjectsFromArray:v.subviews];
    }
}

// 按钮标题：UILabel text / titleLabel.text / UIButton currentTitle / 子树兜底找 UILabel
static NSString *LSBGButtonTitle(UIView *btn) {
    @try {
        if ([btn isKindOfClass:[UIButton class]]) {
            NSString *t = [(UIButton *)btn currentTitle];
            if (t.length) return t;
        }
        id tl = [btn valueForKey:@"titleLabel"];
        if ([tl respondsToSelector:@selector(text)]) {
            NSString *t = [tl text];
            if (t.length) return t;
        }
        id lb = [btn valueForKey:@"text"];
        if ([lb isKindOfClass:[NSString class]] && [(NSString *)lb length]) return lb;
    } @catch (NSException *e) {}
    __block NSString *found = nil;
    LSBGWalkSubviews(btn, ^(UIView *v) {
        if (!found && [v isKindOfClass:[UILabel class]]) {
            NSString *t = [(UILabel *)v text];
            if (t.length) found = t;
        }
    });
    return found;
}

static void LSBGApplyActionButton(UIView *btn, BOOL isClear) {
    if (!btn) return;
    LSBGLoadConfig(NO);
    // 标题匹配（旧版实证：选项/option → opt；清除/删除/clear/delete → clr；其它不碰）
    NSString *t = LSBGButtonTitle(btn);
    NSString *l = t.lowercaseString;
    BOOL isOpt = t.length && ([t containsString:@"选项"] || [l containsString:@"option"] || [l containsString:@"查看"]);
    BOOL isClr = t.length && ([t containsString:@"清除"] || [t containsString:@"删除"] ||
                              [l containsString:@"clear"] || [l containsString:@"delete"]);
    if (gClrBtnClass && [(id)btn isKindOfClass:gClrBtnClass]) isClr = YES;   // 无标题的列表清除按钮
    if (!isOpt && !isClr && !isClear) {
        // 既不是选项也不是清除 → 不动（此前误装过的背景清掉）
        UIView *mv = objc_getAssociatedObject(btn, kBtnBGKey);
        if (mv) LSBGClearBackground(btn,kBtnBGKey);
        return;
    }
    LSBGLocation *loc = (isClear || isClr) ? &gClr : &gOpt;
    NSString *path = loc->enabled ? LSBGLocationPath(loc) : nil;
    LSBGApplyBg(btn, path, loc, kBtnBGKey, 13.0, NO, 0.25f);
}

// 配置变化/锁屏状态变化时，把屏幕上所有卡片和按钮刷一遍
static void LSBGWalkSubviews(UIView *v, void (^block)(UIView *)) {
    if (!v) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:v]; NSUInteger count=0;
    while (pending.count && ++count<=2048) {
        UIView *item=pending.lastObject; [pending removeLastObject];
        if ([item isKindOfClass:LSBGVideoView.class] || objc_getAssociatedObject(item,kBGPathKey)) continue;
        NSArray *children=[item.subviews copy]; block(item);
        if (pending.count+children.count>2048) return;
        [pending addObjectsFromArray:children];
    }
}

static NSTimeInterval gLastCardWalk = 0;
static NSString *gLastCardStage = nil;

static void LSBGRefreshCards(void) {
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        NSArray *wins = [app respondsToSelector:@selector(windows)] ? [app windows] : nil;
        __block NSInteger cards = 0, buttons = 0;
        for (UIWindow *w in wins) {
            LSBGWalkSubviews(w, ^(UIView *v) {
                NSString *cn = NSStringFromClass(v.class);
                if (gPlatterClass && [v isKindOfClass:gPlatterClass]) {
                    LSBGApplyCard(v);
                    cards++;
                    return;
                }
                if ([cn isEqualToString:@"PLPlatterActionButton"]) { LSBGApplyActionButton(v, NO); buttons++; return; }
                if (gOptBtnClass && [v isKindOfClass:gOptBtnClass]) { LSBGApplyActionButton(v, NO); buttons++; return; }
                if (gClrBtnClass && [v isKindOfClass:gClrBtnClass]) { LSBGApplyActionButton(v, YES); buttons++; return; }
                if (gPlatterBtnViewClass && [v isKindOfClass:gPlatterBtnViewClass]) { LSBGApplyCellActions(v); return; }
                for (int i = 0; i < gCellClassCount; i++)
                    if (gCellClasses[i] && [v isKindOfClass:gCellClasses[i]]) { LSBGApplyCard(v); LSBGApplyCellActions(v); cards++; return; }
            });
        }
        NSString *stage = [NSString stringWithFormat:@"cells=%ld buttons=%ld", (long)cards, (long)buttons];
        if (![stage isEqualToString:gLastCardStage]) {
            gLastCardStage = [stage copy];
            LSBGHB(@{@"cardStage": stage});
            LSBGDiagLine([NSString stringWithFormat:@"刷新卡片 %@", stage]);
        }
    } @catch (NSException *e) {}
}

#pragma mark - 模块④：锁屏整体背景（2.0.6 重写：自建独立窗口，DesktopWallpaper 同款架构）
// ===== 2.1.0 iOS 18 锁屏显示修复 =====
// iOS 18 锁屏封面 SBCoverSheetWindow(L1050) 内的 PBUIPosterFloatingView 是不透明海报层，
// 会把 -0.5 的独立窗口整个盖住（有声音、无画面）。修复：锁屏时优先把视频/图片
// 贴进这一层（就是设置面板说明里写的「贴在系统壁纸层上，缩放/上滑都带着走」），
// 找不到该层再回退到原来的独立窗口，老系统行为完全不变。
// （gLockView / gLockPosterMounted 已前移到 hook 区之前定义）

static UIView *LSBGFindSubViewOfClass(UIView *root, Class cls) {
    if (!root || !cls) return nil;
    if ([root isKindOfClass:cls]) return root;
    NSArray *subs = root.subviews;
    for (NSInteger i = (NSInteger)subs.count - 1; i >= 0; i--) {
        UIView *v = LSBGFindSubViewOfClass(subs[i], cls);
        if (v) return v;
    }
    return nil;
}

// 2.1.2：海报层内部结构诊断——dump 子树，确认时间视图到底是 subview 还是画在 layer 上
static void LSBGPosterTreeWalk(UIView *v, NSInteger depth, NSMutableString *out) {
    if (!v || depth > 5 || out.length > 4000) return;
    CGRect f = v.frame;
    NSUInteger nsl = v.layer.sublayers.count;
    [out appendFormat:@"%@%@ f=%.0f,%.0f,%.0f,%.0f a=%.2f h=%d z=%.0f sl=%lu\n",
      [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0],
      NSStringFromClass(v.class) ?: @"?",
      f.origin.x, f.origin.y, f.size.width, f.size.height,
      v.alpha, v.hidden, v.layer.zPosition, (unsigned long)nsl];
    NSArray *subs = v.subviews;
    for (UIView *sub in subs) LSBGPosterTreeWalk(sub, depth + 1, out);
}

static NSString *LSBGPosterTreeDump(UIView *poster) {
    NSMutableString *s = [NSMutableString string];
    if (!poster) return @"nil";
    LSBGPosterTreeWalk(poster, 0, s);
    return s;
}

// 2.1.3：CALayer 级诊断——iOS18 时间/日期是 hosted CALayer 渲染的，UIView 树看不到。
// 直接 dump layer.sublayers（含 zPosition/opacity），一次看清时间 layer 到底在哪、z 多少。
static void LSBGLayerTreeWalk(CALayer *l, NSInteger depth, NSMutableString *out) {
    if (!l || depth > 4 || out.length > 3000) return;
    [out appendFormat:@"%@%@ f=%.0f,%.0f,%.0f,%.0f z=%.0f o=%.2f h=%d\n",
      [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0],
      NSStringFromClass(l.class) ?: @"?",
      l.frame.origin.x, l.frame.origin.y, l.frame.size.width, l.frame.size.height,
      l.zPosition, l.opacity, l.hidden];
    for (CALayer *sub in l.sublayers) LSBGLayerTreeWalk(sub, depth + 1, out);
}
static NSString *LSBGLayerTreeDump(CALayer *root) {
    NSMutableString *s = [NSMutableString string];
    if (!root) return @"nil";
    LSBGLayerTreeWalk(root, 0, s);
    return s;
}

#pragma mark - iOS 16.5 锁屏视图树诊断（2.4.0-diag）
// 目标：一次性看清 iOS 16.5 上「时间视图到底是哪的类、在哪个窗口、什么 frame」，
// 素材 gLockView 又挂在哪个窗口。诊断页点「导出诊断日志到剪贴板」即可整包发回。

static NSString *LSBGDiagPad(NSInteger depth) {
    return [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0];
}

// 关键类是否存在：区分 iOS 16（SBFLockScreenDateView + UILabel 普通视图）
// 与 iOS 18（PBUIPosterFloatingView + CALayerHost 宿主层）
static NSString *LSBGDiagClasses(void) {
    NSArray *names = @[
        @"SBCoverSheetWindow", @"SBCoverSheetView", @"CSCoverSheetView", @"SBCoverSheetPrimarySlidingView",
        @"SBFLockScreenDateView", @"SBFLockScreenDateViewController", @"SBFLockScreenDateViewInset",
        @"NCNotificationListViewController", @"PBUIPosterFloatingView", @"PBUIPosterView",
        @"_SBWallpaperSecureWindow", @"SBWallpaperWindow", @"ISWallpaperView", @"WallpaperContentView",
        @"CALayerHost", @"_UIScenePresentationView", @"NCNotificationListCell", @"PLPlatterView"
    ];
    NSMutableString *s = [NSMutableString string];
    for (NSString *n in names)
        [s appendFormat:@"%@=%@ ", n, objc_getClass(n.UTF8String) ? @"Y" : @"-"];
    return s;
}

// 递归 dump 视图树，疑似时间/日期的视图打 <<< 标记并抓 UILabel 文本（直接看到"9:41"）
static void LSBGDiagWalk(UIView *v, NSInteger depth, NSMutableString *out, NSInteger *hits) {
    if (!v || depth > 11 || out.length > 24000) return;
    NSString *cn = NSStringFromClass(v.class) ?: @"?";
    NSString *low = cn.lowercaseString;
    BOOL suspect = ([low rangeOfString:@"date"].location != NSNotFound) ||
                   ([low rangeOfString:@"time"].location != NSNotFound) ||
                   ([low rangeOfString:@"clock"].location != NSNotFound) ||
                   [v isKindOfClass:[UILabel class]];
    CGRect f = v.frame;
    [out appendFormat:@"%@%@ f=%.0f,%.0f,%.0f,%.0f a=%.2f h=%d z=%.0f%@\n",
      LSBGDiagPad(depth), cn, f.origin.x, f.origin.y, f.size.width, f.size.height,
      v.alpha, v.hidden, v.layer.zPosition, suspect ? @" <<<" : @""];
    if (suspect) {
        (*hits)++;
        if ([v isKindOfClass:[UILabel class]]) {
            NSString *txt = ((UILabel *)v).text;
            if (txt.length) [out appendFormat:@"%@TEXT=\"%@\"\n", LSBGDiagPad(depth + 1), txt];
        }
    }
    for (UIView *sub in v.subviews) LSBGDiagWalk(sub, depth + 1, out, hits);
}

// 所有可见窗口：类名 / level / 显隐 / rootVC + 完整视图树
static NSString *LSBGDiagAllWindows(void) {
    NSMutableString *s = [NSMutableString string];
    NSInteger hits = 0;
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        NSArray *wins = [app respondsToSelector:@selector(windows)] ? [app windows] : nil;
        [s appendFormat:@"windowCount=%lu\n", (unsigned long)wins.count];
        NSInteger wi = 0;
        for (UIWindow *w in wins) {
            NSString *wc = NSStringFromClass(w.class) ?: @"?";
            [s appendFormat:@"\n=== WIN[%ld] %@ L=%.1f hid=%d root=%@ ===\n",
              (long)wi++, wc, w.windowLevel, w.hidden,
              NSStringFromClass(w.rootViewController.class) ?: @"-"];
            if (w.hidden) continue;
            LSBGDiagWalk(w, 0, s, &hits);
            if (s.length > 22000) { [s appendString:@"...(truncated)"]; break; }
        }
    } @catch (NSException *e) {
        [s appendFormat:@"EXC=%@\n", e.reason ?: @"?"];
    }
    [s appendFormat:@"\nSUSPECT_HITS=%ld\n", (long)hits];
    return s;
}

// 专抓 SBCoverSheetWindow（L1050）封面树——时间视图就在这里。
// 深度/长度放大，命中 SBFLockScreenDateView 时把它的子树完整展开。
static void LSBGDiagWalkDeep(UIView *v, NSInteger depth, NSMutableString *out, NSInteger *hits) {
    if (!v || depth > 14 || out.length > 40000) return;
    NSString *cn = NSStringFromClass(v.class) ?: @"?";
    NSString *low = cn.lowercaseString;
    BOOL suspect = ([low rangeOfString:@"date"].location != NSNotFound) ||
                   ([low rangeOfString:@"time"].location != NSNotFound) ||
                   ([low rangeOfString:@"clock"].location != NSNotFound) ||
                   [v isKindOfClass:[UILabel class]];
    CGRect f = v.frame;
    [out appendFormat:@"%@%@ f=%.0f,%.0f,%.0f,%.0f a=%.2f h=%d z=%.0f%@\n",
      LSBGDiagPad(depth), cn, f.origin.x, f.origin.y, f.size.width, f.size.height,
      v.alpha, v.hidden, v.layer.zPosition, suspect ? @" <<<" : @""];
    if (suspect) {
        (*hits)++;
        if ([v isKindOfClass:[UILabel class]]) {
            NSString *txt = ((UILabel *)v).text;
            if (txt.length) [out appendFormat:@"%@TEXT=\"%@\"\n", LSBGDiagPad(depth + 1), txt];
        }
    }
    for (UIView *sub in v.subviews) LSBGDiagWalkDeep(sub, depth + 1, out, hits);
}

// 返回封面窗口视图树字符串；找不到/空返回 nil。lockedOnly=YES 时仅当封面可见才抓。
static NSString *LSBGDiagCoverTree(BOOL lockedOnly) {
    @try {
        Class csCls = objc_getClass("SBCoverSheetWindow");
        if (!csCls) return nil;
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        for (UIWindow *w in ([app respondsToSelector:@selector(windows)] ? [app windows] : nil)) {
            if (![w isKindOfClass:csCls]) continue;
            if (lockedOnly && w.hidden) return nil;      // 封面隐藏=未锁屏，别抓误导数据
            NSMutableString *s = [NSMutableString string];
            [s appendFormat:@"SBCoverSheetWindow L=%.1f hid=%d\n", w.windowLevel, w.hidden];
            NSInteger hits = 0;
            LSBGDiagWalkDeep(w, 0, s, &hits);
            [s appendFormat:@"\nHITS=%ld\n", (long)hits];
            return s;
        }
    } @catch (NSException *e) { return [@"EXC:" stringByAppendingString:e.reason ?: @"?"]; }
    return nil;
}

// 精确抓时间视图 SBFLockScreenDateView：从它自己一路到 SBCoverSheetWindow 的父链
// （每层类名/frame/z/在父中的 index）+ 它的子树。父链决定素材该插到哪一层之下。
static NSString *LSBGDiagDateInfo(void) {
    NSMutableString *s = [NSMutableString string];
    @try {
        Class csCls = objc_getClass("SBCoverSheetWindow");
        Class dateCls = objc_getClass("SBFLockScreenDateView");
        if (!csCls || !dateCls) return @"class-missing";
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        for (UIWindow *w in ([app respondsToSelector:@selector(windows)] ? [app windows] : nil)) {
            if (![w isKindOfClass:csCls] || w.hidden) continue;
            UIView *dateV = LSBGFindSubViewOfClass(w, dateCls);
            if (!dateV) { [s appendString:@"dateView-not-found-in-cover"]; break; }
            UIView *cur = dateV;
            NSInteger d = 0;
            while (cur) {
                NSString *cn = NSStringFromClass(cur.class) ?: @"?";
                NSInteger idx = -1;
                if (cur.superview) idx = [cur.superview.subviews indexOfObject:cur];
                CGRect f = cur.frame;
                [s appendFormat:@"%@%@ f=%.0f,%.0f,%.0f,%.0f z=%.0f a=%.2f h=%d idx=%ld\n",
                  LSBGDiagPad(d), cn, f.origin.x, f.origin.y, f.size.width, f.size.height,
                  cur.layer.zPosition, cur.alpha, cur.hidden, (long)idx];
                cur = cur.superview;
                d++;
            }
            [s appendString:@"--- date subtree ---\n"];
            NSInteger hits = 0;
            LSBGDiagWalkDeep(dateV, 0, s, &hits);
            break;
        }
    } @catch (NSException *e) { [s appendFormat:@"EXC=%@\n", e.reason ?: @"?"]; }
    return s.length ? s : @"empty";
}

static void LSBGRunIOS16Diag(void) {
    static NSTimeInterval last = 0;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    if (now - last < 2.0) return;
    last = now;
    // 封面树：锁屏态抓到一次就锁定，之后不再覆盖（解锁后导出仍能看到）
    static BOOL gCoverCaptured = NO;
    static NSString *gHostAtCapture = nil;
    NSMutableDictionary *kv = [NSMutableDictionary dictionary];
    [kv setObject:LSBGDiagClasses() forKey:@"ios16Classes"];
    [kv setObject:LSBGNow() forKey:@"ios16At"];
    [kv setObject:@"ios16-diag" forKey:@"lastStage"];

    if (!gCoverCaptured) {
        NSString *cover = LSBGDiagCoverTree(YES);
        if (cover.length > 40) {   // 真抓到封面树才算
            gCoverCaptured = YES;
            gHostAtCapture = gLockView.superview ? NSStringFromClass(gLockView.superview.class) : @"nil";
            [kv setObject:cover forKey:@"ios16CoverTree"];
            [kv setObject:gHostAtCapture ?: @"nil" forKey:@"ios16CoverHost"];
            [kv setObject:LSBGDiagDateInfo() forKey:@"ios16DateChain"];
            [kv setObject:LSBGNow() forKey:@"ios16CoverAt"];
        }
    }
    // 桌面/全窗口树：每 3s 覆盖一次即可（看窗口层级、壁纸窗口）
    static NSTimeInterval lastWin = 0;
    if (now - lastWin >= 3.0) {
        lastWin = now;
        [kv setObject:LSBGDiagAllWindows() forKey:@"ios16Windows"];
        NSString *host = gLockView.superview ? NSStringFromClass(gLockView.superview.class) : @"nil";
        [kv setObject:host ?: @"nil" forKey:@"ios16Host"];
    }
    LSBGHB(kv);
}

// 2.1.4：递归判断 layer 子树里是否含 CALayerHost（=iOS18 SwiftUI 锁屏时钟的宿主层）
static UIView *LSBGCoverSheetView(void) {
    Class cls = gCoverClass ?: objc_getClass("CSCoverSheetView");
    if (!cls) return nil;
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        for (UIWindow *w in ([app respondsToSelector:@selector(windows)] ? [app windows] : nil)) {
            NSString *cn = NSStringFromClass(w.class) ?: @"";
            if (![cn containsString:@"CoverSheet"] || w.hidden) continue;
            UIView *v = LSBGFindSubViewOfClass(w, cls);
            if (v) return v;
        }
    } @catch (NSException *e) {}
    return nil;
}

// 找到时间视图 SBFLockScreenDateView 在 CSCoverSheetView 里的「直接子分支」，
// 素材要插到这个分支之下。返回 nil 表示找不到时间分支（不硬插，避免盖住时间）。
static UIView *LSBGTimeBranchInCover(UIView *cover) {
    Class dateCls = objc_getClass("SBFLockScreenDateView");
    if (!dateCls) return nil;
    UIView *dateV = LSBGFindSubViewOfClass(cover, dateCls);
    if (!dateV) return nil;
    UIView *cur = dateV;
    while (cur && cur.superview && cur.superview != cover) cur = cur.superview;
    return (cur && cur.superview == cover) ? cur : nil;   // cover 的直接子视图 = 时间分支
}

// 挂素材进封面：时间分支之下、背景之上。返回 YES 表示挂成功。
static BOOL LSBGMountInCover(BOOL verbose) {
    UIView *cover=LSBGCoverSheetView();
    UIView *background=LSBGViewGetter(cover,@"wallpaperEffectView");
    UIView *foreground=LSBGViewGetter(cover,@"slideableContentView");
    if (!foreground) foreground=LSBGViewGetter(cover,@"contentView");
    // If the clock is a separate sibling, bracket below the earlier branch.
    UIView *time=LSBGTimeBranchInCover(cover);
    UIView *parent=background.superview;
    UIView *front=LSBGDirectBranch(foreground,parent);
    UIView *clock=LSBGDirectBranch(time,parent);
    if (clock && (!front || [parent.subviews indexOfObjectIdenticalTo:clock] < [parent.subviews indexOfObjectIdenticalTo:front])) foreground=clock;
    return LSBGMountBracket(gLockView,cover,background,foreground);
}

static NSString *gLockCurPath;
static UIWindow *gLockWindow; // Kept nil: no unvalidated window fallback.

static void LSBGPreWarmLock(void) {
    @try {
        NSString *path = LSBGLocationPath(&gLock);
        if (!path || !path.length) {
            if (gLockView) {
                LSBGRetireView(gLockView);
                if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView invalidateMedia];
                gLockView = nil;
                gLockCurPath = nil;
            }
            gLockCoverMounted=gLockWallMounted=gLockPosterMounted=NO;
            return;
        }
        if (!gLockView || ![gLockCurPath isEqualToString:path]) {
            if (gLockView) {
                if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
                if (gLockView.superview) [gLockView removeFromSuperview];
                if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView invalidateMedia];
                gLockView = nil;
            }
            gLockWallMounted = NO;
            gLockPosterMounted = NO;
            gLockCoverMounted  = NO;
            gLockView = LSBGMakeLockBackground(path, gLock.sound, 1.0f);
            gLockCurPath = [path copy];
            if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
        }
    } @catch (NSException *e) {}
}

static void LSBGApplyLock(BOOL locked) {
    @try {
        if (!gLock.enabled) {
            // 关开关 = 彻底拆（实例销毁 + 窗口隐藏）
            if (gLockWindow && !gLockWindow.hidden) gLockWindow.hidden = YES;
            if (gLockView) {
                if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
                if (gLockView.superview) [gLockView removeFromSuperview];
                if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView invalidateMedia];
                gLockView = nil;
                gLockCurPath = nil;
            }
            gLockWallMounted = NO;
            gLockPosterMounted = NO;
            gLockCoverMounted  = NO;
            return;
        }
        if (!locked) {
            // 解锁 = 隐藏窗口 + 停播；实例保留/预创建，锁屏秒显示
            if (gLockWindow && !gLockWindow.hidden) gLockWindow.hidden = YES;
            // 2.5.0：从锁屏封面摘下（先停播再摘，避免声音残留）
            if (gLockCoverMounted && gLockView.superview) {
                if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
                [gLockView removeFromSuperview];
                gLockCoverMounted = NO;
            }
            // 2.3.0：从壁纸窗口摘下（壁纸窗口解锁后会被桌面壁纸复用，避免素材残留到桌面）
            if (gLockWallMounted && gLockView.superview) {
                [gLockView removeFromSuperview];
                gLockWallMounted = NO;
            }
            // 2.1.0：从海报层摘下（海报层随封面销毁/重建，避免挂在将死的宿主上）
            if (gLockPosterMounted && gLockView.superview) {
                [gLockView removeFromSuperview];
                gLockPosterMounted = NO;
            }
            if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
            LSBGPreWarmLock();   // 2.0.5：预创建/pause 挂着，锁屏显示即播
            return;
        }
        NSString *path = LSBGLocationPath(&gLock);
        if (!path) {
            if (gLockWindow && !gLockWindow.hidden) gLockWindow.hidden = YES;
            LSBGRetireView(gLockView); gLockView=nil; gLockCurPath=nil;
            gLockCoverMounted=gLockWallMounted=gLockPosterMounted=NO;
            LSBGHB(@{@"lockStage": @"waiting-media"});
            return;
        }

        if (!gLockView || ![gLockCurPath isEqualToString:path]) {
            if (gLockView) {
                if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
                if (gLockView.superview) [gLockView removeFromSuperview];
                if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView invalidateMedia];
                gLockView = nil;
            }
            gLockWallMounted = NO;
            gLockPosterMounted = NO;
            gLockCoverMounted  = NO;
            gLockView = LSBGMakeLockBackground(path, gLock.sound, 1.0f);
            gLockCurPath = [path copy];
            if (!gLockView) { LSBGHB(@{@"lockStage": @"media-load-failed"}); return; }
            gLockView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            LSBGHB(@{@"lockStage": [NSString stringWithFormat:@"mounted %@", path.lastPathComponent]});
            LSBGDiagLine([NSString stringWithFormat:@"锁屏整体背景 %@", path.lastPathComponent]);
        } else if ([gLockView isKindOfClass:[LSBGVideoView class]]) {
            [(LSBGVideoView *)gLockView updateSound:gLock.sound volume:1.0f];
        }
        // 2.0.2：不透明度直射
        if (fabs(gLockView.alpha - gLockOpacity) > 0.001) gLockView.alpha = gLockOpacity;

        // 2.5.0 正解（iOS 16.5）：素材插进锁屏封面 CSCoverSheetView，紧贴时间分支之下。
        // 时间是 BSUIVibrancyEffectView 镂空透出下方内容 → 透出素材，效果与系统壁纸一致。
        // 通知在 CSScrollView(idx4) 天然高于素材，不受影响。素材完整铺满、不挖空、不自绘。
        BOOL mountedCover = LSBGMountInCover(YES);
        gLockCoverMounted=mountedCover; gLockWallMounted=NO; gLockPosterMounted=NO;
        if (gLockWindow) gLockWindow.hidden=YES;
        if (!mountedCover) {
            if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView setActive:NO];
            [gLockView removeFromSuperview];
            LSBGHB(@{@"lockStage":@"waiting-validated-background-plane"});
            return;
        }


        // 2.5.1：黑屏时挂素材但不播放（画面留在层里、声音停）；亮屏心跳自动恢复播放
        // 2.5.3【根治声音残留】：播放前最终复核 isUILocked。解锁动画期间封面窗口还没
        // hidden，即使有钩子传 YES 走进本函数，只要实际已解锁就 pause——绝不残留声音。
        // 只在播放点复核、不动挂载逻辑，避免影响「下滑显示素材」的时机。
        BOOL shouldPlay = LSBGLockState(LSBGIsLocked()) && !gScreenBlanked;
        if ([gLockView isKindOfClass:[LSBGVideoView class]])
            [(LSBGVideoView *)gLockView setActive:shouldPlay];
        // 2.0.8：锁屏态心跳——「没反应」类问题一锤定音：
        // 素材名 | alpha | 挂载 | 窗口隐藏 | 窗口层级 | 类型
        static NSString *gLastLockHB = nil;
        NSString *lockHB = [NSString stringWithFormat:@"%@|a=%.2f|mnt=%d|hid=%d|L=%.1f|%@|host=%@",
                            path.lastPathComponent ?: @"?", gLockView.alpha,
                            gLockView.superview != nil,
                            (gLockCoverMounted ? 0 : (gLockWallMounted ? 0 : (gLockPosterMounted ? 0 : (gLockWindow.hidden ? 1 : 0)))),
                            gLockWindow.windowLevel,
                            [gLockView isKindOfClass:[LSBGLockFrameVideoView class]] ? @"video-frame"
                            : ([gLockView isKindOfClass:[LSBGVideoView class]] ? @"video" : @"image"),
                            gLockCoverMounted ? @"cover" : (gLockWallMounted ? @"wallpaper" : (gLockPosterMounted ? @"poster" : (gLockWindow ? @"window" : @"none")))];
        if (![lockHB isEqualToString:gLastLockHB]) {
            gLastLockHB = [lockHB copy];
            // 2.1.6：只抓「锁屏态」的海报层结构（本函数仅在锁屏态调用），
            // 避免解锁态抓到空树误导定位。首次锁屏抓一次即可。
            UIView *hostPoster = gLockView.superview;
            static BOOL gLockedTreeLogged = NO;
            if (!gLockedTreeLogged && hostPoster) {
                gLockedTreeLogged = YES;
                LSBGHB(@{@"lockStage": [NSString stringWithFormat:@"shown %@", lockHB],
                         @"lockOpacity": @(gLockOpacity),
                         @"lockedPosterTree": LSBGPosterTreeDump(hostPoster),
                         @"lockedPosterLayers": LSBGLayerTreeDump(hostPoster.layer)});
            } else {
                LSBGHB(@{@"lockStage": [NSString stringWithFormat:@"shown %@", lockHB],
                         @"lockOpacity": @(gLockOpacity)});
            }
        }
    } @catch (NSException *e) {
        LSBGHB(@{@"lastError": [e reason] ?: @"lock-exception", @"lastStage": @"lock-exception"});
    }
}


#pragma mark - 模块⑤：桌面背景（自建独立窗口，DesktopWallpaper 2.3.6 架构）

static UIWindow *gWallWindow   = nil;
static UIView   *gWallView     = nil;
static CGFloat   gWallLevel    = -2.5;
static NSInteger gProbeFails   = 0;
static NSString *gCurPath      = nil;
static BOOL      gCurVideo     = NO;
static NSInteger gTicks        = 0;
static CGFloat   gProbeWpL     = 0;
static CGFloat   gProbeHsL     = 0;
static NSString *gProbeWpCls   = nil;
static dispatch_source_t gPollTimer = NULL;

static UIView *LSBGWallpaperViewForVariant(NSInteger variant) {
    @try {
        Class wpc = objc_getClass("SBWallpaperController");
        if (!wpc) return nil;
        id ctrl = ((id(*)(Class, SEL))objc_msgSend)(wpc, @selector(sharedInstance));
        SEL vsel = @selector(wallpaperViewForVariant:);
        if (!ctrl || ![ctrl respondsToSelector:vsel]) return nil;
        UIView *v = ((UIView *(*)(id, SEL, NSInteger))objc_msgSend)(ctrl, vsel, variant);
        return [v isKindOfClass:[UIView class]] ? v : nil;
    } @catch (NSException *e) { return nil; }
}

// 目标层级 = 「系统壁纸窗口」与「主屏窗口」两者层级的中间值——我方永远夹在
// 「系统壁纸之上、图标之下」，系统壁纸层级漂移也跟得住。
static CGFloat LSBGProbeWallpaperLevel(BOOL *foundOut, NSString **hostClassOut,
                                       CGFloat *wpLevelOut, CGFloat *hsLevelOut) {
    UIWindow *wall=LSBGWallpaperViewForVariant(1).window;
    UIWindow *home=gHomeController.viewIfLoaded.window;
    UIApplication *app=UIApplication.sharedApplication;
    for (UIWindow *w in app.windows) {
        if (w==gWallWindow || w==gLockWindow || w.screen!=UIScreen.mainScreen) continue;
        NSString *name=NSStringFromClass(w.class);
        if (!wall && [name containsString:@"Wallpaper"]) wall=w;
        if (!home && [name containsString:@"HomeScreen"]) home=w;
    }
    double lower=wall.windowLevel, upper=home.windowLevel;
    BOOL valid=wall && home && wall!=home && wall.screen==home.screen && wall.screen==UIScreen.mainScreen &&
        isfinite(lower) && isfinite(upper) && lower<upper;
    if (foundOut) *foundOut=valid;
    if (hostClassOut) *hostClassOut=wall ? NSStringFromClass(wall.class) : nil;
    if (wpLevelOut) *wpLevelOut=wall ? lower : 0;
    if (hsLevelOut) *hsLevelOut=home ? upper : 0;
    gProbeWpL=wall ? lower : 0; gProbeHsL=home ? upper : 0;
    gProbeWpCls=wall ? NSStringFromClass(wall.class) : nil;
    // A zero window level is a VALID level, not a missing-value sentinel.
    return valid ? lower+(upper-lower)/2 : NAN;
}
static void LSBGEnsureWallWindow(void) {
    BOOL found=NO; NSString *name=nil; CGFloat lower=0,upper=0;
    CGFloat level=LSBGProbeWallpaperLevel(&found,&name,&lower,&upper);
    if (!found || !isfinite(level)) { if (gWallWindow) gWallWindow.hidden=YES; return; }
    UIWindow *home=gHomeController.viewIfLoaded.window;
    if (!home) for (UIWindow *w in UIApplication.sharedApplication.windows)
        if ([NSStringFromClass(w.class) containsString:@"HomeScreen"] && w.screen==UIScreen.mainScreen) { home=w; break; }
    if (!home || !LSBGRectOK(home.bounds)) return;
    if (gWallWindow && gWallWindow.windowScene!=home.windowScene) {
        gWallWindow.hidden=YES; gWallWindow=nil;
    }
    if (!gWallWindow) {
        gWallWindow=home.windowScene ? [[UIWindow alloc] initWithWindowScene:home.windowScene] : [[UIWindow alloc] initWithFrame:home.bounds];
        gWallWindow.userInteractionEnabled=NO; gWallWindow.opaque=NO;
        gWallWindow.backgroundColor=UIColor.clearColor; gWallWindow.hidden=YES;
    }
    gWallWindow.frame=home.frame;
    gWallWindow.windowLevel=level; gWallLevel=level;
}


static NSString *LSBGWindowsDump(void) {
    NSMutableArray *a = [NSMutableArray array];
    @try {
        id app = ((id(*)(Class, SEL))objc_msgSend)(objc_getClass("UIApplication"), @selector(sharedApplication));
        NSArray *wins = [app respondsToSelector:@selector(windows)] ? [app windows] : nil;
        for (UIWindow *w in wins) {
            [a addObject:[NSString stringWithFormat:@"%@(h%d a%.1f L%.0f %.0fx%.0f)",
                          NSStringFromClass(w.class), w.hidden ? 1 : 0, w.alpha, w.windowLevel,
                          w.bounds.size.width, w.bounds.size.height]];
        }
    } @catch (NSException *e) {}
    return [a componentsJoinedByString:@" | "];
}

static void LSBGApplyHome(BOOL force) {
    @try {
        BOOL locked   = LSBGIsLocked();
        BOOL sbActive = LSBGSpringBoardActive();
        BOOL appFront = LSBGAppIsFront();

        NSString *path = LSBGLocationPath(&gHome);
        BOOL exists = (path.length > 0);

        // 三层分离：visible（画面）/ playing（播放）/ audible（声音）
        // A visible Home controller supplements, never replaces, frontmost safety.
        BOOL homeEvidence=LSBGHomeEvidenceVisible();
        BOOL visible=gHome.enabled && exists && homeEvidence && !gScreenBlanked && !gCCPresented && !locked && sbActive && !appFront;
        BOOL wantAudio = visible && gHome.sound && LSBGAnySceneActive();
        BOOL audible   = wantAudio && gSessionOn;

        if (!visible) {
            if (gWallWindow && !gWallWindow.hidden) gWallWindow.hidden = YES;
            if ([gWallView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gWallView setActive:NO];
            if (!gHome.enabled || !exists) { LSBGRetireView(gWallView); gWallView=nil; gCurPath=nil; }
            NSString *cur = [NSString stringWithFormat:@"inactive en=%d exists=%d lock=%d sbState=%ld scene=%d appFront=%d winHidden=%d front=%@ bks=%ld",
                             gHome.enabled, exists, locked, (long)LSBGSBAppState(), LSBGAnySceneActive() ? 1 : 0,
                             appFront ? 1 : 0, gWallWindow ? (gWallWindow.hidden ? 1 : 0) : 1,
                             LSBGFrontMostBundle() ?: @"-", (long)LSBGBKSState()];
            static NSString *lastInactive = nil;
            if (force || ![lastInactive isEqualToString:cur]) {
                lastInactive = cur;
                LSBGHB(@{@"homeRunState": cur, @"hbAt": LSBGNow(),
                         @"winHidden": @(gWallWindow ? gWallWindow.hidden : YES),
                         @"lastStage": !gHome.enabled ? @"home-disabled" : (!exists ? @"home-waiting-media" : @"home-covered")});
            }
            return;
        }

        LSBGEnsureWallWindow();
        if (!gWallWindow || !isfinite(gWallLevel) || !(gProbeWpL < gWallLevel && gWallLevel < gProbeHsL)) return;
        if (gWallWindow.hidden) gWallWindow.hidden = NO;

        BOOL isVideoNow  = LSBGIsVideoPath(path);
        BOOL mediaChanged = (!gCurPath || ![gCurPath isEqualToString:path] || (gCurVideo != isVideoNow));

        if (!gWallView) {
            gWallView = LSBGMakeBackground(path, gHome.sound, gHomeVolume, 0.0f);
            if (!gWallView) { LSBGHB(@{@"lastError": @"素材加载失败", @"lastStage": @"make-bg-failed"}); return; }
            gWallView.frame = gWallWindow.bounds;
            [gWallWindow addSubview:gWallView];
            mediaChanged = NO;
        } else if (mediaChanged && ([gWallView isKindOfClass:[LSBGVideoView class]] != isVideoNow)) {
            LSBGRetireView(gWallView);
            gWallView = LSBGMakeBackground(path, gHome.sound, gHomeVolume, 0.0f);
            if (!gWallView) { LSBGHB(@{@"lastError": @"素材加载失败", @"lastStage": @"make-bg-failed"}); return; }
            gWallView.frame = gWallWindow.bounds;
            [gWallWindow addSubview:gWallView];
            mediaChanged = NO;
        } else if (mediaChanged) {
            if ([gWallView isKindOfClass:[LSBGVideoView class]]) {
                [(LSBGVideoView *)gWallView loadMedia:path sound:gHome.sound volume:gHomeVolume];
            } else {
                UIImage *img = [path.pathExtension.lowercaseString isEqualToString:@"gif"] ? LSBGGIFImage(path)
                            : [UIImage imageWithContentsOfFile:path];
                if (img) [(UIImageView *)gWallView setImage:img];
            }
        } else if ([gWallView isKindOfClass:[LSBGVideoView class]]) {
            [(LSBGVideoView *)gWallView updateSound:gHome.sound volume:gHomeVolume];
        }

        if (gWallView.superview != gWallWindow) [gWallWindow addSubview:gWallView];
        if (!CGRectEqualToRect(gWallView.frame, gWallWindow.bounds))
            gWallView.frame = gWallWindow.bounds;

        if ([gWallView isKindOfClass:[LSBGVideoView class]]) {
            [(LSBGVideoView *)gWallView setActive:YES];   // 画面可见就播，关声音≠暂停
            [(LSBGVideoView *)gWallView updateSound:gHome.sound volume:gHomeVolume];
        }

        gCurPath  = path;
        gCurVideo = isVideoNow;

        NSInteger bksState = LSBGBKSState();
        NSString *cur = [NSString stringWithFormat:@"en=%d lock=%d sbState=%ld scene=%d life=%d front=%@ layout=%d bks=%ld appFront=%d sound=%d want=%d sess=%d play=%d winHidden=%d media=%@",
                         gHome.enabled ? 1 : 0, locked, (long)LSBGSBAppState(), LSBGAnySceneActive() ? 1 : 0, gSBLifecycleInactive ? 1 : 0,
                         LSBGFrontMostBundle() ?: @"-", LSBGFrontmostIsDesktop() ? 1 : 0, (long)bksState,
                         appFront ? 1 : 0, gHome.sound ? 1 : 0, wantAudio ? 1 : 0, gSessionOn ? 1 : 0, audible ? 1 : 0,
                         gWallWindow.hidden ? 1 : 0, path.lastPathComponent];
        static NSString *lastRun = nil;
        if (force || ![lastRun isEqualToString:cur]) {
            lastRun = cur;
            NSMutableDictionary *kv = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                @"home-applied", @"lastStage", cur, @"homeRunState", LSBGWindowsDump(), @"windows", nil];
            if (force) {
                [kv setObject:LSBGNow() forKey:@"hbAt"];
                [kv setObject:path.lastPathComponent ?: @"" forKey:@"media"];
            } else {
                [kv setObject:LSBGNow() forKey:@"appliedAt"];
                [kv setObject:path.lastPathComponent ?: @"" forKey:@"media"];
            }
            LSBGHB(kv);
        }
    } @catch (NSException *e) {
        LSBGHB(@{@"lastError": [e reason] ?: @"home-exception", @"lastStage": @"home-exception"});
    }
}

#pragma mark - 旧素材 / 旧「当前背景」迁移（老用户无缝升级）

static NSArray<NSString *> *LSBGMediaExts(void) {
    return @[@"png", @"jpg", @"jpeg", @"webp", @"gif", @"mp4", @"mov", @"m4v"];
}

static void LSBGMigrateOldMedia(void) {
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableDictionary *lib = [NSMutableDictionary dictionaryWithContentsOfFile:LSBG_LIB_FILE];
        if (!lib) lib = [NSMutableDictionary dictionary];
        NSMutableArray *items = [lib[@"items"] isKindOfClass:[NSArray class]] ? [lib[@"items"] mutableCopy] : [NSMutableArray array];

        NSMutableSet *known = [NSMutableSet set];
        for (id it in items) if ([it isKindOfClass:[NSDictionary class]]) { id p = it[@"path"]; if ([p isKindOfClass:[NSString class]]) [known addObject:p]; }

        NSArray *oldDirs = @[@"/var/mobile/Documents/LockBackground/Lockscreen",
                             @"/var/mobile/Documents/LockBackground/Home",
                             @"/var/mobile/Documents/LockNCBackground",
                             kFolder];
        NSInteger added = 0;
        for (NSString *dir in oldDirs) {
            if (![fm fileExistsAtPath:dir]) continue;
            NSDirectoryEnumerator *e = [fm enumeratorAtPath:dir];
            NSString *f;
            while ((f = [e nextObject])) {
                if (added >= 80) break;
                if ([f hasPrefix:@"."]) continue;
                NSString *ext = f.pathExtension.lowercaseString;
                if (![LSBGMediaExts() containsObject:ext]) continue;
                NSString *full = [dir stringByAppendingPathComponent:f];
                if ([known containsObject:full]) continue;
                NSString *kind = ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"]) ? @"video" : @"image";
                NSString *name = [f.lastPathComponent stringByDeletingPathExtension];
                [items addObject:@{@"id": [[NSUUID UUID] UUIDString], @"name": name.length ? name : @"未命名",
                                   @"kind": kind, @"path": full, @"date": LSBGNow()}];
                [known addObject:full];
                added++;
            }
        }
        if (added > 0) {
            [lib setObject:items forKey:@"items"];
            [fm createDirectoryAtPath:[LSBG_LIB_FILE stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
            [lib writeToFile:LSBG_LIB_FILE atomically:YES];
            LSBGDiagLine([NSString stringWithFormat:@"迁移旧素材 %ld 个进素材库", (long)added]);
        }
    } @catch (NSException *e) {}
}

static void LSBGMigrateOldCurrentHome(void) {
    @try {
        NSMutableDictionary *cur = [NSMutableDictionary dictionaryWithContentsOfFile:kPlistPath];
        if (!cur) cur = [NSMutableDictionary dictionary];
        if ([cur[@"homePath"] isKindOfClass:[NSString class]] && [cur[@"homePath"] length]) return;   // 已有
        NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:kOldPlistPath];
        if (!old) return;
        NSString *mode = old[@"homeMode"];
        NSString *p = [mode isEqualToString:@"image"] ? old[@"homeImage"] : old[@"homePath"];
        if ([p isKindOfClass:[NSString class]] && p.length && [[NSFileManager defaultManager] fileExistsAtPath:p]) {
            [cur setObject:p forKey:@"homePath"];
            if (!cur[@"homeVolume"] && old[@"homeVolume"]) [cur setObject:old[@"homeVolume"] forKey:@"homeVolume"];
            [cur writeToFile:kPlistPath atomically:YES];
            LSBGDiagLine([NSString stringWithFormat:@"迁移旧桌面当前背景 %@", p.lastPathComponent]);
        }
    } @catch (NSException *e) {}
}

static BOOL LSBGIsMediaFileT(NSString *p) {
    if (![p isKindOfClass:[NSString class]] || !p.length) return NO;
    return [LSBGMediaExts() containsObject:p.pathExtension.lowercaseString];
}

// tweak 侧素材入库（与面板 LSBGLibraryAddExistingFile 同格式；按路径去重）
static void LSBGLibAddExistingT(NSString *path) {
    @try {
        if (!LSBGIsMediaFileT(path)) return;
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return;
        NSMutableDictionary *lib = [[NSDictionary dictionaryWithContentsOfFile:LSBG_LIB_FILE] mutableCopy];
        if (!lib) lib = [NSMutableDictionary dictionary];
        NSMutableArray *items = [lib[@"items"] isKindOfClass:[NSArray class]] ? [lib[@"items"] mutableCopy] : [NSMutableArray array];
        for (id it in items) {
            if ([it isKindOfClass:[NSDictionary class]] && [it[@"path"] isEqualToString:path]) return;   // 已在库中
        }
        NSString *ext  = path.pathExtension.lowercaseString;
        NSString *kind = ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"]) ? @"video" : @"image";
        NSString *name = [path.lastPathComponent stringByDeletingPathExtension];
        [items addObject:@{@"id": [[NSUUID UUID] UUIDString],
                           @"name": name.length ? name : @"未命名",
                           @"kind": kind, @"path": path, @"date": LSBGNow()}];
        [lib setObject:items forKey:@"items"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[LSBG_LIB_FILE stringByDeletingLastPathComponent]
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        [lib writeToFile:LSBG_LIB_FILE atomically:YES];
    } @catch (NSException *e) {}
}

#pragma mark - 旧「锁屏背景通知」(com.hchdjej.lsmv 等) 收编：素材 + 各处当前背景
// 2.0.0 的翻车点：postinst 删了旧插件 dylib，但迁移没扫旧插件的偏好域和目录，
// 用户以前的卡片/按钮/锁屏背景等于丢了。2.0.1 补上：偏好域 + 目录双路扫描，
// 素材进素材库，各处「当前背景」只补空位、不覆盖用户新设的。

// 旧插件偏好域候选（作者 id + 常见命名；另外还会扫 Preferences 目录兜底）
static NSArray *LSBGOldNotifyDomains(void) {
    return @[@"com.hchdjej.lsmv", @"com.hchdjej.lsmvprefs", @"com.hchdjej.LockScreenBGNotify",
             @"LockScreenBGNotify", @"com.hchdjej.lsmvprefs", @"lsmv", @"LNB", @"com.hchdjej.lnb",
             @"com.hchdjej.LSMV"];
}

static NSString *LSBGOldPrefsFilePath(NSString *domain) {
    NSArray *cands = @[[NSString stringWithFormat:@"/var/jb/var/mobile/Library/Preferences/%@.plist", domain],
                       [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", domain]];
    for (NSString *c in cands)
        if ([[NSFileManager defaultManager] fileExistsAtPath:c]) return c;
    return nil;
}

// 捞出某个偏好域里所有「值是媒体文件路径」的键值对（文件优先，CFPreferences 兜底）
static NSDictionary *LSBGOldDomainPaths(NSString *domain) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    @try {
        NSString *fp = LSBGOldPrefsFilePath(domain);
        if (fp) {
            NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:fp];
            for (NSString *k in d) {
                id v = d[k];
                if ([v isKindOfClass:[NSString class]] && LSBGIsMediaFileT(v)) out[k] = v;
            }
        }
    } @catch (NSException *e) {}
    @try {
        CFArrayRef keyList = CFPreferencesCopyKeyList((__bridge CFStringRef)domain,
                                                      kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        NSArray *keys = CFBridgingRelease(keyList);
        for (NSString *k in keys) {
            if (out[k]) continue;
            id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k,
                                                               (__bridge CFStringRef)domain));
            if ([v isKindOfClass:[NSString class]] && LSBGIsMediaFileT(v)) out[k] = v;
        }
    } @catch (NSException *e) {}
    return out;
}

// 按键名（退化到所在文件夹名）猜这路径是哪处背景
static NSString *LSBGOldKeyLocation(NSString *hint) {
    if (![hint isKindOfClass:[NSString class]] || !hint.length) return nil;
    NSString *k = hint.lowercaseString;
    if ([k containsString:@"lock"] || [k containsString:@"锁屏"])  return @"lock";
    if ([k containsString:@"home"] || [k containsString:@"desktop"] || [k containsString:@"桌面"]) return @"home";
    if ([k containsString:@"clear"] || [k containsString:@"delete"] || [k containsString:@"清除"]) return @"clr";
    if ([k containsString:@"option"] || [k containsString:@"opt"] || [k containsString:@"选项"]) return @"opt";
    if ([k containsString:@"msg"] || [k containsString:@"message"] || [k containsString:@"card"] ||
        [k containsString:@"notif"] || [k containsString:@"通知"] || [k containsString:@"横幅"] ||
        [k containsString:@"banner"]) return @"msg";
    return nil;
}

static void LSBGMigrateOldNotify(void) {
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableSet *domains = [NSMutableSet setWithArray:LSBGOldNotifyDomains()];

        // 扫 Preferences 目录，把疑似旧插件的域也拉进来（作者 id / 关键词命中）
        NSArray *prefsDirs = @[@"/var/jb/var/mobile/Library/Preferences", @"/var/mobile/Library/Preferences"];
        for (NSString *dir in prefsDirs) {
            for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
                if (![f hasSuffix:@".plist"]) continue;
                NSString *dom = [f stringByDeletingPathExtension];
                NSString *low = dom.lowercaseString;
                if ([low isEqualToString:@"com.wxk.lockscreenbg"]) continue;
                if ([low containsString:@"hchdjej"] || [low containsString:@"lsmv"] ||
                    [low containsString:@"lnb"] || [low containsString:@"lockscreenbgnotify"] ||
                    [low containsString:@"lockscreennotify"]) [domains addObject:dom];
            }
        }

        // ① 偏好域：捞出旧「当前背景」路径 + 素材进库
        NSMutableDictionary *assign = [NSMutableDictionary dictionary];   // loc -> path（首个命中为准）
        NSInteger recovered = 0;
        for (NSString *dom in domains) {
            NSDictionary *paths = LSBGOldDomainPaths(dom);
            for (NSString *key in paths) {
                NSString *p = paths[key];
                if (![fm fileExistsAtPath:p]) continue;
                LSBGLibAddExistingT(p);
                recovered++;
                NSString *loc = LSBGOldKeyLocation(key);
                if (!loc) loc = LSBGOldKeyLocation(p.stringByDeletingLastPathComponent.lastPathComponent);
                if (loc && !assign[loc]) assign[loc] = p;
            }
        }

        // ② 目录扫描：偏好没捞到时，把旧插件素材目录里的文件收进素材库
        NSArray *roots  = @[@"/var/mobile/Documents", @"/var/mobile/Library"];
        NSArray *kw     = @[@"锁屏", @"背景", @"通知", @"壁纸",
                            @"lockscreen", @"lockbg", @"notify", @"lsmv", @"lnb", @"wallpaper", @"background"];
        for (NSString *root in roots) {
            for (NSString *sub in [fm contentsOfDirectoryAtPath:root error:nil]) {
                NSString *low = sub.lowercaseString;
                BOOL hit = NO;
                for (NSString *k in kw) if ([low containsString:k]) { hit = YES; break; }
                if (!hit) continue;
                NSString *dir = [root stringByAppendingPathComponent:sub];
                BOOL isDir = NO;
                if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) continue;
                NSDirectoryEnumerator *e = [fm enumeratorAtPath:dir];
                NSString *f;
                NSInteger n = 0;
                while ((f = [e nextObject])) {
                    if (n >= 40) break;
                    if ([f hasPrefix:@"."]) continue;
                    if (![LSBGMediaExts() containsObject:f.pathExtension.lowercaseString]) continue;
                    LSBGLibAddExistingT([dir stringByAppendingPathComponent:f]);
                    n++;
                }
            }
        }

        // ③ 各处当前背景：只补空位
        NSMutableDictionary *cur = [NSMutableDictionary dictionaryWithContentsOfFile:kPlistPath];
        if (!cur) cur = [NSMutableDictionary dictionary];
        BOOL changed = NO;
        for (NSString *loc in assign) {
            NSString *key = [loc stringByAppendingString:@"Path"];
            NSString *have = cur[key];
            if ([have isKindOfClass:[NSString class]] && have.length) continue;
            NSString *p = assign[loc];
            if (![fm fileExistsAtPath:p]) continue;
            [cur setObject:p forKey:key];
            changed = YES;
            LSBGDiagLine([NSString stringWithFormat:@"收编旧插件%@背景 %@", loc, p.lastPathComponent]);
        }
        if (changed) [cur writeToFile:kPlistPath atomically:YES];
        if (recovered > 0) {
            LSBGHB(@{@"migrated": @(recovered), @"lastStage": @"old-notify-migrated"});
            LSBGDiagLine([NSString stringWithFormat:@"收编旧插件素材/背景：偏好命中 %ld 处", (long)recovered]);
        }
    } @catch (NSException *e) {}
}

#import "LSBGExtraScenes.h"

#pragma mark - 轮询 + 通知

static NSString *gLastTickCfgSig = nil;

static void LSBGTick(void) {
    @autoreleasepool {
        LSBGLoadConfig(NO);
        gTicks++;
        static NSTimeInterval lastHB = 0;
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        BOOL force = (now - lastHB >= 5.0);
        if (force) {
            lastHB = now;
            LSBGHB(@{@"ticks": @(gTicks),
                     @"winL": @(gWallWindow ? (double)gWallWindow.windowLevel : 0.0),
                     @"wpL": @(gProbeWpL), @"hsL": @(gProbeHsL),
                     @"wpCls": gProbeWpCls ?: @"-",
                     @"winHidden": @(gWallWindow ? gWallWindow.hidden : YES)});
        }

        // 2.5.2：先查背光（主动查询，不依赖会误触发的 hasBlankedScreen 通知）
        LSBGScreenDidBlank(!LSBGScreenIsOn());

        // 2.5.4：综合锁屏态——gLockActive（封面边沿，最早）|| isUILocked（兜底）。
        // 上锁时 gLockActive 先于 isUILocked 翻转，心跳据此立即挂载播放，治「显示慢半拍」；
        // 解锁时两者都早 NO，音频会话等立即停，无残留。
        BOOL locked = LSBGLockState(LSBGIsLocked());
        static BOOL lastLocked = NO;
        BOOL lockChanged = (locked != lastLocked);
        lastLocked = locked;

        // ① 锁屏整体背景
        LSBGApplyLock(locked);

        // ①-diag 2.4.0：锁屏态 dump iOS 16.5 真实视图树（每 3s，写 diag.plist）
        if (locked && gDebug) LSBGRunIOS16Diag();

        // ② 消息卡片 + 按钮：配置变化 / 锁屏状态变化立即刷；否则每 1s 兜底刷一次
        //   （锁屏通知、下拉通知中心、解锁横幅都会出现卡片，不区分锁屏状态）
        BOOL cfgChanged = gCfgSig && ![gCfgSig isEqualToString:gLastTickCfgSig];
        if (cfgChanged) gLastTickCfgSig = [gCfgSig copy];
        if (cfgChanged || lockChanged || now - gLastCardWalk >= 1.0) {
            gLastCardWalk = now;
            LSBGRefreshCards();
        }

        // ③ 桌面背景
        LSBGApplyHome(force);

        // ③b 壁纸层级探针：即使被盖住也每 2s 刷一次（否则诊断里 wpL/hsL 永远是 0，没法排查）
        static NSTimeInterval lastProbe = 0;
        if (now - lastProbe >= 2.0) { lastProbe = now; LSBGProbeWallpaperLevel(NULL, NULL, NULL, NULL); }

        LSBGApplyControl();
        LSBGReconcileMediaActivity();


        // ⑤ 钩子补装（类可能是懒加载的）
        static NSTimeInterval lastArm = 0;
        if (now - lastArm >= 2.0) { lastArm = now; LSBGArmAll(); }

        // ⑥ 挂钩状态心跳（诊断：类+方法 hook 装上没有、卡片类注册了几个）
        if (force) {
            NSMutableArray *hs = [NSMutableArray array];
            for (int i = 0; i < gHookCount; i++)
                [hs addObject:[NSString stringWithFormat:@"%@/%@",
                               NSStringFromClass(gHooks[i].cls), NSStringFromSelector(gHooks[i].sel)]];
            NSString *hookSig = [NSString stringWithFormat:@"n=%d btn=%d platter=%d csvc=%d [%@]",
                                 gHookCount, gBtnHooked ? 1 : 0,
                                 gPlatterClass ? 1 : 0, gCSVCClass ? 1 : 0,
                                 [hs componentsJoinedByString:@","]];
            static NSString *lastHookSig = nil;
            if (![lastHookSig isEqualToString:hookSig]) {
                lastHookSig = [hookSig copy];
                LSBGHB(@{@"hooks": hookSig});
            }
        }
    }
}

// 2.5.2：屏幕是否点亮——查 SBBacklightController 实时状态。
// ★ 2.5.1 教训：hasBlankedScreen 通知在 iOS16.5 上「锁屏瞬间」就发，误判为黑屏导致素材黑屏无声。
// 这里改为主动查询背光，且查不到一律返回 YES（当亮屏）——宁可漏停声音，绝不误停素材。
static BOOL LSBGScreenIsOn(void) {
    @try {
        Class cls = objc_getClass("SBBacklightController");
        if (!cls) return YES;
        id inst = ((id(*)(Class, SEL))objc_msgSend)(cls, @selector(sharedInstance));
        if (!inst) return YES;
        SEL cands[] = { @selector(isScreenOn), @selector(screenIsOn), @selector(backlightIsOn) };
        for (int i = 0; i < 3; i++) {
            if ([inst respondsToSelector:cands[i]])
                return ((BOOL(*)(id, SEL))objc_msgSend)(inst, cands[i]);
        }
    } @catch (NSException *e) {}
    return YES;   // 查不到 = 亮屏，保证素材永远正常显示
}

// 屏幕熄灭/点亮状态切换时才动作（心跳每 0.3s 调用，状态没变直接返回）
static void LSBGScreenDidBlank(BOOL blanked) {
    if (blanked == gScreenBlanked) return;
    gScreenBlanked = blanked;
    @try {
        if (blanked) {
            // 真·屏幕熄灭：停掉锁屏背景画面+声音、杀音频会话
            if ([gLockView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gLockView setActive:NO];
            if ([gWallView isKindOfClass:[LSBGVideoView class]]) [(LSBGVideoView *)gWallView setActive:NO];
            LSBGApplyControl(); LSBGReconcileMediaActivity();
            LSBGKillAudioSession();
        } else {
            // 点亮：恢复锁屏背景播放。2.5.3 加 gLockCoverMounted 复核——
            // 黑屏期间若已解锁摘除了素材，点亮时不能对着游离实例误播（残留声音）。
            if (LSBGLockState(LSBGIsLocked()) && gLockCoverMounted && gLockView.superview &&
                [gLockView isKindOfClass:[LSBGVideoView class]])
                [(LSBGVideoView *)gLockView setActive:YES];
        }
    } @catch (NSException *e) {}
    LSBGHB(@{@"lastStage": blanked ? @"screen-blanked" : @"screen-unblanked", @"hbAt": LSBGNow()});
}

static void LSBGStartNotifyWatch(void) {
    @try {
        int token = 0;
        notify_register_dispatch(kChangedNotify, &token, dispatch_get_main_queue(), ^(int t) {
            LSBGLoadConfig(YES);
            gLastTickCfgSig = nil;   // 强制下跳全刷
            LSBGRefreshCards();
            LSBGApplyLock(LSBGLockState(LSBGIsLocked()));
            LSBGApplyHome(NO);
            LSBGApplyControl(); LSBGReconcileMediaActivity();
            LSBGHB(@{@"notifyAt": LSBGNow()});
        });
        int rtoken = 0;
        notify_register_dispatch(kRebuildNotify, &rtoken, dispatch_get_main_queue(), ^(int t) {
            @try {
                if (gWallWindow) {
                    gWallWindow.hidden = YES;
                    LSBGRetireView(gWallView);
                }
                gWallWindow = nil;
                gWallView   = nil;
                gCurPath    = nil;
                gProbeFails = 0;
                // Explicit retirement before dropping the last media owner.
                LSBGRetireView(gLockView); LSBGRetireView(gCCView); gCCView=nil; gCCPath=nil;
                gLockCoverMounted=gLockPosterMounted=gLockWallMounted=NO;
                LSBGRefreshBackgroundActivity();
                // Lock scene is reconstructed only after the next state validation.
                if (gLockView && gLockView.superview) [gLockView removeFromSuperview];
                if ([gLockView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gLockView invalidateMedia];
                gLockView = nil;
                gLockCurPath = nil;
                LSBGLoadConfig(YES);
                LSBGApplyLock(LSBGLockState(LSBGIsLocked()));
                LSBGApplyHome(NO); LSBGApplyControl(); LSBGReconcileMediaActivity();
                LSBGHB(@{@"lastStage": @"rebuilt", @"rebuiltAt": LSBGNow(), @"ticks": @(gTicks)});
            } @catch (NSException *e) {}
        });
    } @catch (NSException *e) {}
}

#pragma mark - 入口

%ctor {
    @autoreleasepool {
        @try {
            [[NSFileManager defaultManager] createDirectoryAtPath:kFolder
                                      withIntermediateDirectories:YES attributes:nil error:nil];
            [[NSFileManager defaultManager] createDirectoryAtPath:LSBG_MEDIA_LIB_DIR
                                      withIntermediateDirectories:YES attributes:nil error:nil];

            // 老用户无缝升级：旧素材进素材库 + 旧「当前桌面背景」收编
            LSBGMigrateOldMedia();
            LSBGMigrateOldCurrentHome();
            LSBGMigrateOldNotify();   // 2.0.1：收编旧「锁屏背景通知」(lsmv) 的素材与各处当前背景

            @try {
                [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient
                                                 withOptions:AVAudioSessionCategoryOptionMixWithOthers
                                                       error:nil];
            } @catch (NSException *e) {}

            LSBGHB(@{@"loadedAt": LSBGNow(), @"version": kVersion, @"lastStage": @"ctor"});
            LSBGLoadConfig(YES);
            gLastTickCfgSig = [gCfgSig copy];
            LSBGStartNotifyWatch();

            NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
            NSOperationQueue *mq = [NSOperationQueue mainQueue];
            [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:mq
                         usingBlock:^(NSNotification *n) { gSBLifecycleInactive = YES; }];
            [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:mq
                         usingBlock:^(NSNotification *n) { gSBLifecycleInactive = YES; }];
            [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:mq
                         usingBlock:^(NSNotification *n) { gSBLifecycleInactive = NO; }];

            [[NSNotificationCenter defaultCenter] addObserverForName:AVAudioSessionInterruptionNotification
                                                             object:[AVAudioSession sharedInstance]
                                                              queue:mq
                                                         usingBlock:^(NSNotification *note) {
                @try {
                    NSDictionary *info = note.userInfo ?: @{};
                    NSInteger type = [info[AVAudioSessionInterruptionTypeKey] integerValue];
                    if (type == AVAudioSessionInterruptionTypeBegan) {
                        gInterrupted = YES;
                        LSBGKillAudioSession();
                        LSBGHB(@{@"lastStage": @"audio-interrupted"});
                    } else if (type == AVAudioSessionInterruptionTypeEnded) {
                        gInterrupted = NO;
                        LSBGHB(@{@"lastStage": @"interrupt-end"});
                    }
                } @catch (NSException *e) {}
            }];

            // GCD 主队列定时器（NSTimer 挂错 run loop 会永不触发——DesktopWallpaper 2.3.6 的教训）
            gPollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            dispatch_source_set_timer(gPollTimer, DISPATCH_TIME_NOW,
                                      (int64_t)(0.3 * NSEC_PER_SEC), (int64_t)(0.05 * NSEC_PER_SEC));
            dispatch_source_set_event_handler(gPollTimer, ^{ LSBGTick(); });
            dispatch_resume(gPollTimer);

            // 防安全模式：%ctor 时 SpringBoard 窗口体系未就绪，延后到 1.5s 做首次挂钩与应用
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @try {
                    LSBGArmAll();
                    LSBGLoadConfig(YES);
                    LSBGApplyLock(LSBGLockState(LSBGIsLocked()));
                    LSBGRefreshCards();
                    LSBGApplyHome(NO);
                } @catch (NSException *e) {}
            });
        } @catch (NSException *e) {
            LSBGHB(@{@"lastError": [e reason] ?: @"ctor-exception", @"lastStage": @"ctor-exception"});
        }
    }
}
