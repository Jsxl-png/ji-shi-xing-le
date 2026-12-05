#import <UIKit/UIKit.h>
#import <Preferences/PSViewController.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <math.h>
#define PS_RENDERER_CLASS PSPreviewRenderer
#import "../PSRenderer.h"
#undef PS_RENDERER_CLASS

static NSString * const PSPrefsPath = @"/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist";
static NSString * const PSAssetsPath = @"/var/mobile/Library/Application Support/PengSwitch";
static const NSUInteger PSMaxBytes = 16 * 1024 * 1024;
static UIColor *PSPurple(void) { return [UIColor colorWithRed:.66 green:.43 blue:1 alpha:1]; }
static UIColor *PSCardColor(void) { return [UIColor colorWithRed:.105 green:.085 blue:.16 alpha:1]; }
static NSArray<NSString *> *PSAssetKeys(void) { return @[@"thumbOn", @"thumbOff", @"trackOn", @"trackOff"]; }
static NSDictionary *PSDefaults(void) { return @{@"enabled":@NO, @"theme":@"purple", @"continuous":@YES, @"rotate":@YES, @"speed":@2.4, @"thumbScale":@1.0}; }
static NSString *PSThemeDisplayName(NSString *theme) {
    NSDictionary<NSString *, NSString *> *names = @{
        @"purple":@"写轮风·紫", @"blue":@"写轮风·蓝", @"red":@"写轮风·红", @"pink":@"写轮风·粉", @"green":@"写轮风·绿",
        @"aurora":@"极光", @"sunset":@"日落", @"sakura":@"樱花", @"nebula":@"星云", @"firefly":@"萤火花园", @"rainbow":@"彩虹云", @"coral":@"荧光珊瑚",
        @"sharingan3":@"写轮眼·三勾玉", @"mangekyo3":@"万花筒·三刃", @"mangekyo6":@"万花筒·六芒"
    };
    return names[theme] ?: theme;
}
static BOOL PSRegularFile(NSString *path) {
    struct stat st; return lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode) && !S_ISLNK(st.st_mode);
}
static BOOL PSAssetDirectory(void) {
    struct stat st;
    if (lstat(PSAssetsPath.fileSystemRepresentation, &st) == 0) return S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode);
    if (errno != ENOENT) return NO;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:PSAssetsPath withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:NULL]) return NO;
    return lstat(PSAssetsPath.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode);
}
static BOOL PSSafeName(id value) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSString *name = value;
    if (![name.lastPathComponent isEqualToString:name]) return NO;
    if (![@[@"gif",@"png",@"jpg",@"jpeg"] containsObject:name.pathExtension.lowercaseString]) return NO;
    return [[NSUUID alloc] initWithUUIDString:name.stringByDeletingPathExtension] != nil;
}
static NSString *PSAssetPath(id name) {
    if (!PSSafeName(name) || !PSAssetDirectory()) return nil;
    NSString *path = [PSAssetsPath stringByAppendingPathComponent:name];
    return PSRegularFile(path) ? path : nil;
}
static NSMutableDictionary *PSReadPrefs(void) {
    NSDictionary *saved = PSRegularFile(PSPrefsPath) ? [NSDictionary dictionaryWithContentsOfFile:PSPrefsPath] : nil;
    NSMutableDictionary *result = [PSDefaults() mutableCopy];
    if ([saved isKindOfClass:NSDictionary.class]) [result addEntriesFromDictionary:saved];
    return result;
}
static BOOL PSWritePrefs(NSDictionary *prefs) {
    struct stat st;
    if (lstat(PSPrefsPath.fileSystemRepresentation, &st) == 0 && (!S_ISREG(st.st_mode) || S_ISLNK(st.st_mode))) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data || ![data writeToFile:PSPrefsPath options:NSDataWritingAtomic error:NULL]) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.penggg.dynamicswitch/changed"), NULL, NULL, true);
    return YES;
}
static int PSOpenAssets(void) {
    return PSAssetDirectory() ? open(PSAssetsPath.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) : -1;
}
static NSData *PSAssetData(NSString *path) {
    NSString *name = path.lastPathComponent;
    if (!PSSafeName(name)) return nil;
    int dir = PSOpenAssets(); if (dir < 0) return nil;
    int fd = openat(dir, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    close(dir); if (fd < 0) return nil;
    struct stat st; NSMutableData *data = nil;
    if (!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size > 0 && st.st_size <= (off_t)PSMaxBytes) {
        data = [NSMutableData dataWithLength:(NSUInteger)st.st_size]; size_t offset = 0;
        while (offset < data.length) { ssize_t n = read(fd, (uint8_t *)data.mutableBytes + offset, data.length - offset); if (n <= 0) break; offset += (size_t)n; }
        if (offset != data.length) data = nil;
    }
    close(fd); return data;
}
static void PSDeleteAsset(id name) {
    if (!PSSafeName(name)) return;
    int dir = PSOpenAssets(); if (dir < 0) return;
    struct stat st;
    if (!fstatat(dir, [name fileSystemRepresentation], &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode)) unlinkat(dir, [name fileSystemRepresentation], 0);
    close(dir);
}
static BOOL PSFinalizeAsset(NSString *old, NSString *name) {
    if (!PSSafeName(old) || !PSSafeName(name)) return NO;
    int dir = PSOpenAssets(); if (dir < 0) return NO;
    // linkat never overwrites an existing file. The UUID becomes visible atomically.
    BOOL ok = linkat(dir, old.fileSystemRepresentation, dir, name.fileSystemRepresentation, 0) == 0;
    if (ok) { unlinkat(dir, old.fileSystemRepresentation, 0); fsync(dir); }
    close(dir); return ok;
}
// Copy provider temporary representations while their callback is alive. Never edit a Photos original.
static NSString *PSCopyRepresentation(NSURL *url, NSString **reason) {
    if (!url.isFileURL || !PSAssetDirectory()) { *reason = @"素材目录不可用，请检查目录权限。"; return nil; }
    int input = open(url.path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    struct stat st;
    if (input < 0) { *reason = @"无法读取所选图片。"; return nil; }
    if (fstat(input, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > (off_t)PSMaxBytes) {
        close(input); *reason = @"请选择不超过 16 MiB 的有效图片或 GIF。"; return nil;
    }
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"png"];
    int directory = PSOpenAssets();
    int output = directory < 0 ? -1 : openat(directory, name.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0644);
    if (output < 0) { if (directory >= 0) close(directory); close(input); *reason = @"无法创建素材文件。"; return nil; }
    BOOL ok = YES; NSUInteger total = 0; char buffer[32768]; ssize_t count;
    while ((count = read(input, buffer, sizeof(buffer))) > 0) {
        total += (NSUInteger)count;
        if (total > PSMaxBytes) { ok = NO; break; }
        ssize_t offset = 0;
        while (offset < count) { ssize_t n = write(output, buffer + offset, (size_t)(count - offset)); if (n <= 0) { ok = NO; break; } offset += n; }
        if (!ok) break;
    }
    if (count < 0 || total == 0 || fsync(output)) ok = NO;
    close(input); close(output);
    if (!ok) unlinkat(directory, name.fileSystemRepresentation, 0);
    close(directory);
    if (!ok) { *reason = @"复制失败或图片超过 16 MiB。"; return nil; }
    return name;
}
// Preflight encoded metadata before decoding: 120 frames, 4096 px edge, 16M/frame, 96M total.
static BOOL PSInspectImage(NSString *path, NSString **reason, BOOL *isGIF) {
    NSData *encoded = PSAssetData(path);
    CGImageSourceRef source = encoded ? CGImageSourceCreateWithData((__bridge CFDataRef)encoded, (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) { *reason = @"这不是可识别的图片。"; return NO; }
    CFStringRef type = CGImageSourceGetType(source);
    BOOL supported = type && (CFEqual(type, CFSTR("public.png")) || CFEqual(type, CFSTR("public.jpeg")) || CFEqual(type, CFSTR("com.compuserve.gif")));
    if (!supported) { CFRelease(source); *reason = @"目前仅支持 PNG、JPEG、GIF，请将 HEIC 等其他格式转换后导入。"; return NO; }
    *isGIF = CFEqual(type, (__bridge CFStringRef)UTTypeGIF.identifier);
    size_t count = CGImageSourceGetCount(source); BOOL valid = count > 0 && count <= 120;
    double pixels = 0; size_t decodedBytes = 0;
    for (size_t i = 0; valid && i < count; i++) {
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, i, NULL));
        id w = props[(id)kCGImagePropertyPixelWidth], h = props[(id)kCGImagePropertyPixelHeight];
        if (![w isKindOfClass:NSNumber.class] || ![h isKindOfClass:NSNumber.class]) { valid = NO; break; }
        double width = [w doubleValue], height = [h doubleValue];
        double area = width * height; pixels += area;
        valid = isfinite(width) && isfinite(height) && isfinite(area) && width >= 1 && height >= 1 && width <= 4096 && height <= 4096 && floor(width) == width && floor(height) == height && area <= 16000000 && pixels <= 96000000;
        if (!valid) break;
        // Match runtime's 160px thumbnail / 12MiB cumulative decode budget on ALL frames.
        CGImageRef test = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@160, (id)kCGImageSourceShouldCacheImmediately:@YES});
        if (!test) { valid = NO; break; }
        size_t row = CGImageGetBytesPerRow(test), heightPx = CGImageGetHeight(test);
        if (heightPx && row > (12 * 1024 * 1024 - decodedBytes) / heightPx) valid = NO;
        else decodedBytes += row * heightPx;
        CGImageRelease(test);
    }
    CFRelease(source);
    if (!valid) *reason = @"图片超出安全预算或已损坏：最多 120 帧、边长 4096、单帧 1600 万 / 总计 9600 万像素。";
    return valid;
}
// Material thumbnails decode only the first frame (<= 192 px); GIF bytes stay untouched on disk.
static UIImage *PSThumbnail(NSString *path) {
    if (!path) return nil;
    NSData *encoded = PSAssetData(path);
    CGImageSourceRef source = encoded ? CGImageSourceCreateWithData((__bridge CFDataRef)encoded, (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) return nil;
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    id w = properties[(id)kCGImagePropertyPixelWidth], h = properties[(id)kCGImagePropertyPixelHeight];
    double width = [w isKindOfClass:NSNumber.class] ? [w doubleValue] : 0;
    double height = [h isKindOfClass:NSNumber.class] ? [h doubleValue] : 0;
    if (!isfinite(width) || !isfinite(height) || width < 1 || height < 1 || width > 4096 || height > 4096 || width * height > 16000000 || CGImageSourceGetCount(source) > 120) { CFRelease(source); return nil; }
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@192, (id)kCGImageSourceShouldCacheImmediately:@YES});
    UIImage *result = image ? [UIImage imageWithCGImage:image] : nil;
    if (image) CGImageRelease(image); CFRelease(source); return result;
}

