#import "PMPrefsController.h"
#import "PMStore.h"
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <AVKit/AVKit.h>
#import <math.h>

static void PMAlert(UIViewController *controller, NSString *message) {
    NSCAssert(NSThread.isMainThread, @"UI must run on the main thread");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"鹏的动态壁纸" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [controller presentViewController:alert animated:YES completion:nil];
}
static float PMVolume(NSDictionary *values, NSString *scene) {
    id v = values[PMKey(scene,@"Volume")];
    float f = [v isKindOfClass:NSNumber.class] ? [v floatValue] : 0.5f;
    return isfinite(f) ? fmaxf(0,fminf(1,f)) : 0.5f;
}
static void PMAnchorSheet(UIAlertController *sheet, UITableView *table, NSIndexPath *index) {
    sheet.popoverPresentationController.sourceView = table;
    sheet.popoverPresentationController.sourceRect = [table rectForRowAtIndexPath:index];
}

static NSError *PMUIError(NSString *message) {
    return [NSError errorWithDomain:@"com.penggg.motionwallpaper.preferences" code:3
                          userInfo:@{NSLocalizedDescriptionKey:message}];
}
static BOOL PMCanPresentFeedback(UIViewController *controller) {
    if (!controller.isViewLoaded || !controller.view.window || controller.presentedViewController ||
        controller.isBeingDismissed || controller.isBeingPresented || controller.transitionCoordinator) return NO;
    UIViewController *host = controller;
    while (host.parentViewController && ![host.parentViewController isKindOfClass:UINavigationController.class])
        host = host.parentViewController;
    UINavigationController *navigation = host.navigationController;
    if (navigation && (navigation.topViewController != host || navigation.presentedViewController || navigation.transitionCoordinator)) return NO;
    return !host.presentedViewController && !host.isBeingDismissed && !host.isBeingPresented && !host.transitionCoordinator;
}
@class PMSettingsTable;
@interface PMImportResults : NSObject
@property(nonatomic,strong) NSMutableArray<NSString *> *messages;
@property(nonatomic,weak) PMSettingsTable *settingsHost;
@end
@implementation PMImportResults
- (instancetype)init { if ((self = [super init])) _messages = [NSMutableArray array]; return self; }
@end
static BOOL PMPresentImportResults(PMImportResults *results, UIViewController *controller) {
    if (!results.messages.count || !PMCanPresentFeedback(controller)) return NO;
    NSString *message = [results.messages componentsJoinedByString:@"\n\n"];
    [results.messages removeAllObjects];
    PMAlert(controller,message);
    return YES;
}

@interface PMPreviewController : AVPlayerViewController
@property(nonatomic,strong) AVPlayerItem *watchedItem;
@end
@implementation PMPreviewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.watchedItem = self.player.currentItem;
    [self.watchedItem addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
}
- (void)done { [self.player pause]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.watchedItem.status == AVPlayerItemStatusFailed) PMAlert(self,@"视频无法预览，格式可能不支持或文件已损坏。");
    else [self.player play];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.player pause]; }
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)change; (void)context;
    if (object == self.watchedItem && [keyPath isEqual:@"status"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.watchedItem.status == AVPlayerItemStatusFailed && self.view.window && !self.presentedViewController)
                PMAlert(self,@"视频无法预览，格式可能不支持或文件已损坏。");
        });
    } else [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)dealloc { [_watchedItem removeObserver:self forKeyPath:@"status"]; }
@end

@interface PMLibraryController : UITableViewController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic,copy) NSString *scene;
@property(nonatomic,copy) NSArray<NSDictionary *> *entries;
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic) BOOL busy;
@property(nonatomic,strong) NSError *readError;
@property(nonatomic) BOOL readErrorNeedsAlert;
@property(nonatomic,strong) PMImportResults *importResults;
@property(nonatomic,weak) UINavigationController *presentationNavigation;
- (instancetype)initWithScene:(NSString *)scene;
- (void)presentPendingFeedback;
@end

