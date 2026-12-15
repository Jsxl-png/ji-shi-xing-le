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
#import "PSPreviewFit.h"

static NSString * const PSPrefsPath = @"/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist";
static NSString * const PSAssetsPath = @"/var/mobile/Library/Application Support/PengSwitch";
// Homepage candidate palette. Renderer artwork and preferences storage remain untouched.
static UIColor *PSUIRGB(NSUInteger rgb) { return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1]; }
static UIColor *PSPurple(void) { return PSUIRGB(0x6965D9); }
static UIColor *PSCardColor(void) { return PSUIRGB(0xFEFEFE); }
static UIColor *PSPageColor(void) { return PSUIRGB(0xEDF1F8); }
static UIColor *PSSurfaceColor(void) { return PSUIRGB(0xF4F5FB); }
static UIColor *PSInkColor(void) { return PSUIRGB(0x20283D); }
static UIColor *PSMutedColor(void) { return PSUIRGB(0x747F94); }
static UIColor *PSLineColor(void) { return PSUIRGB(0xE5E9F2); }
// Flat pearl-white brand card; identity and the real master share one surface.
@interface PSHeaderBackdrop : UIView
@end
@implementation PSHeaderBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = PSCardColor();
        self.layer.cornerRadius = 22;
        self.layer.borderWidth = .7;
        self.layer.borderColor = PSLineColor().CGColor;
        self.clipsToBounds = YES;
    }
    return self;
}
@end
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
// Mirror only the built-in track. Pre-flip its text in the raster so it
// remains readable after the track is mirrored, just as in the live renderer.
static UIImage *PSCatalogueTrack(NSString *theme, BOOL on, BOOL rtl) {
    if (!rtl || !PSIsReferenceTheme(theme)) return PSThemeImage(theme, on, NO);
    UIImage *image = PSRefRaster(theme, on, NO, -1, YES);
    return image.CGImage ? [UIImage imageWithCGImage:image.CGImage scale:image.scale orientation:UIImageOrientationUpMirrored] : image;
}
static UIImage *PSWideThemeThumbnail(NSString *theme, BOOL on, BOOL rtl) {
    CGSize canvas = CGSizeMake(41, 25), track = PSTrackSizeForTheme(theme);
    CGFloat scale = MIN(canvas.width / track.width, canvas.height / track.height);
    CGRect trackRect = CGRectMake((canvas.width - track.width * scale) / 2.0, (canvas.height - track.height * scale) / 2.0, track.width * scale, track.height * scale);
    CGPoint center = PSPrefsThumbCenter(theme, on, rtl);
    CGFloat side = (PSIsReferenceTheme(theme) ? PSRefDiameter(theme) : 27.0) * scale;
    CGRect thumbRect = CGRectMake(CGRectGetMinX(trackRect) + center.x * scale - side / 2.0, CGRectGetMinY(trackRect) + center.y * scale - side / 2.0, side, side);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat]; format.scale = 2; format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context;
        [PSCatalogueTrack(theme, on, rtl) drawInRect:trackRect];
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
// Private staging is UUID.import, never HEIC/JPEG bytes disguised as a PNG asset.
static BOOL PSImportName(id value) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSString *name = value;
    return [name.lastPathComponent isEqualToString:name] && [name.pathExtension isEqualToString:@"import"] && [[NSUUID alloc] initWithUUIDString:name.stringByDeletingPathExtension] != nil;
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
static void PSNotifyCommit(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"PengSwitchCoreCommit" object:nil];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), PSPreferencesNotification, NULL, NULL, true);
}
static BOOL PSWritePrefs(NSDictionary *prefs) {
    struct stat st;
    if (lstat(PSPrefsPath.fileSystemRepresentation, &st) == 0 && (!S_ISREG(st.st_mode) || S_ISLNK(st.st_mode))) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data || ![data writeToFile:PSPrefsPath options:NSDataWritingAtomic error:NULL]) return NO;
    PSNotifyCommit();
    return YES;
}
static int PSOpenAssets(void) {
    return PSAssetDirectory() ? open(PSAssetsPath.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) : -1;
}
static NSData *PSAssetData(NSString *path) {
    NSString *name = path.lastPathComponent;
    if (!PSSafeName(name) && !PSImportName(name)) return nil;
    int dir = PSOpenAssets(); if (dir < 0) return nil;
    int fd = openat(dir, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    close(dir); if (fd < 0) return nil;
    NSData *data = PSReadBoundedAssetFD(fd);
    close(fd); return data;
}
static void PSDeleteAsset(id name) {
    if (!PSSafeName(name) && !PSImportName(name)) return;
    int dir = PSOpenAssets(); if (dir < 0) return;
    struct stat st;
    if (!fstatat(dir, [name fileSystemRepresentation], &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode)) unlinkat(dir, [name fileSystemRepresentation], 0);
    close(dir);
}
static BOOL PSFinalizeAsset(NSString *old, NSString *name) {
    if (!PSImportName(old) || !PSSafeName(name)) return NO;
    int dir = PSOpenAssets(); if (dir < 0) return NO;
    int fd = openat(dir, old.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    struct stat before, linked;
    BOOL ok = fd >= 0 && !fstat(fd, &before) && S_ISREG(before.st_mode);
    // linkat never overwrites. Verify the published inode, not just a raced path.
    if (ok) ok = linkat(dir, old.fileSystemRepresentation, dir, name.fileSystemRepresentation, 0) == 0;
    BOOL published = ok;
    if (ok) ok = !fstatat(dir, name.fileSystemRepresentation, &linked, AT_SYMLINK_NOFOLLOW) && S_ISREG(linked.st_mode) && linked.st_dev == before.st_dev && linked.st_ino == before.st_ino && linked.st_size == before.st_size;
    if (ok) ok = unlinkat(dir, old.fileSystemRepresentation, 0) == 0 && fsync(dir) == 0;
    if (!ok && published) unlinkat(dir, name.fileSystemRepresentation, 0);
    if (fd >= 0) close(fd); close(dir); return ok;
}
// Copy at most 35MiB while the provider URL is alive; classify immutable bytes later.
static NSString *PSCopyRepresentation(NSURL *url, NSString **reason) {
    if (!url.isFileURL || !PSAssetDirectory()) { *reason = @"素材目录不可用，请检查目录权限。"; return nil; }
    int input = open(url.path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    struct stat st, after;
    if (input < 0) { *reason = @"无法读取所选 PNG / JPEG / HEIC / GIF。"; return nil; }
    if (fstat(input, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > (off_t)PSAssetGIFMaxBytes) {
        close(input); *reason = @"请选择有效素材：GIF 每个最多 35 MiB；PNG / JPEG / HEIC 输入最多 16 MiB。"; return nil;
    }
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"import"];
    int directory = PSOpenAssets();
    int output = directory < 0 ? -1 : openat(directory, name.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (output < 0) { if (directory >= 0) close(directory); close(input); *reason = @"无法创建素材文件。"; return nil; }
    BOOL ok = YES; NSUInteger total = 0; char buffer[32768];
    while (total < (NSUInteger)st.st_size) {
        size_t remaining = (NSUInteger)st.st_size - total;
        ssize_t count = read(input, buffer, MIN(sizeof(buffer), remaining));
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { ok = NO; break; }
        total += (NSUInteger)count;
        if (total > PSAssetGIFMaxBytes) { ok = NO; break; }
        ssize_t offset = 0;
        while (offset < count) {
            ssize_t n = write(output, buffer + offset, (size_t)(count - offset));
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) { ok = NO; break; } offset += n;
        }
        if (!ok) break;
    }
    char extra; ssize_t tail;
    do { tail = read(input, &extra, 1); } while (tail < 0 && errno == EINTR);
    if (tail != 0 || total != (NSUInteger)st.st_size || fstat(input, &after) || !PSAssetFileUnchanged(&st, &after) || fsync(output)) ok = NO;
    close(input); if (close(output)) ok = NO;
    if (!ok) unlinkat(directory, name.fileSystemRepresentation, 0);
    close(directory);
    if (!ok) { *reason = @"复制失败或素材在读取时改变；原有素材已保留。GIF 上限 35 MiB，静态输入 16 MiB。"; return nil; }
    return name;
}
// Preflight ALL metadata first, then validate every <=160px frame against 12MiB.
static BOOL PSInspectImage(CGImageSourceRef source, NSUInteger length, NSString **reason, size_t *decodedBytes) {
    if (!PSAssetMetadataOK(source, length, NO)) { *reason = @"素材格式、字节或元数据预算不合格；GIF 最多 35 MiB / 120 帧，PNG / JPEG 最多 16 MiB，边长 4096、单帧 1600 万 / 总计 9600 万像素。"; return NO; }
    for (size_t i = 0; i < CGImageSourceGetCount(source); i++) {
        CGImageRef test = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@160, (id)kCGImageSourceShouldCacheImmediately:@YES});
        BOOL valid = PSAssetAccumulateDecoded(test, 160, decodedBytes);
        if (test) CGImageRelease(test);
        if (!valid) { *reason = @"素材损坏或缩略解码超出 12 MiB 安全预算；原有素材已保留。"; return NO; }
    }
    return YES;
}
// Write the validated snapshot, not a possibly changed staging path. Failed writes vanish.
static NSString *PSWriteImportData(NSData *data, NSString **reason) {
    if (!data.length || data.length > PSAssetGIFMaxBytes) { *reason = @"规范化输出超过字节预算。"; return nil; }
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"import"];
    int dir = PSOpenAssets();
    int fd = dir < 0 ? -1 : openat(dir, name.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) { if (dir >= 0) close(dir); *reason = @"无法保存规范化素材；原有素材已保留。"; return nil; }
    size_t offset = 0; BOOL ok = YES;
    while (offset < data.length) {
        ssize_t n = write(fd, (const uint8_t *)data.bytes + offset, data.length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { ok = NO; break; } offset += (size_t)n;
    }
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size != (off_t)data.length || fchmod(fd, 0644) || fsync(fd)) ok = NO;
    if (close(fd)) ok = NO;
    if (!ok) unlinkat(dir, name.fileSystemRepresentation, 0);
    close(dir);
    if (!ok) { *reason = @"保存素材失败；原有素材已保留。"; return nil; }
    return name;
}
// Runs only on the serial import queue. HEIC/HEIF is truly encoded to PNG, never renamed.
// Original metadata must pass first; a transformed <=192px thumbnail preserves alpha
// and bakes orientation into pixels. Both this intermediate and output validation are
// charged to the SAME 12MiB budget. No full-resolution UIImage/CGImage decode is used.
static NSString *PSNormalizeRepresentation(NSString *staged, NSString **reason) {
    NSData *encoded = PSAssetData([PSAssetsPath stringByAppendingPathComponent:staged]);
    CGImageSourceRef source = encoded ? CGImageSourceCreateWithData((__bridge CFDataRef)encoded, (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) { *reason = @"无法读取完整素材或图片已损坏；请选择 PNG / JPEG / HEIC / GIF。"; return nil; }
    CFStringRef type = CGImageSourceGetType(source);
    NSUInteger limit = PSAssetByteLimit(type, YES);
    if (!limit || encoded.length > limit) {
        *reason = limit ? @"按实际格式判定超限：GIF 每个最多 35 MiB，PNG / JPEG / HEIC 输入最多 16 MiB。" : @"仅支持实际内容为 PNG / JPEG / HEIC（HEIF）/ GIF 的素材。";
        CFRelease(source); return nil;
    }
    if (!PSAssetMetadataOK(source, encoded.length, YES)) {
        *reason = @"素材损坏或超过安全预算：原图边长最多 4096、单帧 1600 万 / 总计 9600 万像素、最多 120 帧；HEIC / HEIF 仅支持单张，大照片不会绕过检查。";
        CFRelease(source); return nil;
    }
    BOOL heif = PSAssetIsHEIF(type);
    NSString *ext = CFEqual(type, CFSTR("com.compuserve.gif")) ? @"gif" : (CFEqual(type, CFSTR("public.jpeg")) ? @"jpg" : @"png");
    size_t decodedBytes = 0; BOOL valid = YES;
    if (heif) {
        CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@192, (id)kCGImageSourceShouldCacheImmediately:@YES});
        valid = PSAssetAccumulateDecoded(image, 192, &decodedBytes);
        NSMutableData *png = [NSMutableData data];
        CGImageDestinationRef destination = valid ? CGImageDestinationCreateWithData((__bridge CFMutableDataRef)png, CFSTR("public.png"), 1, NULL) : NULL;
        if (destination) {
            CGImageDestinationAddImage(destination, image, (__bridge CFDictionaryRef)@{(id)kCGImagePropertyOrientation:@1});
            valid = CGImageDestinationFinalize(destination);
            CFRelease(destination);
        } else valid = NO;
        if (image) CGImageRelease(image);
        CFRelease(source); source = NULL;
        if (valid && png.length && png.length <= PSAssetStaticMaxBytes) {
            encoded = [png copy];
            source = CGImageSourceCreateWithData((__bridge CFDataRef)encoded, (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO});
            CFStringRef outputType = source ? CGImageSourceGetType(source) : NULL;
            valid = outputType && CFEqual(outputType, CFSTR("public.png")) && CGImageSourceGetCount(source) == 1;
        } else valid = NO;
        if (!valid) *reason = @"HEIC / HEIF 转 PNG 失败、输出损坏或超过 12 MiB 解码 / 16 MiB 字节预算；原有素材已保留。";
    }
    if (valid) valid = PSInspectImage(source, encoded.length, reason, &decodedBytes);
    if (source) CFRelease(source);
    if (!valid) return nil;
    // GIF, PNG and JPEG retain their validated original bytes; only HEIC is encoded.
    NSString *snapshot = PSWriteImportData(encoded, reason);
    if (!snapshot) return nil;
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:ext];
    if (!PSFinalizeAsset(snapshot, name)) { PSDeleteAsset(snapshot); *reason = @"原子保存素材失败；原有素材已保留。"; return nil; }
    return name;
}
// Material thumbnails decode only the first frame (<= 192 px); GIF bytes stay untouched on disk.
static UIImage *PSThumbnail(NSString *path) {
    if (!path) return nil;
    NSData *encoded = PSAssetData(path);
    CGImageSourceRef source = encoded ? CGImageSourceCreateWithData((__bridge CFDataRef)encoded, (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) return nil;
    if (!PSAssetMetadataOK(source, encoded.length, NO)) { CFRelease(source); return nil; }
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@192, (id)kCGImageSourceShouldCacheImmediately:@YES});
    size_t decodedBytes = 0;
    UIImage *result = PSAssetAccumulateDecoded(image, 192, &decodedBytes) ? [UIImage imageWithCGImage:image] : nil;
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
@protocol PSCoreReport <NSObject>
+ (NSString *)runtimeBuild;
+ (NSDictionary *)appliedToSwitch:(UISwitch *)control;
@end
@interface PSPrefsController : PSViewController <PHPickerViewControllerDelegate>
@property(nonatomic,strong) UILabel *runtimeStatus;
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
@property(nonatomic,assign) BOOL catalogueRTL;
@property(nonatomic,strong) NSLayoutConstraint *themeThumbSideConstraint;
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
@property(nonatomic,strong) UIView *previewStage;
@property(nonatomic,strong) NSLayoutConstraint *previewCenterXConstraint;
@property(nonatomic,strong) NSLayoutConstraint *previewStageHeightConstraint;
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
- (void)updateCoreStatus:(NSNotification *)note {
    Class<PSCoreReport> core = (Class<PSCoreReport>)NSClassFromString(@"PengSwitchCoreStatus");
    if (![core respondsToSelector:@selector(runtimeBuild)] || ![core respondsToSelector:@selector(appliedToSwitch:)]) {
        self.runtimeStatus.text = NSClassFromString(@"PSRuntimeRenderer") ? @"设置进程仍在使用旧组件" : @"设置进程未加载开关组件";
        return;
    }
    NSDictionary *report = [core appliedToSwitch:self.toggles[@"enabled"]];
    NSString *current = report[@"theme"];
    NSString *status = !PSBool(self.prefs,@"enabled",NO) ? @"未启用" : @"等待应用";
    if (current) {
        NSString *label = PSThemeDisplayName(current);
        status = [report[@"custom"] boolValue] ? [label stringByAppendingString:@" · 含自定义素材"] : label;
    }
    self.runtimeStatus.text = [NSString stringWithFormat:@"设置进程组件 %@ · 总开关：%@", [core runtimeBuild], status];
}
// PSViewController supports both init and the legacy initForContentSize: loader path.
// No UI work belongs in either initializer; install our own UIView in loadView.
- (void)loadView {
    UIView *rootView = [[UIView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    rootView.backgroundColor = PSPageColor();
    self.view = rootView;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @""; // The hero contains the master switch; version remains below.
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new]; [appearance configureWithOpaqueBackground];
    appearance.backgroundImage = nil; appearance.backgroundColor = PSPageColor(); appearance.shadowColor = UIColor.clearColor;
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName:PSInkColor()};
    appearance.backButtonAppearance.normal.titleTextAttributes = @{NSForegroundColorAttributeName:PSPurple()};
    self.navigationItem.standardAppearance = appearance; self.navigationItem.scrollEdgeAppearance = appearance; self.navigationItem.compactAppearance = appearance;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.prefs = PSReadPrefs(); self.assetViews = [NSMutableDictionary dictionary]; self.assetLabels = [NSMutableDictionary dictionary];
    self.tokens = [NSMutableDictionary dictionary]; self.toggles = [NSMutableDictionary dictionary];
    self.thumbScaleSliders = [NSMutableDictionary dictionary]; self.thumbScaleLabels = [NSMutableDictionary dictionary];
    self.importQueue = dispatch_queue_create("com.penggg.dynamicswitch.import", DISPATCH_QUEUE_SERIAL);
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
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
    UIStackView *previewThemeRow = [self card]; previewThemeRow.axis = UILayoutConstraintAxisVertical; previewThemeRow.spacing = 18; previewThemeRow.accessibilityIdentifier = @"PengSwitchPreviewThemeRow";
    UIStackView *livePreview = [UIStackView new]; livePreview.axis = UILayoutConstraintAxisVertical; livePreview.spacing = 10; [previewThemeRow addArrangedSubview:livePreview];
    [livePreview addArrangedSubview:[self label:@"开关预览" size:19 color:UIColor.whiteColor]];
    [livePreview addArrangedSubview:[self label:@"轻点 / 滑动 · 独立体验" size:11 color:UIColor.lightGrayColor]];
    // This non-clipping stage is the visual wrapper, not a second touch control.
    UIView *previewStage = [UIView new]; self.previewStage = previewStage; previewStage.clipsToBounds = NO; previewStage.backgroundColor = PSSurfaceColor(); previewStage.layer.cornerRadius = 16;
    self.previewStageHeightConstraint = [previewStage.heightAnchor constraintEqualToConstant:136];
    self.previewStageHeightConstraint.active = YES;
    // Reserve the legacy wide-stage minimum. updatePreviewLayout caps only the
    // switch graphic to available width, including both independently sized thumbs.
    self.previewStageMinimumWidthConstraint = [previewStage.widthAnchor constraintGreaterThanOrEqualToConstant:92];
    self.previewSwitch = [[PSPreviewSwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    self.previewSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    // Enlarge the preview switch to 180%; native state and target stay unchanged.
    // Wide themes are centered/capped by updatePreviewLayout without changing hit regions.
    self.previewSwitch.transform = CGAffineTransformMakeScale(3.456, 3.456);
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
    UIStackView *themes = [UIStackView new]; themes.axis = UILayoutConstraintAxisVertical; themes.spacing = 10; [previewThemeRow addArrangedSubview:themes];
    [themes addArrangedSubview:[self label:@"内置主题" size:19 color:UIColor.whiteColor]];
    [themes addArrangedSubview:[self label:@"轻点打开悬浮菜单" size:11 color:UIColor.lightGrayColor]];
    self.themeSelectorButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.themeSelectorButton.accessibilityIdentifier = @"PengSwitchThemeSelector"; self.themeSelectorButton.accessibilityLabel = @"选择内置主题"; self.themeSelectorButton.accessibilityHint = [NSString stringWithFormat:@"轻点打开包含 %lu 款主题的悬浮菜单。选择主题不会改变预览状态、启用设置或自定义素材。", (unsigned long)PSThemeNames().count];
    self.themeSelectorButton.layer.cornerRadius = 14; self.themeSelectorButton.layer.borderWidth = .7; self.themeSelectorButton.layer.borderColor = PSLineColor().CGColor; self.themeSelectorButton.backgroundColor = PSSurfaceColor();
    self.themeSelectorButton.showsMenuAsPrimaryAction = YES;
    UIStackView *themeContent = [UIStackView new]; themeContent.axis = UILayoutConstraintAxisVertical; themeContent.spacing = 6; themeContent.translatesAutoresizingMaskIntoConstraints = NO; themeContent.userInteractionEnabled = NO;
    UIView *themeArtwork = [UIView new]; [themeArtwork.heightAnchor constraintEqualToConstant:64].active = YES;
    // Static artwork, not another UISwitch: native preview geometry/hit area stays unchanged.
    self.themeTrackView = [UIImageView new]; self.themeTrackView.contentMode = UIViewContentModeScaleToFill; self.themeTrackView.translatesAutoresizingMaskIntoConstraints = NO; self.themeTrackView.isAccessibilityElement = NO;
    self.themeThumbView = [UIImageView new]; self.themeThumbView.contentMode = UIViewContentModeScaleAspectFit; self.themeThumbView.translatesAutoresizingMaskIntoConstraints = NO; self.themeThumbView.isAccessibilityElement = NO;
    [themeArtwork addSubview:self.themeTrackView]; [themeArtwork addSubview:self.themeThumbView];
    self.themeTrackWidthConstraint = [self.themeTrackView.widthAnchor constraintEqualToConstant:76.5];
    self.themeThumbSideConstraint = [self.themeThumbView.widthAnchor constraintEqualToConstant:40.5];
    self.themeThumbTrailingConstraint = [self.themeThumbView.trailingAnchor constraintEqualToAnchor:self.themeTrackView.trailingAnchor constant:-3];
    self.themeWideThumbCenterXConstraint = [self.themeThumbView.centerXAnchor constraintEqualToAnchor:self.themeTrackView.centerXAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.themeTrackView.centerXAnchor constraintEqualToAnchor:themeArtwork.centerXAnchor], [self.themeTrackView.centerYAnchor constraintEqualToAnchor:themeArtwork.centerYAnchor],
        self.themeTrackWidthConstraint, [self.themeTrackView.heightAnchor constraintEqualToConstant:46.5],
        self.themeThumbTrailingConstraint, [self.themeThumbView.centerYAnchor constraintEqualToAnchor:self.themeTrackView.centerYAnchor],
        self.themeThumbSideConstraint, [self.themeThumbView.heightAnchor constraintEqualToAnchor:self.themeThumbView.widthAnchor]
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
    [self.stack addArrangedSubview:[self label:@"主题与素材实时应用于上方预览；选择主题不清除自定义素材。缩略图仅显示首帧；系统开启“减弱动态效果”时，预览也会减少动画。" size:11 color:UIColor.lightGrayColor]];
    self.wideTrackHintLabel = [self label:@"加长主题仅扩展视觉，延伸部分不增加点击区域，可能被宿主裁剪。" size:11 color:UIColor.lightGrayColor];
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
    [motion addArrangedSubview:[self label:@"60% · 更小                       180% · 更大\nON / OFF 独立调整，默认 100%，松手后按 5% 步进保存；拖动时仅实时预览，当前预览状态不变。\n支持内置主题及自定义 PNG / JPEG / HEIC / GIF（HEIC 安全转 PNG）。仅调整视觉拇指，不改变轨道、原生开关尺寸或点击区域；放大后可能被宿主视图裁剪。" size:11 color:UIColor.lightGrayColor]];
    UIStackView *assets = [self card]; [assets addArrangedSubview:[self label:@"自定义素材" size:19 color:UIColor.whiteColor]];
    [assets addArrangedSubview:[self label:@"四个位置独立导入 · PNG / JPEG / HEIC / GIF\nGIF 每个 ≤35 MiB / 120 帧，保留原字节；静态输入 ≤16 MiB。HEIC / HEIF 通过检查后转为最长边 ≤192 px 的 PNG（保留透明与方向）。\n所有原图仍受边长 4096、单帧 1600 万 / 累计 9600 万像素及缩略解码 12 MiB 保护；不支持超预算大照片。下方只显示首帧，上方预览使用实际动态素材。" size:12 color:UIColor.lightGrayColor]];
    NSArray *titles = @[@"ON · 拇指",@"OFF · 拇指",@"ON · 轨道",@"OFF · 轨道"];
    // Row 1: ON / OFF thumbs. Row 2: ON / OFF tracks, in equal-width cards.
    for (NSUInteger i = 0; i < PSAssetKeys().count; i += 2) {
        UIStackView *assetRow = [UIStackView new]; assetRow.axis = UILayoutConstraintAxisHorizontal; assetRow.spacing = 10; assetRow.distribution = UIStackViewDistributionFillEqually; assetRow.alignment = UIStackViewAlignmentFill; assetRow.accessibilityIdentifier = i == 0 ? @"PengSwitchThumbMaterialsRow" : @"PengSwitchTrackMaterialsRow";
        [assets addArrangedSubview:assetRow];
        for (NSUInteger j = i; j < MIN(i + 2, PSAssetKeys().count); j++) [self addAsset:PSAssetKeys()[j] title:titles[j] to:assetRow];
    }
    UIButton *clear = [self actionButton:@"清除全部自定义素材" action:@selector(clearAllTapped:)]; [clear setTitleColor:[UIColor colorWithRed:1 green:.48 blue:.63 alpha:1] forState:UIControlStateNormal]; [assets addArrangedSubview:clear];
    [self.stack addArrangedSubview:[self label:@"作用范围：允许加载本插件的 App 中常见标准 UISwitch（包括设置中的标准开关），实际覆盖取决于越狱环境及注入配置。\n不保证覆盖 App 自绘开关、非标准控件或控制中心。\n未导入素材或素材无效时，自动回退到所选内置主题。\n通过系统照片选择器按需访问，不读取整个照片库。\n需要兼容的越狱与插件注入环境；不代表所有机型、iOS 版本均已实测或存在可用越狱。" size:12 color:UIColor.lightGrayColor]];
    // Version and remaining copy stay at the scroll-content bottom.
    UIStackView *footer = [UIStackView new]; footer.axis = UILayoutConstraintAxisVertical; footer.spacing = 8; footer.alignment = UIStackViewAlignmentFill;
    footer.accessibilityIdentifier = @"PSInformationFooter";
    footer.layoutMargins = UIEdgeInsetsMake(16, 0, 8, 0); footer.layoutMarginsRelativeArrangement = YES;
    NSBundle *preferencesBundle = [NSBundle bundleForClass:self.class];
    id versionValue = [preferencesBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *version = [versionValue isKindOfClass:NSString.class] && [versionValue length] ? versionValue : @"—";
    NSString *build = [preferencesBundle objectForInfoDictionaryKey:@"CFBundleVersion"];
    UILabel *footerVersion = [self label:[NSString stringWithFormat:@"鹏的动态开关 · 鹏gg\n%@ · Build %@", version, build ?: @"—"] size:12 color:UIColor.lightGrayColor];
    footerVersion.numberOfLines = 2; footerVersion.accessibilityIdentifier = @"PengSwitchFooterIdentity";
    UILabel *footerMotto = [self label:@"让每一次切换，都有自己的光。" size:12 color:UIColor.lightGrayColor];
    UILabel *footerMark = [self label:@"◒" size:22 color:PSPurple()]; footerMark.isAccessibilityElement = NO;
    for (UILabel *label in @[footerMark, footerMotto, footerVersion]) {
        label.textAlignment = NSTextAlignmentCenter; label.adjustsFontForContentSizeCategory = YES;
        label.font = [UIFont preferredFontForTextStyle:label == footerMark ? UIFontTextStyleTitle2 : UIFontTextStyleCaption1];
        [footer addArrangedSubview:label];
    }
    self.runtimeStatus = [self label:@"" size:12 color:UIColor.secondaryLabelColor];
    self.runtimeStatus.numberOfLines = 0;
    self.runtimeStatus.textAlignment = NSTextAlignmentCenter;
    self.runtimeStatus.accessibilityIdentifier = @"PengSwitchRuntimeStatus";
    [footer addArrangedSubview:self.runtimeStatus];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateCoreStatus:) name:@"PengSwitchCoreDidApply" object:nil];
    [self.stack addArrangedSubview:footer];
    [self refresh];
}
- (void)addNavigationHero {
    PSHeaderBackdrop *hero = [[PSHeaderBackdrop alloc] initWithFrame:CGRectZero]; hero.accessibilityIdentifier = @"PengSwitchNavigationHero";
    UIStackView *content = [UIStackView new]; content.axis = UILayoutConstraintAxisVertical; content.spacing = 12; content.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:20], [content.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-20],
        [content.topAnchor constraintEqualToAnchor:hero.topAnchor constant:20], [content.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-20]
    ]];
    UIStackView *titleRow = [UIStackView new]; titleRow.axis = UILayoutConstraintAxisHorizontal; titleRow.alignment = UIStackViewAlignmentCenter; titleRow.spacing = 10;
    UILabel *headline = [self label:@"开关控制台" size:25 color:PSInkColor()];
    headline.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[UIFont systemFontOfSize:25 weight:UIFontWeightSemibold]]; headline.adjustsFontForContentSizeCategory = YES;
    [titleRow addArrangedSubview:headline];
    UIView *badge = [UIView new]; badge.backgroundColor = [PSPurple() colorWithAlphaComponent:.10]; badge.layer.cornerRadius = 9; badge.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *badgeText = [self label:@"外观设置" size:10 color:PSPurple()]; badgeText.translatesAutoresizingMaskIntoConstraints = NO; [badge addSubview:badgeText];
    [NSLayoutConstraint activateConstraints:@[[badgeText.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor constant:8], [badgeText.trailingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:-8], [badgeText.topAnchor constraintEqualToAnchor:badge.topAnchor constant:5], [badgeText.bottomAnchor constraintEqualToAnchor:badge.bottomAnchor constant:-5], [badge.heightAnchor constraintGreaterThanOrEqualToConstant:24]]];
    [titleRow addArrangedSubview:badge]; [content addArrangedSubview:titleRow];
    UILabel *tagline = [self label:@"让每次切换，都合你心意。" size:12 color:PSMutedColor()]; tagline.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; tagline.adjustsFontForContentSizeCategory = YES; [content addArrangedSubview:tagline];
    UIView *divider = [UIView new]; divider.backgroundColor = PSLineColor(); [divider.heightAnchor constraintEqualToConstant:1].active = YES; [content addArrangedSubview:divider];
    // One real master, retaining enabled key, target/action and disk persistence.
    [self addToggle:@"enabled" title:@"启用动态开关" subtitle:@"默认关闭；开启后应用于允许加载插件的 App 中常见标准 UISwitch" to:content];
    [self.stack addArrangedSubview:hero];
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size color:(UIColor *)color {
    if ([color isEqual:UIColor.whiteColor]) color = PSInkColor();
    else if ([color isEqual:UIColor.lightGrayColor]) color = PSMutedColor();
    UILabel *label = [UILabel new]; label.text = text; label.numberOfLines = 0; label.font = [UIFont systemFontOfSize:size weight:size >= 19 ? UIFontWeightSemibold : UIFontWeightRegular]; label.textColor = color; return label;
}
- (UIStackView *)card { return [self cardToParent:self.stack]; }
- (UIStackView *)cardToParent:(UIStackView *)parent {
    UIStackView *card = [UIStackView new]; card.axis = UILayoutConstraintAxisVertical; card.spacing = 12; card.backgroundColor = PSCardColor(); card.layer.cornerRadius = 22; card.layer.borderWidth = .7; card.layer.borderColor = PSLineColor().CGColor;
    card.layoutMargins = UIEdgeInsetsMake(18, 16, 18, 16); card.layoutMarginsRelativeArrangement = YES; [parent addArrangedSubview:card]; return card;
}
- (UIButton *)actionButton:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; [button setTitle:title forState:UIControlStateNormal]; button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; button.tintColor = PSPurple(); button.backgroundColor = [PSPurple() colorWithAlphaComponent:.10]; button.layer.cornerRadius = 10; [button.heightAnchor constraintGreaterThanOrEqualToConstant:40].active = YES; [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return button;
}
- (UIImage *)themeMenuThumbnail:(NSString *)theme {
    if (PSUsesWideTrack(theme) || PSIsReferenceTheme(theme)) return PSWideThemeThumbnail(theme, YES, self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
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
    if (![self saveValue:theme key:@"theme"]) return;
    [self refresh];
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
    UIStackView *block = [UIStackView new]; block.axis = UILayoutConstraintAxisVertical; block.spacing = 8; block.layoutMargins = UIEdgeInsetsMake(12, 8, 12, 8); block.layoutMarginsRelativeArrangement = YES; block.backgroundColor = PSSurfaceColor(); block.layer.cornerRadius = 14; block.accessibilityIdentifier = [@"PengSwitchMaterial_" stringByAppendingString:key];
    // The full-width thumbnail and centered multiline text avoid narrow row overlap.
    UIImageView *preview = [UIImageView new]; preview.contentMode = UIViewContentModeScaleAspectFit; preview.backgroundColor = PSPageColor(); preview.layer.cornerRadius = 12; preview.clipsToBounds = YES; preview.accessibilityLabel = [title stringByAppendingString:@" 首帧预览"]; [preview.heightAnchor constraintEqualToConstant:66].active = YES; self.assetViews[key] = preview;
    UILabel *name = [self label:title size:15 color:UIColor.whiteColor]; name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; name.adjustsFontForContentSizeCategory = YES; name.textAlignment = NSTextAlignmentCenter; name.lineBreakMode = NSLineBreakByWordWrapping; [name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    UILabel *status = [self label:@"内置主题" size:11 color:UIColor.lightGrayColor]; status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2]; status.adjustsFontForContentSizeCategory = YES; status.textAlignment = NSTextAlignmentCenter; status.lineBreakMode = NSLineBreakByWordWrapping; [status setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical]; self.assetLabels[key] = status;
    [block addArrangedSubview:preview]; [block addArrangedSubview:name]; [block addArrangedSubview:status];
    UIStackView *buttons = [UIStackView new]; buttons.axis = UILayoutConstraintAxisVertical; buttons.spacing = 8;
    UIButton *import = [self actionButton:@"导入图片 / GIF" action:@selector(importTapped:)]; import.accessibilityIdentifier = key; import.accessibilityLabel = [title stringByAppendingString:@" 导入 PNG、JPEG、HEIC 或 GIF"];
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
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; self.previewSwitch.previewVisible = YES; [self updateCoreStatus:nil]; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updatePreviewLayout];
}
- (void)updatePreviewLayout {
    if (!self.previewSwitch) return;
    NSString *theme = PSSelectedTheme(self.previewSwitch.previewPreferences ?: self.prefs ?: @{});
    BOOL wide = PSUsesWideTrack(theme);
    BOOL rtl = self.previewSwitch.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGSize track = PSTrackSizeForTheme(theme);
    // The switch is 180% of the original preview size; width is capped to fit.
    CGFloat scale = wide ? 2.4192 : 3.456;
    NSDictionary *previewPreferences = self.previewSwitch.previewPreferences ?: self.prefs ?: @{};
    CGFloat diameter = PSIsReferenceTheme(theme) ? PSRefDiameter(theme) : 27.0;
    PSPreviewFit fit = PSPreviewFitForTrack(track.width, scale, diameter,
        PSThumbScaleForState(previewPreferences, YES), PSThumbScaleForState(previewPreferences, NO), CGRectGetWidth(self.previewStage.bounds));
    scale = fit.scale;
    if (self.previewStageHeightConstraint.constant != fit.height) self.previewStageHeightConstraint.constant = fit.height;
    CGAffineTransform transform = CGAffineTransformMakeScale(scale, scale);
    if (!CGAffineTransformEqualToTransform(self.previewSwitch.transform, transform)) self.previewSwitch.transform = transform;
    // Center the trailing-aligned 64pt decoration in LTR/RTL at the actual scale.
    // The 51 x 31 constraints and UIKit touch handling stay native.
    CGFloat offset = wide ? (track.width - 51.0) * scale / 2.0 * (rtl ? -1 : 1) : 0;
    if (self.previewCenterXConstraint.constant != offset) self.previewCenterXConstraint.constant = offset;
    if (self.previewStageMinimumWidthConstraint.active != wide) self.previewStageMinimumWidthConstraint.active = wide;
    CGFloat trackWidth = track.width * 1.5;
    if (self.themeTrackWidthConstraint.constant != trackWidth) self.themeTrackWidthConstraint.constant = trackWidth;
    CGFloat thumbSide = diameter * 1.5;
    if (self.themeThumbSideConstraint.constant != thumbSide) self.themeThumbSideConstraint.constant = thumbSide;
    if (self.catalogueRTL != rtl) {
        self.catalogueRTL = rtl;
        self.themeTrackView.image = PSCatalogueTrack(theme, YES, rtl);
        self.themeSelectorButton.menu = [self themeSelectionMenu];
    }
    // Use the actual endpoints for wide tracks and all reference artwork.
    if (wide || PSIsReferenceTheme(theme)) {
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
    [self updateCoreStatus:nil];
    for (NSString *key in self.toggles) { id value = self.prefs[key]; self.toggles[key].on = [value isKindOfClass:NSNumber.class] ? [value boolValue] : [PSDefaults()[key] boolValue]; }
    NSArray<NSString *> *themes = PSThemeNames();
    NSString *theme = PSSelectedTheme(self.prefs); NSUInteger index = [themes indexOfObject:theme];
    if (index == NSNotFound) index = 0;
    NSString *name = PSThemeDisplayName(theme);
    self.catalogueRTL = self.previewSwitch.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.themeTrackView.image = PSCatalogueTrack(theme, YES, self.catalogueRTL); self.themeThumbView.image = PSThemeImage(theme, YES, YES);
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
    if ((value && [previous isEqual:value]) || (!value && !previous)) {
        self.prefs = next;
        if ([key isEqualToString:@"theme"]) PSNotifyCommit(); // reselect = refresh all processes
        return YES;
    }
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
    // Request current HEIC/HEIF explicitly when offered; some providers only advertise
    // public.image or return JPEG instead. The handler always inspects actual bytes.
    NSString *type = nil;
    for (NSString *candidate in @[UTTypeGIF.identifier, @"public.heic", @"public.heif", UTTypePNG.identifier, UTTypeJPEG.identifier, UTTypeImage.identifier]) {
        if ([provider hasItemConformingToTypeIdentifier:candidate]) { type = candidate; break; }
    }
    if (!type) { [self message:@"所选内容不包含可读取的 PNG / JPEG / HEIC / GIF。请更换素材。"]; return; }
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
                    NSString *issue = reason; NSString *name = nil;
                    if (staged) {
                        name = PSNormalizeRepresentation(staged, &issue);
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