// A real UISwitch owns all touch handling and accessibility. Runtime skips this class;
// the shared renderer supplies only non-interactive CALayers above the native control.
@interface PSPreviewSwitch : UISwitch
@property(nonatomic,strong) PSPreviewRenderer *previewRenderer;
@property(nonatomic,copy) NSDictionary *previewPreferences;
@property(nonatomic,copy) void (^previewStateDidChange)(BOOL on);
@property(nonatomic,assign) BOOL previewVisible;
@property(nonatomic,assign) BOOL previewUpdateQueued;
@property(nonatomic,assign) BOOL previewAnimatePending;
- (void)queuePreviewRefreshAnimated:(BOOL)animated;
@end

@implementation PSPreviewSwitch
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) [self preparePreview];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) [self preparePreview];
    return self;
}
- (void)preparePreview {
    if (self.previewRenderer) return;
    self.previewRenderer = [PSPreviewRenderer new];
    self.previewRenderer.root.zPosition = 1000;
    [self.layer addSublayer:self.previewRenderer.root];
    self.accessibilityIdentifier = @"PengSwitchLivePreview";
    self.accessibilityLabel = @"开关预览";
    self.accessibilityHint = @"轻点或滑动切换预览，不会更改启用设置。";
    [self addTarget:self action:@selector(previewValueChanged:) forControlEvents:UIControlEventValueChanged];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(previewWillResignActive:) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(previewWillResignActive:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(previewDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(previewMotionChanged:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_previewRenderer stop];
}
- (BOOL)previewIsActive {
    return self.previewVisible && self.window && !self.hidden && self.alpha > 0 && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}
- (void)setPreviewPreferences:(NSDictionary *)preferences {
    // Override only this in-memory snapshot: previewing must never enable the tweak.
    NSMutableDictionary *snapshot = [preferences mutableCopy] ?: [NSMutableDictionary dictionary];
    snapshot[@"enabled"] = @YES;
    _previewPreferences = [snapshot copy];
    [self queuePreviewRefreshAnimated:NO];
}
- (void)setPreviewVisible:(BOOL)visible {
    _previewVisible = visible;
    if (!visible) [self.previewRenderer stop];
    [self queuePreviewRefreshAnimated:NO];
}
- (void)previewValueChanged:(UISwitch *)sender {
    // UIKit can deliver ValueChanged before its final state assignment. Read isOn
    // once on the next main-queue turn, coalescing touch + setter + layout callbacks.
    [self queuePreviewRefreshAnimated:YES];
}
- (void)queuePreviewRefreshAnimated:(BOOL)animated {
    if (!self.previewRenderer) return;
    self.previewAnimatePending |= animated;
    if (self.previewUpdateQueued) return;
    self.previewUpdateQueued = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        PSPreviewSwitch *strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL animate = strongSelf.previewAnimatePending;
        strongSelf.previewUpdateQueued = NO; strongSelf.previewAnimatePending = NO;
        BOOL active = [strongSelf previewIsActive];
        strongSelf.previewRenderer.root.hidden = strongSelf.isTracking || strongSelf.hidden || strongSelf.alpha <= 0;
        if (!active) [strongSelf.previewRenderer stop];
        // While dragging, native UISwitch visuals follow the finger. Preserve the
        // renderer's pre-gesture state until release so ValueChanged can animate.
        if (strongSelf.isTracking && active) {
            if (UIAccessibilityIsReduceMotionEnabled()) [strongSelf.previewRenderer stop];
            return;
        }
        BOOL rtl = strongSelf.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        [strongSelf.previewRenderer applyPreferences:strongSelf.previewPreferences ?: @{} on:strongSelf.isOn bounds:strongSelf.bounds rtl:rtl enabled:strongSelf.enabled active:active animated:animate && active];
        if (strongSelf.previewStateDidChange) strongSelf.previewStateDidChange(strongSelf.isOn);
    });
}
- (void)setOn:(BOOL)on { [super setOn:on]; [self queuePreviewRefreshAnimated:NO]; }
- (void)setOn:(BOOL)on animated:(BOOL)animated { [super setOn:on animated:animated]; [self queuePreviewRefreshAnimated:animated]; }
- (void)setEnabled:(BOOL)enabled { [super setEnabled:enabled]; [self queuePreviewRefreshAnimated:NO]; }
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL tracking = [super beginTrackingWithTouch:touch withEvent:event];
    if (tracking) self.previewRenderer.root.hidden = YES;
    return tracking;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [super endTrackingWithTouch:touch withEvent:event];
    [self queuePreviewRefreshAnimated:YES];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    [super cancelTrackingWithEvent:event];
    [self queuePreviewRefreshAnimated:YES];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.previewRenderer.root.superlayer != self.layer) [self.layer addSublayer:self.previewRenderer.root];
    [self queuePreviewRefreshAnimated:NO];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self.previewRenderer stop];
    [self queuePreviewRefreshAnimated:NO];
}
- (void)previewWillResignActive:(NSNotification *)notification { [self.previewRenderer stop]; }
- (void)previewDidBecomeActive:(NSNotification *)notification { [self queuePreviewRefreshAnimated:NO]; }
- (void)previewMotionChanged:(NSNotification *)notification { [self queuePreviewRefreshAnimated:NO]; }
@end

