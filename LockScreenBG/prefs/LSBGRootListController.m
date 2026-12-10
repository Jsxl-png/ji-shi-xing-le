// LSBGRootListController.m — 设置主页：六处背景，每处独立开关 / 素材 / 声音
#import "LSBGCommon.h"
#import "LSBGPickerController.h"

// 青绿色（teal）—— 深浅模式都看得清（沿用微信输入法工具栏同款）
static UIColor *LSBGTealColor(void) {
    return [UIColor colorWithRed:26.0 / 255.0
                           green:185.0 / 255.0
                            blue:160.0 / 255.0
                           alpha:1.0];
}

// 面包 bundle 里的红色恐龙头像，多路径兜底
static UIImage *LSBGDinoImage(void) {
    static UIImage *img = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *b = [NSBundle bundleForClass:NSClassFromString(@"LSBGRootListController")] ?: [NSBundle mainBundle];
        for (NSString *p in @[[[b resourcePath] stringByAppendingPathComponent:@"dino.png"],
                              [b pathForResource:@"dino" ofType:@"png"]]) {
            if (p && [[NSFileManager defaultManager] fileExistsAtPath:p]) {
                img = [UIImage imageWithContentsOfFile:p];
                if (img) break;
            }
        }
    });
    return img;
}

// 2.5.8：动漫背景图（bundle 里的 anime_bg.png），多路径兜底
static UIImage *LSBGAnimeBGImage(void) {
    static UIImage *img = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *b = [NSBundle bundleForClass:NSClassFromString(@"LSBGRootListController")] ?: [NSBundle mainBundle];
        for (NSString *p in @[[[b resourcePath] stringByAppendingPathComponent:@"anime_bg.png"],
                              [b pathForResource:@"anime_bg" ofType:@"png"]]) {
            if (p && [[NSFileManager defaultManager] fileExistsAtPath:p]) {
                img = [UIImage imageWithContentsOfFile:p];
                if (img) break;
            }
        }
    });
    return img;
}

// 2.5.9：分组标题彩色图标（bundle 里的手绘 PNG）
static UIImage *LSBGSectionIcon(NSInteger idx) {
    static NSArray *names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"ic_msg", @"ic_opt", @"ic_clr", @"ic_lock", @"ic_home", @"ic_tools", @"ic_tools"];
    });
    if (idx < 0 || idx >= (NSInteger)names.count) return nil;
    NSBundle *b = [NSBundle bundleForClass:NSClassFromString(@"LSBGRootListController")] ?: [NSBundle mainBundle];
    NSString *p = [b pathForResource:names[idx] ofType:@"png"];
    return p ? [UIImage imageWithContentsOfFile:p] : nil;
}
static NSString *LSBGSectionTitle(NSInteger idx) {
    static NSArray *titles = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        titles = @[@"消息卡片", @"选项按钮", @"清除按钮", @"锁屏背景", @"桌面背景", @"控制中心", @"素材与工具"];
    });
    if (idx < 0 || idx >= (NSInteger)titles.count) return @"";
    return titles[idx];
}

@interface LSBGRootListController : LSBGBaseListController
@property (nonatomic, retain) UIView *dinoHeaderView;
@end

@implementation LSBGRootListController

// 2.5.5：简约版 footer——只显示当前素材，去掉冗长技术说明
static NSString *LSBGSimpleFooter(NSString *loc) {
    return [NSString stringWithFormat:@"当前：%@", LSBGLocationDesc(loc)];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *s = [NSMutableArray array];
        LSBGMigrateIfNeeded();

        // 顶部说明（头像卡片由 header 承载）
        [s addObject:[self lsbgGroup:@"总开关"
            footer:@"关闭后：六处背景、素材、声音全部停止，一处不漏；重新打开即刻恢复原设置。"]];
        // 2.6.0：总开关放第一行，头像卡片正下方，一键关闭所有
        [s addObject:[self lsbgSwitch:@"总开关（关闭全部）" key:LSBG_KEY_MASTER_ENABLED defaultValue:@YES]];

        // ① 消息背景
        [s addObject:[self lsbgGroup:@"消息卡片" footer:LSBGSimpleFooter(LSBG_LOC_MSG)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_MSG_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickMsg:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_MSG_SOUND defaultValue:@NO]]];

        // ② 选项按钮背景
        [s addObject:[self lsbgGroup:@"选项按钮" footer:LSBGSimpleFooter(LSBG_LOC_OPT)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_OPT_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickOpt:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_OPT_SOUND defaultValue:@NO]]];

        // ③ 清除按钮背景
        [s addObject:[self lsbgGroup:@"清除按钮" footer:LSBGSimpleFooter(LSBG_LOC_CLR)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_CLR_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickClr:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_CLR_SOUND defaultValue:@NO]]];

        // ④ 锁屏整体背景
        [s addObject:[self lsbgGroup:@"锁屏背景" footer:LSBGSimpleFooter(LSBG_LOC_LOCK)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_LOCK_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickLock:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_LOCK_SOUND defaultValue:@NO]]];

        // ⑤ 桌面背景
        [s addObject:[self lsbgGroup:@"桌面背景" footer:LSBGSimpleFooter(LSBG_LOC_HOME)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_HOME_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickHome:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_HOME_SOUND defaultValue:@NO]]];

        // ⑥ 控制中心：独立素材/开关/声音；不继承桌面或锁屏的选择。
        [s addObject:[self lsbgGroup:@"控制中心" footer:LSBGSimpleFooter(LSBG_LOC_CC)]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"启用" key:LSBG_KEY_CC_ENABLED defaultValue:@YES]]];
        [s addObject:[self lsbgMasterAware:[self lsbgButton:@"更换素材" action:@selector(lsbgPickControl:)]]];
        [s addObject:[self lsbgMasterAware:[self lsbgSwitch:@"声音" key:LSBG_KEY_CC_SOUND defaultValue:@NO]]];
        // 素材库 / 工具
        [s addObject:[self lsbgGroup:@"素材与工具" footer:nil]];
        [s addObject:[self lsbgButton:[NSString stringWithFormat:@"素材库（%lu）", (unsigned long)LSBGLibraryItems().count]
                              action:@selector(lsbgOpenMaterials:)]];
        [s addObject:[self lsbgButton:@"立即刷新" action:@selector(lsbgRefresh:)]];
        [s addObject:[self lsbgLink:@"运行诊断" detailClass:@"LSBGDiagnosticController"]];

        _specifiers = s;
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;   // 让「当前素材 / 素材库个数」刷新
    [self reloadSpecifiers];
}

