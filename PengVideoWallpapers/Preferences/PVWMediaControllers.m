// SPDX-License-Identifier: GPL-3.0-only
#import "PVWMediaControllers.h"
#import "PVWMediaStore.h"
#import "../Shared/PVWShared.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <AVKit/AVKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>

static NSString *PVWTimeString(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger value = (NSInteger)seconds;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(value / 60), (long)(value % 60)];
}
static void PVWAnchorSheet(UIAlertController *sheet, UIView *view, CGRect rect, UIBarButtonItem *item) {
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (item) popover.barButtonItem = item;
    else { popover.sourceView = view; popover.sourceRect = rect; }
}

// No synchronous video/image decode on the UI thread. Two workers, small images,
// explicit cancellation, and an independently bounded decoded-image cache.
@interface PVWImageTask : NSObject
@property(atomic) BOOL cancelled;
@property(atomic, strong) NSOperation *operation;
- (void)cancel;
@end
@implementation PVWImageTask
- (void)cancel { self.cancelled = YES; [self.operation cancel]; }
@end

@interface PVWThumbnailLoader : NSObject
@property(nonatomic, strong) NSOperationQueue *queue;
@property(nonatomic, strong) NSCache<NSString *, UIImage *> *cache;
@property(nonatomic, strong) NSHashTable<PVWImageTask *> *tasks;
- (PVWImageTask *)loadEntry:(NSDictionary *)entry completion:(void (^)(UIImage *image))completion;
- (void)cancelAll;
@end
@implementation PVWThumbnailLoader
- (instancetype)init {
    if ((self = [super init])) {
        static NSOperationQueue *jpegQueue;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            jpegQueue = [NSOperationQueue new];
            jpegQueue.name = @"com.penggg.videowallpapers.jpeg-thumbnails";
            jpegQueue.maxConcurrentOperationCount = 2;
            jpegQueue.qualityOfService = NSQualityOfServiceUtility;
        });
        _queue = jpegQueue;
        _tasks = [NSHashTable weakObjectsHashTable];
        _cache = [NSCache new];
        _cache.countLimit = 64;
        _cache.totalCostLimit = 24 * 1024 * 1024;
    }
    return self;
}
- (PVWImageTask *)loadEntry:(NSDictionary *)entry completion:(void (^)(UIImage *image))completion {
    PVWImageTask *task = [PVWImageTask new];
    [self.tasks addObject:task];
    NSString *key = [NSString stringWithFormat:@"%@-%@", entry[@"ID"], entry[@"PosterTime"] ?: @0];
    UIImage *cached = [self.cache objectForKey:key];
    if (cached) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!task.cancelled) completion(cached); });
        return task;
    }
    __weak PVWImageTask *weakTask = task;
    NSCache *cache = self.cache;
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            PVWImageTask *task = weakTask;
            if (!task || task.cancelled) return;
            CGImageRef cgImage = NULL;
            NSURL *posterURL = [[PVWMediaStore sharedStore] posterURLForEntry:entry];
            if (posterURL) {
                CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)posterURL, NULL);
                if (source) {
                    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
                        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
                        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @240};
                    cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
                    CFRelease(source);
                }
            }
            // The store always creates a real frame JPEG on import. Missing or
            // corrupt JPEGs stay placeholders; never start a video decoder here.
            UIImage *image = cgImage ? [UIImage imageWithCGImage:cgImage] : nil;
            if (cgImage) CGImageRelease(cgImage);
            if (task.cancelled) return;
            if (image) [cache setObject:image forKey:key cost:(NSUInteger)(image.size.width * image.size.height * 4)];
            dispatch_async(dispatch_get_main_queue(), ^{ if (!task.cancelled) completion(image); });
        }
    }];
    task.operation = operation;
    [self.queue addOperation:operation];
    return task;
}
- (void)cancelAll { for (PVWImageTask *task in self.tasks) [task cancel]; }
- (void)dealloc { for (PVWImageTask *task in _tasks) [task cancel]; }
@end