// PreferenceLoader opens this proper PSViewController directly; all controls live
// on its first page, without replacing any PSListController table view.
@interface PSPrefsController : PSViewController <PHPickerViewControllerDelegate>
@property(nonatomic,strong) NSMutableDictionary *prefs;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UILabel *speedLabel;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UIImageView *> *assetViews;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UILabel *> *assetLabels;
@property(nonatomic,strong) NSMutableDictionary<NSString *, NSString *> *tokens;
@property(nonatomic,strong) UIButton *themeSelectorButton;
@property(nonatomic,strong) UIImageView *themeTrackView;
@property(nonatomic,strong) UIImageView *themeThumbView;
@property(nonatomic,strong) UILabel *themeNameLabel;
@property(nonatomic,strong) UILabel *themeIndexLabel;
@property(nonatomic,strong) UIButton *themeExpansionButton;
@property(nonatomic,strong) UIView *themeGridContainer;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UIButton *> *themeGridButtons;
@property(nonatomic,assign) BOOL themesExpanded;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UISwitch *> *toggles;
@property(nonatomic,strong) UISlider *speedSlider;
@property(nonatomic,strong) UISlider *thumbScaleSlider;
@property(nonatomic,strong) UILabel *thumbScaleLabel;
@property(nonatomic,strong) PSPreviewSwitch *previewSwitch;
@property(nonatomic,strong) UILabel *previewStateLabel;
@property(nonatomic,copy) NSString *pickerKey;
@property(nonatomic,strong) dispatch_queue_t importQueue;
@end

