#import "VSBLibraryViewController.h"
#import "VSBPrefsSupport.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

@interface VSBVideoPreviewController : UIViewController
@property (nonatomic, copy) NSString *videoPath, *videoTitle;
@property (nonatomic, copy) void (^apply)(void);
@property (nonatomic, strong) AVQueuePlayer *player;
@property (nonatomic, strong) AVPlayerLooper *looper;
@property (nonatomic, strong) AVPlayerLayer *playerLayer;
@property (nonatomic, strong) AVPlayerItem *observedItem;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation VSBVideoPreviewController
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor = UIColor.blackColor;
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:self.videoPath]];
    self.player = [AVQueuePlayer queuePlayerWithItems:@[]];
    self.player.muted = YES; self.player.volume = 0.5;
    self.player.preventsDisplaySleepDuringVideoPlayback = NO;
    self.looper = [AVPlayerLooper playerLooperWithPlayer:self.player templateItem:item];
    self.playerLayer = [AVPlayerLayer playerLayerWithPlayer:self.player];
    self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    [self.view.layer addSublayer:self.playerLayer];
    self.statusLabel = [UILabel new]; self.statusLabel.text = self.videoTitle;
    self.statusLabel.textColor = UIColor.whiteColor; self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 2;
    UIButton *close = [self button:@"关闭" action:@selector(close)];
    UIButton *mute = [self button:@"试听声音" action:@selector(toggleMute:)];
    UIButton *apply = [self button:@"应用到锁屏" action:@selector(applyVideo)];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, close, mute, apply]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 10;
    stack.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65]; stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16]
    ]];
    self.observedItem = self.player.currentItem;
    [self.observedItem addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:NULL];
}
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal]; button.tintColor = UIColor.whiteColor;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return button;
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (object == self.observedItem && [keyPath isEqualToString:@"status"]) {
        if (self.observedItem.status == AVPlayerItemStatusFailed) dispatch_async(dispatch_get_main_queue(), ^{
            self.statusLabel.text = @"无法播放此视频，请关闭后重新导入。";
        });
    } else [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.playerLayer.frame = self.view.bounds; [CATransaction commit];
}
// Retain the layer and looper while hidden; an interrupted dismissal can reappear.
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self.player play]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.player pause]; }
- (void)dealloc {
    [_observedItem removeObserver:self forKeyPath:@"status"];
    [_player pause]; [_looper disableLooping]; _playerLayer.player = nil;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)toggleMute:(UIButton *)button {
    self.player.muted = !self.player.muted;
    [button setTitle:self.player.muted ? @"试听声音" : @"静音预览" forState:UIControlStateNormal];
}
- (void)applyVideo {
    void (^apply)(void) = self.apply;
    [self dismissViewControllerAnimated:YES completion:^{ if (apply) apply(); }];
}
@end

@interface VSBLibraryViewController ()
@property (nonatomic, copy) NSArray<NSDictionary *> *videos;
@property (nonatomic, copy) NSString *selectedPath;
@property (nonatomic, strong) NSCache *covers;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL writing;
@end

