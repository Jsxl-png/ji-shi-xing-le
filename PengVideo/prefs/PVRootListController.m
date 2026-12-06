#import "PVRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <ImageIO/ImageIO.h>
#import <fcntl.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <unistd.h>
#import <stdio.h>
#import <errno.h>
#import <math.h>

static NSString * const PVPreferencesPath = @"/var/mobile/Library/Preferences/com.penggg.lockvideo.plist";
static NSString * const PVVideoDirectory = @"/var/mobile/Library/PengLockVideo";
static NSString * const PVErrorDomain = @"com.penggg.lockvideo.import";

static NSDictionary *PVDefaults(void) {
    return @{@"enabled": @YES, @"lockEnabled": @YES, @"homeEnabled": @YES, @"controlEnabled": @YES,
             @"lockVolume": @0.0f, @"homeVolume": @0.0f, @"controlVolume": @0.0f,
             @"lockSoundEnabled": @NO, @"homeSoundEnabled": @NO, @"controlSoundEnabled": @NO,
             @"lockPath": @"", @"homePath": @"", @"controlPath": @"",
             @"notificationEnabled": @NO, @"notificationVideoPath": @"",
             @"notificationSoundEnabled": @NO, @"notificationVolume": @0.0f,
             @"notificationOptionsEnabled": @NO, @"notificationOptionsVideoPath": @"",
             @"notificationOptionsSoundEnabled": @NO, @"notificationOptionsVolume": @0.0f,
             @"notificationClearEnabled": @NO, @"notificationClearVideoPath": @"",
             @"notificationClearSoundEnabled": @NO, @"notificationClearVolume": @0.0f,
             @"settingsEnabled": @NO, @"settingsVideoPath": @"",
             @"settingsSoundEnabled": @NO, @"settingsVolume": @0.0f};
}

static NSError *PVError(NSString *message) {
    return [NSError errorWithDomain:PVErrorDomain code:1
                          userInfo:@{NSLocalizedDescriptionKey: message ?: @"操作失败"}];
}

static NSArray<NSString *> *PVSlots(void) { return @[@"lock", @"home", @"control", @"notification", @"notificationOptions", @"notificationClear", @"settings"]; }
static NSString *PVPathKey(NSString *slot) {
    // Keep the three original path keys unchanged; all new scenes use VideoPath.
    return [slot stringByAppendingString:([@[@"lock", @"home", @"control"] containsObject:slot] ? @"Path" : @"VideoPath")];
}
static NSString *PVSceneTitle(NSString *slot) {
    return @{@"lock": @"锁屏", @"home": @"主屏幕", @"control": @"控制中心",
             @"notification": @"消息背景", @"notificationOptions": @"选项背景", @"notificationClear": @"清除背景（暂不可用）",
             @"settings": @"整个设置 App（实验）"}[slot] ?: @"视频";
}
static NSString *PVSceneIdentifier(NSString *slot) {
    return [slot stringByReplacingCharactersInRange:NSMakeRange(0, 1)
        withString:[[slot substringToIndex:1] uppercaseString]];
}
static float PVSceneVolume(NSDictionary *values, NSString *slot) {
    id number = values[[slot stringByAppendingString:@"Volume"]];
    float volume = [number isKindOfClass:NSNumber.class] ? [number floatValue] : 0;
    id sound = values[[slot stringByAppendingString:@"SoundEnabled"]];
    return [sound isKindOfClass:NSNumber.class] && [sound boolValue] && isfinite(volume)
        ? fmaxf(0, fminf(1, volume)) : 0;
}
static NSString *PVLibraryKey(NSString *slot) { return [slot stringByAppendingString:@"Library"]; }

static NSString *PVLibraryPath(id value) {
    if (![value isKindOfClass:NSString.class] || ![value isAbsolutePath] ||
        ![value isEqualToString:[value stringByStandardizingPath]]) return nil;
    return value;
}

static NSString *PVOwnedVideoPath(id value, NSString *slot) {
    NSString *path = PVLibraryPath(value);
    if (!path || ![PVSlots() containsObject:slot] ||
        ![path.stringByDeletingLastPathComponent isEqualToString:PVVideoDirectory]) return nil;
    NSString *name = path.lastPathComponent;
    if ([name isEqualToString:[slot stringByAppendingString:@".mp4"]]) return path;
    NSString *prefix = [slot stringByAppendingString:@"-"];
    if (![name hasPrefix:prefix] || ![name hasSuffix:@".mp4"]) return nil;
    NSString *identifier = [[name stringByDeletingPathExtension] substringFromIndex:prefix.length];
    return [[NSUUID alloc] initWithUUIDString:identifier] ? path : nil;
}

static BOOL PVVideoReadable(NSString *path) {
    if (!PVLibraryPath(path)) return NO;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    return [attributes[NSFileType] isEqual:NSFileTypeRegular] &&
        [attributes[NSFileSize] unsignedLongLongValue] > 0 &&
        [NSFileManager.defaultManager isReadableFileAtPath:path];
}

static NSString *PVVideoName(id value, NSString *path) {
    NSString *name = [value isKindOfClass:NSString.class] ? [value lastPathComponent] : nil;
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) name = path.lastPathComponent ?: @"视频";
    return name.length > 160 ? [name substringToIndex:160] : name;
}