@interface PMSettingsTable : UITableViewController
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic,strong) NSError *readError;
@property(nonatomic) BOOL readErrorNeedsAlert;
@property(nonatomic,strong) PMImportResults *importResults;
- (void)reloadValues;
- (void)presentPendingFeedback;
@end
@implementation PMPrefsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"鹏的动态壁纸";
    PMSettingsTable *table = [[PMSettingsTable alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [self addChildViewController:table];
    table.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:table.view];
    [NSLayoutConstraint activateConstraints:@[
        [table.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [table.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [table.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]]];
    [table didMoveToParentViewController:self];
}
@end
@implementation PMSettingsTable
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.importResults = [[PMImportResults alloc] init];
    self.importResults.settingsHost = self;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadValues];
}
- (void)reloadValues {
    NSError *error = nil;
    NSDictionary *stored = [PMStore read:&error];
    if (stored) self.values = stored;
    else if (!self.values) self.values = PMDefaults();
    self.readError = stored ? nil : (error ?: PMUIError(@"设置无法读取，请重新打开此页重试。"));
    self.readErrorNeedsAlert = self.readError != nil;
    [self.tableView reloadData];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator ?: self.navigationController.transitionCoordinator;
    if (transition) [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
        [self presentPendingFeedback];
    }];
    [self presentPendingFeedback];
}
- (void)presentPendingFeedback {
    if (PMPresentImportResults(self.importResults,self)) return;
    if (self.readErrorNeedsAlert && PMCanPresentFeedback(self)) {
        self.readErrorNeedsAlert = NO;
        PMAlert(self,self.readError.localizedDescription);
    }
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 7; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { (void)tableView; return section == 0 ? 1 : 4; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView; return section == 0 ? @"总开关" : PMSceneTitle(PMScenes()[section-1]);
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0 && self.readError) return @"设置暂时无法读取：保留上次显示，不代表已关闭。请返回后重新打开此页重试；未确认前暂停修改。";
    if (section == 0) return @"默认全部关闭且静音。关闭总开关立即停止播放，保留各场景配置。配置会自动保存，不需要重启设置。";
    if (section == 1) return @"消息、选项及清除背景是否呈现，取决于系统通知界面及运行时适配；开启设置不代表所有系统版本均支持。";
    if (section == 6) return @"鹏gg · 0.1.1 build2\n独立插件，不读取或迁移其他插件的设置。仅选择所需视频即可，无需授予完整相册权限。播放声音可能影响其他音频。";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSString *scene = index.section ? PMScenes()[index.section-1] : nil;
    if (!index.section || index.row == 0 || index.row == 2) {
        NSString *key = !index.section ? @"Enabled" : PMKey(scene,index.row == 0 ? @"Enabled" : @"SoundEnabled");
        cell.textLabel.text = !index.section ? @"启用全局开关" : (index.row == 0 ? @"启用此背景" : @"播放声音");
        UISwitch *toggle = [[UISwitch alloc] init]; toggle.on = [self.values[key] boolValue];
        toggle.enabled = self.readError == nil;
        toggle.accessibilityIdentifier = key; toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if (index.row == 1) {
        cell.textLabel.text = @"视频素材库";
        NSString *active = self.values[PMKey(scene,@"VideoPath")]; NSString *name = @"未选择";
        for (NSDictionary *entry in [PMStore library:self.values scene:scene])
            if ([entry[@"path"] isEqual:active]) name = entry[@"name"];
        if (active.length && ![PMStore readable:active]) name = @"视频丢失 / 不可读";
        cell.detailTextLabel.text = name; cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; label.adjustsFontForContentSizeCategory = YES;
        label.text = [NSString stringWithFormat:@"音量  %.0f%%",PMVolume(self.values,scene)*100];
        label.tag = 101;
        UISlider *slider = [[UISlider alloc] init]; slider.minimumValue = 0; slider.maximumValue = 1;
        slider.enabled = self.readError == nil;
        slider.value = PMVolume(self.values,scene); slider.accessibilityIdentifier = PMKey(scene,@"Volume");
        slider.accessibilityLabel = [PMSceneTitle(scene) stringByAppendingString:@"音量"];
        slider.accessibilityValue = label.text;
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderFinished:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[label,slider]];
        stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 4; stack.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:stack];
        UILayoutGuide *guide = cell.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:4],
            [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-4],
            [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
            [slider.heightAnchor constraintGreaterThanOrEqualToConstant:32]]];
    }
    return cell;
}
- (BOOL)save:(NSString *)key value:(id)value {
    if (self.readError) { [self.tableView reloadData]; return NO; }
    NSError *error = nil; BOOL ok = [PMStore write:@{key:value} error:&error];
    NSError *readError = nil; NSDictionary *stored = ok ? [PMStore read:&readError] : nil;
    if (ok && stored) {
        self.values = stored; self.readError = nil; self.readErrorNeedsAlert = NO;
    } else {
        self.readError = error ?: readError ?: PMUIError(ok ? @"设置已保存，但回读失败；请重新打开设置确认。" : @"设置保存失败，请重新打开此页确认。" );
        self.readErrorNeedsAlert = YES;
        [self.tableView reloadData];
        [self presentPendingFeedback];
    }
    return ok && stored != nil;
}
- (void)toggleChanged:(UISwitch *)toggle { [self save:toggle.accessibilityIdentifier value:@(toggle.on)]; }
- (void)sliderChanged:(UISlider *)slider {
    UILabel *label = [slider.superview viewWithTag:101];
    label.text = [NSString stringWithFormat:@"音量  %.0f%%",slider.value*100]; slider.accessibilityValue = label.text;
    // VoiceOver changes do not necessarily deliver touch-up events.
    if (!slider.tracking) [self sliderFinished:slider];
}
- (void)sliderFinished:(UISlider *)slider { [self save:slider.accessibilityIdentifier value:@(slider.value)]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (index.section && index.row == 1) {
        PMLibraryController *library = [[PMLibraryController alloc] initWithScene:PMScenes()[index.section-1]];
        library.importResults = self.importResults;
        library.values = self.values;
        library.entries = [PMStore library:self.values scene:library.scene];
        [self.navigationController pushViewController:library animated:YES];
    }
}
@end

