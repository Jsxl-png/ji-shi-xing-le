#pragma once
#import <Foundation/Foundation.h>
#import <math.h>
#import <string.h>

// Shared public contract: independent project; no legacy domains or migration.
#define PM_PREFS_DOMAIN @"com.penggg.motionwallpaper"
#define PM_PREFS_NOTIFICATION "com.penggg.motionwallpaper/preferences.changed"
#define PM_MEDIA_DIRECTORY @"/var/mobile/Library/PengMotionWallpaper"
#define PM_PACKAGE_IDENTIFIER @"com.penggg.motionwallpaper"
#define PM_DISPLAY_NAME @"鹏的动态壁纸"
#define PM_AUTHOR @"鹏gg"
#define PM_VERSION @"0.1.1"
#define PM_BUILD @"2"

static NSString * const PMPreferenceDomain = PM_PREFS_DOMAIN;
static NSString * const PMPreferencesDomain = PM_PREFS_DOMAIN;
static NSString * const PMMediaDirectory = PM_MEDIA_DIRECTORY;
static NSString * const PMPreferencesChangedNotification = @PM_PREFS_NOTIFICATION;

static inline NSArray<NSString *> *PMScenes(void) {
    return @[@"notification", @"notificationOptions", @"notificationClear", @"lock", @"home", @"control"];
}
static inline BOOL PMIsScene(NSString *scene) {
    return [scene isKindOfClass:NSString.class] && [PMScenes() containsObject:scene];
}
static inline NSString *PMKey(NSString *scene, NSString *suffix) {
    return PMIsScene(scene) ? [scene stringByAppendingString:suffix] : nil;
}
static inline NSDictionary<NSString *, id> *PMDefaultPreferences(void) {
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithObject:@NO forKey:@"Enabled"];
    for (NSString *scene in PMScenes()) {
        values[PMKey(scene, @"Enabled")] = @NO;
        values[PMKey(scene, @"VideoPath")] = @"";
        values[PMKey(scene, @"SoundEnabled")] = @NO;
        values[PMKey(scene, @"Volume")] = @0.5;
        values[PMKey(scene, @"Library")] = @[]; // entries: { path: string, name: string }
    }
    return values;
}
static inline double PMClampedVolume(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0.5;
    double number = [value doubleValue];
    return isfinite(number) ? fmax(0.0, fmin(1.0, number)) : 0.5;
}
// Lexical check for UI/import/delete callers. Runtime additionally opens with
// O_NOFOLLOW and verifies canonical components, regular-file type and ownership.
static inline BOOL PMPathIsInMediaDirectory(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length || path.length > 4096) return NO;
    const char *bytes = path.UTF8String;
    if (!bytes || strlen(bytes) != [path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return NO;
    if (![path isEqualToString:path.stringByStandardizingPath]) return NO;
    return [path.stringByDeletingLastPathComponent isEqualToString:PM_MEDIA_DIRECTORY] &&
        path.lastPathComponent.length > 0;
}