// Provider URLs are untrusted: copy only an actual regular file, never a symlink,
// directory, network URL or an existing staging destination. Called off main.
static BOOL PVCopyProviderMovie(NSURL *source, NSString *destination, NSError **error) {
    if (!source.isFileURL) { if (error) *error = PVError(@"相册未提供本地视频文件。"); return NO; }
    int input = open(source.path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    struct stat info;
    if (input < 0 || fstat(input, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0) {
        if (input >= 0) close(input);
        if (error) *error = PVError(@"相册视频不是可安全读取的普通文件。");
        return NO;
    }
    int output = open(destination.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (output < 0) {
        int code = errno; close(input);
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
        return NO;
    }
    BOOL ok = YES; int code = 0; char buffer[65536];
    for (;;) {
        ssize_t count = read(input, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { ok = NO; code = errno; break; }
        if (!count) break;
        ssize_t offset = 0;
        while (offset < count) {
            ssize_t written = write(output, buffer + offset, (size_t)(count - offset));
            if (written < 0 && errno == EINTR) continue;
            if (written <= 0) { ok = NO; code = written < 0 ? errno : EIO; break; }
            offset += written;
        }
        if (!ok) break;
    }
    close(input);
    if (close(output) != 0 && ok) { ok = NO; code = errno; }
    if (!ok) {
        unlink(destination.fileSystemRepresentation);
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
    }
    return ok;
}

// A damaged/unreadable plist must not be silently overwritten with defaults.
static NSMutableDictionary *PVLoadPreferences(NSError **error) {
    NSMutableDictionary *values = [PVDefaults() mutableCopy];
    if ([NSFileManager.defaultManager fileExistsAtPath:PVPreferencesPath]) {
        NSData *data = [NSData dataWithContentsOfFile:PVPreferencesPath options:0 error:error];
        if (!data) return nil;
        id disk = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
            format:NULL error:error];
        if (![disk isKindOfClass:NSDictionary.class]) {
            if (error && !*error) *error = PVError(@"设置文件损坏，未覆盖原文件。请先备份并修复设置文件。");
            return nil;
        }
        [values addEntriesFromDictionary:disk];
        // Pre-0.3 users with a nonzero volume must not be silently muted.
        for (NSString *scene in @[@"lock", @"home", @"control"]) {
            NSString *soundKey = [scene stringByAppendingString:@"SoundEnabled"];
            id oldVolume = disk[[scene stringByAppendingString:@"Volume"]];
            if (!disk[soundKey] && [oldVolume isKindOfClass:NSNumber.class])
                values[soundKey] = @([oldVolume floatValue] > 0);
        }
        // Before explicit clearing, older builds may rely on the conventional filename.
        for (NSString *slot in PVSlots()) {
            NSString *key = PVPathKey(slot);
            NSString *legacy = [PVVideoDirectory stringByAppendingPathComponent:[slot stringByAppendingString:@".mp4"]];
            if (!disk[key] && PVVideoReadable(legacy)) values[key] = legacy;
        }
    } else {
        for (NSString *slot in PVSlots()) {
            NSString *legacy = [PVVideoDirectory stringByAppendingPathComponent:[slot stringByAppendingString:@".mp4"]];
            if (PVVideoReadable(legacy)) values[PVPathKey(slot)] = legacy;
        }
    }
    return values;
}

static NSDictionary *PVReadPreferences(void) {
    @synchronized ([PVRootListController class]) {
        return [PVLoadPreferences(NULL) copy] ?: PVDefaults();
    }
}

// Atomic multi-key commits keep a scene's library and existing runtime path in sync.
static BOOL PVWritePreferences(NSDictionary *changes, NSError **error) {
    @synchronized ([PVRootListController class]) {
        NSMutableDictionary *values = PVLoadPreferences(error);
        if (!values) return NO;
        [values addEntriesFromDictionary:changes];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
            format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
        if (!data || ![data writeToFile:PVPreferencesPath
            options:(NSDataWritingAtomic | NSDataWritingFileProtectionNone) error:error]) return NO;
        chmod(PVPreferencesPath.fileSystemRepresentation, 0644);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFSTR("com.penggg.lockvideo/Reload"), NULL, NULL, true);
        return YES;
    }
}

static BOOL PVWritePreference(NSString *key, id value, NSError **error) {
    return PVWritePreferences(@{key: value}, error);
}

// Normalize untrusted plist arrays; retain missing files so users can remove them.
// An existing absolute legacy path is listed, but is NEVER implicitly owned/deleted.
static NSArray<NSDictionary *> *PVLibrary(NSDictionary *values, NSString *slot) {
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    id stored = values[PVLibraryKey(slot)];
    if ([stored isKindOfClass:NSArray.class]) {
        for (id item in stored) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSString *path = PVLibraryPath(item[@"path"]);
            if (!path || [seen containsObject:path]) continue;
            [entries addObject:@{@"path": path, @"name": PVVideoName(item[@"name"], path)}];
            [seen addObject:path];
        }
    }
    NSString *active = PVLibraryPath(values[PVPathKey(slot)]);
    if (active && ![seen containsObject:active])
        [entries addObject:@{@"path": active, @"name": PVVideoName(nil, active)}];
    return [entries copy];
}

static NSArray<NSDictionary *> *PVReadLibrary(NSString *slot, NSError **error) {
    @synchronized ([PVRootListController class]) {
        NSDictionary *values = PVLoadPreferences(error);
        if (!values) return @[];
        // Read normalization is non-destructive. Persist only on an explicit edit/import.
        return PVLibrary(values, slot);
    }
}

// Delete only regular files with an exact owned name. Never recursively remove
// directories, follow a video-directory symlink, or delete another scene's reference.
static BOOL PVRemoveUnreferencedVideo(NSString *path, NSString *slot, NSError **error) {
    if (!PVOwnedVideoPath(path, slot)) return YES;
    @synchronized ([PVRootListController class]) {
        NSDictionary *values = PVLoadPreferences(error);
        if (!values) return NO;
        for (NSString *scene in PVSlots()) {
            if ([values[PVPathKey(scene)] isEqual:path]) return YES;
            for (NSDictionary *entry in PVLibrary(values, scene))
                if ([entry[@"path"] isEqual:path]) return YES;
        }
        struct stat info;
        if (lstat(PVVideoDirectory.fileSystemRepresentation, &info) != 0) {
            if (errno == ENOENT) return YES;
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            return NO;
        }
        if (!S_ISDIR(info.st_mode)) {
            if (error) *error = PVError(@"视频目录不是普通目录，已跳过文件删除。");
            return NO;
        }
        for (NSString *file in @[path, [path stringByAppendingString:@".poster.jpg"]]) {
            if (lstat(file.fileSystemRepresentation, &info) != 0) {
                if (errno == ENOENT) continue;
            } else if (!S_ISREG(info.st_mode)) {
                if (error) *error = PVError(@"视频或封面不是普通文件，已跳过文件删除。");
                return NO;
            } else if (unlink(file.fileSystemRepresentation) == 0) continue;
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            return NO;
        }
        return YES;
    }
}

static BOOL PVSelectVideo(NSString *slot, NSString *path, NSError **error) {
    @synchronized ([PVRootListController class]) {
        NSDictionary *values = PVLoadPreferences(error);
        if (!values) return NO;
        NSArray *entries = PVLibrary(values, slot);
        BOOL found = NO;
        for (NSDictionary *entry in entries) if ([entry[@"path"] isEqual:path]) found = YES;
        if (!found || !PVVideoReadable(path)) {
            if (error) *error = PVError(@"视频不存在或不可读，请重新导入或删除此项。");
            return NO;
        }
        return PVWritePreferences(@{PVLibraryKey(slot): entries, PVPathKey(slot): path}, error);
    }
}

static BOOL PVDeleteVideo(NSString *slot, NSString *path, NSError **error) {
    @synchronized ([PVRootListController class]) {
        NSDictionary *values = PVLoadPreferences(error);
        if (!values) return NO;
        NSMutableArray *entries = [PVLibrary(values, slot) mutableCopy];
        NSIndexSet *matches = [entries indexesOfObjectsPassingTest:^BOOL(NSDictionary *entry, NSUInteger index, BOOL *stop) {
            (void)index; (void)stop;
            return [entry[@"path"] isEqual:path];
        }];
        if (!matches.count) return YES;
        [entries removeObjectsAtIndexes:matches];
        NSString *active = PVLibraryPath(values[PVPathKey(slot)]) ?: @"";
        if ([active isEqual:path]) {
            active = @"";
            for (NSDictionary *entry in entries.reverseObjectEnumerator) {
                if (PVVideoReadable(entry[@"path"])) { active = entry[@"path"]; break; }
            }
        }
        if (!PVWritePreferences(@{PVLibraryKey(slot): entries, PVPathKey(slot): active}, error)) return NO;
        return PVRemoveUnreferencedVideo(path, slot, error);
    }
}

// Decode a small cover frame BEFORE committing the new video path. SpringBoard
// can show this video frame immediately while its AVPlayer prepares the movie.
static BOOL PVCreatePoster(NSURL *videoURL, NSString *posterPath, NSError **error) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:videoURL options:nil];
    AVAssetImageGenerator *generator = [[AVAssetImageGenerator alloc] initWithAsset:asset];
    generator.appliesPreferredTrackTransform = YES;
    generator.maximumSize = CGSizeMake(1080, 1920);
    CGImageRef frame = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:error];
    if (!frame) return NO;
    UIImage *image = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    NSData *data = UIImageJPEGRepresentation(image, 0.85);
    if (!data) {
        if (error) *error = PVError(@"无法生成视频首帧，请选择其他视频。");
        return NO;
    }
    if (![data writeToFile:posterPath
        options:(NSDataWritingAtomic | NSDataWritingFileProtectionNone) error:error]) return NO;
    chmod(posterPath.fileSystemRepresentation, 0644);
    return YES;
}