@interface PVWMediaCell : UITableViewCell
@property(nonatomic, strong) PVWImageTask *imageTask;
@property(nonatomic, copy) NSString *representedID;
@end
@implementation PVWMediaCell
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = 62, x = 16 + side + 14;
    self.imageView.frame = CGRectMake(16, (self.contentView.bounds.size.height - side) / 2, side, side);
    CGFloat width = MAX(0, self.contentView.bounds.size.width - x - 12);
    CGFloat titleHeight = self.textLabel.font.lineHeight;
    CGFloat detailHeight = self.detailTextLabel.font.lineHeight;
    CGFloat y = (self.contentView.bounds.size.height - titleHeight - detailHeight - 6) / 2;
    self.textLabel.frame = CGRectMake(x, y, width, titleHeight);
    self.detailTextLabel.frame = CGRectMake(x, y + titleHeight + 6, width, detailHeight);
}
- (void)prepareForReuse { [super prepareForReuse]; [self.imageTask cancel]; self.imageTask = nil; self.representedID = nil; self.imageView.image = nil; }
- (void)dealloc { [_imageTask cancel]; }
@end

// Preview is deliberately separate from the wallpaper's configuration and audio.
@interface PVWPreviewController : AVPlayerViewController
- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title;
@end
@implementation PVWPreviewController
- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title {
    if ((self = [super init])) {
        self.title = title;
        self.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:[AVURLAsset URLAssetWithURL:url options:@{AVURLAssetReferenceRestrictionsKey: @(AVAssetReferenceRestrictionForbidAll)}]]];
        self.player.muted = YES;
        self.player.allowsExternalPlayback = NO;
        self.allowsPictureInPicturePlayback = NO;
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"开启声音" style:UIBarButtonItemStylePlain target:self action:@selector(toggleSound)];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pausePreview) name:UIApplicationWillResignActiveNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pausePreview) name:AVAudioSessionInterruptionNotification object:nil];
    }
    return self;
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self.player play]; }
- (void)toggleSound { self.player.muted = !self.player.muted; self.navigationItem.rightBarButtonItem.title = self.player.muted ? @"开启声音" : @"静音"; }
- (void)pausePreview { [self.player pause]; self.player.muted = YES; self.navigationItem.rightBarButtonItem.title = @"开启声音"; }
- (void)viewWillDisappear:(BOOL)animated { [self pausePreview]; [super viewWillDisappear:animated]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [self.player pause]; }
@end

@interface PVWMediaLibraryController () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic, copy) void (^selectionHandler)(NSDictionary *entry);
@property(nonatomic, copy) NSArray<NSDictionary *> *entries;
@property(nonatomic, strong) PVWThumbnailLoader *thumbnails;
@property(nonatomic, strong) UIBarButtonItem *importButton;
@property(nonatomic, strong) NSProgress *providerProgress;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) NSUInteger refreshGeneration;
@property(nonatomic, copy) NSDictionary *pendingNotice;
@property(nonatomic) BOOL noticeScheduled;
@property(nonatomic) NSUInteger noticeAttempts;
@property(nonatomic) BOOL originalPopGestureEnabled;
@property(nonatomic, weak) UIGestureRecognizer *hostPopGesture;
@end

