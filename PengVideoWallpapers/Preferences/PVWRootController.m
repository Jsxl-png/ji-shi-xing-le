// SPDX-License-Identifier: GPL-3.0-only
#import "PVWRootController.h"
#import "PVWMediaControllers.h"
#import "PVWMediaStore.h"
#import "../Shared/PVWShared.h"
#import <math.h>

@interface PVWVolumeSlider : UISlider
@end
@implementation PVWVolumeSlider
- (void)accessibilityIncrement { self.value = MIN(1, self.value + .05f); [self sendActionsForControlEvents:UIControlEventValueChanged | UIControlEventTouchUpInside]; }
- (void)accessibilityDecrement { self.value = MAX(0, self.value - .05f); [self sendActionsForControlEvents:UIControlEventValueChanged | UIControlEventTouchUpInside]; }
@end

@interface PVWRootController ()
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, copy) NSDictionary *preferences;
@property(nonatomic, copy) NSArray<NSDictionary *> *entries;
@property(nonatomic) NSUInteger refreshGeneration;
@end

@implementation PVWRootController
- (void)loadView {
    [super loadView];
    self.title = @"鹏的视频壁纸";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
    self.preferences = PVWReadPreferences();
    self.entries = @[];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 126)];
    UILabel *eyebrow = [UILabel new];
    eyebrow.text = @"PENG · VIDEO WALLPAPERS";
    eyebrow.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    eyebrow.textColor = UIColor.systemBlueColor;
    UILabel *title = [UILabel new];
    title.text = @"让日常，动起来。";
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle1];
    title.textColor = UIColor.labelColor;
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"锁屏与主屏幕，各有自己的风景。";
    subtitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    subtitle.textColor = UIColor.secondaryLabelColor;
    subtitle.numberOfLines = 0;
    for (UILabel *label in @[eyebrow, title, subtitle]) label.adjustsFontForContentSizeCategory = YES;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, subtitle]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 7;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-24],
        [stack.centerYAnchor constraintEqualToAnchor:header.centerYAnchor]
    ]];
    self.tableView.tableHeaderView = header;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadSettings) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSettings];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)reloadSettings {
    self.preferences = PVWReadPreferences();
    [self.tableView reloadData];
    NSUInteger generation = ++self.refreshGeneration;
    __weak typeof(self) weakSelf = self;
    [[PVWMediaStore sharedStore] refreshWithCompletion:^(NSArray<NSDictionary *> *entries, NSError *error) {
        typeof(self) self = weakSelf;
        if (!self || generation != self.refreshGeneration) return;
        self.entries = entries ?: @[];
        self.navigationItem.prompt = error ? @"素材库读取失败，请进入素材库查看详情" : nil;
        [self.tableView reloadData];
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (section == 1 || section == 2) ? 4 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"总开关", @"锁定屏幕", @"主屏幕", @"素材与管理"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"默认关闭。关闭后只移除本插件的视频图层，保留系统壁纸与原生交互。";
    if (section == 1) return @"仅在锁屏可见时播放。默认静音；声音可能受到系统音量与音频环境影响。";
    if (section == 2) return @"与锁屏独立设置。在应用内、息屏或页面不可见时停止播放；控制中心与通知横幅不设置视频背景。";
    return @"仅在本机保存导入的副本，不修改原视频。支持最长 30 分钟、单边不超过 4096 像素的视频；单个不超过 250 MiB，素材库最多 128 项 / 2 GiB。\n基于 Eneko / NSSpiral 开源工作，遵循 GPL-3.0-only。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    // Dedicated fresh controls avoid accidental target/key reuse between scenes.
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSInteger section = indexPath.section, row = indexPath.row;
    NSString *scene = section == 1 ? @"Lock" : @"Home";
    if (section == 0 || ((section == 1 || section == 2) && (row == 0 || row == 2))) {
        NSString *key = section == 0 ? @"Enabled" : [scene stringByAppendingString:row == 0 ? @"Enabled" : @"SoundEnabled"];
        cell.textLabel.text = section == 0 ? @"启用视频壁纸" : (row == 0 ? @"启用此屏幕" : @"播放视频声音");
        UISwitch *toggle = [UISwitch new];
        toggle.on = [self.preferences[key] boolValue];
        toggle.accessibilityIdentifier = key;
        toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if ((section == 1 || section == 2) && row == 1) {
        cell.textLabel.text = @"选择视频";
        NSString *identifier = self.preferences[[scene stringByAppendingString:@"VideoID"]];
        NSString *name = identifier.length ? @"视频已不可用，请重新选择" : @"未选择";
        for (NSDictionary *entry in self.entries) if ([entry[@"ID"] isEqual:identifier]) { name = entry[@"Title"]; break; }
        cell.detailTextLabel.text = name;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if ((section == 1 || section == 2) && row == 3) {
        NSString *key = [scene stringByAppendingString:@"Volume"];
        float value = [self.preferences[key] floatValue];
        cell.textLabel.text = [NSString stringWithFormat:@"音量 %d%%", (int)lroundf(value * 100)];
        PVWVolumeSlider *slider = [[PVWVolumeSlider alloc] initWithFrame:CGRectMake(0, 0, 170, 36)];
        slider.minimumValue = 0;
        slider.maximumValue = 1;
        slider.value = value;
        slider.enabled = [self.preferences[[scene stringByAppendingString:@"SoundEnabled"]] boolValue];
        slider.accessibilityLabel = [NSString stringWithFormat:@"%@音量", section == 1 ? @"锁屏" : @"主屏幕"];
        slider.accessibilityValue = [NSString stringWithFormat:@"%d%%", (int)lroundf(value * 100)];
        slider.accessibilityIdentifier = key;
        [slider addTarget:self action:@selector(volumeChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(volumeCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [slider addTarget:self action:@selector(volumeCancelled:) forControlEvents:UIControlEventTouchCancel];
        cell.accessoryView = slider;
    } else {
        cell.textLabel.text = @"视频素材库";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个视频", (unsigned long)self.entries.count];
        cell.imageView.image = [UIImage systemImageNamed:@"square.stack.3d.up"];
        cell.imageView.tintColor = UIColor.systemBlueColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}
- (void)toggleChanged:(UISwitch *)sender { [self saveChanges:@{sender.accessibilityIdentifier: @(sender.on)}]; }
- (void)volumeChanged:(UISlider *)sender {
    sender.accessibilityValue = [NSString stringWithFormat:@"%d%%", (int)lroundf(sender.value * 100)];
    UITableViewCell *cell = (UITableViewCell *)sender.superview;
    while (cell && ![cell isKindOfClass:UITableViewCell.class]) cell = (UITableViewCell *)cell.superview;
    cell.textLabel.text = [NSString stringWithFormat:@"音量 %d%%", (int)lroundf(sender.value * 100)];
}
- (void)volumeCommitted:(UISlider *)sender { [self saveChanges:@{sender.accessibilityIdentifier: @(sender.value)}]; }
- (void)volumeCancelled:(UISlider *)sender { [self.tableView reloadData]; }
- (BOOL)saveChanges:(NSDictionary *)changes {
    NSError *error = nil;
    BOOL success = PVWWritePreferences(changes, &error);
    self.preferences = PVWReadPreferences();
    [self.tableView reloadData];
    UIViewController *presenter = self.navigationController.topViewController ?: self;
    if (!success && presenter.isViewLoaded && presenter.view.window && !presenter.presentedViewController) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未能保存设置" message:error.localizedDescription ?: @"请稍后重试。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
    }
    return success;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 3) {
        [self.navigationController pushViewController:[[PVWMediaLibraryController alloc] initWithSelectionHandler:nil] animated:YES];
    } else if ((indexPath.section == 1 || indexPath.section == 2) && indexPath.row == 1) {
        NSString *key = indexPath.section == 1 ? @"LockVideoID" : @"HomeVideoID";
        __weak typeof(self) weakSelf = self;
        PVWMediaLibraryController *library = [[PVWMediaLibraryController alloc] initWithSelectionHandler:^(NSDictionary *entry) {
            typeof(self) self = weakSelf;
            if (![[PVWMediaStore sharedStore] videoURLForEntry:entry]) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"视频已不可用" message:@"请刷新素材库或重新导入，当前选择未被更改。" preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self.navigationController.topViewController presentViewController:alert animated:YES completion:nil];
                return;
            }
            if ([self saveChanges:@{key: entry[@"ID"]}]) [self.navigationController popToViewController:self animated:YES];
        }];
        [self.navigationController pushViewController:library animated:YES];
    }
}
@end