// iOS 16-compatible asynchronous preset probing; never block the Settings UI.
static void PVFindExportSession(AVAsset *asset, NSArray<NSString *> *presets, NSUInteger index,
                                void (^completion)(AVAssetExportSession *)) {
    if (index >= presets.count) { completion(nil); return; }
    NSString *preset = presets[index];
    [AVAssetExportSession determineCompatibilityOfExportPreset:preset withAsset:asset
        outputFileType:AVFileTypeMPEG4 completionHandler:^(BOOL compatible) {
            if (compatible) {
                AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:asset presetName:preset];
                if (session && [session.supportedFileTypes containsObject:AVFileTypeMPEG4]) {
                    completion(session);
                    return;
                }
            }
            PVFindExportSession(asset, presets, index + 1, completion);
        }];
}

@interface PVPreviewController : AVPlayerViewController
@end
@implementation PVPreviewController
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pauseForResignActive:)
        name:UIApplicationWillResignActiveNotification object:nil];
}
- (void)pauseForResignActive:(__unused NSNotification *)notification {
    [self.player pause];
}
- (void)viewWillDisappear:(BOOL)animated {
    [self.player pause];
    [super viewWillDisappear:animated];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

@interface PVVideoCell : UITableViewCell
@property (nonatomic, copy) NSString *videoPath;
@end
@implementation PVVideoCell
@end

// Cover decoding and legacy frame extraction never run on Settings' main thread.
static void PVLoadThumbnail(NSString *path, void (^completion)(UIImage *)) {
    static NSCache *cache;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new]; cache.totalCostLimit = 8 * 1024 * 1024;
        queue = dispatch_queue_create("com.penggg.lockvideo.thumbnails", DISPATCH_QUEUE_SERIAL);
    });
    UIImage *cached = [cache objectForKey:path];
    if (cached) { completion(cached); return; }
    dispatch_async(queue, ^{
        @autoreleasepool {
            UIImage *image = nil;
            NSURL *posterURL = [NSURL fileURLWithPath:[path stringByAppendingString:@".poster.jpg"]];
            CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)posterURL, NULL);
            CGImageRef frame = source ? CGImageSourceCreateThumbnailAtIndex(source, 0,
                (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                    (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
                    (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @120}) : NULL;
            if (source) CFRelease(source);
            if (!frame && PVVideoReadable(path)) {
                AVAssetImageGenerator *generator = [[AVAssetImageGenerator alloc] initWithAsset:
                    [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil]];
                generator.maximumSize = CGSizeMake(120, 120);
                generator.appliesPreferredTrackTransform = YES;
                frame = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
            }
            if (frame) {
                image = [UIImage imageWithCGImage:frame];
                [cache setObject:image forKey:path cost:CGImageGetBytesPerRow(frame) * CGImageGetHeight(frame)];
                CGImageRelease(frame);
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
        }
    });
}

