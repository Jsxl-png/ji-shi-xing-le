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
// Text-free artwork behind original copy; no reference assets or custom fonts.
@interface PSHeaderBackdrop : UIView
@end
@implementation PSHeaderBackdrop
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
        UIColor *left = [UIColor colorWithRed:.055 green:.035 blue:.085 alpha:1];
        UIColor *right = [UIColor colorWithRed:.12 green:.065 blue:.18 alpha:1];
        gradient.colors = @[(__bridge id)left.CGColor, (__bridge id)right.CGColor];
        gradient.startPoint = CGPointMake(0, .3); gradient.endPoint = CGPointMake(1, .7);
        self.layer.cornerRadius = 22; self.clipsToBounds = YES;
    }
    return self;
}
@end
// Original text-free navigation artwork; no reference-image assets or custom fonts.
static UIImage *PSNavigationBackground(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat]; format.scale = 1; format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(512, 96) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIColor *left = [UIColor colorWithRed:.055 green:.035 blue:.085 alpha:1];
        UIColor *right = [UIColor colorWithRed:.12 green:.065 blue:.18 alpha:1];
        NSArray *colors = @[(__bridge id)left.CGColor, (__bridge id)right.CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        if (gradient) { CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(512, 96), 0); CGGradientRelease(gradient); }
        CGColorSpaceRelease(space);
    }];
}
static UIImage *PSNavigationEmblem(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat]; format.scale = 2; format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32) format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context;
        UIBezierPath *star = [UIBezierPath bezierPath];
        [star moveToPoint:CGPointMake(16, 2)];
        [star addLineToPoint:CGPointMake(20, 12)]; [star addLineToPoint:CGPointMake(30, 16)];
        [star addLineToPoint:CGPointMake(20, 20)]; [star addLineToPoint:CGPointMake(16, 30)];
        [star addLineToPoint:CGPointMake(12, 20)]; [star addLineToPoint:CGPointMake(2, 16)];
        [star addLineToPoint:CGPointMake(12, 12)]; [star closePath];
        [[UIColor colorWithRed:.92 green:.87 blue:1 alpha:1] setStroke];
        star.lineWidth = 1.4; star.lineJoinStyle = kCGLineJoinRound; [star stroke];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