@implementation VSBLibraryViewController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"锁屏视频库"; self.tableView.rowHeight = 76;
    self.covers = [NSCache new]; self.covers.countLimit = 60;
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadLibrary]; }
- (void)reloadLibrary {
    NSUInteger token = ++self.generation;
    dispatch_async(VSBPrefsQueue(), ^{
        NSDictionary *prefs = VSBEditablePrefs();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.generation) return;
            self.videos = prefs[@"videos"]; self.selectedPath = prefs[@"videoPath"];
            UILabel *empty = [UILabel new]; empty.text = @"尚无视频，请返回设置导入。"; empty.textAlignment = NSTextAlignmentCenter;
            self.tableView.backgroundView = self.videos.count ? nil : empty;
            [self.tableView reloadData];
        });
    });
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.videos.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"video"];
    NSDictionary *row = self.videos[indexPath.row]; NSString *ident = row[@"id"];
    cell.textLabel.text = row[@"title"]; cell.accessoryType = UITableViewCellAccessoryDetailButton;
    cell.detailTextLabel.text = [row[@"videoPath"] isEqual:self.selectedPath] ? @"当前锁屏视频" : @"轻点预览并应用到锁屏";
    cell.imageView.image = [self.covers objectForKey:ident] ?: [UIImage systemImageNamed:@"film"];
    cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
    if (![self.covers objectForKey:ident]) {
        NSUInteger token = self.generation;
        dispatch_async(VSBPrefsQueue(), ^{
            NSString *path = VSBManagedFile(row[@"coverPath"]); struct stat st;
            UIImage *image;
            if (path && lstat(path.fileSystemRepresentation, &st) == 0 && st.st_size <= 2 * 1024 * 1024) {
                CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
                if (source) {
                    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@96,
                        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                        (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES};
                    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
                    if (thumb) { image = [UIImage imageWithCGImage:thumb]; CGImageRelease(thumb); }
                    CFRelease(source);
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (token != self.generation) return;
                [self.covers setObject:image ?: [UIImage systemImageNamed:@"film"] forKey:ident];
                UITableViewCell *visible = [self.tableView cellForRowAtIndexPath:indexPath];
                if (indexPath.row < (NSInteger)self.videos.count && [self.videos[indexPath.row][@"id"] isEqual:ident]) {
                    visible.imageView.image = [self.covers objectForKey:ident]; [visible setNeedsLayout];
                }
            });
        });
    }
    return cell;
}
// Resolve by UUID against the latest disk snapshot, not a stale row index.
- (void)changeVideo:(NSDictionary *)snapshot title:(NSString *)title deleting:(BOOL)deleting {
    if (self.writing) return; self.writing = YES;
    dispatch_async(VSBPrefsQueue(), ^{
        NSMutableDictionary *prefs = VSBEditablePrefs(); NSMutableArray *list = [prefs[@"videos"] mutableCopy];
        NSUInteger index = [list indexOfObjectPassingTest:^BOOL(NSDictionary *row, NSUInteger __unused idx, BOOL __unused *stop) {
            return [row[@"id"] isEqual:snapshot[@"id"]] && [row[@"videoPath"] isEqual:snapshot[@"videoPath"]];
        }];
        BOOL ok = NO; NSString *message = @"视频记录已变化，请重试。";
        if (index != NSNotFound) {
            NSDictionary *row = list[index];
            if (deleting) {
                [list removeObjectAtIndex:index];
                if ([prefs[@"videoPath"] isEqual:row[@"videoPath"]]) prefs[@"videoPath"] = @"";
            } else if (title) {
                NSMutableDictionary *renamed = [row mutableCopy]; renamed[@"title"] = title; list[index] = renamed;
            } else if (VSBVideoPath(row[@"videoPath"])) prefs[@"videoPath"] = row[@"videoPath"];
            else { message = @"视频文件不存在或路径不安全，请重新导入。"; goto done; }
            prefs[@"videos"] = list;
            // Persist deselection before deleting any file. Failed writes leave media intact.
            ok = VSBSavePrefs(prefs); message = ok ? @"已保存；应用视频不会自动打开启用开关。" : @"设置保存失败，未删除任何文件。";
            if (ok && deleting) {
                BOOL cleaned = YES;
                for (NSString *path in @[row[@"videoPath"], row[@"coverPath"]]) {
                    if (!path.length) continue;
                    BOOL referenced = [prefs[@"videoPath"] isEqual:path];
                    for (NSDictionary *other in list) if ([other[@"videoPath"] isEqual:path] || [other[@"coverPath"] isEqual:path]) referenced = YES;
                    if (!referenced && !VSBRemoveMedia(path, row[@"id"])) cleaned = NO;
                }
                message = cleaned ? @"视频记录及文件已删除。" : @"记录已删除；不安全的路径或无法清理的文件已保留。";
            }
        }
    done:
        dispatch_async(dispatch_get_main_queue(), ^{
            self.writing = NO; [self reloadLibrary];
            VSBMessage(self, ok ? @"完成" : @"操作失败", message);
        });
    });
}
- (void)renameVideo:(NSDictionary *)row {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重命名视频" message:@"请输入 1–200 个字符。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = row[@"title"]; field.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *__unused action) {
        NSString *title = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length || title.length > 200) {
            dispatch_async(dispatch_get_main_queue(), ^{ VSBMessage(self, @"名称无效", @"名称须为 1–200 个字符。"); }); return;
        }
        [self changeVideo:row title:title deleting:NO];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < (NSInteger)self.videos.count && !self.writing) [self renameVideo:self.videos[indexPath.row]];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.writing || indexPath.row >= (NSInteger)self.videos.count) return;
    NSDictionary *row = self.videos[indexPath.row]; NSUInteger token = self.generation;
    dispatch_async(VSBPrefsQueue(), ^{
        NSString *path = VSBVideoPath(row[@"videoPath"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.generation || self.presentedViewController || !self.view.window) return;
            if (!path) { VSBMessage(self, @"无法预览", @"视频文件已丢失或路径不安全，请重新导入。"); return; }
            VSBVideoPreviewController *preview = [VSBVideoPreviewController new];
            preview.videoPath = path; preview.videoTitle = row[@"title"];
            preview.modalPresentationStyle = UIModalPresentationFullScreen;
            __weak typeof(self) weakSelf = self;
            preview.apply = ^{ [weakSelf changeVideo:row title:nil deleting:NO]; };
            [self presentViewController:preview animated:YES completion:nil];
        });
    });
}
- (void)confirmDelete:(NSDictionary *)row {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除视频？" message:@"若为当前锁屏视频，将先清除选择，再删除文件。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *__unused action) {
        [self changeVideo:row title:nil deleting:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.videos.count || self.writing) return nil;
    NSDictionary *row = self.videos[indexPath.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *__unused action, UIView *__unused view, void (^done)(BOOL)) {
        [self confirmDelete:row]; done(YES);
    }];
    UIContextualAction *rename = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"重命名" handler:^(UIContextualAction *__unused action, UIView *__unused view, void (^done)(BOOL)) {
        [self renameVideo:row]; done(YES);
    }];
    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[del, rename]];
    config.performsFirstActionWithFullSwipe = NO; return config;
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style == UITableViewCellEditingStyleDelete && indexPath.row < (NSInteger)self.videos.count && !self.writing) [self confirmDelete:self.videos[indexPath.row]];
}
@end