@implementation PMLibraryController
- (instancetype)initWithScene:(NSString *)scene {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _scene = [scene copy]; _entries = @[]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = [PMSceneTitle(self.scene) stringByAppendingString:@"素材库"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(clearLibrary)];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 56;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; self.presentationNavigation = self.navigationController; [self reloadLibrary];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator ?: self.navigationController.transitionCoordinator;
    if (transition) [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
        [self presentPendingFeedback];
    }];
    [self presentPendingFeedback];
}
- (void)presentPendingFeedback {
    if (PMPresentImportResults(self.importResults,self)) return;
    if (self.readErrorNeedsAlert && PMCanPresentFeedback(self)) {
        self.readErrorNeedsAlert = NO;
        PMAlert(self,self.readError.localizedDescription);
    }
}
- (void)reloadLibrary {
    NSError *error = nil; NSDictionary *stored = [PMStore read:&error];
    if (stored) {
        self.values = stored;
        self.entries = [PMStore library:stored scene:self.scene];
    }
    self.readError = stored ? nil : (error ?: PMUIError(@"素材库设置无法读取，请返回后重新打开此页重试。"));
    self.readErrorNeedsAlert = self.readError != nil;
    self.navigationItem.rightBarButtonItem.enabled = !self.busy && !self.readError && self.entries.count > 0;
    [self.tableView reloadData];
}
- (void)setImportBusy:(BOOL)busy {
    self.busy = busy;
    self.navigationItem.prompt = busy ? @"正在复制并验证视频，请稍候…" : nil;
    self.navigationItem.rightBarButtonItem.enabled = !busy && !self.readError && self.entries.count > 0;
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; return section == 0 ? 2 : (section == 1 ? MAX((NSInteger)self.entries.count,1) : 1);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView; return @[@"导入视频",@"已导入的视频",@"当前选择"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0 && self.readError) return @"素材库暂时无法读取或保存：保留上次显示，并暂停导入、选择和删除。请返回后重新打开此页确认。";
    if (section == 0) return @"从相册或文件导入最大 1 GB 的视频；会复制到本插件专用目录。导入成功自动选中，不会自动打开任何开关。iCloud 文件可能需要先下载。";
    if (section == 1) return @"轻点视频可选择、预览或删除，也可左滑删除。删除只移除此场景的引用；其他场景仍在使用的视频不会从磁盘删除。预览遵循此场景的声音开关和音量。";
    return @"取消选择保留素材库和场景开关。清空素材库需点右上角垃圾桶并确认。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (index.section == 0) {
        cell.textLabel.text = index.row == 0 ? @"从相册导入视频" : @"从文件导入视频";
        cell.imageView.image = [UIImage systemImageNamed:index.row == 0 ? @"photo.on.rectangle" : @"folder"];
        cell.textLabel.textColor = (self.busy || self.readError) ? UIColor.secondaryLabelColor : self.view.tintColor;
    } else if (index.section == 1) {
        if (!self.entries.count) {
            cell.textLabel.text = @"暂无视频"; cell.detailTextLabel.text = @"请先从相册或文件导入。";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            NSDictionary *entry = self.entries[index.row]; cell.textLabel.text = entry[@"name"];
            BOOL readable = [PMStore readable:entry[@"path"]];
            cell.detailTextLabel.text = readable ? @"选择 · 预览 · 删除" : @"文件丢失或不可读 · 可删除后重新导入";
            cell.accessoryType = [entry[@"path"] isEqual:self.values[PMKey(self.scene,@"VideoPath")]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
    } else {
        cell.textLabel.text = @"取消选择当前视频";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    cell.userInteractionEnabled = !self.busy && !self.readError;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES]; if (self.busy || self.readError) return;
    if (index.section == 0) { if (index.row == 0) [self choosePhotos]; else [self chooseFiles]; return; }
    if (index.section == 2) {
        NSError *error = nil;
        if (![PMStore write:@{PMKey(self.scene,@"VideoPath"):@""} error:&error]) PMAlert(self,error.localizedDescription);
        [self reloadLibrary]; return;
    }
    if (!self.entries.count) return;
    NSDictionary *entry = self.entries[index.row];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry[@"name"] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"使用此视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (![PMStore select:entry[@"path"] scene:self.scene error:&error]) PMAlert(self,error.localizedDescription);
        [self reloadLibrary];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"预览视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [self preview:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"删除视频" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [self confirmRemove:[NSSet setWithObject:entry[@"path"]] all:NO];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    PMAnchorSheet(sheet,tableView,index); [self presentViewController:sheet animated:YES completion:nil];
}
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView; return !self.busy && !self.readError && index.section == 1 && self.entries.count > 0;
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    if (self.busy || self.readError) return;
    if (style == UITableViewCellEditingStyleDelete && index.row < (NSInteger)self.entries.count)
        [self confirmRemove:[NSSet setWithObject:self.entries[index.row][@"path"]] all:NO];
}
- (void)clearLibrary {
    if (self.busy || self.readError || !self.entries.count) return;
    [self confirmRemove:[NSSet setWithArray:[self.entries valueForKey:@"path"]] all:YES];
}
- (void)confirmRemove:(NSSet<NSString *> *)paths all:(BOOL)all {
    if (self.busy || self.readError) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:all ? @"清空此场景素材库？" : @"删除此视频？"
        message:@"此场景的当前选择也会被移除（如适用）。其他场景仍在引用的文件会保留。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:all ? @"清空" : @"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (![PMStore removePaths:paths scene:self.scene error:&error]) PMAlert(self,error.localizedDescription ?: @"删除失败。");
        [self reloadLibrary];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)preview:(NSDictionary *)entry {
    if (![PMStore readable:entry[@"path"]]) { PMAlert(self,@"视频已丢失或无法读取，请重新导入。"); return; }
    PMPreviewController *preview = [[PMPreviewController alloc] init];
    preview.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:entry[@"path"]]];
    NSDictionary *values = [PMStore read:NULL] ?: PMDefaults();
    preview.player.muted = ![values[PMKey(self.scene,@"SoundEnabled")] boolValue];
    preview.player.volume = PMVolume(values,self.scene); preview.title = entry[@"name"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:preview];
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)choosePhotos {
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.videosFilter; configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!results.count) return;
        NSItemProvider *provider = results.firstObject.itemProvider;
        if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) { [self finishImport:PMUIError(@"选择的项目没有提供视频文件。")]; return; }
        [self setImportBusy:YES];
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            // Provider URLs expire when this callback returns. Copy inside it, not later.
            if (!url || error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self finishImport:error ?: PMUIError(@"无法读取相册视频，请检查 iCloud 下载状态后重试。")];
                }); return;
            }
            [PMStore importURL:url name:provider.suggestedName ?: url.lastPathComponent scene:self.scene completion:^(NSError *importError) {
                [self finishImport:importError];
            }];
        }];
    }];
}
- (void)chooseFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeMovie] asCopy:YES];
    picker.delegate = self; picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *url = urls.firstObject;
    [self setImportBusy:YES];
    [controller dismissViewControllerAnimated:YES completion:^{ [self presentPendingFeedback]; }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL access = [url startAccessingSecurityScopedResource];
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        NSError *coordinationError = nil; __block BOOL invoked = NO;
        [coordinator coordinateReadingItemAtURL:url options:0 error:&coordinationError byAccessor:^(NSURL *newURL) {
            invoked = YES;
            [PMStore importURL:newURL name:url.lastPathComponent scene:self.scene completion:^(NSError *error) { [self finishImport:error]; }];
        }];
        if (access) [url stopAccessingSecurityScopedResource];
        if (!invoked) dispatch_async(dispatch_get_main_queue(), ^{
            [self finishImport:coordinationError ?: [NSError errorWithDomain:@"com.penggg.motionwallpaper.preferences" code:2 userInfo:@{NSLocalizedDescriptionKey:@"文件未能下载或协调读取，请先在文件 App 中下载后重试。"}]];
        });
    });
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { (void)controller; }
- (void)finishImport:(NSError *)error {
    NSCAssert(NSThread.isMainThread,@"Import completion must arrive on main");
    [self setImportBusy:NO]; [self reloadLibrary];
    PMSettingsTable *settings = self.importResults.settingsHost;
    [settings reloadValues];
    // Store the result BEFORE checking visibility. The original settings host
    // retains the same queue even if this library was popped during copying.
    if (!self.importResults) self.importResults = [[PMImportResults alloc] init];
    NSString *message = error.localizedDescription ?: self.readError.localizedDescription;
    if (!message.length) message = @"已导入并选中视频。全局、场景和声音开关保持原状。";
    [self.importResults.messages addObject:[NSString stringWithFormat:@"%@：%@",PMSceneTitle(self.scene),message]];
    [self presentPendingFeedback];
    [settings presentPendingFeedback];
}
@end
