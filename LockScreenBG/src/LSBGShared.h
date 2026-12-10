// LSBGShared.h — 锁屏背景通知·合集 2.0 配置常量（tweak 与设置面板共用）
#ifndef LSBG_SHARED_H
#define LSBG_SHARED_H

// ===== 配置域 =====
#define LSBG_PREFS_DOMAIN_C      "com.wxk.lockscreenbg"
#define LSBG_CHANGED_NOTIFICATION_C "com.wxk.lockscreenbg/changed"
#define LSBG_REBUILD_NOTIFICATION_C "com.wxk.lockscreenbg/rebuild"
#define LSBG_PREFS_DOMAIN        @"com.wxk.lockscreenbg"

// ===== 路径 =====
#define LSBG_MEDIA_ROOT  @"/var/mobile/Documents/桌面壁纸"
#define LSBG_DIAG_FILE   @"/var/mobile/Documents/桌面壁纸/diag.plist"
#define LSBG_DYLIB_PATH LSBGInstalledPath(@"/Library/MobileSubstrate/DynamicLibraries/LockScreenBG.dylib")
#define LSBG_FILTER_PLIST LSBGInstalledPath(@"/Library/MobileSubstrate/DynamicLibraries/LockScreenBG.plist")

#pragma mark - 偏好键（每处位置：启用 / 声音 / 当前素材路径）
// 消息背景（锁屏/横幅通知卡片）
#define LSBG_KEY_MSG_ENABLED @"msgEnabled"
#define LSBG_KEY_MSG_SOUND   @"msgSound"
#define LSBG_KEY_MSG_PATH    @"msgPath"
// 选项按钮背景（通知左滑「选项」按钮）
#define LSBG_KEY_OPT_ENABLED @"optEnabled"
#define LSBG_KEY_OPT_SOUND   @"optSound"
#define LSBG_KEY_OPT_PATH    @"optPath"
// 清除按钮背景（通知左滑「清除」按钮 + 列表清除按钮）
#define LSBG_KEY_CLR_ENABLED @"clrEnabled"
#define LSBG_KEY_CLR_SOUND   @"clrSound"
#define LSBG_KEY_CLR_PATH    @"clrPath"
// 锁屏整体背景（动态壁纸）
#define LSBG_KEY_LOCK_ENABLED @"lockEnabled"
#define LSBG_KEY_LOCK_SOUND   @"lockSound"
#define LSBG_KEY_LOCK_PATH    @"lockPath"
#define LSBG_KEY_LOCK_OPACITY @"lockOpacity"   // 0.0 ~ 1.0（默认 1.0；2.0.2 新增，直射 alpha）
// 桌面背景（主屏壁纸）
#define LSBG_KEY_HOME_ENABLED @"homeEnabled"
#define LSBG_KEY_HOME_SOUND   @"homeSound"
#define LSBG_KEY_HOME_VOLUME  @"homeVolume"   // 0.0 ~ 1.0（默认 1.0）
#define LSBG_KEY_HOME_PATH    @"homePath"

// 2.6.0：总开关——一键关闭五处背景与全部声音（默认开；关闭时所有 enabled 强制失效）
#define LSBG_KEY_MASTER_ENABLED @"masterEnabled"

#define LSBG_KEY_CC_ENABLED @"controlEnabled"
#define LSBG_KEY_CC_SOUND @"controlSound"
#define LSBG_KEY_CC_PATH @"controlPath"

#define LSBG_KEY_DEBUG @"debug"

#pragma mark - 素材库（设置面板侧管理：记录 / 命名 / 切换 / 替换）
#define LSBG_MEDIA_LIB_DIR @"/var/mobile/Documents/桌面壁纸/素材库"
#define LSBG_LIB_FILE      @"/var/mobile/Documents/桌面壁纸/素材库.plist"

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#if LSBG_NATIVE_ROOTHIDE
#import <roothide.h>
#endif
static inline NSString *LSBGInstalledPath(NSString *path) {
#if LSBG_NATIVE_ROOTHIDE
    return jbroot(path);
#else
    return [@"/var/jb" stringByAppendingString:path];
#endif
}

#include <math.h>
static inline BOOL LSBGBoolValue(id v, BOOL fallback) {
    @try {
        if ([v isKindOfClass:NSNumber.class]) {
            double d = [v doubleValue];
            return isfinite(d) && (d == 0 || d == 1) ? (d == 1) : fallback;
        }
        if ([v isKindOfClass:NSString.class]) {
            NSString *s = [[v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
            if ([@[@"1", @"true", @"yes"] containsObject:s]) return YES;
            if ([@[@"0", @"false", @"no"] containsObject:s]) return NO;
        }
    } @catch (__unused NSException *e) {}
    return fallback;
}
#endif
#endif
