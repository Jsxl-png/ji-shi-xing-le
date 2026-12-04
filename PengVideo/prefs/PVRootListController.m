#import "PVRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <stdio.h>
#import <errno.h>
#import <math.h>

static NSString * const PVPreferencesPath = @"/var/mobile/Library/Preferences/com.penggg.lockvideo.plist";
static NSString * const PVVideoDirectory = @"/var/mobile/Library/PengLockVideo";
static NSString * const PVErrorDomain = @"com.penggg.lockvideo.import";

static NSDictionary *PVDefaults(void) {
    return @{@"enabled": @YES, @"lockEnabled": @YES, @"homeEnabled": @YES, @"controlEnabled": @YES,
             @"lockVolume": @0.0f, @"homeVolume": @0.0f, @"controlVolume": @0.0f,
             @"lockPath": @"", @"homePath": @"", @"controlPath": @""};
}

static NSError *PVError(NSString *message) {
    return [NSError errorWithDomain:PVErrorDomain code:1
                          userInfo:@{NSLocalizedDescriptionKey: message ?: @"操作失败"}];
}

static NSString *PVOwnedVideoPath(id value, NSString *slot) {
    if (![value isKindOfClass:NSString.class] ||
        ![[value stringByDeletingLastPathComponent] isEqualToString:PVVideoDirectory]) return nil;
    NSString *name = [value lastPathComponent];
    BOOL legacy = [name isEqualToString:[slot stringByAppendingString:@".mp4"]];
    BOOL current = [name hasPrefix:[slot stringByAppendingString:@"-"]] && [name hasSuffix:@".mp4"];
    return legacy || current ? value : nil;
}

static NSDictionary *PVReadPreferences(void) {
    @synchronized ([PVRootListController class]) {
        NSMutableDictionary *values = [PVDefaults() mutableCopy];
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:PVPreferencesPath];
        if (disk) [values addEntriesFromDictionary:disk];
        return [values copy];
    }
}

