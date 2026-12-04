#import "PVRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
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
             @"lockPath": @"", @"homePath": @"", @"controlPath": @""};
}

static NSError *PVError(NSString *message) {
    return [NSError errorWithDomain:PVErrorDomain code:1
                          userInfo:@{NSLocalizedDescriptionKey: message ?: @"操作失败"}];
}

static NSArray<NSString *> *PVSlots(void) { return @[@"lock", @"home", @"control"]; }
static NSString *PVPathKey(NSString *slot) { return [slot stringByAppendingString:@"Path"]; }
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
        NSArray *entries = PVLibrary(values, slot);
        if (![entries isEqual:values[PVLibraryKey(slot)]] &&
            (entries.count || values[PVLibraryKey(slot)])) {
            PVWritePreferences(@{PVLibraryKey(slot): entries,
                PVPathKey(slot): values[PVPathKey(slot)]}, error);
        }
        return entries;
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

@interface PVVideoLibraryController : UITableViewController
- (instancetype)initWithSlot:(NSString *)slot;
@property (nonatomic, copy) NSString *slot;
@property (nonatomic, copy) NSArray<NSDictionary *> *entries;
@end

@implementation PVVideoLibraryController
- (instancetype)initWithSlot:(NSString *)slot {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) { _slot = [slot copy]; _entries = @[]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [@{@"lock": @"锁屏视频库", @"home": @"主屏幕视频库", @"control": @"控制中心视频库"} objectForKey:self.slot];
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
    NSError *error = nil;
    self.entries = PVReadLibrary(self.slot, &error);
    [self.tableView reloadData];
    self.navigationItem.rightBarButtonItem.enabled = self.entries.count > 0;
    UILabel *empty = [UILabel new];
    empty.text = @"暂无视频\n返回上一页从相册添加视频";
    empty.numberOfLines = 0;
    empty.textAlignment = NSTextAlignmentCenter;
    empty.textColor = UIColor.secondaryLabelColor;
    self.tableView.backgroundView = self.entries.count ? nil : empty;
    [self showLibraryError:error];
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
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"video"];
    NSDictionary *entry = self.entries[indexPath.row];
    BOOL selected = [PVReadPreferences()[PVPathKey(self.slot)] isEqual:entry[@"path"]];
    BOOL readable = PVVideoReadable(entry[@"path"]);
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
    if (self.presentedViewController || indexPath.row >= (NSInteger)self.entries.count) return;
    NSError *error = nil;
    PVSelectVideo(self.slot, self.entries[indexPath.row][@"path"], &error);
    [self reloadLibrary];
    [self showLibraryError:error];
}
- (void)previewEntry:(UIButton *)sender {
    if (self.presentedViewController || sender.tag < 0 || sender.tag >= (NSInteger)self.entries.count) return;
    NSString *path = self.entries[sender.tag][@"path"];
    if (!PVVideoReadable(path)) { [self showLibraryError:PVError(@"视频不存在或不可读。")]; return; }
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
        NSError *error = nil;
        PVDeleteVideo(strongSelf.slot, entry[@"path"], &error);
        [strongSelf reloadLibrary];
        [strongSelf showLibraryError:error];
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
        self.title = @"鹏的锁屏视频";
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSError *migrationError = nil;
    for (NSString *slot in PVSlots()) {
        PVReadLibrary(slot, &migrationError);
        if (migrationError) break;
    }
    [self refreshImportUI];
    if (migrationError) [self showError:migrationError];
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
    for (NSString *identifier in @[@"importLock", @"clearLock", @"libraryLock", @"importHome", @"clearHome", @"libraryHome", @"importControl", @"clearControl", @"libraryControl"]) {
        PSSpecifier *specifier = [self specifierForID:identifier];
        [specifier setProperty:@(self.operationID == nil) forKey:@"enabled"];
        [self reloadSpecifier:specifier];
    }
    NSDictionary *preferences = PVReadPreferences();
    for (NSString *slot in @[@"lock", @"home", @"control"]) {
        NSString *capitalized = [slot capitalizedString];
        PSSpecifier *preview = [self specifierForID:[@"preview" stringByAppendingString:capitalized]];
        NSString *path = preferences[[slot stringByAppendingString:@"Path"]];
        BOOL available = PVVideoReadable(path);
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

- (void)showLibraryForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    [self.navigationController pushViewController:[[PVVideoLibraryController alloc] initWithSlot:slot] animated:YES];
}

- (void)previewVideoForSlot:(NSString *)slot {
    if (self.operationID || self.presentedViewController) return;
    NSDictionary *preferences = PVReadPreferences();
    NSString *path = preferences[[slot stringByAppendingString:@"Path"]];
    if (!PVVideoReadable(path)) {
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
            if (made) made = [manager createDirectoryAtPath:stage withIntermediateDirectories:NO
                attributes:@{NSFilePosixPermissions: @0700, NSFileProtectionKey: NSFileProtectionNone}
                error:&directoryError];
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
    NSString *displayName = self.importName ?: destination.lastPathComponent;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *attributes = @{NSFilePosixPermissions: @0644, NSFileProtectionKey: NSFileProtectionNone};
        NSString *stagedPoster = [url.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"converted.poster.jpg"];
        BOOL installedVideo = NO, installedPoster = NO;
        BOOL ok = [fm setAttributes:attributes ofItemAtPath:url.path error:&error];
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
    NSDictionary *titles = @{@"lock": @"清空锁屏视频库？", @"home": @"清空主屏幕视频库？", @"control": @"清空控制中心视频库？"};
    NSString *title = titles[slot] ?: @"清空视频库？";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:@"将移除本场景所有已保存视频并停止播放。只删除插件管理的副本，不会删除相册原件或旧版外部路径文件。若只删除一个视频，请到视频库中操作。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.operationID) return;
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
