#import "PVWShared.h"
#import <CoreFoundation/CoreFoundation.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <math.h>
#include <errno.h>

NSString * const PVWPreferencesDomain = @"com.penggg.videowallpapers";
NSString * const PVWPreferencesChangedNotification = @"com.penggg.videowallpapers/preferences.changed";
NSString * const PVWLibraryChangedNotification = @"com.penggg.videowallpapers/library.changed";
NSString * const PVWErrorDomain = @"com.penggg.videowallpapers.error";
NSUInteger const PVWMaximumEntries = 128;
unsigned long long const PVWMaximumVideoBytes = 250ULL * 1024 * 1024;
unsigned long long const PVWMaximumLibraryBytes = 2ULL * 1024 * 1024 * 1024;
NSTimeInterval const PVWMinimumDuration = 0.001;
NSTimeInterval const PVWMaximumDuration = 1800;
NSUInteger const PVWMaximumDimension = 4096;

NSError *PVWError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:PVWErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey:message ?: @"操作失败"}];
}
NSString *PVWLibraryRoot(void) {
    // User data is intentionally outside the jailbreak prefix, for BOTH schemes.
    return @"/var/mobile/Library/Preferences/com.penggg.videowallpapers.media";
}
BOOL PVWIsValidVideoID(NSString *identifier) {
    if (![identifier isKindOfClass:NSString.class] || identifier.length != 36) return NO;
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:identifier];
    return uuid && [[uuid.UUIDString lowercaseString] isEqualToString:identifier];
}
static NSDictionary *PVWDefaults(void) {
    return @{@"Enabled":@NO,@"LockEnabled":@NO,@"HomeEnabled":@NO,
             @"LockVideoID":@"",@"HomeVideoID":@"",
             @"LockSoundEnabled":@NO,@"HomeSoundEnabled":@NO,
             @"LockVolume":@0.35,@"HomeVolume":@0.35};
}
static id PVWSanitize(NSString *key, id value) {
    if ([key hasSuffix:@"VideoID"]) {
        return [value isKindOfClass:NSString.class] && ([(NSString *)value length] == 0 || PVWIsValidVideoID(value)) ? value : nil;
    }
    if (![value isKindOfClass:NSNumber.class]) return nil;
    double n = [value doubleValue];
    if (!isfinite(n)) return nil;
    if ([key hasSuffix:@"Volume"]) return n >= 0 && n <= 1 ? @(n) : nil;
    return (n == 0 || n == 1) ? @([value boolValue]) : nil;
}
NSDictionary *PVWReadPreferences(void) {
    CFStringRef domain = (__bridge CFStringRef)PVWPreferencesDomain;
    CFPreferencesSynchronize(domain, CFSTR("mobile"), kCFPreferencesAnyHost);
    NSMutableDictionary *result = [PVWDefaults() mutableCopy];
    for (NSString *key in PVWDefaults()) {
        id raw = CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef)key, domain, CFSTR("mobile"), kCFPreferencesAnyHost));
        id value = PVWSanitize(key, raw);
        if (value) result[key] = value;
    }
    return [result copy];
}
BOOL PVWWritePreferences(NSDictionary *changes, NSError **error) {
    if (![changes isKindOfClass:NSDictionary.class] || !changes.count || changes.count > PVWDefaults().count) {
        if (error) *error = PVWError(1,@"设置内容无效"); return NO;
    }
    NSMutableDictionary *checked = [NSMutableDictionary dictionary];
    for (id key in changes) {
        if (![key isKindOfClass:NSString.class] || !PVWDefaults()[key] || !PVWSanitize(key, changes[key])) {
            if (error) *error = PVWError(2,@"设置值或视频标识无效"); return NO;
        }
        checked[key] = PVWSanitize(key, changes[key]);
    }
    CFStringRef domain = (__bridge CFStringRef)PVWPreferencesDomain;
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)checked, NULL, domain, CFSTR("mobile"), kCFPreferencesAnyHost);
    if (!CFPreferencesSynchronize(domain, CFSTR("mobile"), kCFPreferencesAnyHost)) {
        if (error) *error = PVWError(3,@"无法保存设置，请检查偏好目录权限"); return NO;
    }
    NSDictionary *readback = PVWReadPreferences();
    for (NSString *key in checked) {
        if (![checked[key] isEqual:readback[key]]) {
            if (error) *error = PVWError(4,@"设置保存后校验失败"); return NO;
        }
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)PVWPreferencesChangedNotification, NULL, NULL, YES);
    return YES;
}
static BOOL PVWRealDirectory(NSString *path) {
    struct stat st; return lstat(path.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode);
}
BOOL PVWLibraryDirectoriesAreSafe(void) {
    NSString *root = PVWLibraryRoot();
    return PVWRealDirectory(root) && PVWRealDirectory([root stringByAppendingPathComponent:@"Media"]) &&
        PVWRealDirectory([root stringByAppendingPathComponent:@"Posters"]) && PVWRealDirectory([root stringByAppendingPathComponent:@"Staging"]);
}
BOOL PVWEnsureLibraryDirectories(NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *relative in @[@"",@"Media",@"Posters",@"Staging"]) {
        NSString *path = relative.length ? [PVWLibraryRoot() stringByAppendingPathComponent:relative] : PVWLibraryRoot();
        struct stat st;
        if (lstat(path.fileSystemRepresentation,&st) == 0) {
            if (!S_ISDIR(st.st_mode) || S_ISLNK(st.st_mode)) { if(error)*error=PVWError(10,@"素材目录不是安全的普通目录"); return NO; }
        } else if (errno != ENOENT || ![fm createDirectoryAtPath:path withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0755} error:error]) {
            if(error && !*error)*error=PVWError(11,@"无法创建素材目录"); return NO;
        }
    }
    return PVWLibraryDirectoriesAreSafe();
}
static NSData *PVWReadSmallRegularFile(NSString *path, NSUInteger limit, NSError **error) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    if (fd < 0) { if(error)*error=PVWError(errno, @"无法读取素材索引"); return nil; }
    struct stat st; BOOL safe = fstat(fd,&st)==0 && S_ISREG(st.st_mode) && st.st_size>0 && (unsigned long long)st.st_size<=limit;
    if(!safe){close(fd);if(error)*error=PVWError(12,@"素材索引类型或大小无效");return nil;}
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
    NSUInteger offset=0;
    while(offset<data.length) {
        ssize_t n=read(fd,(uint8_t *)data.mutableBytes+offset,data.length-offset);
        if(n<0 && errno==EINTR)continue;
        if(n<=0){close(fd);if(error)*error=PVWError(13,@"素材索引读取不完整");return nil;}
        offset+=(NSUInteger)n;
    }
    uint8_t tail; ssize_t more=read(fd,&tail,1); close(fd);
    if(more!=0){if(error)*error=PVWError(14,@"素材索引在读取中发生变化");return nil;}
    return data;
}
static BOOL PVWNumberInRange(id n, double lo, double hi) {
    return [n isKindOfClass:NSNumber.class] && isfinite([n doubleValue]) && [n doubleValue]>=lo && [n doubleValue]<=hi;
}
NSArray<NSDictionary *> *PVWValidatedEntries(NSArray *entries, NSError **error) {
    if (![entries isKindOfClass:NSArray.class] || entries.count>PVWMaximumEntries) {
        if(error)*error=PVWError(16,@"素材索引记录集合无效或超出数量上限");return nil;
    }
    NSMutableSet *ids=[NSMutableSet set];NSMutableArray *checked=[NSMutableArray array];unsigned long long total=0;
    for(id item in entries) {
        NSString *identifier=nil,*filename=nil,*poster=nil,*title=nil;
        if(![item isKindOfClass:NSDictionary.class])goto invalid;
        identifier=item[@"ID"];filename=item[@"Filename"];poster=item[@"PosterFilename"];title=item[@"Title"];
        if(!PVWIsValidVideoID(identifier) || [ids containsObject:identifier] || ![filename isKindOfClass:NSString.class] || ![title isKindOfClass:NSString.class] || title.length>120)goto invalid;
        if(![@[@"mp4",@"mov",@"m4v"] containsObject:filename.pathExtension] || ![[filename stringByDeletingPathExtension] isEqualToString:identifier])goto invalid;
        if(![poster isKindOfClass:NSString.class] || ![poster isEqualToString:[identifier stringByAppendingString:@".jpg"]])goto invalid;
        if(!PVWNumberInRange(item[@"Bytes"],1,(double)PVWMaximumVideoBytes) || !PVWNumberInRange(item[@"Duration"],PVWMinimumDuration,PVWMaximumDuration) ||
           !PVWNumberInRange(item[@"Width"],1,PVWMaximumDimension) || !PVWNumberInRange(item[@"Height"],1,PVWMaximumDimension) ||
           !PVWNumberInRange(item[@"PosterTime"],0,[item[@"Duration"] doubleValue]) || ![item[@"CreatedAt"] isKindOfClass:NSDate.class])goto invalid;
        total += [item[@"Bytes"] unsignedLongLongValue];if(total>PVWMaximumLibraryBytes)goto invalid;
        [ids addObject:identifier];[checked addObject:[item copy]];
        continue;
invalid:
        if(error)*error=PVWError(17,@"素材索引含有无效记录，已停止读取以保护原文件");return nil;
    }
    return [checked copy];
}
NSArray<NSDictionary *> *PVWReadLibraryEntries(NSError **error) {
    NSString *root=PVWLibraryRoot(); struct stat st;
    if(lstat(root.fileSystemRepresentation,&st)!=0 && errno==ENOENT)return @[];
    if(!PVWLibraryDirectoriesAreSafe()){if(error)*error=PVWError(15,@"素材目录不安全或不可读取");return nil;}
    NSString *path=[root stringByAppendingPathComponent:@"Library.plist"];
    if(lstat(path.fileSystemRepresentation,&st)!=0 && errno==ENOENT)return @[];
    NSData *data=PVWReadSmallRegularFile(path,512*1024,error);if(!data)return nil;
    id doc=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:error];
    if(![doc isKindOfClass:NSDictionary.class] || ![doc[@"Schema"] isEqual:@1]){
        if(error)*error=PVWError(16,@"素材索引格式不受支持");return nil;
    }
    return PVWValidatedEntries(doc[@"Entries"],error);
}
static NSURL *PVWRegularOwnedURL(NSString *folder,NSString *filename,unsigned long long maximum,unsigned long long exact) {
    if(!PVWLibraryDirectoriesAreSafe() || ![filename isEqualToString:filename.lastPathComponent])return nil;
    NSString *path=[[PVWLibraryRoot() stringByAppendingPathComponent:folder] stringByAppendingPathComponent:filename];
    struct stat st;
    if(lstat(path.fileSystemRepresentation,&st)!=0 || !S_ISREG(st.st_mode) || S_ISLNK(st.st_mode) || st.st_size<=0 ||
       (unsigned long long)st.st_size>maximum || (exact && (unsigned long long)st.st_size!=exact) || st.st_nlink!=1)return nil;
    return [NSURL fileURLWithPath:path];
}
NSURL *PVWVideoURLForID(NSString *identifier) {
    if(!PVWIsValidVideoID(identifier))return nil;
    NSArray *entries=PVWReadLibraryEntries(NULL);if(!entries)return nil;
    for(NSDictionary *entry in entries)if([entry[@"ID"] isEqualToString:identifier])
        return PVWRegularOwnedURL(@"Media",entry[@"Filename"],PVWMaximumVideoBytes,[entry[@"Bytes"] unsignedLongLongValue]);
    return nil;
}
NSURL *PVWPosterURLForID(NSString *identifier) {
    if(!PVWIsValidVideoID(identifier))return nil;
    NSArray *entries=PVWReadLibraryEntries(NULL);if(!entries)return nil;
    for(NSDictionary *entry in entries)if([entry[@"ID"] isEqualToString:identifier])
        return PVWRegularOwnedURL(@"Posters",entry[@"PosterFilename"],2*1024*1024,0);
    return nil;
}