// Serialize read-modify-write in this process; preserve every unrelated key.
static BOOL PVWritePreference(NSString *key, id value, NSError **error) {
    @synchronized ([PVRootListController class]) {
        NSMutableDictionary *values = [PVReadPreferences() mutableCopy];
        values[key] = value;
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

@interface PVRootListController ()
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
        self.title = @"鹏的锁屏视频";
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
    NSString *path = PVReadPreferences()[[slot stringByAppendingString:@"Path"]];
    if (![path isKindOfClass:[NSString class]] || path.length == 0) return @"未导入";
    if (![[NSFileManager defaultManager] isReadableFileAtPath:path]) return @"文件不存在或不可读";
    return @"已导入";
}

- (void)refreshImportUI {
    if (!_specifiers) return;
    for (NSString *identifier in @[@"importLock", @"clearLock", @"importHome", @"clearHome", @"importControl", @"clearControl"]) {
        PSSpecifier *specifier = [self specifierForID:identifier];
        [specifier setProperty:@(self.operationID == nil) forKey:@"enabled"];
        [self reloadSpecifier:specifier];
    }
    NSDictionary *preferences = PVReadPreferences();
    for (NSString *slot in @[@"lock", @"home", @"control"]) {
        NSString *capitalized = [slot capitalizedString];
        PSSpecifier *preview = [self specifierForID:[@"preview" stringByAppendingString:capitalized]];
        NSString *path = preferences[[slot stringByAppendingString:@"Path"]];
        BOOL available = [path isKindOfClass:NSString.class] && path.length > 0 &&
                         [NSFileManager.defaultManager isReadableFileAtPath:path];
        [preview setProperty:@(self.operationID == nil && available) forKey:@"enabled"];
        [self reloadSpecifier:preview];
        PSSpecifier *group = [self specifierForID:[slot stringByAppendingString:@"Group"]];
        [group setProperty:slot forKey:@"slot"];
        NSString *status = [self videoStatusForSpecifier:group];
        [group setProperty:[status stringByAppendingString:@"。视频音量独立调节，仍受系统媒体音量与静音模式影响。"] forKey:@"footerText"];
        [self reloadSpecifier:group];
    }
    self.navigationItem.prompt = self.operationID ? @"正在导入，请勿退出设置" : nil;
}

- (void)showError:(NSError *)error {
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

- (void)previewVideoForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    NSDictionary *preferences = PVReadPreferences();
    NSString *path = preferences[[slot stringByAppendingString:@"Path"]];
    if (![path isKindOfClass:NSString.class] || path.length == 0 ||
        ![NSFileManager.defaultManager isReadableFileAtPath:path]) {
        [self showError:PVError(@"请先导入对应视频，再点查看视频。")];
        return;
    }
    PVPreviewController *preview = [PVPreviewController new];
    preview.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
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
    self.importSlot = slot;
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
        if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
            [self finishImport:token error:PVError(@"所选项目不是可导出的视频。")];
            return;
        }
        self.busyStatus = @"正在读取视频…";
        NSString *stage = [PVVideoDirectory stringByAppendingPathComponent:
            [@".Import-" stringByAppendingString:token]];
        self.stageDirectory = stage;
        [self refreshImportUI];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSFileManager *manager = [NSFileManager defaultManager];
            NSError *directoryError = nil;
            NSDictionary *attributes = @{NSFilePosixPermissions: @0755,
                                           NSFileProtectionKey: NSFileProtectionNone};
            BOOL made = [manager createDirectoryAtPath:PVVideoDirectory withIntermediateDirectories:YES
                                            attributes:attributes error:&directoryError];
            if (made) made = [manager setAttributes:attributes ofItemAtPath:PVVideoDirectory error:&directoryError];
            if (made) made = [manager createDirectoryAtPath:stage withIntermediateDirectories:NO
                attributes:@{NSFilePosixPermissions: @0700, NSFileProtectionKey: NSFileProtectionNone}
                error:&directoryError];
            if (!made) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self finishImport:token error:directoryError]; });
                return;
            }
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
                        if (![manager copyItemAtURL:url toURL:stagedURL error:&copyError]) stagedURL = nil;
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
                [[NSFileManager defaultManager] removeItemAtPath:stage error:NULL];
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
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *attributes = @{NSFilePosixPermissions: @0644, NSFileProtectionKey: NSFileProtectionNone};
        BOOL ok = [fm setAttributes:attributes ofItemAtPath:url.path error:&error];
        if (ok) ok = PVCreatePoster(url, poster, &error);
        if (ok && rename(url.fileSystemRepresentation, destination.fileSystemRepresentation) != 0) {
            ok = NO;
            error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        }
        NSString *key = [slot stringByAppendingString:@"Path"];
        NSString *previous = PVOwnedVideoPath(PVReadPreferences()[key], slot);
        if (ok) {
            ok = PVWritePreference(key, destination, &error);
            if (!ok) [fm removeItemAtPath:destination error:NULL];
            else if (previous && ![previous isEqualToString:destination]) {
                [fm removeItemAtPath:previous error:NULL];
                [fm removeItemAtPath:[previous stringByAppendingString:@".poster.jpg"] error:NULL];
            }
        }
        if (!ok) [fm removeItemAtPath:poster error:NULL];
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
    if (stage) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [NSFileManager.defaultManager removeItemAtPath:stage error:nil];
    });
    [self refreshImportUI];
    if (error) [self showError:error];
}

- (void)confirmClearSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    NSDictionary *titles = @{@"lock": @"清除锁屏视频？", @"home": @"清除主屏幕视频？", @"control": @"清除控制中心视频？"};
    NSString *title = titles[slot] ?: @"清除视频？";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:@"只删除插件导入的副本，不会删除相册中的原视频。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        typeof(self) strongSelf = weakSelf;
        NSError *error = nil;
        NSString *key = [slot stringByAppendingString:@"Path"];
        NSString *path = PVOwnedVideoPath(PVReadPreferences()[key], slot);
        BOOL ok = PVWritePreference(key, @"", &error);
        if (ok && path) {
            if ([NSFileManager.defaultManager fileExistsAtPath:path])
                ok = [NSFileManager.defaultManager removeItemAtPath:path error:&error];
            [NSFileManager.defaultManager removeItemAtPath:[path stringByAppendingString:@".poster.jpg"] error:NULL];
        }
        [strongSelf refreshImportUI];
        if (!ok) [strongSelf showError:error];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dealloc {
    [_progressTimer invalidate];
    [_providerProgress cancel];
    [_exportSession cancelExport];
}
@end
