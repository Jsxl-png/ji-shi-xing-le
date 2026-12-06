#import "PMStore.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

NSString * const PMMediaDirectory = @"/var/mobile/Library/PengMotionWallpaper";
static NSString * const PMPlist = @"/var/mobile/Library/Preferences/com.penggg.motionwallpaper.plist";
static NSError *PMError(NSString *text) {
    return [NSError errorWithDomain:@"com.penggg.motionwallpaper.preferences" code:1
                          userInfo:@{NSLocalizedDescriptionKey:text}];
}
NSArray<NSString *> *PMScenes(void) {
    return @[@"notification", @"notificationOptions", @"notificationClear", @"lock", @"home", @"control"];
}
NSString *PMSceneTitle(NSString *scene) {
    return @{@"notification":@"消息背景", @"notificationOptions":@"选项背景",
             @"notificationClear":@"清除背景", @"lock":@"锁屏背景", @"home":@"主屏幕背景",
             @"control":@"控制中心背景"}[scene] ?: @"视频";
}
NSString *PMKey(NSString *scene, NSString *suffix) { return [scene stringByAppendingString:suffix]; }
NSDictionary *PMDefaults(void) {
    NSMutableDictionary *d = [@{@"Enabled":@NO} mutableCopy];
    for (NSString *s in PMScenes()) {
        d[PMKey(s,@"Enabled")] = @NO; d[PMKey(s,@"VideoPath")] = @"";
        d[PMKey(s,@"SoundEnabled")] = @NO; d[PMKey(s,@"Volume")] = @0.5;
        d[PMKey(s,@"Library")] = @[];
    }
    return d;
}
static BOOL PMOwnedPath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || ![path isEqual:path.stringByStandardizingPath] ||
        ![path.stringByDeletingLastPathComponent isEqual:PMMediaDirectory]) return NO;
    NSString *ext = path.pathExtension.lowercaseString;
    return [@[@"mov",@"mp4",@"m4v"] containsObject:ext] &&
        [[NSUUID alloc] initWithUUIDString:path.lastPathComponent.stringByDeletingPathExtension] != nil;
}
// /var -> /private/var is Apple's normal filesystem alias. Only that exact
// system alias is allowed; the media directory and remaining ancestors may not be symlinks.
static BOOL PMDirectory(BOOL create, NSError **error) {
    NSString *current = @"";
    for (NSString *part in PMMediaDirectory.pathComponents) {
        current = [current stringByAppendingPathComponent:part];
        struct stat st;
        if (lstat(current.fileSystemRepresentation, &st) != 0) {
            if (errno == ENOENT && create && [current isEqual:PMMediaDirectory] &&
                mkdir(current.fileSystemRepresentation,0755) == 0) continue;
            if (error) *error = PMError(@"无法访问视频目录，请检查目录和权限。"); return NO;
        }
        if ([current isEqualToString:@"/var"] && S_ISLNK(st.st_mode)) {
            char target[64] = {0};
            ssize_t length = readlink("/var",target,sizeof(target)-1);
            if (length > 0 && (strcmp(target,"/private/var") == 0 || strcmp(target,"private/var") == 0) && stat("/var",&st) == 0 && S_ISDIR(st.st_mode)) continue;
        }
        if (!S_ISDIR(st.st_mode) || S_ISLNK(st.st_mode)) {
            if (error) *error = PMError(@"视频目录或上级路径不是安全的真实目录。"); return NO;
        }
    }
    return YES;
}
static BOOL PMUnlinkOwned(NSString *path) {
    if (!PMOwnedPath(path) || !PMDirectory(NO,NULL)) return NO;
    int directory = open(PMMediaDirectory.fileSystemRepresentation,O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (directory < 0) return NO;
    struct stat st;
    int result = fstatat(directory,path.lastPathComponent.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW);
    BOOL ok = result < 0 && errno == ENOENT;
    if (result == 0 && S_ISREG(st.st_mode) && !S_ISLNK(st.st_mode))
        ok = unlinkat(directory,path.lastPathComponent.fileSystemRepresentation,0) == 0;
    close(directory); return ok;
}
// Validate an existing legacy backing file without treating it as the live
// preferences source: a fixed pathname need not name the effective CF domain.
static BOOL PMValidateBackingFile(NSError **error) {
    struct stat st;
    if (lstat(PMPlist.fileSystemRepresentation,&st) != 0) {
        if (errno == ENOENT) return YES;
        if (error) *error = PMError(@"无法检查设置文件，请检查权限。"); return NO;
    }
    if (!S_ISREG(st.st_mode) || S_ISLNK(st.st_mode)) {
        if (error) *error = PMError(@"设置文件不是普通文件，已停止读写。"); return NO;
    }
    NSData *data = [NSData dataWithContentsOfFile:PMPlist options:0 error:error];
    if (!data) return NO;
    id disk = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:error];
    if (![disk isKindOfClass:NSDictionary.class]) {
        if (error && !*error) *error = PMError(@"设置文件已损坏，未覆盖原文件。请备份后修复。"); return NO;
    }
    return YES;
}
static NSDictionary *PMCopyStoredPreferences(NSError **error) {
    CFStringRef domain = CFSTR("com.penggg.motionwallpaper");
    // Every read and write uses this exact app/user/host tuple, as does runtime.
    if (!CFPreferencesSynchronize(domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)) {
        if (error) *error = PMError(@"无法同步读取设置。未把读取失败当成默认关闭，请稍后重试。"); return nil;
    }
    id stored = CFBridgingRelease(CFPreferencesCopyMultiple(NULL,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
    if (![stored isKindOfClass:NSDictionary.class]) {
        if (error) *error = PMError(@"无法回读设置服务，未覆盖已有配置。"); return nil;
    }
    return stored;
}
static NSMutableDictionary *PMLoad(NSError **error) {
    if (!PMValidateBackingFile(error)) return nil;
    NSDictionary *stored = PMCopyStoredPreferences(error); if (!stored) return nil;
    NSDictionary *defaults = PMDefaults();
    NSMutableDictionary *values = [defaults mutableCopy];
    [values addEntriesFromDictionary:stored];
    // Normalize only our exact keys; unknown keys are preserved, never migrated.
    for (NSString *key in defaults) {
        id fallback = defaults[key], value = values[key];
        if (![value isKindOfClass:[fallback class]] &&
            !([fallback isKindOfClass:NSNumber.class] && [value isKindOfClass:NSNumber.class]) &&
            !([fallback isKindOfClass:NSString.class] && [value isKindOfClass:NSString.class]) &&
            !([fallback isKindOfClass:NSArray.class] && [value isKindOfClass:NSArray.class])) values[key] = fallback;
    }
    return values;
}
static NSSet<NSString *> *PMReferences(NSDictionary *values) {
    NSMutableSet *referenced = [NSMutableSet set];
    for (NSString *scene in PMScenes()) {
        id active = values[PMKey(scene,@"VideoPath")];
        if ([active isKindOfClass:NSString.class]) [referenced addObject:active];
        id list = values[PMKey(scene,@"Library")];
        if ([list isKindOfClass:NSArray.class]) for (id item in list)
            if ([item isKindOfClass:NSDictionary.class] && [item[@"path"] isKindOfClass:NSString.class]) [referenced addObject:item[@"path"]];
    }
    return referenced;
}
@implementation PMStore
+ (NSDictionary *)read:(NSError **)error { @synchronized(self) { return [PMLoad(error) copy]; } }
+ (BOOL)write:(NSDictionary *)changes error:(NSError **)error {
    @synchronized(self) {
        if (!PMValidateBackingFile(error)) return NO;
        NSDictionary *before = PMCopyStoredPreferences(error); if (!before) return NO;
        // One daemon transaction, followed by an exact read-back. A successful
        // synchronize alone is not proof that all requested values were saved.
        CFStringRef domain = CFSTR("com.penggg.motionwallpaper");
        CFPreferencesSetMultiple((__bridge CFDictionaryRef)changes,NULL,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
        BOOL synchronized = CFPreferencesSynchronize(domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
        NSDictionary *saved = synchronized ? PMCopyStoredPreferences(NULL) : nil;
        BOOL verified = saved != nil;
        for (NSString *key in changes) if (![saved[key] isEqual:changes[key]]) verified = NO;
        if (!verified) {
            NSMutableDictionary *restore = [NSMutableDictionary dictionary];
            NSMutableArray *remove = [NSMutableArray array];
            for (NSString *key in changes) {
                if (before[key]) restore[key] = before[key]; else [remove addObject:key];
            }
            CFPreferencesSetMultiple((__bridge CFDictionaryRef)restore,(__bridge CFArrayRef)remove,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
            BOOL rolledBack = CFPreferencesSynchronize(domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
            NSDictionary *restored = rolledBack ? PMCopyStoredPreferences(NULL) : nil;
            rolledBack = restored != nil;
            for (NSString *key in changes) {
                if (before[key] ? ![restored[key] isEqual:before[key]] : restored[key] != nil) rolledBack = NO;
            }
            if (error) *error = PMError(rolledBack ? @"设置未能完整保存，已恢复原配置。请检查权限后重试。" : @"设置保存和恢复未能确认。请保留视频文件，不要反复导入；重新打开设置检查。");
            return NO;
        }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFSTR("com.penggg.motionwallpaper/preferences.changed"),NULL,NULL,true);
        return YES;
    }
}
+ (BOOL)readable:(NSString *)path {
    if (!PMOwnedPath(path) || !PMDirectory(NO,NULL)) return NO;
    struct stat st;
    return lstat(path.fileSystemRepresentation,&st) == 0 && S_ISREG(st.st_mode) &&
        !S_ISLNK(st.st_mode) && st.st_size > 0 && access(path.fileSystemRepresentation,R_OK) == 0;
}
+ (NSArray<NSDictionary *> *)library:(NSDictionary *)values scene:(NSString *)scene {
    NSMutableArray *result = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
    id list = values[PMKey(scene,@"Library")];
    if ([list isKindOfClass:NSArray.class]) for (id entry in list) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSString *path = entry[@"path"];
        if (!PMOwnedPath(path) || [seen containsObject:path]) continue;
        id name = entry[@"name"];
        if (![name isKindOfClass:NSString.class] || ![name length]) name = path.lastPathComponent;
        [result addObject:@{@"path":path,@"name":name}]; [seen addObject:path];
    }
    id active = values[PMKey(scene,@"VideoPath")];
    if (PMOwnedPath(active) && ![seen containsObject:active])
        [result addObject:@{@"path":active,@"name":[active lastPathComponent]}];
    return result;
}
+ (BOOL)select:(NSString *)path scene:(NSString *)scene error:(NSError **)error {
    @synchronized(self) {
        NSDictionary *values = PMLoad(error); if (!values) return NO;
        BOOL listed = NO;
        for (NSDictionary *entry in [self library:values scene:scene]) if ([entry[@"path"] isEqual:path]) listed = YES;
        if (!listed || ![self readable:path]) {
            if (error) *error = PMError(@"视频已丢失或无法读取，请重新导入。"); return NO;
        }
        return [self write:@{PMKey(scene,@"VideoPath"):path} error:error];
    }
}
+ (BOOL)removePaths:(NSSet<NSString *> *)paths scene:(NSString *)scene error:(NSError **)error {
    @synchronized(self) {
        NSMutableDictionary *values = PMLoad(error); if (!values) return NO;
        NSMutableArray *kept = [NSMutableArray array];
        for (NSDictionary *entry in [self library:values scene:scene])
            if (![paths containsObject:entry[@"path"]]) [kept addObject:entry];
        NSMutableDictionary *changes = [@{PMKey(scene,@"Library"):kept} mutableCopy];
        if ([paths containsObject:values[PMKey(scene,@"VideoPath")]]) changes[PMKey(scene,@"VideoPath")] = @"";
        if (![self write:changes error:error]) return NO;
        // Reference decisions use a fresh, verified live-domain snapshot, never
        // the pre-commit view or the legacy plist. Failure preserves disk data.
        values = PMLoad(error); if (!values) return NO;
        for (NSString *key in changes) if (![values[key] isEqual:changes[key]]) {
            if (error) *error = PMError(@"素材库发生变化，已保留磁盘文件，请刷新后重试。");
            return NO;
        }
        NSSet *referenced = PMReferences(values);
        BOOL ok = YES;
        for (NSString *path in paths) {
            if (!PMOwnedPath(path) || [referenced containsObject:path] || !PMDirectory(NO,NULL)) continue;
            if (!PMUnlinkOwned(path)) ok = NO;
        }
        if (!ok && error) *error = PMError(@"素材库已更新，但部分磁盘文件无法删除（可能是权限问题）。");
        return ok;
    }
}

+ (void)importURL:(NSURL *)url name:(NSString *)name scene:(NSString *)scene completion:(void (^)(NSError *))completion {
    void (^finish)(NSError *) = ^(NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ completion(error); }); };
    if (!url.isFileURL || ![PMScenes() containsObject:scene]) { finish(PMError(@"未提供本地视频文件。")); return; }
    NSError *error = nil;
    if (!PMDirectory(YES,&error)) { finish(error); return; }
    NSString *ext = url.pathExtension.lowercaseString;
    if (![@[@"mov",@"mp4",@"m4v"] containsObject:ext]) ext = @"mov";
    NSString *path = [PMMediaDirectory stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:ext]];
    int input = open(url.path.fileSystemRepresentation,O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    struct stat st;
    if (input < 0 || fstat(input,&st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > 1024LL*1024*1024) {
        if (input >= 0) close(input);
        finish(PMError(@"请选择可读取的普通视频文件，大小需在 0 至 1 GB 之间。")); return;
    }
    int directory = open(PMMediaDirectory.fileSystemRepresentation,O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    int output = directory < 0 ? -1 : openat(directory,path.lastPathComponent.fileSystemRepresentation,O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW,0600);
    if (directory >= 0) close(directory);
    if (output < 0) { close(input); finish(PMError(@"无法创建视频副本，请检查存储空间和目录权限。")); return; }
    BOOL ok = YES; char buffer[65536]; long long total = 0;
    for (;;) {
        ssize_t count = read(input,buffer,sizeof(buffer));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { ok = NO; break; } if (!count) break;
        total += count; if (total > 1024LL*1024*1024) { ok = NO; break; }
        ssize_t offset = 0;
        while (offset < count) {
            ssize_t n = write(output,buffer+offset,(size_t)(count-offset));
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) { ok = NO; break; } offset += n;
        }
        if (!ok) break;
    }
    close(input);
    if (fsync(output) != 0 || fchmod(output,0644) != 0) ok = NO;
    if (close(output) != 0) ok = NO;
    if (!ok || total == 0) { PMUnlinkOwned(path); finish(PMError(@"复制视频失败，请检查可用存储空间后重试。")); return; }
    // iOS 15+ asynchronous track loading, not deprecated synchronous asset.tracks.
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *loadError) {
        if (loadError || tracks.count == 0) {
            PMUnlinkOwned(path);
            finish(PMError(@"文件没有可读取的视频轨道，可能已损坏、受保护或格式不支持。")); return;
        }
        NSError *commitError = nil;
        @synchronized(self) {
            NSDictionary *values = PMLoad(&commitError);
            if (values) {
                NSMutableArray *list = [[self library:values scene:scene] mutableCopy];
                NSString *safeName = [name.lastPathComponent stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (!safeName.length) safeName = @"导入的视频";
                if (safeName.length > 160) safeName = [safeName substringToIndex:160];
                [list addObject:@{@"path":path,@"name":safeName}];
                BOOL committed = [self write:@{PMKey(scene,@"Library"):list, PMKey(scene,@"VideoPath"):path} error:&commitError];
                if (!committed && !commitError) commitError = PMError(@"视频已复制，但导入记录未能保存。请检查权限后重试。");
            } else if (!commitError) {
                commitError = PMError(@"视频已复制，但无法读取原设置，未报告导入成功。");
            }
        }
        // Commit/rollback may be uncertain even if a later local read omits
        // the path. Preserve this owned copy for diagnosis/recovery; never
        // delete potentially referenced media on a failed preference write.
        finish(commitError);
    }];
}
@end