@interface PVVideoLibraryController : UITableViewController
- (instancetype)initWithSlot:(NSString *)slot;
@property (nonatomic, copy) NSString *slot;
@property (nonatomic, copy) NSArray<NSDictionary *> *entries;
@property (nonatomic, copy) NSString *activePath;
@property (nonatomic, copy) NSSet<NSString *> *readablePaths;
@property (nonatomic) BOOL busy;
@end

@implementation PVVideoLibraryController
- (instancetype)initWithSlot:(NSString *)slot {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) { _slot = [slot copy]; _entries = @[]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [PVSceneTitle(self.slot) stringByAppendingString:@"视频库"];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadLibrary];
}
- (void)showLibraryError:(NSError *)error {
    if (!error) return;
    if (self.presentedViewController) {
        if ([self.presentedViewController isKindOfClass:UIAlertController.class])
            [self dismissViewControllerAnimated:YES completion:^{ [self showLibraryError:error]; }];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"操作未完成"
        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)reloadLibrary {
    self.busy = YES;
    self.tableView.userInteractionEnabled = NO;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSArray *entries = PVReadLibrary(self.slot, &error);
        NSString *active = PVLibraryPath(PVReadPreferences()[PVPathKey(self.slot)]);
        NSMutableSet *readable = [NSMutableSet set];
        for (NSDictionary *entry in entries)
            if (PVVideoReadable(entry[@"path"])) [readable addObject:entry[@"path"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.entries = entries; self.activePath = active; self.readablePaths = readable;
            self.busy = NO; self.tableView.userInteractionEnabled = YES;
            [self.tableView reloadData];
            self.navigationItem.rightBarButtonItem.enabled = self.entries.count > 0;
            UILabel *empty = [UILabel new];
            empty.text = @"暂无视频\n返回上一页从相册添加视频";
            empty.numberOfLines = 0; empty.textAlignment = NSTextAlignmentCenter;
            empty.textColor = UIColor.secondaryLabelColor;
            self.tableView.backgroundView = self.entries.count ? nil : empty;
            [self showLibraryError:error];
        });
    });
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return self.entries.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return @"点击名称切换当前视频；点击右侧预览不会切换。左滑或点编辑可删除单个视频。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PVVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video"];
    if (!cell) cell = [[PVVideoCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"video"];
    NSDictionary *entry = self.entries[indexPath.row];
    NSString *path = entry[@"path"];
    cell.videoPath = path;
    BOOL selected = [self.activePath isEqual:path];
    BOOL readable = [self.readablePaths containsObject:path];
    cell.imageView.image = [UIImage systemImageNamed:@"film"];
    cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
    cell.imageView.clipsToBounds = YES;
    __weak PVVideoCell *weakCell = cell;
    PVLoadThumbnail(path, ^(UIImage *image) {
        PVVideoCell *current = weakCell;
        if (image && [current.videoPath isEqual:path]) {
            // Fix the thumbnail canvas size so UIKit's standard cell stays compact.
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(48, 60), YES, 0);
            [UIColor.secondarySystemGroupedBackgroundColor setFill]; UIRectFill(CGRectMake(0, 0, 48, 60));
            CGFloat scale = MAX(48 / image.size.width, 60 / image.size.height);
            CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
            [image drawInRect:CGRectMake((48-size.width)/2, (60-size.height)/2, size.width, size.height)];
            current.imageView.image = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext(); [current setNeedsLayout];
        }
    });
    cell.textLabel.text = entry[@"name"];
    cell.textLabel.numberOfLines = 2;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@", selected ? @"✓ 正在使用" : @"点击使用此视频",
        readable ? @"" : @" · 文件不可用"];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = selected ? UIColor.systemBlueColor : UIColor.secondaryLabelColor;
    cell.accessibilityValue = cell.detailTextLabel.text;
    UIButton *preview = [UIButton buttonWithType:UIButtonTypeSystem];
    [preview setTitle:@"预览" forState:UIControlStateNormal];
    preview.frame = CGRectMake(0, 0, 56, 44);
    preview.tag = indexPath.row;
    preview.enabled = readable;
    preview.accessibilityLabel = [@"预览 " stringByAppendingString:entry[@"name"]];
    [preview addTarget:self action:@selector(previewEntry:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = preview;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busy || self.presentedViewController || indexPath.row >= (NSInteger)self.entries.count) return;
    NSString *path = self.entries[indexPath.row][@"path"];
    self.busy = YES; self.tableView.userInteractionEnabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        PVSelectVideo(self.slot, path, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadLibrary]; [self showLibraryError:error];
        });
    });
}
- (void)previewEntry:(UIButton *)sender {
    if (self.presentedViewController || sender.tag < 0 || sender.tag >= (NSInteger)self.entries.count) return;
    NSString *path = self.entries[sender.tag][@"path"];
    if (!PVVideoReadable(path)) { [self showLibraryError:PVError(@"视频不存在或不可读。")]; return; }
    PVPreviewController *preview = [PVPreviewController new];
    preview.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    preview.player.volume = PVSceneVolume(PVReadPreferences(), self.slot);
    preview.showsPlaybackControls = YES;
    preview.allowsPictureInPicturePlayback = NO;
    preview.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:preview animated:YES completion:^{
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
            self.presentedViewController == preview) [preview.player play];
    }];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if (style != UITableViewCellEditingStyleDelete || self.presentedViewController ||
        indexPath.row >= (NSInteger)self.entries.count) return;
    NSDictionary *entry = self.entries[indexPath.row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[@"删除视频：" stringByAppendingString:entry[@"name"]]
        message:@"只删除插件管理的副本，不会删除相册原件。旧版外部路径仅从列表移除。删除当前视频后自动选择最近添加且可用的视频，没有则停止此场景视频。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = YES; strongSelf.tableView.userInteractionEnabled = NO;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *error = nil;
            PVDeleteVideo(strongSelf.slot, entry[@"path"], &error);
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf reloadLibrary]; [strongSelf showLibraryError:error];
            });
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

