#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <math.h>

static NSString *const VSBPreferencesPath = @"/var/mobile/Library/Preferences/com.peng.vsblockscreen.plist";
static NSString *const VSBReloadNotification = @"com.peng.vsblockscreen.reload";
static inline NSString *VSBMediaDirectory(void) { return @"/var/mobile/Library/VSBLockScreen"; }
static inline NSDictionary *VSBReadPrefs(void) {
    id p = [NSDictionary dictionaryWithContentsOfFile:VSBPreferencesPath];
    return [p isKindOfClass:NSDictionary.class] ? p : @{};
}
static inline BOOL VSBSavePrefs(NSDictionary *p) {
    if (![p isKindOfClass:NSDictionary.class]) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:VSBPreferencesPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    if (![p writeToFile:VSBPreferencesPath atomically:YES]) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)VSBReloadNotification, NULL, NULL, YES);
    return YES;
}
static inline BOOL VSBBool(id v, BOOL fallback) {
    return [v isKindOfClass:NSNumber.class] ? [v boolValue] : fallback;
}
static inline float VSBVolume(id v) {
    double n = [v isKindOfClass:NSNumber.class] ? [v doubleValue] : 0.5;
    return isfinite(n) ? (float)fmax(0.0, fmin(1.0, n)) : 0.5f;
}
// Only direct regular non-symlink files in our private media directory.
static inline NSString *VSBManagedFile(id raw) {
    if (![raw isKindOfClass:NSString.class] || [raw length] == 0) return nil;
    NSString *path = raw;
    if (![path isEqualToString:path.stringByStandardizingPath] || ![path.stringByDeletingLastPathComponent isEqualToString:VSBMediaDirectory()]) return nil;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > 256LL*1024*1024) return nil;
    // /var itself is a system alias to /private/var on iOS; don't reject it.
    // Still reject redirected mobile data directories and the media directory.
    for (NSString *dir in @[@"/var/mobile", @"/var/mobile/Library", VSBMediaDirectory()]) {
        if (lstat(dir.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) return nil;
    }
    return path;
}
static inline NSString *VSBVideoPath(id raw) {
    NSString *p = VSBManagedFile(raw);
    NSString *ext = p.pathExtension.lowercaseString;
    return [@[@"mp4", @"mov", @"m4v"] containsObject:ext ?: @""] ? p : nil;
}