@implementation PVWMediaLibraryController
- (instancetype)initWithSelectionHandler:(void (^)(NSDictionary *))handler {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _selectionHandler = [handler copy]; _entries = @[]; _thumbnails = [PVWThumbnailLoader new];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.selectionHandler ? @"选择视频" : @"视频素材库";
    self.hostPopGesture = self.navigationController.interactivePopGestureRecognizer;
    self.originalPopGestureEnabled = self.hostPopGesture.enabled;
    self.importButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(importTapped:)];
    self.importButton.accessibilityLabel = @"导入视频";
    self.navigationItem.rightBarButtonItem = self.importButton;
    self.tableView.rowHeight = 86;
    self.tableView.estimatedRowHeight = 86;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refreshLibrary) forControlEvents:UIControlEventValueChanged];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshLibrary) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refreshLibrary]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self presentPendingNotice]; }
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    for (PVWMediaCell *cell in self.tableView.visibleCells) [cell.imageTask cancel];
    [self.thumbnails cancelAll];
}
- (void)didReceiveMemoryWarning { [super didReceiveMemoryWarning]; [self.thumbnails.cache removeAllObjects]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_providerProgress cancel]; [_thumbnails cancelAll]; if (_busy) _hostPopGesture.enabled = _originalPopGestureEnabled; }
- (void)setBusy:(BOOL)busy message:(NSString *)message {
    self.busy = busy;
    self.importButton.enabled = !busy;
    self.navigationItem.hidesBackButton = busy;
    self.navigationController.interactivePopGestureRecognizer.enabled = busy ? NO : self.originalPopGestureEnabled;
    self.navigationItem.prompt = busy ? message : nil;
    if (busy) { ++self.refreshGeneration; self.refreshing = NO; [self.refreshControl endRefreshing]; }
    [self.tableView reloadData];
}
- (void)refreshLibrary {
    if (self.busy) { [self.refreshControl endRefreshing]; return; }
    NSUInteger generation = ++self.refreshGeneration;
    self.refreshing = YES;
    __weak typeof(self) weakSelf = self;
    [[PVWMediaStore sharedStore] refreshWithCompletion:^(NSArray<NSDictionary *> *entries, NSError *error) {
        typeof(self) self = weakSelf;
        if (!self || generation != self.refreshGeneration) return;
        self.refreshing = NO;
        [self.refreshControl endRefreshing];
        if (error) { [self showNotice:@"无法读取素材库" message:error.localizedDescription]; return; }
        self.entries = entries ?: @[];
        [self.thumbnails.cache removeAllObjects];
        [self.tableView reloadData];
        [self updateEmptyState];
    }];
}
- (void)updateEmptyState {
    if (self.entries.count) { self.tableView.backgroundView = nil; return; }
    UILabel *label = [UILabel new];
    label.text = @"还没有视频\n\n点按右上角 ＋，从照片或文件导入。\n视频只保存在本机，不会上传。";
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.secondaryLabelColor;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.adjustsFontForContentSizeCategory = YES;
    self.tableView.backgroundView = label;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.entries.count; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return MAX(86, ceil([UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight + [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1].lineHeight + 28));
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"本机视频"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.selectionHandler ? @"点按视频以选择。右侧详情按钮可以预览、选取封面或管理视频；这些操作不会自动改变当前选择。" : @"点按视频以预览、设置为壁纸或更换封面。删除会同时清除此视频在锁屏和主屏幕的引用，不会删除照片或文件中的原件。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PVWMediaCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Video"];
    if (!cell) cell = [[PVWMediaCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Video"];
    [cell.imageTask cancel];
    NSDictionary *entry = self.entries[indexPath.row];
    cell.representedID = entry[@"ID"];
    cell.textLabel.text = entry[@"Title"] ?: @"未命名视频";
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    NSDictionary *prefs = PVWReadPreferences();
    NSString *selection = @"";
    BOOL lock = [prefs[@"LockVideoID"] isEqual:entry[@"ID"]], home = [prefs[@"HomeVideoID"] isEqual:entry[@"ID"]];
    if (lock && home) selection = @" · 锁屏与主屏幕";
    else if (lock) selection = @" · 锁屏";
    else if (home) selection = @" · 主屏幕";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %.1f MiB%@", PVWTimeString([entry[@"Duration"] doubleValue]), [entry[@"Bytes"] doubleValue] / 1048576., selection];
    cell.imageView.image = [UIImage systemImageNamed:@"video.fill"];
    cell.imageView.tintColor = UIColor.secondaryLabelColor;
    cell.imageView.backgroundColor = UIColor.secondarySystemFillColor;
    cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
    cell.imageView.clipsToBounds = YES;
    cell.imageView.layer.cornerRadius = 10;
    cell.accessoryType = UITableViewCellAccessoryDetailButton;
    cell.userInteractionEnabled = !self.busy;
    __weak PVWMediaCell *weakCell = cell;
    NSString *identifier = entry[@"ID"];
    PVWImageTask *task = [self.thumbnails loadEntry:entry completion:^(UIImage *image) {
        PVWMediaCell *cell = weakCell;
        if (!cell || ![cell.representedID isEqual:identifier] || cell.imageTask.cancelled) return;
        if (image) { cell.imageView.image = image; [cell setNeedsLayout]; }
    }];
    cell.imageTask = task;
    return cell;
}
- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath { if ([cell isKindOfClass:PVWMediaCell.class]) [((PVWMediaCell *)cell).imageTask cancel]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busy || indexPath.row < 0 || (NSUInteger)indexPath.row >= self.entries.count) return;
    NSDictionary *entry = self.entries[indexPath.row];
    if (self.selectionHandler) self.selectionHandler(entry);
    else [self showActionsForEntry:entry indexPath:indexPath];
}
- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    if (!self.busy && indexPath.row >= 0 && (NSUInteger)indexPath.row < self.entries.count) [self showActionsForEntry:self.entries[indexPath.row] indexPath:indexPath];
}
- (void)showActionsForEntry:(NSDictionary *)entry indexPath:(NSIndexPath *)indexPath {
    if (self.busy || self.presentedViewController) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry[@"Title"] message:@"预览和选取封面不会改变当前壁纸选择。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"设为锁屏视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf selectEntry:entry lock:YES home:NO]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"设为主屏幕视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf selectEntry:entry lock:NO home:YES]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"同时设为锁屏与主屏幕" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf selectEntry:entry lock:YES home:YES]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"预览视频（默认静音）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf previewEntry:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"选取视频帧作为封面" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf editPosterForEntry:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"删除视频…" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) { [weakSelf confirmDeleteEntry:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    PVWAnchorSheet(sheet, self.tableView, [self.tableView rectForRowAtIndexPath:indexPath], nil);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)selectEntry:(NSDictionary *)entry lock:(BOOL)lock home:(BOOL)home {
    if (self.busy) return;
    if (![[PVWMediaStore sharedStore] videoURLForEntry:entry]) { [self showNotice:@"视频已不可用" message:@"请刷新素材库或重新导入。原有选择保持不变。"]; return; }
    NSMutableDictionary *changes = [NSMutableDictionary new];
    if (lock) changes[@"LockVideoID"] = entry[@"ID"];
    if (home) changes[@"HomeVideoID"] = entry[@"ID"];
    NSError *error = nil;
    if (!PVWWritePreferences(changes, &error)) [self showNotice:@"未能设置视频" message:error.localizedDescription];
    else { [self.tableView reloadData]; [self showNotice:@"已选择视频" message:@"已保存视频选择。是否播放仍由总开关和各屏幕开关决定，声音设置不会被更改。"]; }
}
- (void)previewEntry:(NSDictionary *)entry {
    if (self.busy) return;
    NSURL *url = [[PVWMediaStore sharedStore] videoURLForEntry:entry];
    if (!url) { [self showNotice:@"无法预览" message:@"视频文件已不可用，请刷新或重新导入。"]; return; }
    [self.navigationController pushViewController:[[PVWPreviewController alloc] initWithURL:url title:entry[@"Title"]] animated:YES];
}
- (void)editPosterForEntry:(NSDictionary *)entry {
    if (self.busy) return;
    __weak typeof(self) weakSelf = self;
    PVWPosterController *poster = [[PVWPosterController alloc] initWithEntry:entry completion:^{ [weakSelf refreshLibrary]; }];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:poster];
    navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:navigation animated:YES completion:nil];
}
- (void)confirmDeleteEntry:(NSDictionary *)entry {
    if (self.busy) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除这个视频？" message:@"本机素材副本及封面将被删除。锁屏与主屏幕若选用了此视频，其选择会一并清空；其他视频和原始文件不受影响。" preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
        typeof(self) self = weakSelf;
        if (!self || self.busy) return;
        [self setBusy:YES message:@"正在删除…"];
        [[PVWMediaStore sharedStore] deleteVideoWithID:entry[@"ID"] completion:^(BOOL success, NSError *error) {
            typeof(self) self = weakSelf;
            [self setBusy:NO message:nil];
            [self refreshLibrary];
            if (success && error) [self showNotice:@"视频已移出素材库，但清理未完成" message:error.localizedDescription];
            else [self showNotice:success ? @"已删除视频" : @"删除失败" message:success ? @"已清理素材副本及相关壁纸选择。" : error.localizedDescription];
        }];
    }]];
    // UIAlertController's alert style has no popover; the action sheets above do.
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)importTapped:(UIBarButtonItem *)sender {
    if (self.busy || self.presentedViewController) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"导入视频" message:@"将创建本机副本，原始视频不会被修改。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"从照片选择视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf openPhotos]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"从文件选择视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf openFiles]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    PVWAnchorSheet(sheet, self.view, self.view.bounds, sender);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)openPhotos {
    if (self.busy) return;
    [self setBusy:YES message:@"正在选择视频…"];
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.videosFilter;
    configuration.selectionLimit = 1;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    picker.presentationController.delegate = self;
    [self presentViewController:picker animated:YES completion:^{ picker.presentationController.delegate = self; }];
}
- (void)openFiles {
    if (self.busy) return;
    [self setBusy:YES message:@"正在选择视频…"];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeMovie] asCopy:NO];
    picker.allowsMultipleSelection = NO;
    picker.delegate = self;
    picker.presentationController.delegate = self;
    [self presentViewController:picker animated:YES completion:^{ picker.presentationController.delegate = self; }];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    // Interactive dismissal is cancellation, not an import failure.
    if ([presentationController.presentedViewController isKindOfClass:PHPickerViewController.class] || [presentationController.presentedViewController isKindOfClass:UIDocumentPickerViewController.class]) {
        [self.providerProgress cancel]; self.providerProgress = nil;
        [self setBusy:NO message:nil];
    }
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) { [self setBusy:NO message:nil]; return; }
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [self finishImportWithEntry:nil error:PVWError(201, @"照片提供方未返回可读取的视频。请尝试从文件导入。")]; return;
    }
    self.navigationItem.prompt = @"正在下载并导入视频…";
    NSString *name = provider.suggestedName ?: @"照片视频";
    __weak typeof(self) weakSelf = self;
    self.providerProgress = [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
        typeof(self) self = weakSelf;
        if (!self) return;
        if (!url || error) {
            // Only the error crosses to main. Never defer a provider's temp URL.
            NSError *failure = error ?: PVWError(202, @"照片提供方没有返回视频文件。请稍后重试。");
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finishImportWithEntry:nil error:failure]; });
            return;
        }
        // CONTRACT: the store synchronously snapshots this temporary URL before
        // returning, including security scope. It MUST be called in this callback.
        [[PVWMediaStore sharedStore] importVideoAtURL:url suggestedName:name completion:^(NSDictionary *entry, NSError *importError) {
            [weakSelf finishImportWithEntry:entry error:importError];
        }];
    }];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { [self setBusy:NO message:nil]; }
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) { [self setBusy:NO message:nil]; return; }
    self.navigationItem.prompt = @"正在导入视频…";
    NSURL *url = urls.firstObject;
    __weak typeof(self) weakSelf = self;
    // Files URLs are persistent document-provider references, unlike PHPicker's
    // callback-scoped temporary URL. Snapshot large Files imports off the UI
    // thread; the store alone starts/stops security-scoped access.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [[PVWMediaStore sharedStore] importVideoAtURL:url suggestedName:url.lastPathComponent completion:^(NSDictionary *entry, NSError *error) {
            [weakSelf finishImportWithEntry:entry error:error];
        }];
    });
}
- (void)finishImportWithEntry:(NSDictionary *)entry error:(NSError *)error {
    self.providerProgress = nil;
    [self setBusy:NO message:nil];
    [self refreshLibrary];
    if (entry && !error) [self showNotice:@"导入成功" message:@"视频已加入本机素材库。导入不会自动替换当前壁纸，请点按视频进行设置。"]; 
    else if (error.code != NSUserCancelledError && error.code != NSURLErrorCancelled) [self showNotice:@"未能导入视频" message:error.localizedDescription ?: @"请确认文件是受支持的视频，并检查剩余存储空间。"]; 
}
- (void)showNotice:(NSString *)title message:(NSString *)message {
    self.pendingNotice = @{ @"title": title ?: @"提示", @"message": message ?: @"请稍后重试。" };
    self.noticeAttempts = 0;
    [self presentPendingNotice];
}
- (void)presentPendingNotice {
    if (!self.pendingNotice || !self.isViewLoaded || !self.view.window || self.navigationController.topViewController != self) return;
    if (self.presentedViewController || self.transitionCoordinator) {
        if (!self.noticeScheduled && self.noticeAttempts < 20) {
            self.noticeAttempts++;
            self.noticeScheduled = YES;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                weakSelf.noticeScheduled = NO; [weakSelf presentPendingNotice];
            });
        }
        return;
    }
    NSDictionary *notice = self.pendingNotice;
    self.pendingNotice = nil;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:notice[@"title"] message:notice[@"message"] preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) { [weakSelf presentPendingNotice]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

// Process-wide single-permit renderer. A UI timeout/cancel suppresses delivery
// but DOES NOT release the permit: only AVFoundation's terminal callback does.
// If AVFoundation never acknowledges cancellation, later requests fail closed
// instead of creating more decoder work. No request or callback owns a UI owner.
@class PVWFrameRequest;
@interface PVWFrameRenderer : NSObject
@property(nonatomic, strong) dispatch_queue_t stateQueue;
@property(nonatomic, strong) PVWFrameRequest *activeRequest;
+ (instancetype)sharedRenderer;
- (PVWFrameRequest *)requestEntry:(NSDictionary *)entry time:(NSTimeInterval)seconds completion:(void (^)(UIImage *, NSTimeInterval, NSError *))completion;
- (void)cancelRequest:(PVWFrameRequest *)request;
@end

@interface PVWFrameRequest : NSObject
@property(atomic) BOOL cancelled;
@property(nonatomic) BOOL delivered;
@property(nonatomic, strong) AVAssetImageGenerator *generator;
@property(nonatomic, copy) void (^completion)(UIImage *, NSTimeInterval, NSError *);
- (void)cancel;
@end
@implementation PVWFrameRequest
- (void)cancel { self.cancelled = YES; [[PVWFrameRenderer sharedRenderer] cancelRequest:self]; }
@end

@implementation PVWFrameRenderer
+ (instancetype)sharedRenderer {
    static PVWFrameRenderer *renderer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        renderer = [PVWFrameRenderer new];
        renderer.stateQueue = dispatch_queue_create("com.penggg.videowallpapers.frame-renderer", DISPATCH_QUEUE_SERIAL);
    });
    return renderer;
}
- (void)deliverRequest:(PVWFrameRequest *)request image:(UIImage *)image time:(NSTimeInterval)seconds error:(NSError *)error {
    // All fields except cancelled are private to stateQueue.
    if (request.delivered) return;
    request.delivered = YES;
    void (^completion)(UIImage *, NSTimeInterval, NSError *) = request.completion;
    request.completion = nil;
    if (request.cancelled || !completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!request.cancelled) completion(image, seconds, error);
    });
}
- (PVWFrameRequest *)requestEntry:(NSDictionary *)entry time:(NSTimeInterval)seconds completion:(void (^)(UIImage *, NSTimeInterval, NSError *))completion {
    PVWFrameRequest *request = [PVWFrameRequest new];
    request.completion = completion;
    NSDictionary *snapshot = [entry copy];
    dispatch_async(self.stateQueue, ^{
        if (request.cancelled) { request.completion = nil; return; }
        if (self.activeRequest) {
            [self deliverRequest:request image:nil time:seconds error:PVWError(211, @"上一帧仍在结束处理，请稍后移动滑块重试。为保护性能，未启动新的解码器。")];
            return;
        }
        NSURL *url = [[PVWMediaStore sharedStore] videoURLForEntry:snapshot];
        if (!url) {
            [self deliverRequest:request image:nil time:seconds error:PVWError(212, @"视频已不可用，请取消并刷新素材库。")];
            return;
        }
        self.activeRequest = request; // exactly one process-wide renderer permit
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{
            AVURLAssetPreferPreciseDurationAndTimingKey: @YES,
            AVURLAssetReferenceRestrictionsKey: @(AVAssetReferenceRestrictionForbidAll)}];
        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        generator.appliesPreferredTrackTransform = YES;
        generator.maximumSize = CGSizeMake(1200, 1200);
        generator.requestedTimeToleranceBefore = kCMTimeZero;
        generator.requestedTimeToleranceAfter = kCMTimeZero;
        request.generator = generator;
        __weak PVWFrameRequest *weakRequest = request;
        [generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:CMTimeMakeWithSeconds(seconds, 600)]] completionHandler:^(CMTime requestedTime, CGImageRef frame, CMTime actualTime, AVAssetImageGeneratorResult result, NSError *error) {
            (void)requestedTime;
            PVWFrameRequest *finished = weakRequest;
            if (!finished) return;
            UIImage *image = result == AVAssetImageGeneratorSucceeded && frame ? [UIImage imageWithCGImage:frame] : nil;
            NSTimeInterval actualSeconds = CMTIME_IS_VALID(actualTime) ? CMTimeGetSeconds(actualTime) : seconds;
            if (!isfinite(actualSeconds)) actualSeconds = seconds;
            NSError *failure = image ? nil : (error ?: PVWError(213, @"无法读取这一帧，请移动滑块重试。"));
            dispatch_async(self.stateQueue, ^{
                if (self.activeRequest != finished) return;
                [self deliverRequest:finished image:image time:MAX(0, actualSeconds) error:failure];
                finished.generator = nil;
                self.activeRequest = nil; // ONLY terminal AVFoundation callback
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), self.stateQueue, ^{
            if (self.activeRequest != request || request.delivered) return;
            [self deliverRequest:request image:nil time:seconds error:PVWError(214, @"读取视频帧超时。你可以取消，或稍后移动滑块重试；原有封面未被修改。")];
            [request.generator cancelAllCGImageGeneration];
            // Intentionally keep activeRequest until the real terminal callback.
        });
    });
    return request;
}
- (void)cancelRequest:(PVWFrameRequest *)request {
    dispatch_async(self.stateQueue, ^{
        request.completion = nil;
        if (self.activeRequest == request) [request.generator cancelAllCGImageGeneration];
        // No permit release here: cancellation is a request, not termination.
    });
}
@end