@interface PVRootListController ()
// PHPicker's delegate is weak. Keep the controller alive through asynchronous
// provider loading/export, even if PreferenceLoader pops the Settings pane.
@property (nonatomic, strong) PVRootListController *importRetainer;
@property (nonatomic, copy) NSString *importName;
@property (nonatomic, copy) NSString *operationID;
@property (nonatomic, copy) NSString *importSlot;
@property (nonatomic, copy) NSString *stageDirectory;
@property (nonatomic, copy) NSString *busyStatus;
@property (nonatomic, strong) AVAssetExportSession *exportSession;
@property (nonatomic, strong) NSProgress *providerProgress;
@property (nonatomic, strong) NSTimer *progressTimer;
@end

@implementation PVRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        // No proven Clear-button runtime adapter: retain values/library, but do
        // not offer ineffective playback controls or mutate stored preferences.
        for (PSSpecifier *specifier in _specifiers) {
            NSString *key = [specifier propertyForKey:@"key"];
            if (key && [@[@"notificationClearEnabled", @"notificationClearSoundEnabled", @"notificationClearVolume"] containsObject:key])
                [specifier setProperty:@NO forKey:@"enabled"];
        }
        self.title = @"鹏的锁屏视频";
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"画廊"
            style:UIBarButtonItemStylePlain target:self action:@selector(showGallery)];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshImportUI];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    id value = PVReadPreferences()[key];
    if ([key hasSuffix:@"Volume"]) {
        float volume = [value isKindOfClass:[NSNumber class]] ? [value floatValue] : 0.0f;
        return @(isfinite(volume) ? fminf(1.0f, fmaxf(0.0f, volume)) : 0.0f);
    }
    return [value isKindOfClass:[NSNumber class]] ? value : (PVDefaults()[key] ?: @NO);
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!PVDefaults()[key] || ![value isKindOfClass:[NSNumber class]]) return;
    if ([key hasSuffix:@"Volume"]) {
        float volume = [value floatValue];
        value = @(isfinite(volume) ? fminf(1.0f, fmaxf(0.0f, volume)) : 0.0f);
    } else {
        value = @([value boolValue]);
    }
    NSError *error = nil;
    if (!PVWritePreference(key, value, &error)) {
        [self reloadSpecifier:specifier];
        [self showError:error];
    }
}

- (id)videoStatusForSpecifier:(PSSpecifier *)specifier {
    NSString *slot = [specifier propertyForKey:@"slot"];
    if (self.operationID && [self.importSlot isEqualToString:slot])
        return self.busyStatus ?: @"正在选择…";
    NSDictionary *values = PVReadPreferences();
    NSString *path = PVLibraryPath(values[PVPathKey(slot)]);
    NSUInteger count = PVLibrary(values, slot).count;
    NSString *current = !path.length ? @"未选择" : (PVVideoReadable(path) ? @"已选择" : @"当前文件不可用");
    return [NSString stringWithFormat:@"视频库 %lu 个 · %@", (unsigned long)count, current];
}

- (void)refreshImportUI {
    if (!_specifiers) return;
    for (NSString *slot in PVSlots()) {
        for (NSString *action in @[@"import", @"clear", @"library"]) {
            PSSpecifier *specifier = [self specifierForID:[action stringByAppendingString:PVSceneIdentifier(slot)]];
            if (!specifier) continue;
            [specifier setProperty:@(self.operationID == nil) forKey:@"enabled"];
            [self reloadSpecifier:specifier];
        }
    }
    self.navigationItem.rightBarButtonItem.enabled = self.operationID == nil;
    NSDictionary *preferences = PVReadPreferences();
    for (NSString *slot in PVSlots()) {
        NSString *capitalized = PVSceneIdentifier(slot);
        PSSpecifier *preview = [self specifierForID:[@"preview" stringByAppendingString:capitalized]];
        NSString *path = preferences[PVPathKey(slot)];
        BOOL available = PVVideoReadable(path);
        [preview setProperty:@(self.operationID == nil && available) forKey:@"enabled"];
        [self reloadSpecifier:preview];
        PSSpecifier *group = [self specifierForID:[slot stringByAppendingString:@"Group"]];
        [group setProperty:slot forKey:@"slot"];
        NSString *status = [self videoStatusForSpecifier:group];
        NSString *purpose = @{@"notification": @"通知卡片背景。", @"notificationOptions": @"通知侧滑操作按钮背景。",
            @"notificationClear": @"暂不可用，保留系统原生背景。未实现可靠的清除按钮适配；已有视频库及导入、预览、删除功能仍可使用。",
            @"settings": @"实验功能：面向整个 iOS 设置 App 的标准列表页面，不仅此插件页面；未知特殊页及不支持的页面安全跳过，不保证所有页面生效。保留文字及原生交互，可能影响可读性与续航。"}[slot] ?: @"";
        NSString *footer = [slot isEqualToString:@"notificationClear"]
            ? [NSString stringWithFormat:@"%@%@。", purpose, status]
            : [NSString stringWithFormat:@"%@%@。声音关闭时静音；开启声音后按本场景音量播放，仍受系统媒体音量影响。", purpose, status];
        [group setProperty:footer forKey:@"footerText"];
        [self reloadSpecifier:group];
    }
    self.navigationItem.prompt = self.operationID ? @"正在导入，请勿退出设置" : nil;
}