static NSArray<NSString *> *PSAssetKeys(void) { return @[@"thumbOn", @"thumbOff", @"trackOn", @"trackOff"]; }
// Keep state-specific keys absent: PSReadPrefs merges defaults before the shared helper
// can fall back to a saved legacy thumbScale. Each explicit state override wins alone.
static NSDictionary *PSDefaults(void) { return @{@"enabled":@NO, @"theme":@"purple", @"continuous":@YES, @"rotate":@YES, @"speed":@2.4, @"thumbScale":@1.0}; }
static NSString *PSThemeDisplayName(NSString *theme) {
    // Use the single canonical catalogue for both legacy and video-style entries.
    return PSThemeDisplayNames()[theme] ?: theme;
}
// Catalogue geometry only; live preview always delegates artwork/custom priority
// to the shared renderer. Track and round thumb use one uniform scale.
static CGPoint PSPrefsThumbCenter(NSString *theme, BOOL on, BOOL rtl) {
    CGSize size = PSTrackSizeForTheme(theme);
    return CGPointMake((on != rtl) ? size.width - size.height / 2.0 : size.height / 2.0, size.height / 2.0);
}
static UIImage *PSWideThemeThumbnail(NSString *theme, BOOL on, BOOL rtl) {
    CGSize canvas = CGSizeMake(41, 25), track = PSTrackSizeForTheme(theme);
    CGFloat scale = MIN(canvas.width / track.width, canvas.height / track.height);
    CGRect trackRect = CGRectMake((canvas.width - track.width * scale) / 2.0, (canvas.height - track.height * scale) / 2.0, track.width * scale, track.height * scale);
    CGPoint center = PSPrefsThumbCenter(theme, on, rtl);
    CGFloat side = 27.0 * scale;
    CGRect thumbRect = CGRectMake(CGRectGetMinX(trackRect) + center.x * scale - side / 2.0, CGRectGetMinY(trackRect) + center.y * scale - side / 2.0, side, side);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat]; format.scale = 2; format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context;
        [PSThemeImage(theme, on, NO) drawInRect:trackRect];
        [PSThemeImage(theme, on, YES) drawInRect:thumbRect];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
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
        NSDictionary *snapshot = strongSelf.previewPreferences ?: @{};
        BOOL keepsCustom = PSKeepsCustomAppearance(PSSelectedTheme(snapshot));
        strongSelf.previewRenderer.root.hidden = (!keepsCustom && strongSelf.isTracking) || strongSelf.hidden || strongSelf.alpha <= 0;
        if (!active) [strongSelf.previewRenderer stop];
        // Preserve the native drag fallback for the other fifteen themes. Both
        // custom-covered themes follow only UIKit's actual isOn value.
        if (!keepsCustom && strongSelf.isTracking && active) {
            if (UIAccessibilityIsReduceMotionEnabled()) [strongSelf.previewRenderer stop];
            return;
        }
        BOOL rtl = strongSelf.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        BOOL on = strongSelf.isOn;
        [strongSelf.previewRenderer applyPreferences:snapshot on:on bounds:strongSelf.bounds rtl:rtl enabled:strongSelf.enabled active:active animated:animate && active];
        if (strongSelf.previewStateDidChange) strongSelf.previewStateDidChange(on);
    });
}
- (void)setOn:(BOOL)on { [super setOn:on]; [self queuePreviewRefreshAnimated:NO]; }
- (void)setOn:(BOOL)on animated:(BOOL)animated { [super setOn:on animated:animated]; [self queuePreviewRefreshAnimated:animated]; }
- (void)setEnabled:(BOOL)enabled { [super setEnabled:enabled]; [self queuePreviewRefreshAnimated:NO]; }
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL tracking = [super beginTrackingWithTouch:touch withEvent:event];
    if (tracking) {
        if (PSKeepsCustomAppearance(PSSelectedTheme(self.previewPreferences ?: @{}))) [self queuePreviewRefreshAnimated:YES];
        else self.previewRenderer.root.hidden = YES;
    }
    return tracking;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL tracking = [super continueTrackingWithTouch:touch withEvent:event];
    if (PSKeepsCustomAppearance(PSSelectedTheme(self.previewPreferences ?: @{}))) [self queuePreviewRefreshAnimated:YES];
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
@property(nonatomic,strong) NSLayoutConstraint *themeTrackWidthConstraint;
@property(nonatomic,strong) NSLayoutConstraint *themeThumbTrailingConstraint;
@property(nonatomic,strong) NSLayoutConstraint *themeWideThumbCenterXConstraint;
@property(nonatomic,strong) UILabel *wideTrackHintLabel;
@property(nonatomic,strong) UILabel *themeNameLabel;
@property(nonatomic,strong) UILabel *themeIndexLabel;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UISwitch *> *toggles;
@property(nonatomic,strong) UISlider *speedSlider;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UISlider *> *thumbScaleSliders;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UILabel *> *thumbScaleLabels;
@property(nonatomic,strong) PSPreviewSwitch *previewSwitch;
@property(nonatomic,strong) NSLayoutConstraint *previewCenterXConstraint;
@property(nonatomic,strong) NSLayoutConstraint *previewStageMinimumWidthConstraint;
@property(nonatomic,strong) UILabel *previewStateLabel;
@property(nonatomic,copy) NSString *pickerKey;
@property(nonatomic,strong) dispatch_queue_t importQueue;
- (void)addNavigationHero;
- (void)updatePreviewLayout;
- (UIStackView *)cardToParent:(UIStackView *)parent;
- (UIImage *)themeMenuThumbnail:(NSString *)theme;
- (UIMenu *)themeSelectionMenu;
- (void)applyThemeSelection:(NSString *)theme;
- (void)addThumbScaleSliderForState:(BOOL)on to:(UIStackView *)parent;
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
    self.title = @""; // Full branding and version are centered in the bottom footer.
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new]; [appearance configureWithOpaqueBackground];
    appearance.backgroundImage = PSNavigationBackground(); appearance.backgroundColor = [UIColor colorWithRed:.08 green:.045 blue:.12 alpha:1]; appearance.shadowColor = UIColor.clearColor;
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.whiteColor};
    appearance.backButtonAppearance.normal.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.whiteColor};
    self.navigationItem.standardAppearance = appearance; self.navigationItem.scrollEdgeAppearance = appearance; self.navigationItem.compactAppearance = appearance;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.prefs = PSReadPrefs(); self.assetViews = [NSMutableDictionary dictionary]; self.assetLabels = [NSMutableDictionary dictionary];
    self.tokens = [NSMutableDictionary dictionary]; self.toggles = [NSMutableDictionary dictionary];
    self.thumbScaleSliders = [NSMutableDictionary dictionary]; self.thumbScaleLabels = [NSMutableDictionary dictionary];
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
    [self addNavigationHero];
    UIStackView *general = [self card];
    [self addToggle:@"enabled" title:@"启用动态开关" subtitle:@"默认关闭；开启后应用于允许加载插件的 App 中常见标准 UISwitch" to:general];
    UIStackView *previewThemeRow = [UIStackView new]; previewThemeRow.axis = UILayoutConstraintAxisHorizontal; previewThemeRow.spacing = 12; previewThemeRow.distribution = UIStackViewDistributionFillEqually; previewThemeRow.alignment = UIStackViewAlignmentFill; previewThemeRow.accessibilityIdentifier = @"PengSwitchPreviewThemeRow";
    [self.stack addArrangedSubview:previewThemeRow];
    UIStackView *livePreview = [self cardToParent:previewThemeRow]; livePreview.layoutMargins = UIEdgeInsetsMake(14, 12, 14, 12); livePreview.spacing = 10;
    [livePreview addArrangedSubview:[self label:@"开关预览" size:19 color:UIColor.whiteColor]];
    [livePreview addArrangedSubview:[self label:@"轻点 / 滑动 · 独立体验" size:11 color:UIColor.lightGrayColor]];
    // This non-clipping stage is the visual wrapper, not a second touch control.
    UIView *previewStage = [UIView new]; previewStage.clipsToBounds = NO; [previewStage.heightAnchor constraintEqualToConstant:84].active = YES;
    // At 1.12x, both endpoints of a 180% thumb fit inside 92 x 55 pt.
    // Enable this width reservation only for theme 9; a 320 pt page provides 112 pt.
    self.previewStageMinimumWidthConstraint = [previewStage.widthAnchor constraintGreaterThanOrEqualToConstant:92];
    self.previewSwitch = [[PSPreviewSwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    self.previewSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    // Retain the other fifteen previews' 1.6x baseline. Theme 9 uses 1.12x below;
    // its extra visual track does not extend the underlying UISwitch hit region.
    self.previewSwitch.transform = CGAffineTransformMakeScale(1.6, 1.6);
    [self.previewSwitch setOn:YES animated:NO];
    [previewStage addSubview:self.previewSwitch];
    self.previewCenterXConstraint = [self.previewSwitch.centerXAnchor constraintEqualToAnchor:previewStage.centerXAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.previewSwitch.widthAnchor constraintEqualToConstant:51], [self.previewSwitch.heightAnchor constraintEqualToConstant:31],
        self.previewCenterXConstraint, [self.previewSwitch.centerYAnchor constraintEqualToAnchor:previewStage.centerYAnchor]
    ]];
    [livePreview addArrangedSubview:previewStage];
    self.previewStateLabel = [self label:@"预览状态：开启 ON" size:15 color:PSPurple()]; self.previewStateLabel.textAlignment = NSTextAlignmentCenter;
    [livePreview addArrangedSubview:self.previewStateLabel];
    __weak typeof(self) weakSelf = self;
    self.previewSwitch.previewStateDidChange = ^(BOOL on) {
        PSPrefsController *strongSelf = weakSelf;
        strongSelf.previewStateLabel.text = on ? @"预览状态：开启 ON" : @"预览状态：关闭 OFF";
    };
    [livePreview addArrangedSubview:[self label:@"不改变总开关设置" size:11 color:UIColor.lightGrayColor]];
    UIStackView *themes = [self cardToParent:previewThemeRow]; themes.layoutMargins = UIEdgeInsetsMake(14, 12, 14, 12); themes.spacing = 10;
    [themes addArrangedSubview:[self label:@"内置主题" size:19 color:UIColor.whiteColor]];
    [themes addArrangedSubview:[self label:@"轻点打开悬浮菜单" size:11 color:UIColor.lightGrayColor]];
    self.themeSelectorButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.themeSelectorButton.accessibilityIdentifier = @"PengSwitchThemeSelector"; self.themeSelectorButton.accessibilityLabel = @"选择内置主题"; self.themeSelectorButton.accessibilityHint = [NSString stringWithFormat:@"轻点打开包含 %lu 款主题的悬浮菜单。选择主题不会改变预览状态、启用设置或自定义素材。", (unsigned long)PSThemeNames().count];
    self.themeSelectorButton.layer.cornerRadius = 14; self.themeSelectorButton.layer.borderWidth = 1.5; self.themeSelectorButton.layer.borderColor = PSPurple().CGColor; self.themeSelectorButton.backgroundColor = [PSPurple() colorWithAlphaComponent:.10];
    self.themeSelectorButton.showsMenuAsPrimaryAction = YES;
    UIStackView *themeContent = [UIStackView new]; themeContent.axis = UILayoutConstraintAxisVertical; themeContent.spacing = 6; themeContent.translatesAutoresizingMaskIntoConstraints = NO; themeContent.userInteractionEnabled = NO;
    UIView *themeArtwork = [UIView new]; [themeArtwork.heightAnchor constraintEqualToConstant:64].active = YES;
    // Static artwork, not another UISwitch: native preview geometry/hit area stays unchanged.
    self.themeTrackView = [UIImageView new]; self.themeTrackView.contentMode = UIViewContentModeScaleToFill; self.themeTrackView.translatesAutoresizingMaskIntoConstraints = NO; self.themeTrackView.isAccessibilityElement = NO;
    self.themeThumbView = [UIImageView new]; self.themeThumbView.contentMode = UIViewContentModeScaleAspectFit; self.themeThumbView.translatesAutoresizingMaskIntoConstraints = NO; self.themeThumbView.isAccessibilityElement = NO;
    [themeArtwork addSubview:self.themeTrackView]; [themeArtwork addSubview:self.themeThumbView];
    self.themeTrackWidthConstraint = [self.themeTrackView.widthAnchor constraintEqualToConstant:76.5];
    self.themeThumbTrailingConstraint = [self.themeThumbView.trailingAnchor constraintEqualToAnchor:self.themeTrackView.trailingAnchor constant:-3];
    self.themeWideThumbCenterXConstraint = [self.themeThumbView.centerXAnchor constraintEqualToAnchor:self.themeTrackView.centerXAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.themeTrackView.centerXAnchor constraintEqualToAnchor:themeArtwork.centerXAnchor], [self.themeTrackView.centerYAnchor constraintEqualToAnchor:themeArtwork.centerYAnchor],
        self.themeTrackWidthConstraint, [self.themeTrackView.heightAnchor constraintEqualToConstant:46.5],
        self.themeThumbTrailingConstraint, [self.themeThumbView.centerYAnchor constraintEqualToAnchor:self.themeTrackView.centerYAnchor],
        [self.themeThumbView.widthAnchor constraintEqualToConstant:40.5], [self.themeThumbView.heightAnchor constraintEqualToConstant:40.5]
    ]];
    self.themeNameLabel = [self label:@"" size:14 color:UIColor.whiteColor]; self.themeNameLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; self.themeNameLabel.adjustsFontForContentSizeCategory = YES; self.themeNameLabel.lineBreakMode = NSLineBreakByWordWrapping; self.themeNameLabel.textAlignment = NSTextAlignmentCenter; self.themeNameLabel.accessibilityIdentifier = @"PengSwitchCurrentThemeName"; self.themeNameLabel.isAccessibilityElement = NO; [self.themeNameLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    self.themeIndexLabel = [self label:@"" size:11 color:PSPurple()]; self.themeIndexLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2]; self.themeIndexLabel.adjustsFontForContentSizeCategory = YES; self.themeIndexLabel.textAlignment = NSTextAlignmentCenter; self.themeIndexLabel.accessibilityIdentifier = @"PengSwitchCurrentThemeIndex"; self.themeIndexLabel.isAccessibilityElement = NO;
    [themeContent addArrangedSubview:themeArtwork]; [themeContent addArrangedSubview:self.themeNameLabel]; [themeContent addArrangedSubview:self.themeIndexLabel]; [self.themeSelectorButton addSubview:themeContent];
    [NSLayoutConstraint activateConstraints:@[
        [themeContent.topAnchor constraintEqualToAnchor:self.themeSelectorButton.topAnchor constant:8], [themeContent.bottomAnchor constraintEqualToAnchor:self.themeSelectorButton.bottomAnchor constant:-8],
        [themeContent.leadingAnchor constraintEqualToAnchor:self.themeSelectorButton.leadingAnchor constant:8], [themeContent.trailingAnchor constraintEqualToAnchor:self.themeSelectorButton.trailingAnchor constant:-8]
    ]];
    [themes addArrangedSubview:self.themeSelectorButton];
    [themes addArrangedSubview:[self label:[NSString stringWithFormat:@"%lu 款原创 · 点选 ▾", (unsigned long)PSThemeNames().count] size:11 color:PSPurple()]];
    [self.stack addArrangedSubview:[self label:@"主题与素材实时应用于左侧预览；选择主题不清除自定义素材。缩略图仅显示首帧；系统开启“减弱动态效果”时，预览也会减少动画。" size:11 color:UIColor.lightGrayColor]];
    self.wideTrackHintLabel = [self label:@"第 9 款仅加长视觉，延伸部分不增加点击区域，可能被宿主裁剪。" size:11 color:UIColor.lightGrayColor];
    self.wideTrackHintLabel.hidden = YES; [self.stack addArrangedSubview:self.wideTrackHintLabel];
    UIStackView *motion = [self card]; [motion addArrangedSubview:[self label:@"动态细节" size:19 color:UIColor.whiteColor]];
    [self addToggle:@"continuous" title:@"持续动态" subtitle:@"开启后持续播放动态效果" to:motion];
    [self addToggle:@"rotate" title:@"拇指旋转" subtitle:@"让圆形拇指随光影转动" to:motion];
    self.speedLabel = [self label:@"" size:14 color:UIColor.whiteColor]; [motion addArrangedSubview:self.speedLabel];
    self.speedSlider = [UISlider new]; self.speedSlider.minimumValue = .6; self.speedSlider.maximumValue = 8; self.speedSlider.minimumTrackTintColor = PSPurple();
    [self.speedSlider addTarget:self action:@selector(speedChanged:) forControlEvents:UIControlEventValueChanged];
    [self.speedSlider addTarget:self action:@selector(speedCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [motion addArrangedSubview:self.speedSlider]; [motion addArrangedSubview:[self label:@"0.6 秒 · 更快                       8.0 秒 · 更舒缓" size:11 color:UIColor.lightGrayColor]];
    [self addThumbScaleSliderForState:YES to:motion];
    [self addThumbScaleSliderForState:NO to:motion];
    [motion addArrangedSubview:[self label:@"60% · 更小                       180% · 更大\nON / OFF 独立调整，默认 100%，松手后按 5% 步进保存；拖动时仅实时预览，当前预览状态不变。\n支持内置主题及自定义 PNG / JPEG / GIF。仅调整视觉拇指，不改变轨道、原生开关尺寸或点击区域；放大后可能被宿主视图裁剪。" size:11 color:UIColor.lightGrayColor]];
    UIStackView *assets = [self card]; [assets addArrangedSubview:[self label:@"自定义素材" size:19 color:UIColor.whiteColor]];
    [assets addArrangedSubview:[self label:@"四个位置独立导入 · 图片 / GIF\nGIF 原始字节保留；下方缩略图只显示首帧，上方开关预览使用实际动态素材。" size:12 color:UIColor.lightGrayColor]];
    NSArray *titles = @[@"ON · 拇指",@"OFF · 拇指",@"ON · 轨道",@"OFF · 轨道"];
    // Row 1: ON / OFF thumbs. Row 2: ON / OFF tracks, in equal-width cards.
    for (NSUInteger i = 0; i < PSAssetKeys().count; i += 2) {
        UIStackView *assetRow = [UIStackView new]; assetRow.axis = UILayoutConstraintAxisHorizontal; assetRow.spacing = 10; assetRow.distribution = UIStackViewDistributionFillEqually; assetRow.alignment = UIStackViewAlignmentFill; assetRow.accessibilityIdentifier = i == 0 ? @"PengSwitchThumbMaterialsRow" : @"PengSwitchTrackMaterialsRow";
        [assets addArrangedSubview:assetRow];
        for (NSUInteger j = i; j < MIN(i + 2, PSAssetKeys().count); j++) [self addAsset:PSAssetKeys()[j] title:titles[j] to:assetRow];
    }
    UIButton *clear = [self actionButton:@"清除全部自定义素材" action:@selector(clearAllTapped:)]; [clear setTitleColor:[UIColor colorWithRed:1 green:.48 blue:.63 alpha:1] forState:UIControlStateNormal]; [assets addArrangedSubview:clear];
    [self.stack addArrangedSubview:[self label:@"作用范围：允许加载本插件的 App 中常见标准 UISwitch（包括设置中的标准开关），实际覆盖取决于越狱环境及注入配置。\n不保证覆盖 App 自绘开关、非标准控件或控制中心。\n未导入素材或素材无效时，自动回退到所选内置主题。\n通过系统照片选择器按需访问，不读取整个照片库。\n需要兼容的越狱与插件注入环境；不代表所有机型、iOS 版本均已实测或存在可用越狱。" size:12 color:UIColor.lightGrayColor]];
    // Branding belongs at the scroll-content bottom, never over the controls.
    UIStackView *footer = [UIStackView new]; footer.axis = UILayoutConstraintAxisVertical; footer.spacing = 8; footer.alignment = UIStackViewAlignmentFill;
    footer.accessibilityIdentifier = @"PSInformationFooter";
    footer.layoutMargins = UIEdgeInsetsMake(16, 0, 8, 0); footer.layoutMarginsRelativeArrangement = YES;
    NSBundle *preferencesBundle = [NSBundle bundleForClass:self.class];
    id versionValue = [preferencesBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *version = [versionValue isKindOfClass:NSString.class] && [versionValue length] ? versionValue : @"—";
    UILabel *footerTitle = [self label:@"鹏的动态开关" size:23 color:UIColor.whiteColor];
    UILabel *footerAuthor = [self label:@"作者 鹏gg  ·  原创动态主题" size:12 color:PSPurple()];
    UILabel *footerVersion = [self label:[NSString stringWithFormat:@"版本 %@", version] size:12 color:UIColor.lightGrayColor];
    UILabel *footerMotto = [self label:@"让每一次切换，都有自己的光。" size:12 color:UIColor.lightGrayColor];
    UILabel *footerOriginal = [self label:@"PENG SWITCH  /  ORIGINAL" size:11 color:PSPurple()];
    footerTitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    for (UILabel *label in @[footerTitle, footerAuthor, footerVersion, footerMotto, footerOriginal]) {
        label.textAlignment = NSTextAlignmentCenter; label.adjustsFontForContentSizeCategory = YES;
        if (label != footerTitle) label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        [footer addArrangedSubview:label];
    }
    [self.stack addArrangedSubview:footer];
    [self refresh];
}
- (void)addNavigationHero {
    PSHeaderBackdrop *hero = [[PSHeaderBackdrop alloc] initWithFrame:CGRectZero]; hero.accessibilityIdentifier = @"PengSwitchNavigationHero";
    UIStackView *content = [UIStackView new]; content.axis = UILayoutConstraintAxisVertical; content.spacing = 20; content.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:18], [content.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-18],
        [content.topAnchor constraintEqualToAnchor:hero.topAnchor constant:22], [content.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-24]
    ]];
    UIStackView *identity = [UIStackView new]; identity.axis = UILayoutConstraintAxisHorizontal; identity.spacing = 9; identity.alignment = UIStackViewAlignmentCenter;
    UIImageView *emblem = [[UIImageView alloc] initWithImage:PSNavigationEmblem()]; emblem.contentMode = UIViewContentModeScaleAspectFit; emblem.isAccessibilityElement = NO;
    [emblem.widthAnchor constraintEqualToConstant:22].active = YES; [emblem.heightAnchor constraintEqualToConstant:22].active = YES;
    UILabel *section = [self label:@"光影控制台" size:17 color:UIColor.whiteColor]; section.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; section.adjustsFontForContentSizeCategory = YES;
    UILabel *edition = [self label:@"PENG / MOTION" size:10 color:PSPurple()]; edition.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2]; edition.adjustsFontForContentSizeCategory = YES; edition.textAlignment = NSTextAlignmentRight;
    [identity addArrangedSubview:emblem]; [identity addArrangedSubview:section]; [identity addArrangedSubview:[UIView new]]; [identity addArrangedSubview:edition];
    [content addArrangedSubview:identity];
    UILabel *kicker = [self label:@"为每一次切换，添一点不同。" size:11 color:PSPurple()]; kicker.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; kicker.adjustsFontForContentSizeCategory = YES;
    [content addArrangedSubview:kicker];
    UILabel *headline = [self label:@"轻触之间，\n动感随心流转。" size:29 color:UIColor.whiteColor];
    headline.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleLargeTitle] scaledFontForFont:[UIFont systemFontOfSize:29 weight:UIFontWeightBold]]; headline.adjustsFontForContentSizeCategory = YES;
    [content addArrangedSubview:headline];
    UILabel *detail = [self label:@"拇指独立旋转 · 轨道随心变化\n内置主题与自定义素材，自由搭配。" size:12 color:UIColor.lightGrayColor]; detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; detail.adjustsFontForContentSizeCategory = YES;
    [content addArrangedSubview:detail];
    [self.stack addArrangedSubview:hero];
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size color:(UIColor *)color {
    UILabel *label = [UILabel new]; label.text = text; label.numberOfLines = 0; label.font = [UIFont systemFontOfSize:size weight:size >= 19 ? UIFontWeightSemibold : UIFontWeightRegular]; label.textColor = color; return label;
}
- (UIStackView *)card { return [self cardToParent:self.stack]; }
- (UIStackView *)cardToParent:(UIStackView *)parent {
    UIStackView *card = [UIStackView new]; card.axis = UILayoutConstraintAxisVertical; card.spacing = 12; card.backgroundColor = PSCardColor(); card.layer.cornerRadius = 22; card.layer.borderWidth = .7; card.layer.borderColor = [PSPurple() colorWithAlphaComponent:.19].CGColor;
    card.layoutMargins = UIEdgeInsetsMake(18, 16, 18, 16); card.layoutMarginsRelativeArrangement = YES; [parent addArrangedSubview:card]; return card;
}
- (UIButton *)actionButton:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; [button setTitle:title forState:UIControlStateNormal]; button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; button.tintColor = PSPurple(); button.backgroundColor = [PSPurple() colorWithAlphaComponent:.10]; button.layer.cornerRadius = 10; [button.heightAnchor constraintGreaterThanOrEqualToConstant:40].active = YES; [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return button;
}
- (UIImage *)themeMenuThumbnail:(NSString *)theme {
    if (PSUsesWideTrack(theme)) return PSWideThemeThumbnail(theme, YES, self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    // Bounded original-color artwork, composed at menu-thumbnail size.
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat]; format.scale = 2; format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(41, 25) format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [PSThemeImage(theme, YES, NO) drawInRect:CGRectMake(0, 0, 41, 25)];
        [PSThemeImage(theme, YES, YES) drawInRect:CGRectMake(17.7, 1.6, 21.7, 21.7)];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
- (UIMenu *)themeSelectionMenu {
    NSString *selected = PSSelectedTheme(self.prefs);
    NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSString *theme in PSThemeNames()) {
        UIAction *action = [UIAction actionWithTitle:PSThemeDisplayName(theme) image:[self themeMenuThumbnail:theme] identifier:theme handler:^(UIAction *selectedAction) {
            PSPrefsController *strongSelf = weakSelf; if (!strongSelf) return;
            [strongSelf applyThemeSelection:theme];
        }];
        action.state = [theme isEqualToString:selected] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    // Native anchored menu: selection and outside-tap cancellation dismiss it.
    return [UIMenu menuWithTitle:[NSString stringWithFormat:@"选择内置主题 · %lu 款", (unsigned long)PSThemeNames().count] children:actions];
}
- (void)applyThemeSelection:(NSString *)theme {
    if (![PSThemeNames() containsObject:theme]) return;
    [self saveValue:theme key:@"theme"]; [self refresh];
    // Refresh rebuilds selected action states, retaining native preview.on and master.
}
- (void)addThumbScaleSliderForState:(BOOL)on to:(UIStackView *)parent {
    NSString *key = on ? @"thumbScaleOn" : @"thumbScaleOff";
    NSString *state = on ? @"ON" : @"OFF";
    UILabel *label = [self label:@"" size:14 color:UIColor.whiteColor]; self.thumbScaleLabels[key] = label; [parent addArrangedSubview:label];
    UISlider *slider = [UISlider new]; slider.minimumValue = 60; slider.maximumValue = 180; slider.value = 100; slider.continuous = YES; slider.minimumTrackTintColor = PSPurple();
    slider.accessibilityIdentifier = key; slider.accessibilityLabel = [NSString stringWithFormat:@"%@ 拇指大小", state]; slider.accessibilityHint = @"60% 至 180%，结束调整时按 5% 步进保存。仅改变此状态的视觉拇指大小，不切换预览状态。";
    [slider addTarget:self action:@selector(thumbSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(thumbSizeCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    self.thumbScaleSliders[key] = slider; [parent addArrangedSubview:slider];
    UIButton *reset = [self actionButton:[NSString stringWithFormat:@"恢复 %@ 拇指至 100%%", state] action:@selector(resetThumbSize:)]; reset.accessibilityIdentifier = key; reset.accessibilityHint = [NSString stringWithFormat:@"仅将 %@ 拇指大小恢复为 100%% 并保存，另一状态保持不变。", state]; [parent addArrangedSubview:reset];
}
- (void)addToggle:(NSString *)key title:(NSString *)title subtitle:(NSString *)subtitle to:(UIStackView *)parent {
    UIStackView *row = [UIStackView new]; row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 10; row.alignment = UIStackViewAlignmentCenter;
    UIStackView *text = [UIStackView new]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 4; [text addArrangedSubview:[self label:title size:16 color:UIColor.whiteColor]]; [text addArrangedSubview:[self label:subtitle size:11 color:UIColor.lightGrayColor]];
    UISwitch *toggle = [UISwitch new]; toggle.onTintColor = PSPurple(); toggle.accessibilityIdentifier = key; toggle.accessibilityLabel = title; [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal]; [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged]; self.toggles[key] = toggle;
    [row addArrangedSubview:text]; [row addArrangedSubview:toggle]; [parent addArrangedSubview:row];
}
- (void)addAsset:(NSString *)key title:(NSString *)title to:(UIStackView *)parent {
    UIStackView *block = [UIStackView new]; block.axis = UILayoutConstraintAxisVertical; block.spacing = 8; block.layoutMargins = UIEdgeInsetsMake(12, 8, 12, 8); block.layoutMarginsRelativeArrangement = YES; block.backgroundColor = [UIColor colorWithWhite:0 alpha:.16]; block.layer.cornerRadius = 14; block.accessibilityIdentifier = [@"PengSwitchMaterial_" stringByAppendingString:key];
    // The full-width thumbnail and centered multiline text avoid narrow row overlap.
    UIImageView *preview = [UIImageView new]; preview.contentMode = UIViewContentModeScaleAspectFit; preview.backgroundColor = [UIColor colorWithWhite:0 alpha:.2]; preview.layer.cornerRadius = 12; preview.clipsToBounds = YES; preview.accessibilityLabel = [title stringByAppendingString:@" 首帧预览"]; [preview.heightAnchor constraintEqualToConstant:66].active = YES; self.assetViews[key] = preview;
    UILabel *name = [self label:title size:15 color:UIColor.whiteColor]; name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; name.adjustsFontForContentSizeCategory = YES; name.textAlignment = NSTextAlignmentCenter; name.lineBreakMode = NSLineBreakByWordWrapping; [name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    UILabel *status = [self label:@"内置主题" size:11 color:UIColor.lightGrayColor]; status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2]; status.adjustsFontForContentSizeCategory = YES; status.textAlignment = NSTextAlignmentCenter; status.lineBreakMode = NSLineBreakByWordWrapping; [status setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical]; self.assetLabels[key] = status;
    [block addArrangedSubview:preview]; [block addArrangedSubview:name]; [block addArrangedSubview:status];
    UIStackView *buttons = [UIStackView new]; buttons.axis = UILayoutConstraintAxisVertical; buttons.spacing = 8;
    UIButton *import = [self actionButton:@"导入图片 / GIF" action:@selector(importTapped:)]; import.accessibilityIdentifier = key; import.accessibilityLabel = [title stringByAppendingString:@" 导入图片或 GIF"];
    UIButton *clear = [self actionButton:@"单独清除" action:@selector(clearTapped:)]; clear.accessibilityIdentifier = key; clear.accessibilityLabel = [title stringByAppendingString:@" 单独清除"];
    for (UIButton *button in @[import, clear]) { button.titleLabel.numberOfLines = 0; button.titleLabel.lineBreakMode = NSLineBreakByWordWrapping; button.titleLabel.textAlignment = NSTextAlignmentCenter; button.contentEdgeInsets = UIEdgeInsetsMake(8, 4, 8, 4); [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES; }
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
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updatePreviewLayout];
}
- (void)updatePreviewLayout {
    if (!self.previewSwitch) return;
    NSString *theme = PSSelectedTheme(self.previewSwitch.previewPreferences ?: self.prefs ?: @{});
    BOOL wide = PSUsesWideTrack(theme);
    BOOL rtl = self.previewSwitch.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat scale = wide ? 1.12 : 1.6;
    CGAffineTransform transform = CGAffineTransformMakeScale(scale, scale);
    if (!CGAffineTransformEqualToTransform(self.previewSwitch.transform, transform)) self.previewSwitch.transform = transform;
    // Renderer aligns to native trailing: -13 pt in LTR, +13 pt in RTL.
    // Offset the native center by +7.28 / -7.28 pt to center the long visual
    // in its wrapper. The 51 x 31 constraints and UIKit touch handling stay native.
    CGSize track = PSTrackSizeForTheme(theme);
    CGFloat offset = wide ? (track.width - 51.0) * scale / 2.0 * (rtl ? -1 : 1) : 0;
    if (self.previewCenterXConstraint.constant != offset) self.previewCenterXConstraint.constant = offset;
    if (self.previewStageMinimumWidthConstraint.active != wide) self.previewStageMinimumWidthConstraint.active = wide;
    CGFloat trackWidth = track.width * 1.5;
    if (self.themeTrackWidthConstraint.constant != trackWidth) self.themeTrackWidthConstraint.constant = trackWidth;
    // Keep the original trailing constraint for the other fifteen catalogue cards.
    // Theme 9 uses the same explicit two-end centers as its menu thumbnail.
    if (wide) {
        if (self.themeThumbTrailingConstraint.active) self.themeThumbTrailingConstraint.active = NO;
        CGFloat thumbOffset = (PSPrefsThumbCenter(theme, YES, rtl).x - track.width / 2.0) * 1.5;
        if (self.themeWideThumbCenterXConstraint.constant != thumbOffset) self.themeWideThumbCenterXConstraint.constant = thumbOffset;
        if (!self.themeWideThumbCenterXConstraint.active) self.themeWideThumbCenterXConstraint.active = YES;
    } else {
        if (self.themeWideThumbCenterXConstraint.active) self.themeWideThumbCenterXConstraint.active = NO;
        if (!self.themeThumbTrailingConstraint.active) self.themeThumbTrailingConstraint.active = YES;
    }
    if (self.wideTrackHintLabel.hidden != !wide) self.wideTrackHintLabel.hidden = !wide;
}
- (void)refreshPreview {
    // Scrubbing stays in this shared snapshot; only committed values reach disk.
    NSMutableDictionary *preview = [self.prefs mutableCopy];
    if (self.speedSlider) preview[@"speed"] = @(self.speedSlider.value);
    // Snapshot both values even when the preview currently shows the other state.
    for (NSString *key in self.thumbScaleSliders) {
        UISlider *slider = self.thumbScaleSliders[key];
        preview[key] = @(PSThumbScaleForState(@{key:@(slider.value / 100.0)}, [key isEqualToString:@"thumbScaleOn"]));
    }
    self.previewSwitch.previewPreferences = preview;
    [self updatePreviewLayout];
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
    self.themeSelectorButton.menu = [self themeSelectionMenu];
    for (NSString *key in self.thumbScaleSliders) self.thumbScaleSliders[key].value = PSThumbScaleForState(self.prefs, [key isEqualToString:@"thumbScaleOn"]) * 100.0;
    [self updateThumbScaleDisplay];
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
- (void)toggleChanged:(UISwitch *)sender { [self saveValue:@(sender.isOn) key:sender.accessibilityIdentifier]; [self refreshPreview]; }
- (void)speedChanged:(UISlider *)sender { self.speedLabel.text = [NSString stringWithFormat:@"动态周期   %.1f 秒", sender.value]; sender.accessibilityLabel = @"动态周期（秒）"; sender.accessibilityValue = [NSString stringWithFormat:@"%.1f",sender.value]; [self refreshPreview]; }
- (void)speedCommitted:(UISlider *)sender { [self saveValue:@(roundf(sender.value * 10) / 10) key:@"speed"]; [self refreshPreview]; }
- (void)updateThumbScaleDisplay {
    for (NSString *key in self.thumbScaleSliders) {
        UISlider *slider = self.thumbScaleSliders[key];
        NSString *percent = [NSString stringWithFormat:@"%.1f", slider.value];
        if ([percent hasSuffix:@".0"]) percent = [percent substringToIndex:percent.length - 2];
        NSString *value = [percent stringByAppendingString:@"%"];
        self.thumbScaleLabels[key].text = [NSString stringWithFormat:@"%@ · 拇指大小   %@", [key isEqualToString:@"thumbScaleOn"] ? @"ON" : @"OFF", value];
        slider.accessibilityValue = value;
    }
}
- (void)thumbSizeChanged:(UISlider *)sender {
    NSString *key = sender.accessibilityIdentifier;
    if (!key || self.thumbScaleSliders[key] != sender) return;
    sender.value = PSThumbScaleForState(@{key:@(sender.value / 100.0)}, [key isEqualToString:@"thumbScaleOn"]) * 100.0;
    [self updateThumbScaleDisplay];
    // Touch scrubbing is preview-only. VoiceOver and explicit non-tracking
    // ValueChanged events have no touch-up event, so commit those immediately.
    if (!sender.isTracking) { [self thumbSizeCommitted:sender]; return; }
    [self refreshPreview];
}
- (void)thumbSizeCommitted:(UISlider *)sender {
    NSString *key = sender.accessibilityIdentifier;
    if (!key || self.thumbScaleSliders[key] != sender) return;
    CGFloat scale = PSThumbScaleForState(@{key:@(sender.value / 100.0)}, [key isEqualToString:@"thumbScaleOn"]);
    CGFloat percent = round(scale * 20.0) * 5.0;
    sender.value = percent; [self updateThumbScaleDisplay];
    // Merge and notify only this state key; leave legacy thumbScale untouched.
    [self saveValue:@(percent / 100.0) key:key];
    [self refreshPreview];
}
- (void)resetThumbSize:(UIButton *)sender {
    NSString *key = sender.accessibilityIdentifier; if (!key) return;
    UISlider *slider = self.thumbScaleSliders[key]; if (!slider) return;
    slider.value = 100; [self updateThumbScaleDisplay];
    [self saveValue:@1.0 key:key];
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