@interface PVWPosterController () <UIAdaptivePresentationControllerDelegate>
@property(nonatomic, copy) NSDictionary *entry;
@property(nonatomic, copy) void (^completion)(void);
@property(nonatomic, strong) UIImageView *frameView;
@property(nonatomic, strong) UISlider *slider;
@property(nonatomic, strong) UILabel *timeLabel;
@property(nonatomic, strong) UILabel *hintLabel;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) PVWFrameRequest *frameRequest;
@property(nonatomic, strong) UIBarButtonItem *saveButton;
@property(atomic) NSUInteger frameGeneration;
@property(nonatomic) NSTimeInterval duration;
@property(nonatomic) NSTimeInterval displayedTime;
@property(nonatomic) BOOL frameReady;
@property(nonatomic) BOOL saving;
@property(atomic) BOOL closing;
@end

@implementation PVWPosterController
- (instancetype)initWithEntry:(NSDictionary *)entry completion:(void (^)(void))completion {
    if ((self = [super init])) {
        _entry = [entry copy]; _completion = [completion copy];
        _duration = [entry[@"Duration"] doubleValue];
        if (!isfinite(_duration) || _duration <= 0) _duration = 0;
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选取封面";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancelTapped)];
    self.saveButton = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(saveTapped)];
    self.saveButton.enabled = NO;
    self.navigationItem.rightBarButtonItem = self.saveButton;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    self.frameView = [UIImageView new];
    self.frameView.backgroundColor = UIColor.blackColor;
    self.frameView.contentMode = UIViewContentModeScaleAspectFit;
    self.frameView.clipsToBounds = YES;
    self.frameView.layer.cornerRadius = 16;
    self.frameView.isAccessibilityElement = YES;
    self.frameView.accessibilityLabel = @"当前视频帧预览";
    self.timeLabel = [UILabel new];
    self.timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightMedium];
    self.timeLabel.textAlignment = NSTextAlignmentCenter;
    self.slider = [UISlider new];
    self.slider.minimumValue = 0;
    self.slider.maximumValue = (float)MAX(0, self.duration - .002);
    self.slider.value = MIN(self.slider.maximumValue, MAX(0, [self.entry[@"PosterTime"] doubleValue]));
    self.slider.enabled = self.duration > 0;
    self.slider.accessibilityLabel = @"封面时间";
    [self.slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    self.hintLabel = [UILabel new];
    self.hintLabel.numberOfLines = 0;
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.textColor = UIColor.secondaryLabelColor;
    self.hintLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.hintLabel.adjustsFontForContentSizeCategory = YES;
    UILabel *explanation = [UILabel new];
    explanation.text = @"拖动滑块，选择视频中的真实画面。\n只有点按“保存”才会更新封面；取消不会修改视频、封面或壁纸选择。";
    explanation.numberOfLines = 0;
    explanation.textAlignment = NSTextAlignmentCenter;
    explanation.textColor = UIColor.secondaryLabelColor;
    explanation.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    explanation.adjustsFontForContentSizeCategory = YES;
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.frameView, self.timeLabel, self.slider, self.spinner, self.hintLabel, explanation]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 18;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:22],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-22],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44],
        [self.frameView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:.46]
    ]];
    [self requestFrame];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.presentationController.delegate = self;
}
- (void)sliderChanged:(UISlider *)slider { [self requestFrame]; }
- (void)requestFrame {
    if (self.closing || self.saving) return;
    NSUInteger generation = ++self.frameGeneration;
    self.frameReady = NO;
    self.saveButton.enabled = NO;
    [self.frameRequest cancel];
    self.frameRequest = nil;
    [self.spinner startAnimating];
    NSTimeInterval requested = self.slider.value;
    self.slider.accessibilityValue = PVWTimeString(requested);
    self.timeLabel.text = [NSString stringWithFormat:@"%@ / %@", PVWTimeString(requested), PVWTimeString(self.duration)];
    self.hintLabel.text = @"正在读取视频画面…";
    __weak typeof(self) weakSelf = self;
    // Coalescing is main-thread-only. The service owns no strong UI reference.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) self = weakSelf;
        if (!self || self.closing || generation != self.frameGeneration) return;
        self.frameRequest = [[PVWFrameRenderer sharedRenderer] requestEntry:self.entry time:requested completion:^(UIImage *image, NSTimeInterval actualSeconds, NSError *error) {
            typeof(self) self = weakSelf;
            if (!self || self.closing || generation != self.frameGeneration) return;
            [self.spinner stopAnimating];
            self.frameView.image = image;
            self.frameReady = image != nil;
            self.saveButton.enabled = self.frameReady;
            self.displayedTime = isfinite(actualSeconds) ? MAX(0, actualSeconds) : requested;
            self.timeLabel.text = [NSString stringWithFormat:@"%@ / %@", PVWTimeString(self.displayedTime), PVWTimeString(self.duration)];
            self.hintLabel.text = image ? @"这张画面只会在保存后成为新封面。" : (error.localizedDescription ?: @"无法读取这一帧，请移动滑块重试。视频也可能已被删除。");
        }];
    });
}
- (void)saveTapped {
    if (self.saving || self.closing || !self.frameReady) return;
    self.saving = YES;
    self.modalInPresentation = YES;
    self.navigationController.modalInPresentation = YES;
    self.saveButton.enabled = NO;
    self.navigationItem.leftBarButtonItem.enabled = NO;
    self.slider.enabled = NO;
    self.hintLabel.text = @"正在保存封面…";
    [self.spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [[PVWMediaStore sharedStore] updatePosterForVideoID:self.entry[@"ID"] atTime:self.displayedTime completion:^(BOOL success, NSError *error) {
        typeof(self) self = weakSelf;
        if (!self) return;
        self.saving = NO;
        [self.spinner stopAnimating];
        self.modalInPresentation = NO;
        self.navigationController.modalInPresentation = NO;
        if (success) {
            self.closing = YES;
            void (^completion)(void) = self.completion;
            [self dismissViewControllerAnimated:YES completion:completion];
        } else {
            self.saveButton.enabled = self.frameReady;
            self.navigationItem.leftBarButtonItem.enabled = YES;
            self.slider.enabled = self.duration > 0;
            self.hintLabel.text = @"未保存。你可以重试或取消。";
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"封面保存失败" message:error.localizedDescription ?: @"请稍后重试，原有封面未被此页面更改。" preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:alert animated:YES completion:nil];
        }
    }];
}
- (void)cancelWork { ++self.frameGeneration; [self.frameRequest cancel]; self.frameRequest = nil; }
- (void)cancelTapped {
    if (self.saving) return;
    self.closing = YES;
    [self cancelWork];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (BOOL)presentationControllerShouldDismiss:(UIPresentationController *)presentationController { return !self.saving; }
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController { self.closing = YES; [self cancelWork]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self cancelWork]; }
- (void)dealloc { [_frameRequest cancel]; }
@end