@implementation PSPrefsController
// PSViewController supports both init and the legacy initForContentSize: loader path.
// No UI work belongs in either initializer; install our own UIView in loadView.
- (void)loadView {
    UIView *rootView = [[UIView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    rootView.backgroundColor = [UIColor colorWithRed:.045 green:.035 blue:.075 alpha:1];
    self.view = rootView;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"鹏的动态开关";
    self.prefs = PSReadPrefs(); self.assetViews = [NSMutableDictionary dictionary]; self.assetLabels = [NSMutableDictionary dictionary];
    self.tokens = [NSMutableDictionary dictionary]; self.toggles = [NSMutableDictionary dictionary];
    self.importQueue = dispatch_queue_create("com.penggg.dynamicswitch.import", DISPATCH_QUEUE_SERIAL);
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    self.stack = [UIStackView new]; self.stack.axis = UILayoutConstraintAxisVertical; self.stack.spacing = 16; self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:self.stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:18], [self.stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-18],
        [self.stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18], [self.stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],
        [self.stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36]
    ]];
    UIStackView *hero = [self card];
    UILabel *eyebrow = [self label:@"PENG SWITCH  /  ORIGINAL" size:11 color:PSPurple()]; eyebrow.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold]; [hero addArrangedSubview:eyebrow];
    [hero addArrangedSubview:[self label:@"鹏的动态开关" size:29 color:UIColor.whiteColor]];
    [hero addArrangedSubview:[self label:@"让每一次切换，都有自己的光。" size:14 color:UIColor.lightGrayColor]];
    [hero addArrangedSubview:[self label:@"作者 鹏gg  ·  原创动态主题" size:12 color:PSPurple()]];
    [self addToggle:@"enabled" title:@"启用动态开关" subtitle:@"默认关闭；开启后应用于允许加载插件的 App 中常见标准 UISwitch" to:hero];
    UIStackView *livePreview = [self card];
    [livePreview addArrangedSubview:[self label:@"开关预览" size:19 color:UIColor.whiteColor]];
    [livePreview addArrangedSubview:[self label:@"轻点或滑动下方开关，实时体验 ON / OFF。\n预览独立于总开关，不会修改启用设置。" size:12 color:UIColor.lightGrayColor]];
    UIView *previewStage = [UIView new]; [previewStage.heightAnchor constraintEqualToConstant:84].active = YES;
    self.previewSwitch = [[PSPreviewSwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    self.previewSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    // Keep native 51 x 31 geometry; scale the entire control and its hit region.
    self.previewSwitch.transform = CGAffineTransformMakeScale(1.6, 1.6);
    [self.previewSwitch setOn:YES animated:NO];
    [previewStage addSubview:self.previewSwitch];
    [NSLayoutConstraint activateConstraints:@[
        [self.previewSwitch.widthAnchor constraintEqualToConstant:51], [self.previewSwitch.heightAnchor constraintEqualToConstant:31],
        [self.previewSwitch.centerXAnchor constraintEqualToAnchor:previewStage.centerXAnchor], [self.previewSwitch.centerYAnchor constraintEqualToAnchor:previewStage.centerYAnchor]
    ]];
    [livePreview addArrangedSubview:previewStage];
    self.previewStateLabel = [self label:@"预览状态：开启 ON" size:15 color:PSPurple()]; self.previewStateLabel.textAlignment = NSTextAlignmentCenter;
    [livePreview addArrangedSubview:self.previewStateLabel];
    __weak typeof(self) weakSelf = self;
    self.previewSwitch.previewStateDidChange = ^(BOOL on) {
        PSPrefsController *strongSelf = weakSelf;
        strongSelf.previewStateLabel.text = on ? @"预览状态：开启 ON" : @"预览状态：关闭 OFF";
    };
    [livePreview addArrangedSubview:[self label:@"主题、动态周期与四个素材位置均实时应用；素材缩略图仍只显示首帧。系统开启“减弱动态效果”时预览也会减少动画。" size:11 color:UIColor.lightGrayColor]];
    UIStackView *themes = [self card];
    [themes addArrangedSubview:[self label:@"内置主题" size:19 color:UIColor.whiteColor]];
    [themes addArrangedSubview:[self label:@"15 款原创光影 · 轻点主题图切换下一款" size:12 color:UIColor.lightGrayColor]];
    self.themeSelectorButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.themeSelectorButton.accessibilityIdentifier = @"PengSwitchThemeSelector"; self.themeSelectorButton.accessibilityLabel = @"切换下一款内置主题"; self.themeSelectorButton.accessibilityHint = @"轻点主题图，循环切换到下一款。不会改变上方预览的开关状态。";
    self.themeSelectorButton.layer.cornerRadius = 14; self.themeSelectorButton.layer.borderWidth = 1.5; self.themeSelectorButton.layer.borderColor = PSPurple().CGColor; self.themeSelectorButton.backgroundColor = [PSPurple() colorWithAlphaComponent:.10];
    [self.themeSelectorButton.heightAnchor constraintEqualToConstant:72].active = YES;
    // Static artwork, not another UISwitch: native preview geometry/hit area stays unchanged.
    self.themeTrackView = [UIImageView new]; self.themeTrackView.contentMode = UIViewContentModeScaleToFill; self.themeTrackView.translatesAutoresizingMaskIntoConstraints = NO; self.themeTrackView.userInteractionEnabled = NO; self.themeTrackView.isAccessibilityElement = NO;
    self.themeThumbView = [UIImageView new]; self.themeThumbView.contentMode = UIViewContentModeScaleAspectFit; self.themeThumbView.translatesAutoresizingMaskIntoConstraints = NO; self.themeThumbView.userInteractionEnabled = NO; self.themeThumbView.isAccessibilityElement = NO;
    [self.themeSelectorButton addSubview:self.themeTrackView]; [self.themeSelectorButton addSubview:self.themeThumbView];
    [NSLayoutConstraint activateConstraints:@[
        [self.themeTrackView.centerXAnchor constraintEqualToAnchor:self.themeSelectorButton.centerXAnchor], [self.themeTrackView.centerYAnchor constraintEqualToAnchor:self.themeSelectorButton.centerYAnchor],
        [self.themeTrackView.widthAnchor constraintEqualToConstant:76.5], [self.themeTrackView.heightAnchor constraintEqualToConstant:46.5],
        [self.themeThumbView.trailingAnchor constraintEqualToAnchor:self.themeTrackView.trailingAnchor constant:-3], [self.themeThumbView.centerYAnchor constraintEqualToAnchor:self.themeTrackView.centerYAnchor],
        [self.themeThumbView.widthAnchor constraintEqualToConstant:40.5], [self.themeThumbView.heightAnchor constraintEqualToConstant:40.5]
    ]];
    [self.themeSelectorButton addTarget:self action:@selector(themeTapped:) forControlEvents:UIControlEventTouchUpInside]; [themes addArrangedSubview:self.themeSelectorButton];
    self.themeNameLabel = [self label:@"" size:17 color:UIColor.whiteColor]; self.themeNameLabel.textAlignment = NSTextAlignmentCenter; self.themeNameLabel.isAccessibilityElement = YES; self.themeNameLabel.accessibilityIdentifier = @"PengSwitchCurrentThemeName"; self.themeNameLabel.accessibilityLabel = @"当前内置主题"; [themes addArrangedSubview:self.themeNameLabel];
    self.themeIndexLabel = [self label:@"" size:12 color:PSPurple()]; self.themeIndexLabel.textAlignment = NSTextAlignmentCenter; self.themeIndexLabel.isAccessibilityElement = YES; self.themeIndexLabel.accessibilityIdentifier = @"PengSwitchCurrentThemeIndex"; self.themeIndexLabel.accessibilityLabel = @"主题序号"; [themes addArrangedSubview:self.themeIndexLabel];
    UIStackView *themeNavigation = [UIStackView new]; themeNavigation.axis = UILayoutConstraintAxisHorizontal; themeNavigation.spacing = 10; themeNavigation.distribution = UIStackViewDistributionFillEqually;
    UIButton *previousTheme = [self actionButton:@"上一款" action:@selector(previousThemeTapped:)]; previousTheme.accessibilityIdentifier = @"PengSwitchPreviousTheme";
    UIButton *nextTheme = [self actionButton:@"下一款" action:@selector(nextThemeTapped:)]; nextTheme.accessibilityIdentifier = @"PengSwitchNextTheme";
    [themeNavigation addArrangedSubview:previousTheme]; [themeNavigation addArrangedSubview:nextTheme]; [themes addArrangedSubview:themeNavigation];
    self.themesExpanded = NO;
    self.themeExpansionButton = [self actionButton:@"展开全部15款" action:@selector(toggleThemeGallery:)]; self.themeExpansionButton.accessibilityIdentifier = @"PengSwitchExpandAllThemes"; self.themeExpansionButton.accessibilityValue = @"已收起"; self.themeExpansionButton.accessibilityHint = @"在当前页面展开或收起全部主题，不改变所选主题。"; [themes addArrangedSubview:self.themeExpansionButton];
    self.themeGridButtons = [NSMutableDictionary dictionary];
    self.themeGridContainer = [UIView new]; self.themeGridContainer.accessibilityIdentifier = @"PengSwitchAllThemes";
    UIStackView *themeGrid = [UIStackView new]; themeGrid.axis = UILayoutConstraintAxisVertical; themeGrid.spacing = 10; themeGrid.translatesAutoresizingMaskIntoConstraints = NO; [self.themeGridContainer addSubview:themeGrid];
    // Let UIStackView collapse this wrapper to zero without fighting its contents.
    NSLayoutConstraint *gridBottom = [themeGrid.bottomAnchor constraintEqualToAnchor:self.themeGridContainer.bottomAnchor]; gridBottom.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[[themeGrid.topAnchor constraintEqualToAnchor:self.themeGridContainer.topAnchor], [themeGrid.leadingAnchor constraintEqualToAnchor:self.themeGridContainer.leadingAnchor], [themeGrid.trailingAnchor constraintEqualToAnchor:self.themeGridContainer.trailingAnchor], gridBottom]];
    NSArray<NSString *> *allThemes = PSThemeNames();
    // Two columns leave readable names on small phones; multiline labels grow vertically.
    for (NSUInteger i = 0; i < allThemes.count; i += 2) {
        UIStackView *row = [UIStackView new]; row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 10; row.distribution = UIStackViewDistributionFillEqually;
        for (NSUInteger j = i; j < MIN(i + 2, allThemes.count); j++) {
            NSString *key = allThemes[j]; UIButton *button = [self themeGridButton:key]; self.themeGridButtons[key] = button; [row addArrangedSubview:button];
        }
        if (row.arrangedSubviews.count == 1) { UIView *spacer = [UIView new]; spacer.isAccessibilityElement = NO; [row addArrangedSubview:spacer]; }
        [themeGrid addArrangedSubview:row];
    }
    [themes addArrangedSubview:self.themeGridContainer]; self.themeGridContainer.hidden = YES;
    [themes addArrangedSubview:[self label:@"主题图为内置样式示意，实际效果见上方预览。\n切换不会清除自定义素材；有效的自定义素材仍按四个位置分别覆盖内置主题。" size:11 color:UIColor.lightGrayColor]];
    UIStackView *motion = [self card]; [motion addArrangedSubview:[self label:@"动态细节" size:19 color:UIColor.whiteColor]];
    [self addToggle:@"continuous" title:@"持续动态" subtitle:@"开启后持续播放动态效果" to:motion];
    [self addToggle:@"rotate" title:@"拇指旋转" subtitle:@"让圆形拇指随光影转动" to:motion];
    self.speedLabel = [self label:@"" size:14 color:UIColor.whiteColor]; [motion addArrangedSubview:self.speedLabel];
    self.speedSlider = [UISlider new]; self.speedSlider.minimumValue = .6; self.speedSlider.maximumValue = 8; self.speedSlider.minimumTrackTintColor = PSPurple();
    [self.speedSlider addTarget:self action:@selector(speedChanged:) forControlEvents:UIControlEventValueChanged];
    [self.speedSlider addTarget:self action:@selector(speedCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [motion addArrangedSubview:self.speedSlider]; [motion addArrangedSubview:[self label:@"0.6 秒 · 更快                       8.0 秒 · 更舒缓" size:11 color:UIColor.lightGrayColor]];
    self.thumbScaleLabel = [self label:@"" size:14 color:UIColor.whiteColor]; [motion addArrangedSubview:self.thumbScaleLabel];
    self.thumbScaleSlider = [UISlider new]; self.thumbScaleSlider.minimumValue = 60; self.thumbScaleSlider.maximumValue = 140; self.thumbScaleSlider.value = 100; self.thumbScaleSlider.continuous = YES; self.thumbScaleSlider.minimumTrackTintColor = PSPurple();
    self.thumbScaleSlider.accessibilityIdentifier = @"thumbScale"; self.thumbScaleSlider.accessibilityLabel = @"拇指大小"; self.thumbScaleSlider.accessibilityHint = @"60% 至 140%，结束调整时按 5% 步进保存。仅改变视觉拇指大小。";
    [self.thumbScaleSlider addTarget:self action:@selector(thumbSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.thumbScaleSlider addTarget:self action:@selector(thumbSizeCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [motion addArrangedSubview:self.thumbScaleSlider];
    [motion addArrangedSubview:[self label:@"60% · 更小                       140% · 更大\n默认 100%，松手后按 5% 步进保存；拖动时仅实时预览。\nON / OFF 使用相同大小，支持内置主题及自定义 PNG / JPEG / GIF。仅调整视觉拇指，不改变轨道、原生开关尺寸或点击区域；放大后可能被宿主视图裁剪。" size:11 color:UIColor.lightGrayColor]];
    UIButton *resetThumbScale = [self actionButton:@"恢复拇指原大小" action:@selector(resetThumbSize:)]; resetThumbScale.accessibilityIdentifier = @"resetThumbScale"; resetThumbScale.accessibilityHint = @"将拇指大小恢复为 100% 并保存。"; [motion addArrangedSubview:resetThumbScale];
    UIStackView *assets = [self card]; [assets addArrangedSubview:[self label:@"自定义素材" size:19 color:UIColor.whiteColor]];
    [assets addArrangedSubview:[self label:@"四个位置独立导入 · 图片 / GIF\nGIF 原始字节保留；下方缩略图只显示首帧，上方开关预览使用实际动态素材。" size:12 color:UIColor.lightGrayColor]];
    NSArray *titles = @[@"ON · 拇指",@"OFF · 拇指",@"ON · 轨道",@"OFF · 轨道"];
    for (NSUInteger i = 0; i < 4; i++) [self addAsset:PSAssetKeys()[i] title:titles[i] to:assets];
    UIButton *clear = [self actionButton:@"清除全部自定义素材" action:@selector(clearAllTapped:)]; [clear setTitleColor:[UIColor colorWithRed:1 green:.48 blue:.63 alpha:1] forState:UIControlStateNormal]; [assets addArrangedSubview:clear];
    [self.stack addArrangedSubview:[self label:@"作用范围：允许加载本插件的 App 中常见标准 UISwitch（包括设置中的标准开关），实际覆盖取决于越狱环境及注入配置。\n不保证覆盖 App 自绘开关、非标准控件或控制中心。\n未导入素材或素材无效时，自动回退到所选内置主题。\n通过系统照片选择器按需访问，不读取整个照片库。\n需要兼容的越狱与插件注入环境；不代表所有机型、iOS 版本均已实测或存在可用越狱。" size:12 color:UIColor.lightGrayColor]];
    [self refresh];
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size color:(UIColor *)color {
    UILabel *label = [UILabel new]; label.text = text; label.numberOfLines = 0; label.font = [UIFont systemFontOfSize:size weight:size >= 19 ? UIFontWeightSemibold : UIFontWeightRegular]; label.textColor = color; return label;
}
- (UIStackView *)card {
    UIStackView *card = [UIStackView new]; card.axis = UILayoutConstraintAxisVertical; card.spacing = 12; card.backgroundColor = PSCardColor(); card.layer.cornerRadius = 22; card.layer.borderWidth = .7; card.layer.borderColor = [PSPurple() colorWithAlphaComponent:.19].CGColor;
    card.layoutMargins = UIEdgeInsetsMake(18, 16, 18, 16); card.layoutMarginsRelativeArrangement = YES; [self.stack addArrangedSubview:card]; return card;
}
- (UIButton *)actionButton:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; [button setTitle:title forState:UIControlStateNormal]; button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; button.tintColor = PSPurple(); button.backgroundColor = [PSPurple() colorWithAlphaComponent:.10]; button.layer.cornerRadius = 10; [button.heightAnchor constraintGreaterThanOrEqualToConstant:40].active = YES; [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return button;
}
- (UIButton *)themeGridButton:(NSString *)key {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom]; button.accessibilityIdentifier = key; button.accessibilityLabel = PSThemeDisplayName(key); button.accessibilityHint = @"应用此内置主题，保留自定义素材和预览开关状态。"; button.layer.cornerRadius = 12; button.layer.borderWidth = 1.5;
    UIStackView *content = [UIStackView new]; content.axis = UILayoutConstraintAxisVertical; content.spacing = 6; content.translatesAutoresizingMaskIntoConstraints = NO; content.userInteractionEnabled = NO; content.isAccessibilityElement = NO;
    UIView *artwork = [UIView new]; [artwork.heightAnchor constraintEqualToConstant:44].active = YES;
    UIImageView *track = [[UIImageView alloc] initWithImage:PSThemeImage(key, YES, NO)]; track.translatesAutoresizingMaskIntoConstraints = NO; track.contentMode = UIViewContentModeScaleToFill; track.isAccessibilityElement = NO;
    UIImageView *thumb = [[UIImageView alloc] initWithImage:PSThemeImage(key, YES, YES)]; thumb.translatesAutoresizingMaskIntoConstraints = NO; thumb.contentMode = UIViewContentModeScaleAspectFit; thumb.isAccessibilityElement = NO;
    [artwork addSubview:track]; [artwork addSubview:thumb];
    [NSLayoutConstraint activateConstraints:@[[track.centerXAnchor constraintEqualToAnchor:artwork.centerXAnchor], [track.centerYAnchor constraintEqualToAnchor:artwork.centerYAnchor], [track.widthAnchor constraintEqualToConstant:59], [track.heightAnchor constraintEqualToConstant:35], [thumb.trailingAnchor constraintEqualToAnchor:track.trailingAnchor constant:-2], [thumb.centerYAnchor constraintEqualToAnchor:track.centerYAnchor], [thumb.widthAnchor constraintEqualToConstant:31], [thumb.heightAnchor constraintEqualToConstant:31]]];
    UILabel *name = [self label:PSThemeDisplayName(key) size:13 color:UIColor.whiteColor]; name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; name.adjustsFontForContentSizeCategory = YES; name.lineBreakMode = NSLineBreakByWordWrapping; name.textAlignment = NSTextAlignmentCenter; name.isAccessibilityElement = NO; [name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [content addArrangedSubview:artwork]; [content addArrangedSubview:name]; [button addSubview:content];
    [NSLayoutConstraint activateConstraints:@[[content.topAnchor constraintEqualToAnchor:button.topAnchor constant:8], [content.bottomAnchor constraintEqualToAnchor:button.bottomAnchor constant:-8], [content.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:8], [content.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-8]]];
    [button addTarget:self action:@selector(galleryThemeTapped:) forControlEvents:UIControlEventTouchUpInside]; return button;
}
- (void)addToggle:(NSString *)key title:(NSString *)title subtitle:(NSString *)subtitle to:(UIStackView *)parent {
    UIStackView *row = [UIStackView new]; row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 10; row.alignment = UIStackViewAlignmentCenter;
    UIStackView *text = [UIStackView new]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 4; [text addArrangedSubview:[self label:title size:16 color:UIColor.whiteColor]]; [text addArrangedSubview:[self label:subtitle size:11 color:UIColor.lightGrayColor]];
    UISwitch *toggle = [UISwitch new]; toggle.onTintColor = PSPurple(); toggle.accessibilityIdentifier = key; toggle.accessibilityLabel = title; [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal]; [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged]; self.toggles[key] = toggle;
    [row addArrangedSubview:text]; [row addArrangedSubview:toggle]; [parent addArrangedSubview:row];
}
- (void)addAsset:(NSString *)key title:(NSString *)title to:(UIStackView *)parent {
    UIStackView *block = [UIStackView new]; block.axis = UILayoutConstraintAxisVertical; block.spacing = 8;
    UIStackView *row = [UIStackView new]; row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 12; row.alignment = UIStackViewAlignmentCenter;
    UIImageView *preview = [UIImageView new]; preview.contentMode = UIViewContentModeScaleAspectFit; preview.backgroundColor = [UIColor colorWithWhite:0 alpha:.2]; preview.layer.cornerRadius = 12; preview.clipsToBounds = YES; preview.accessibilityLabel = [title stringByAppendingString:@" 首帧预览"]; [preview.widthAnchor constraintEqualToConstant:66].active = YES; [preview.heightAnchor constraintEqualToConstant:58].active = YES; self.assetViews[key] = preview;
    UIStackView *text = [UIStackView new]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 5; [text addArrangedSubview:[self label:title size:15 color:UIColor.whiteColor]]; UILabel *status = [self label:@"内置主题" size:11 color:UIColor.lightGrayColor]; self.assetLabels[key] = status; [text addArrangedSubview:status];
    [row addArrangedSubview:preview]; [row addArrangedSubview:text]; [block addArrangedSubview:row];
    UIStackView *buttons = [UIStackView new]; buttons.axis = UILayoutConstraintAxisHorizontal; buttons.spacing = 8; buttons.distribution = UIStackViewDistributionFillEqually;
    UIButton *import = [self actionButton:@"导入图片 / GIF" action:@selector(importTapped:)]; import.accessibilityIdentifier = key;
    UIButton *clear = [self actionButton:@"单独清除" action:@selector(clearTapped:)]; clear.accessibilityIdentifier = key;
    [buttons addArrangedSubview:import]; [buttons addArrangedSubview:clear]; [block addArrangedSubview:buttons]; [parent addArrangedSubview:block];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.previewSwitch.previewVisible = NO;
    // Presenting PHPicker is not cancellation. Leaving the preferences stack is.
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        for (NSString *key in PSAssetKeys()) self.tokens[key] = NSUUID.UUID.UUIDString;
        self.pickerKey = nil;
    }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; self.navigationController.navigationBar.tintColor = PSPurple(); if (self.stack) { self.prefs = PSReadPrefs(); [self refresh]; } }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; self.previewSwitch.previewVisible = YES; }
- (void)refreshPreview {
    // Scrubbing stays in this shared snapshot; only committed values reach disk.
    NSMutableDictionary *preview = [self.prefs mutableCopy];
    if (self.speedSlider) preview[@"speed"] = @(self.speedSlider.value);
    if (self.thumbScaleSlider) preview[@"thumbScale"] = @(PSThumbScale(@{@"thumbScale":@(self.thumbScaleSlider.value / 100.0)}));
    self.previewSwitch.previewPreferences = preview;
    // Never assign previewSwitch.on here: theme/import refreshes retain its state.
}
- (void)refresh {
    for (NSString *key in self.toggles) { id value = self.prefs[key]; self.toggles[key].on = [value isKindOfClass:NSNumber.class] ? [value boolValue] : [PSDefaults()[key] boolValue]; }
    NSArray<NSString *> *themes = PSThemeNames();
    NSString *theme = PSSelectedTheme(self.prefs); NSUInteger index = [themes indexOfObject:theme];
    if (index == NSNotFound) index = 0;
    NSString *name = PSThemeDisplayName(theme);
    self.themeTrackView.image = PSThemeImage(theme, YES, NO); self.themeThumbView.image = PSThemeImage(theme, YES, YES);
    self.themeNameLabel.text = name; self.themeNameLabel.accessibilityValue = name;
    self.themeIndexLabel.text = [NSString stringWithFormat:@"%lu / %lu", (unsigned long)(index + 1), (unsigned long)themes.count];
    self.themeIndexLabel.accessibilityValue = [NSString stringWithFormat:@"第 %lu 款，共 %lu 款", (unsigned long)(index + 1), (unsigned long)themes.count];
    self.themeSelectorButton.accessibilityValue = [NSString stringWithFormat:@"%@，%@", name, self.themeIndexLabel.accessibilityValue];
    for (NSString *key in self.themeGridButtons) {
        UIButton *button = self.themeGridButtons[key]; BOOL selected = [key isEqualToString:theme]; button.selected = selected;
        button.layer.borderColor = (selected ? PSPurple() : [UIColor colorWithWhite:1 alpha:.12]).CGColor; button.backgroundColor = [PSPurple() colorWithAlphaComponent:selected ? .20 : .04];
        button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0); button.accessibilityValue = selected ? @"已选中" : @"未选中";
    }
    self.thumbScaleSlider.value = PSThumbScale(self.prefs) * 100.0; [self updateThumbScaleDisplay];
    id speed = self.prefs[@"speed"]; double value = [speed isKindOfClass:NSNumber.class] ? [speed doubleValue] : 2.4; if (!isfinite(value)) value = 2.4;
    self.speedSlider.value = fmin(8, fmax(.6, value)); [self speedChanged:self.speedSlider];
    for (NSString *key in PSAssetKeys()) {
        NSString *path = PSAssetPath(self.prefs[key]); UIImage *image = PSThumbnail(path);
        BOOL on = [key hasSuffix:@"On"], thumb = [key hasPrefix:@"thumb"];
        self.assetViews[key].image = image ?: PSThemeImage(theme, on, thumb);
        self.assetLabels[key].text = image ? ([path.pathExtension.lowercaseString isEqualToString:@"gif"] ? @"GIF 已导入 · 首帧预览" : @"图片已导入 · 首帧预览") : @"使用内置主题 · 自动回退";
    }
}
- (void)message:(NSString *)message {
    if (!self.view.window || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"鹏的动态开关" message:message preferredStyle:UIAlertControllerStyleAlert]; [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:alert animated:YES completion:nil];
}
// Always merge against disk at commit time; unrelated keys and another panel's changes survive.
- (BOOL)saveValue:(id)value key:(NSString *)key {
    NSMutableDictionary *next = PSReadPrefs(); id previous = next[key];
    if ((value && [previous isEqual:value]) || (!value && !previous)) { self.prefs = next; return YES; }
    if (value) next[key] = value; else [next removeObjectForKey:key];
    if (!PSWritePrefs(next)) { [self message:@"偏好保存失败，未应用更改。请检查 /var/mobile/Library/Preferences 的写入权限。"]; self.prefs = PSReadPrefs(); [self refresh]; return NO; }
    self.prefs = next; return YES;
}
- (void)toggleThemeGallery:(UIButton *)sender {
    self.themesExpanded = !self.themesExpanded;
    self.themeGridContainer.hidden = !self.themesExpanded;
    [self.themeExpansionButton setTitle:self.themesExpanded ? @"收起全部主题" : @"展开全部15款" forState:UIControlStateNormal];
    self.themeExpansionButton.accessibilityValue = self.themesExpanded ? @"已展开" : @"已收起";
    // Expansion is view state only: no refresh, plist write, or preview state change.
}
- (void)galleryThemeTapped:(UIButton *)sender {
    NSString *theme = sender.accessibilityIdentifier; if (![PSThemeNames() containsObject:theme]) return;
    [self saveValue:theme key:@"theme"]; [self refresh];
    // Do not collapse: selection, previous, and next all preserve expanded state.
}
- (void)stepTheme:(NSInteger)direction {
    NSArray<NSString *> *themes = PSThemeNames(); if (!themes.count) return;
    // Start from the current saved theme, not a stale gallery/button identifier.
    NSUInteger index = [themes indexOfObject:PSSelectedTheme(PSReadPrefs())]; if (index == NSNotFound) index = 0;
    NSUInteger next = direction < 0 ? (index + themes.count - 1) % themes.count : (index + 1) % themes.count;
    [self saveValue:themes[next] key:@"theme"]; [self refresh];
}
- (void)themeTapped:(UIButton *)sender { [self nextThemeTapped:sender]; }
- (void)previousThemeTapped:(UIButton *)sender { [self stepTheme:-1]; }
- (void)nextThemeTapped:(UIButton *)sender { [self stepTheme:1]; }
- (void)toggleChanged:(UISwitch *)sender { [self saveValue:@(sender.isOn) key:sender.accessibilityIdentifier]; [self refreshPreview]; }
- (void)speedChanged:(UISlider *)sender { self.speedLabel.text = [NSString stringWithFormat:@"动态周期   %.1f 秒", sender.value]; sender.accessibilityLabel = @"动态周期（秒）"; sender.accessibilityValue = [NSString stringWithFormat:@"%.1f",sender.value]; [self refreshPreview]; }
- (void)speedCommitted:(UISlider *)sender { [self saveValue:@(roundf(sender.value * 10) / 10) key:@"speed"]; [self refreshPreview]; }
- (void)updateThumbScaleDisplay {
    NSString *percent = [NSString stringWithFormat:@"%.1f", self.thumbScaleSlider.value];
    if ([percent hasSuffix:@".0"]) percent = [percent substringToIndex:percent.length - 2];
    NSString *value = [percent stringByAppendingString:@"%"];
    self.thumbScaleLabel.text = [@"拇指大小   " stringByAppendingString:value];
    self.thumbScaleSlider.accessibilityValue = value;
}
- (void)thumbSizeChanged:(UISlider *)sender {
    sender.value = PSThumbScale(@{@"thumbScale":@(sender.value / 100.0)}) * 100.0;
    [self updateThumbScaleDisplay];
    // Touch scrubbing is preview-only. VoiceOver and explicit non-tracking
    // ValueChanged events have no touch-up event, so commit those immediately.
    if (!sender.isTracking) { [self thumbSizeCommitted:sender]; return; }
    [self refreshPreview];
}
- (void)thumbSizeCommitted:(UISlider *)sender {
    CGFloat percent = round(PSThumbScale(@{@"thumbScale":@(sender.value / 100.0)}) * 20.0) * 5.0;
    sender.value = percent; [self updateThumbScaleDisplay];
    [self saveValue:@(percent / 100.0) key:@"thumbScale"];
    [self refreshPreview];
}
- (void)resetThumbSize:(UIButton *)sender {
    self.thumbScaleSlider.value = 100; [self updateThumbScaleDisplay];
    [self saveValue:@1.0 key:@"thumbScale"];
    [self refreshPreview];
}
- (void)clearTapped:(UIButton *)sender {
    NSString *key = sender.accessibilityIdentifier; self.tokens[key] = NSUUID.UUID.UUIDString;
    id old = PSReadPrefs()[key]; if ([self saveValue:nil key:key]) PSDeleteAsset(old); [self refresh];
}
- (void)clearAllTapped:(UIButton *)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清除全部素材？" message:@"四个位置将恢复为所选内置主题，不会修改系统照片库。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除全部" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        PSPrefsController *strongSelf = weakSelf; if (!strongSelf) return;
        NSMutableDictionary *next = PSReadPrefs(); NSMutableArray *old = [NSMutableArray array]; BOOL changed = NO;
        for (NSString *key in PSAssetKeys()) { strongSelf.tokens[key] = NSUUID.UUID.UUIDString; if (next[key]) { [old addObject:next[key]]; [next removeObjectForKey:key]; changed = YES; } }
        if (!changed || PSWritePrefs(next)) { for (id name in old) PSDeleteAsset(name); strongSelf.prefs = next; [strongSelf refresh]; }
        else [strongSelf message:@"偏好保存失败，原有素材已保留。"];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)importTapped:(UIButton *)sender {
    if (self.presentedViewController) return;
    self.pickerKey = sender.accessibilityIdentifier;
    self.tokens[self.pickerKey] = NSUUID.UUID.UUIDString;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.selectionLimit = 1; configuration.filter = PHPickerFilter.imagesFilter;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration]; picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSString *key = self.pickerKey; self.pickerKey = nil;
    NSString *token = key ? self.tokens[key] : nil;
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count || !key || !token) { if (key) self.tokens[key] = NSUUID.UUID.UUIDString; return; }
    NSItemProvider *provider = results.firstObject.itemProvider;
    NSString *type = [provider hasItemConformingToTypeIdentifier:UTTypeGIF.identifier] ? UTTypeGIF.identifier : UTTypeImage.identifier;
    if (![provider hasItemConformingToTypeIdentifier:type]) { [self message:@"所选内容不包含可读取的图片。请选择图片或 GIF。"]; return; }
    self.assetLabels[key].text = @"正在导入与安全检查…";
    __weak typeof(self) weakSelf = self; dispatch_queue_t queue = self.importQueue;
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
        @autoreleasepool {
            NSString *reason = nil;
            // URL is valid only during this callback, so the raw byte copy must finish here.
            NSString *staged = error ? nil : PSCopyRepresentation(url, &reason);
            if (!staged && !reason) reason = @"读取失败，可能是 iCloud 素材尚未下载。请稍后重试。";
            dispatch_async(queue, ^{
                @autoreleasepool {
                    NSString *issue = reason; NSString *name = nil; BOOL gif = NO;
                    if (staged) {
                        NSString *path = PSAssetPath(staged);
                        if (path && PSInspectImage(path, &issue, &gif)) {
                            name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:gif ? @"gif" : @"png"];
                            if (!PSFinalizeAsset(staged, name)) { issue = @"保存素材失败。"; name = nil; }
                        }
                        PSDeleteAsset(staged);
                    }
                    NSString *finishedName = name;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PSPrefsController *strongSelf = weakSelf;
                        if (!strongSelf || ![strongSelf.tokens[key] isEqualToString:token]) { PSDeleteAsset(finishedName); return; }
                        if (!finishedName) { [strongSelf refresh]; [strongSelf message:issue ?: @"素材无法导入。请尝试其他图片。"]; return; }
                        id old = PSReadPrefs()[key];
                        if ([strongSelf saveValue:finishedName key:key]) PSDeleteAsset(old); else PSDeleteAsset(finishedName);
                        [strongSelf refresh];
                    });
                }
            });
        }
    }];
}
@end