#pragma mark - 2.6.0 总开关

// 总开关关闭时把五处的 cell 置灰，直观表达"已被总开关接管"
- (PSSpecifier *)lsbgMasterAware:(PSSpecifier *)sp {
    id mv = LSBGGetPref(LSBG_KEY_MASTER_ENABLED);
    BOOL masterOn = LSBGBoolValue(mv,YES);
    if (!masterOn) [sp setProperty:@NO forKey:@"enabled"];
    return sp;
}

// 总开关切换：立即通知 SpringBoard（绕开基类 0.4s 限流，保证一键即停），
// 下一帧重建列表刷新置灰态。
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    @try {
        NSString *key = [specifier propertyForKey:@"key"];
        if ([key isKindOfClass:[NSString class]] && [key isEqualToString:LSBG_KEY_MASTER_ENABLED]) {
            [[self class] lsbgNotifyChanged];
            __weak typeof(self) w = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(w) s = w;
                if (!s) return;
                s->_specifiers = nil;
                [s reloadSpecifiers];
            });
        }
    } @catch (NSException *e) {}
}

#pragma mark - 顶部头像卡片（标准 UITableView section header，必定渲染）

- (UIView *)dinoHeaderView {
    if (!_dinoHeaderView) {
        CGFloat w = self.view.bounds.size.width > 0 ? self.view.bounds.size.width : 340.0;
        UIView *hv = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 176)];
        hv.backgroundColor = [UIColor clearColor];
        hv.autoresizingMask = UIViewAutoresizingFlexibleWidth;

        // 圆角卡片（动漫背景图铺底 + 细描边）
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 10, w - 32, 156)];
        card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        card.backgroundColor = [UIColor secondarySystemBackgroundColor] ?: [UIColor colorWithWhite:0.95 alpha:1];
        card.layer.cornerRadius = 16.0;
        card.layer.masksToBounds = YES;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = [UIColor separatorColor].CGColor;
        // 2.5.8：动漫背景图铺底
        UIImageView *bgIV = [[UIImageView alloc] initWithFrame:card.bounds];
        bgIV.image = LSBGAnimeBGImage();
        bgIV.contentMode = UIViewContentModeScaleAspectFill;
        bgIV.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [card addSubview:bgIV];
        [hv addSubview:card];

        // 红色恐龙头像（圆角 20，水平居中）
        CGFloat avSize = 76.0;
        UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake((w - avSize) / 2.0, 22, avSize, avSize)];
        avatar.image = LSBGDinoImage();
        avatar.layer.cornerRadius = 20.0;
        avatar.layer.masksToBounds = YES;
        avatar.contentMode = UIViewContentModeScaleAspectFill;
        avatar.backgroundColor = [UIColor clearColor];
        avatar.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        avatar.tag = 1001;
        [hv addSubview:avatar];

        // 主标题
        UILabel *line1 = [[UILabel alloc] initWithFrame:CGRectMake(0, 106, w, 22)];
        line1.text = @"Ai 时代 人人都是大师";
        line1.font = [UIFont boldSystemFontOfSize:16];
        line1.textColor = [UIColor whiteColor];
        line1.shadowColor = [UIColor colorWithWhite:0 alpha:0.6];
        line1.shadowOffset = CGSizeMake(0, 1);
        line1.textAlignment = NSTextAlignmentCenter;
        line1.backgroundColor = [UIColor clearColor];
        line1.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [hv addSubview:line1];

        // 署名（青绿色）
        UILabel *line2 = [[UILabel alloc] initWithFrame:CGRectMake(0, 132, w, 18)];
        line2.text = @"by～骚强";
        line2.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        line2.textColor = [UIColor colorWithRed:1.0 green:0.85 blue:0.9 alpha:1.0]; // 淡粉，配动漫背景
        line2.shadowColor = [UIColor colorWithWhite:0 alpha:0.6];
        line2.shadowOffset = CGSizeMake(0, 1);
        line2.textAlignment = NSTextAlignmentCenter;
        line2.backgroundColor = [UIColor clearColor];
        line2.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [hv addSubview:line2];

        _dinoHeaderView = hv;
    }
    return _dinoHeaderView;
}

- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return 176.0;
    if (section >= 1 && section <= 7) return 36.0;   // 2.5.9：彩色图标标题
    return [super tableView:tv heightForHeaderInSection:section];
}

- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)section {
    if (section == 0) {
        UIView *hv = [self dinoHeaderView];
        CGFloat tw = tv.bounds.size.width;
        if (tw > 0) hv.frame = CGRectMake(0, 0, tw, 176);
        for (UIView *sub in hv.subviews) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                sub.center = CGPointMake(tw / 2.0, sub.center.y);
            }
        }
        return hv;
    }
    // 2.5.9：section 1~6 用「彩色图标 + 标题」自定义 header
    if (section >= 1 && section <= 7) {
        NSInteger idx = section - 1;
        CGFloat tw = tv.bounds.size.width;
        UIView *hv = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tw, 36)];
        hv.backgroundColor = [UIColor clearColor];
        hv.autoresizingMask = UIViewAutoresizingFlexibleWidth;

        // 图标 22×22，左对齐到 20pt（与系统分组标题左边距一致）
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(20, 7, 22, 22)];
        iv.image = LSBGSectionIcon(idx);
        iv.contentMode = UIViewContentModeScaleAspectFit;
        [hv addSubview:iv];

        // 标题
        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(50, 0, tw - 66, 36)];
        lbl.text = LSBGSectionTitle(idx);
        lbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        lbl.textColor = [UIColor colorWithRed:0.45 green:0.45 blue:0.48 alpha:1.0];
        lbl.backgroundColor = [UIColor clearColor];
        lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [hv addSubview:lbl];
        return hv;
    }
    return [super tableView:tv viewForHeaderInSection:section];
}

#pragma mark - 切换素材（打开对应位置的选择页）

- (void)lsbgPickMsg:(id)sender  { [self lsbgOpenPicker:LSBG_LOC_MSG]; }
- (void)lsbgPickOpt:(id)sender  { [self lsbgOpenPicker:LSBG_LOC_OPT]; }
- (void)lsbgPickClr:(id)sender  { [self lsbgOpenPicker:LSBG_LOC_CLR]; }
- (void)lsbgPickLock:(id)sender { [self lsbgOpenPicker:LSBG_LOC_LOCK]; }
- (void)lsbgPickHome:(id)sender { [self lsbgOpenPicker:LSBG_LOC_HOME]; }
- (void)lsbgPickControl:(id)sender { [self lsbgOpenPicker:LSBG_LOC_CC]; }

- (void)lsbgOpenPicker:(NSString *)loc {
    @try {
        Class cls = NSClassFromString(@"LSBGPickerController");
        LSBGPickerController *p = cls ? [[cls alloc] initWithLocation:loc] : nil;
        if (!p) { [self lsbgAlert:@"打不开" msg:@"素材选择页创建失败。"]; return; }
        if (self.navigationController) {
            [self.navigationController pushViewController:p animated:YES];
        } else {
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:p];
            [self presentViewController:nav animated:YES completion:nil];
        }
    } @catch (NSException *e) {
        [self lsbgAlert:@"打不开" msg:e.reason ?: @"未知错误"];
    }
}

- (void)lsbgOpenMaterials:(id)sender {
    @try {
        Class cls = NSClassFromString(@"LSBGMaterialsController");
        UIViewController *m = cls ? [[cls alloc] init] : nil;
        if (!m) { [self lsbgAlert:@"打不开" msg:@"素材库页面创建失败。"]; return; }
        if (self.navigationController) {
            [self.navigationController pushViewController:m animated:YES];
        } else {
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:m];
            [self presentViewController:nav animated:YES completion:nil];
        }
    } @catch (NSException *e) {
        [self lsbgAlert:@"打不开" msg:e.reason ?: @"未知错误"];
    }
}

- (void)lsbgRefresh:(id)sender {
    [[self class] lsbgNotifyChanged];
    [self lsbgAlert:@"已刷新" msg:@"已重新读取设置。"];
}

@end