- (void)showError:(NSError *)error {
    if ([self.presentedViewController isKindOfClass:UIAlertController.class]) {
        [self dismissViewControllerAnimated:YES completion:^{ [self showError:error]; }];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"操作未完成"
        message:error.localizedDescription ?: @"发生未知错误，请重试。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    if (self.viewIfLoaded.window && !self.presentedViewController)
        [self presentViewController:alert animated:YES completion:nil];
}

- (void)importLockVideo { [self beginImportForSlot:@"lock"]; }
- (void)importHomeVideo { [self beginImportForSlot:@"home"]; }
- (void)importControlVideo { [self beginImportForSlot:@"control"]; }
- (void)clearLockVideo { [self confirmClearSlot:@"lock"]; }
- (void)clearHomeVideo { [self confirmClearSlot:@"home"]; }
- (void)clearControlVideo { [self confirmClearSlot:@"control"]; }
- (void)previewLockVideo { [self previewVideoForSlot:@"lock"]; }
- (void)previewHomeVideo { [self previewVideoForSlot:@"home"]; }
- (void)previewControlVideo { [self previewVideoForSlot:@"control"]; }
- (void)showLockLibrary { [self showLibraryForSlot:@"lock"]; }
- (void)showHomeLibrary { [self showLibraryForSlot:@"home"]; }
- (void)showControlLibrary { [self showLibraryForSlot:@"control"]; }

- (void)importNotificationVideo { [self beginImportForSlot:@"notification"]; }
- (void)importNotificationOptionsVideo { [self beginImportForSlot:@"notificationOptions"]; }
- (void)importNotificationClearVideo { [self beginImportForSlot:@"notificationClear"]; }
- (void)clearNotificationVideo { [self confirmClearSlot:@"notification"]; }
- (void)clearNotificationOptionsVideo { [self confirmClearSlot:@"notificationOptions"]; }
- (void)clearNotificationClearVideo { [self confirmClearSlot:@"notificationClear"]; }
- (void)previewNotificationVideo { [self previewVideoForSlot:@"notification"]; }
- (void)previewNotificationOptionsVideo { [self previewVideoForSlot:@"notificationOptions"]; }
- (void)previewNotificationClearVideo { [self previewVideoForSlot:@"notificationClear"]; }
- (void)showNotificationLibrary { [self showLibraryForSlot:@"notification"]; }
- (void)showNotificationOptionsLibrary { [self showLibraryForSlot:@"notificationOptions"]; }
- (void)showNotificationClearLibrary { [self showLibraryForSlot:@"notificationClear"]; }

- (void)importSettingsVideo { [self beginImportForSlot:@"settings"]; }
- (void)clearSettingsVideo { [self confirmClearSlot:@"settings"]; }
- (void)previewSettingsVideo { [self previewVideoForSlot:@"settings"]; }
- (void)showSettingsLibrary { [self showLibraryForSlot:@"settings"]; }

- (void)showGallery {
    if (self.operationID || self.presentedViewController) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"视频画廊"
        message:@"选择场景，管理独立视频库" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *slot in PVSlots()) {
        [menu addAction:[UIAlertAction actionWithTitle:PVSceneTitle(slot) style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                [self dismissViewControllerAnimated:YES completion:^{
                    [self.navigationController pushViewController:[[PVVideoLibraryController alloc] initWithSlot:slot] animated:YES];
                }];
            }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:menu animated:YES completion:nil];
}

- (void)showLibraryForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    [self.navigationController pushViewController:[[PVVideoLibraryController alloc] initWithSlot:slot] animated:YES];
}

- (void)previewVideoForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    NSDictionary *preferences = PVReadPreferences();
    NSString *path = preferences[PVPathKey(slot)];
    if (!PVVideoReadable(path)) {
        [self showError:PVError(@"请先导入对应视频，再点查看视频。")];
        return;
    }
    PVPreviewController *preview = [PVPreviewController new];
    preview.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    preview.player.volume = PVSceneVolume(preferences, slot);
    preview.showsPlaybackControls = YES;
    preview.allowsPictureInPicturePlayback = NO;
    preview.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:preview animated:YES completion:^{
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
            self.presentedViewController == preview) [preview.player play];
    }];
}

- (void)beginImportForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    self.operationID = NSUUID.UUID.UUIDString;
    self.importRetainer = self;
    self.importSlot = slot;
    self.importName = nil;
    self.busyStatus = @"正在选择…";
    [self refreshImportUI];
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = [PHPickerFilter videosFilter];
    configuration.selectionLimit = 1;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCompatible;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    picker.modalInPresentation = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSString *token = self.operationID;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (![self.operationID isEqualToString:token]) return;
        if (results.count == 0) {
            [self finishImport:token error:nil]; // System picker cancel is not an error.
            return;
        }
        NSItemProvider *provider = results.firstObject.itemProvider;
        self.importName = PVVideoName(provider.suggestedName,
            [@"视频-" stringByAppendingString:[token substringToIndex:8]]);
        if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
            [self finishImport:token error:PVError(@"所选项目不是可导出的视频。")];
            return;
        }
        self.busyStatus = @"正在读取视频…";
        NSString *stage = [PVVideoDirectory stringByAppendingPathComponent:
            [@".Import-" stringByAppendingString:token]];
        [self refreshImportUI];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSFileManager *manager = [NSFileManager defaultManager];
            NSError *directoryError = nil;
            NSDictionary *attributes = @{NSFilePosixPermissions: @0755,
                                           NSFileProtectionKey: NSFileProtectionNone};
            BOOL made = [manager createDirectoryAtPath:PVVideoDirectory withIntermediateDirectories:YES
                                            attributes:attributes error:&directoryError];
            struct stat directoryInfo;
            if (made && (lstat(PVVideoDirectory.fileSystemRepresentation, &directoryInfo) != 0 ||
                         !S_ISDIR(directoryInfo.st_mode))) {
                made = NO;
                directoryError = PVError(@"视频目录不是普通目录，无法安全导入。");
            }
            if (made) made = [manager setAttributes:attributes ofItemAtPath:PVVideoDirectory error:&directoryError];
            if (made && mkdir(stage.fileSystemRepresentation, 0700) != 0) {
                made = NO;
                directoryError = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            }
            if (made) {
                made = [manager setAttributes:@{NSFileProtectionKey: NSFileProtectionNone}
                    ofItemAtPath:stage error:&directoryError];
                if (!made) rmdir(stage.fileSystemRepresentation); // Only the new empty directory.
            }
            if (!made) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self finishImport:token error:directoryError]; });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([self.operationID isEqualToString:token]) self.stageDirectory = stage;
            });
            NSProgress *progress = [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier
                completionHandler:^(NSURL *url, NSError *loadError) {
                    // The provider URL dies when this callback returns. Copy HERE, not on a later queue.
                    NSError *copyError = loadError;
                    NSURL *stagedURL = nil;
                    if (url && !copyError) {
                        NSString *extension = url.pathExtension.lowercaseString;
                        if (!extension.length || extension.length > 12 ||
                            [extension rangeOfCharacterFromSet:
                                [[NSCharacterSet alphanumericCharacterSet] invertedSet]].location != NSNotFound)
                            extension = @"mov";
                        // This is an input-only container name, never the final MP4.
                        stagedURL = [NSURL fileURLWithPath:[stage stringByAppendingPathComponent:
                            [@"source" stringByAppendingPathExtension:extension]]];
                        if (!PVCopyProviderMovie(url, stagedURL.path, &copyError)) stagedURL = nil;
                    }
                    if (!stagedURL) {
                        NSError *failure = copyError ?: PVError(@"无法读取视频；请确认 iCloud 视频已下载，且设备有足够空间。");
                        dispatch_async(dispatch_get_main_queue(), ^{ [self finishImport:token error:failure]; });
                        return;
                    }
                    [self prepareExportFromURL:stagedURL stage:stage token:token];
                }];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([self.operationID isEqualToString:token]) self.providerProgress = progress;
            });
        });
    }];
}

- (void)prepareExportFromURL:(NSURL *)sourceURL stage:(NSString *)stage token:(NSString *)token {
    // Asset probing and preset selection can block; never do either on the Settings UI thread.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:sourceURL options:nil];
        if ([asset tracksWithMediaType:AVMediaTypeVideo].count == 0 || asset.hasProtectedContent) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishImport:token error:PVError(@"视频没有有效画面，或受 DRM 保护，无法转换。")];
            });
            return;
        }
        PVFindExportSession(asset, @[AVAssetExportPreset1920x1080, AVAssetExportPresetHighestQuality,
                                      AVAssetExportPresetMediumQuality, AVAssetExportPresetLowQuality], 0,
            ^(AVAssetExportSession *session) {
        if (!session) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishImport:token error:PVError(@"系统无法将此视频转换为 MP4，请选择其他视频。")];
            });
            return;
        }
        NSURL *outputURL = [NSURL fileURLWithPath:[stage stringByAppendingPathComponent:@"converted.mp4"]];
        session.outputURL = outputURL;
        session.outputFileType = AVFileTypeMPEG4;
        session.shouldOptimizeForNetworkUse = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self.operationID isEqualToString:token]) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    [[NSFileManager defaultManager] removeItemAtPath:stage error:NULL];
                });
                return;
            }
            self.providerProgress = nil;
            self.exportSession = session;
            self.busyStatus = @"正在转换 0%";
            [self refreshImportUI];
            __weak typeof(self) weakSelf = self;
            self.progressTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *timer) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || ![strongSelf.operationID isEqualToString:token]) { [timer invalidate]; return; }
                strongSelf.busyStatus = [NSString stringWithFormat:@"正在转换 %.0f%%", session.progress * 100.0f];
                PSSpecifier *group = [strongSelf specifierForID:
                    [strongSelf.importSlot stringByAppendingString:@"Group"]];
                if (group) {
                    [group setProperty:strongSelf.busyStatus forKey:@"footerText"];
                    [strongSelf reloadSpecifier:group];
                }
            }];
            [session exportAsynchronouslyWithCompletionHandler:^{
                if (session.status != AVAssetExportSessionStatusCompleted) {
                    NSError *error = session.error ?: PVError(session.status == AVAssetExportSessionStatusCancelled
                        ? @"视频转换已取消。" : @"视频转换失败，请检查剩余空间或尝试其他视频。");
                    dispatch_async(dispatch_get_main_queue(), ^{ [self finishImport:token error:error]; });
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (![self.operationID isEqualToString:token]) return;
                    [self.progressTimer invalidate];
                    self.progressTimer = nil;
                    self.busyStatus = @"正在保存…";
                    [self refreshImportUI];
                    [self installExportAtURL:outputURL slot:self.importSlot token:token];
                });
            }];
        });
        }); // PVFindExportSession
    });
}

- (void)installExportAtURL:(NSURL *)url slot:(NSString *)slot token:(NSString *)token {
    NSString *destination = [PVVideoDirectory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"%@-%@.mp4", slot, token]];
    NSString *poster = [destination stringByAppendingString:@".poster.jpg"];
    NSString *displayName = self.importName ?: destination.lastPathComponent;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *attributes = @{NSFilePosixPermissions: @0644, NSFileProtectionKey: NSFileProtectionNone};
        NSString *stagedPoster = [url.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"converted.poster.jpg"];
        BOOL installedVideo = NO, installedPoster = NO;
        struct stat rootInfo, stageInfo, videoInfo;
        NSString *stage = url.path.stringByDeletingLastPathComponent;
        NSString *expectedStage = [PVVideoDirectory stringByAppendingPathComponent:[@".Import-" stringByAppendingString:token]];
        BOOL ok = [PVSlots() containsObject:slot] && [[NSUUID alloc] initWithUUIDString:token] &&
            [stage isEqualToString:expectedStage] &&
            lstat(PVVideoDirectory.fileSystemRepresentation, &rootInfo) == 0 && S_ISDIR(rootInfo.st_mode) &&
            lstat(stage.fileSystemRepresentation, &stageInfo) == 0 && S_ISDIR(stageInfo.st_mode) &&
            lstat(url.path.fileSystemRepresentation, &videoInfo) == 0 && S_ISREG(videoInfo.st_mode);
        if (!ok) error = PVError(@"导入目录或视频路径发生变化，已停止保存。");
        if (ok) ok = [fm setAttributes:attributes ofItemAtPath:url.path error:&error];
        if (ok) ok = PVCreatePoster(url, stagedPoster, &error);
        // moveItem refuses to overwrite an existing destination. Stage both
        // files first, and roll back only files this operation actually moved.
        if (ok) {
            installedVideo = [fm moveItemAtPath:url.path toPath:destination error:&error];
            ok = installedVideo;
        }
        if (ok) {
            installedPoster = [fm moveItemAtPath:stagedPoster toPath:poster error:&error];
            ok = installedPoster;
        }
        if (ok) {
            @synchronized ([PVRootListController class]) {
                NSDictionary *values = PVLoadPreferences(&error);
                if (!values) ok = NO;
                else {
                    NSMutableArray *entries = [PVLibrary(values, slot) mutableCopy];
                    [entries addObject:@{@"path": destination, @"name": PVVideoName(displayName, destination)}];
                    ok = PVWritePreferences(@{PVLibraryKey(slot): entries, PVPathKey(slot): destination}, &error);
                }
            }
        }
        // A failed commit leaves the previous path/library intact. Only this
        // operation's newly-created files can be rolled back; older imports stay.
        if (!ok) {
            if (installedVideo) unlink(destination.fileSystemRepresentation);
            if (installedPoster) unlink(poster.fileSystemRepresentation);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishImport:token error:ok ? nil : (error ?: PVError(@"无法保存视频。"))];
        });
    });
}

- (void)finishImport:(NSString *)token error:(NSError *)error {
    if (![self.operationID isEqualToString:token]) return;
    [self.progressTimer invalidate];
    self.progressTimer = nil;
    self.providerProgress = nil;
    self.exportSession = nil;
    NSString *stage = self.stageDirectory;
    self.operationID = nil;
    self.importSlot = nil;
    self.stageDirectory = nil;
    self.busyStatus = nil;
    self.importName = nil;
    if (stage) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [NSFileManager.defaultManager removeItemAtPath:stage error:nil];
    });
    [self refreshImportUI];
    if (error) [self showError:error];
    self.importRetainer = nil;
}

- (void)confirmClearSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    NSString *title = [NSString stringWithFormat:@"清空%@视频库？", PVSceneTitle(slot)];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:@"将移除本场景所有已保存视频并停止播放。只删除插件管理的副本，不会删除相册原件或旧版外部路径文件。若只删除一个视频，请到视频库中操作。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.operationID) return;
        NSString *token = NSUUID.UUID.UUIDString;
        strongSelf.operationID = token; strongSelf.importSlot = slot;
        strongSelf.busyStatus = @"正在清空…";
        [strongSelf refreshImportUI];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL ok = NO;
        @synchronized ([PVRootListController class]) {
            NSDictionary *values = PVLoadPreferences(&error);
            if (values) {
                NSArray *entries = PVLibrary(values, slot);
                ok = PVWritePreferences(@{PVLibraryKey(slot): @[], PVPathKey(slot): @""}, &error);
                if (ok) {
                    for (NSDictionary *entry in entries) {
                        NSError *deleteError = nil;
                        if (!PVRemoveUnreferencedVideo(entry[@"path"], slot, &deleteError)) {
                            ok = NO;
                            if (!error) error = deleteError;
                        }
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [strongSelf finishImport:token error:ok ? nil : (error ?: PVError(@"清空未完成。"))];
        });
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dealloc {
    [_progressTimer invalidate];
    [_providerProgress cancel];
    [_exportSession cancelExport];
}
@end
