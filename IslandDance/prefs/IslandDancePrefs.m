#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#include <sys/stat.h>
#include <stdio.h>
#include <errno.h>
#include <math.h>
#include <string.h>

static NSString *const PDPrefsPath = @"/var/mobile/Library/Preferences/com.penggg.islanddance.plist";
static NSString *const PDAssetDirectory = @"/var/mobile/Library/Preferences/PengIslandDance";
static CFStringRef const PDReloadNotification = CFSTR("com.penggg.islanddance/Reload");
static const unsigned long long PDMaxBytes = 32ULL * 1024ULL * 1024ULL;
static const uint64_t PDMaxPixels = 32000000ULL;

static NSError *PDError(NSString *message) {
    return [NSError errorWithDomain:@"com.penggg.islanddance.import" code:1
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSDictionary *PDReadPrefs(void) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:PDPrefsPath];
    return prefs ?: @{};
}

static double PDNumber(id value, double fallback, double minimum, double maximum) {
    if (![value isKindOfClass:[NSNumber class]]) return fallback;
    double number = [value doubleValue];
    return isfinite(number) ? fmax(minimum, fmin(maximum, number)) : fallback;
}

// Stage in the destination directory, set access before rename, then notify only
// after commit. A failed write never truncates the currently active plist.
static BOOL PDWritePrefs(NSDictionary *prefs, NSError **error) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs
                  format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!data) return NO;
    NSString *temporary = [PDPrefsPath stringByAppendingFormat:@".%@.tmp", NSUUID.UUID.UUIDString];
    if (![data writeToFile:temporary options:NSDataWritingAtomic error:error]) return NO;
    if (![[NSFileManager defaultManager] setAttributes:@{NSFileProtectionKey: NSFileProtectionNone}
                                         ofItemAtPath:temporary error:error]) {
        [[NSFileManager defaultManager] removeItemAtPath:temporary error:NULL];
        return NO;
    }
    if (chmod(temporary.fileSystemRepresentation, 0644) != 0 ||
        rename(temporary.fileSystemRepresentation, PDPrefsPath.fileSystemRepresentation) != 0) {
        int saved = errno;
        [[NSFileManager defaultManager] removeItemAtPath:temporary error:NULL];
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:saved userInfo:nil];
        return NO;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        PDReloadNotification, NULL, NULL, YES);
    return YES;
}

static BOOL PDPrepareDirectory(NSError **error) {
    NSFileManager *manager = [NSFileManager defaultManager];
    if (![manager createDirectoryAtPath:PDAssetDirectory withIntermediateDirectories:YES
                            attributes:@{NSFilePosixPermissions: @0755,
                                         NSFileProtectionKey: NSFileProtectionNone} error:error]) return NO;
    NSDictionary *attributes = [manager attributesOfItemAtPath:PDAssetDirectory error:error];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeDirectory]) {
        if (error) *error = PDError(@"素材目录无效；不允许符号链接或普通文件。");
        return NO;
    }
    if (chmod(PDAssetDirectory.fileSystemRepresentation, 0755) != 0) {
        if (error) *error = PDError(@"无法设置素材目录读取权限。");
        return NO;
    }
    return [manager setAttributes:@{NSFileProtectionKey: NSFileProtectionNone}
                    ofItemAtPath:PDAssetDirectory error:error];
}

// Only remove managed, direct-child assets; never delete arbitrary preference paths.
static BOOL PDIsManagedPath(id path) {
    if (![path isKindOfClass:[NSString class]]) return NO;
    NSString *name = [path lastPathComponent];
    return [[path stringByDeletingLastPathComponent] isEqualToString:PDAssetDirectory] &&
           [name hasPrefix:@"asset-"] &&
           ([@"gif" isEqualToString:[name pathExtension]] || [@"img" isEqualToString:[name pathExtension]]);
}

static void PDRemoveOldAsset(id path) {
    if (PDIsManagedPath(path)) [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

// NSItemProvider URLs expire when its callback returns. This bounded copy is
// deliberately synchronous INSIDE that callback, before any dispatch_async.
static NSString *PDCopyProviderFile(NSURL *url, NSError **error) {
    if (!url.isFileURL || !PDPrepareDirectory(error)) return nil;
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:error];
    if (!attributes) return nil;
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
        [attributes[NSFileSize] unsignedLongLongValue] > PDMaxBytes) {
        if (error) *error = PDError(@"请选择不超过 32 MiB 的普通图片文件。");
        return nil;
    }
    NSString *path = [PDAssetDirectory stringByAppendingPathComponent:
                      [NSString stringWithFormat:@".incoming-%@", NSUUID.UUID.UUIDString]];
    NSInputStream *input = [NSInputStream inputStreamWithURL:url];
    NSOutputStream *output = [NSOutputStream outputStreamToFileAtPath:path append:NO];
    [input open];
    [output open];
    uint8_t buffer[65536];
    unsigned long long total = 0;
    BOOL success = YES;
    for (;;) {
        NSInteger count = [input read:buffer maxLength:sizeof(buffer)];
        if (count == 0) break;
        if (count < 0) { success = NO; break; }
        total += (unsigned long long)count;
        if (total > PDMaxBytes) { success = NO; break; }
        NSInteger offset = 0;
        while (offset < count) {
            NSInteger written = [output write:buffer + offset maxLength:(NSUInteger)(count - offset)];
            if (written <= 0) { success = NO; break; }
            offset += written;
        }
        if (!success) break;
    }
    NSError *streamError = input.streamError ?: output.streamError;
    [input close];
    [output close];
    if (!success || total == 0 || streamError) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        if (error) *error = streamError ?: PDError(@"复制失败、文件为空或超过 32 MiB；旧舞者未更改。");
        return nil;
    }
    if (![[NSFileManager defaultManager] setAttributes:@{NSFileProtectionKey: NSFileProtectionNone,
                                                         NSFilePosixPermissions: @0644}
                                         ofItemAtPath:path error:error]) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        return nil;
    }
    return path;
}

// Bound GIF structure before asking ImageIO to enumerate potentially enormous
// frame tables. Sub-blocks are skipped without LZW decompression.
static BOOL PDPreflightGIF(NSString *path, NSError **error) {
    uint8_t signature[6] = {0};
    FILE *file = fopen(path.fileSystemRepresentation, "rb");
    size_t read = file ? fread(signature, 1, sizeof(signature), file) : 0;
    if (file) fclose(file);
    if (read != 6 || (memcmp(signature, "GIF87a", 6) && memcmp(signature, "GIF89a", 6))) return YES;
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:error];
    if (!data) return NO;
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    NSString *failure = nil;
    if (length < 13 || length > PDMaxBytes) failure = @"GIF 文件头不完整或文件超过 32 MiB。";
    uint64_t width = 0, height = 0;
    NSUInteger position = 13, frames = 0;
    if (!failure) {
        width = (uint64_t)bytes[6] | ((uint64_t)bytes[7] << 8);
        height = (uint64_t)bytes[8] | ((uint64_t)bytes[9] << 8);
        if (!width || !height || width > 8192 || height > 8192) failure = @"GIF 画布宽高必须在 1–8192 像素之间。";
        if (bytes[10] & 0x80) position += 3U * (1U << ((bytes[10] & 7) + 1));
    }
    BOOL trailer = NO;
    while (!failure && position < length) {
        uint8_t tag = bytes[position++];
        if (tag == 0x3B) { trailer = YES; break; }
        if (tag == 0x21) {
            if (position >= length) { failure = @"GIF 扩展块已截断。"; break; }
            position++; // Extension label; remaining payload is a sub-block chain.
        } else if (tag == 0x2C) {
            if (length - position < 9) { failure = @"GIF 帧描述已截断。"; break; }
            uint64_t left = (uint64_t)bytes[position] | ((uint64_t)bytes[position + 1] << 8);
            uint64_t top = (uint64_t)bytes[position + 2] | ((uint64_t)bytes[position + 3] << 8);
            uint64_t frameWidth = (uint64_t)bytes[position + 4] | ((uint64_t)bytes[position + 5] << 8);
            uint64_t frameHeight = (uint64_t)bytes[position + 6] | ((uint64_t)bytes[position + 7] << 8);
            uint8_t packed = bytes[position + 8];
            position += 9;
            frames++;
            if (frames > 120) { failure = @"GIF 超过 120 帧；不会静默丢帧。"; break; }
            if (!frameWidth || !frameHeight || left + frameWidth > width || top + frameHeight > height) {
                failure = @"GIF 帧为空或超出逻辑画布。";
                break;
            }
            if (width * height * frames > PDMaxPixels) {
                failure = @"GIF 解码画布宽×高×帧数超过 3200 万像素。";
                break;
            }
            if (packed & 0x80) position += 3U * (1U << ((packed & 7) + 1));
            if (position >= length) { failure = @"GIF 调色板或像素数据已截断。"; break; }
            position++; // LZW minimum code size; ImageIO validates the payload later.
        } else { failure = @"GIF 含无效数据块。"; break; }
        BOOL ended = NO;
        while (position < length) {
            NSUInteger size = bytes[position++];
            if (!size) { ended = YES; break; }
            if (size > length - position) break;
            position += size;
        }
        if (!ended) failure = @"GIF 数据子块已截断。";
    }
    if (!failure && (!trailer || frames == 0)) failure = @"GIF 缺少有效帧或结束标记。";
    if (failure && error) *error = PDError(failure);
    return failure == nil;
}

// Inspect headers/dimensions/count BEFORE decoding. Preview frames are separately
// downsampled to <=144 pixels per side; full-resolution animation is never loaded.
static NSDictionary *PDInspectAsset(NSString *path, BOOL makePreview, NSError **error) {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:error];
    if (!attributes) return nil;
    unsigned long long bytes = [attributes[NSFileSize] unsignedLongLongValue];
    if (bytes == 0 || bytes > PDMaxBytes) {
        if (error) *error = PDError(@"素材必须为非空文件，且不得超过 32 MiB。");
        return nil;
    }
    if (!PDPreflightGIF(path, error)) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache: @NO});
    if (!source) {
        if (error) *error = PDError(@"无法识别此图片文件；未更改旧舞者。");
        return nil;
    }
    CFStringRef type = CGImageSourceGetType(source);
    BOOL gif = type && CFEqual(type, (__bridge CFStringRef)UTTypeGIF.identifier);
    size_t count = CGImageSourceGetCount(source);
    NSString *failure = nil;
    if (count == 0) failure = @"图片没有可读取的帧。";
    else if (gif && count > 120) failure = @"GIF 超过 120 帧；不会自动丢帧或转为静态图片。";
    else if (!gif && count != 1) failure = @"仅支持 GIF 动画或单帧静态图片；不支持其他多帧格式。";
    uint64_t pixels = 0;
    uint64_t canvasWidth = 0, canvasHeight = 0;
    if (gif && !failure) {
        // Optimized GIF frames can contain tiny rectangles on a huge logical
        // canvas. Account for the decoded canvas, not just those rectangles.
        uint8_t header[10] = {0};
        FILE *file = fopen(path.fileSystemRepresentation, "rb");
        size_t headerBytes = file ? fread(header, 1, sizeof(header), file) : 0;
        if (file) fclose(file);
        if (headerBytes != sizeof(header)) failure = @"GIF 文件头不完整。";
        else {
            canvasWidth = (uint64_t)header[6] | ((uint64_t)header[7] << 8);
            canvasHeight = (uint64_t)header[8] | ((uint64_t)header[9] << 8);
            if (canvasWidth == 0 || canvasHeight == 0 || canvasWidth > 8192 || canvasHeight > 8192)
                failure = @"GIF 逻辑画布宽高必须在 1–8192 像素之间。";
        }
    }
    NSMutableArray<NSNumber *> *delays = [NSMutableArray array];
    for (size_t index = 0; !failure && index < count; index++) {
        NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
        id rawWidth = properties[(__bridge NSString *)kCGImagePropertyPixelWidth];
        id rawHeight = properties[(__bridge NSString *)kCGImagePropertyPixelHeight];
        double width = [rawWidth isKindOfClass:[NSNumber class]] ? [rawWidth doubleValue] : 0;
        double height = [rawHeight isKindOfClass:[NSNumber class]] ? [rawHeight doubleValue] : 0;
        if (!isfinite(width) || !isfinite(height) || width < 1 || height < 1 ||
            width > 8192 || height > 8192 || floor(width) != width || floor(height) != height) {
            failure = @"图片或 GIF 某帧尺寸无效；每帧宽高必须在 1–8192 像素之间。";
            break;
        }
        if ((uint64_t)width > canvasWidth) canvasWidth = (uint64_t)width;
        if ((uint64_t)height > canvasHeight) canvasHeight = (uint64_t)height;
        pixels = canvasWidth * canvasHeight * (uint64_t)count;
        if (pixels > PDMaxPixels) {
            failure = @"解码画布宽×高×帧数超过 3200 万像素；为避免解压内存过高，已拒绝导入。";
            break;
        }
        NSDictionary *gifProperties = properties[(__bridge NSString *)kCGImagePropertyGIFDictionary];
        NSNumber *delay = gifProperties[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime] ?:
                          gifProperties[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
        double seconds = delay.doubleValue;
        if (!isfinite(seconds) || seconds < 0.02) seconds = 0.1;
        [delays addObject:@(seconds)];
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray array];
    // Validate all frames even for imports: corrupt data must not replace a good asset.
    for (size_t index = 0; !failure && index < count; index++) {
        @autoreleasepool {
            NSDictionary *options = @{
                (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
                (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @144,
                (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES
            };
            CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, (__bridge CFDictionaryRef)options);
            if (!thumbnail) failure = @"图片包含无法解码的帧；旧舞者未更改。";
            else {
                if (makePreview) [frames addObject:[UIImage imageWithCGImage:thumbnail scale:1 orientation:UIImageOrientationUp]];
                CGImageRelease(thumbnail);
            }
        }
    }
    CFRelease(source);
    if (failure) {
        if (error) *error = PDError(failure);
        return nil;
    }
    return @{ @"gif": @(gif), @"count": @(count), @"frames": frames, @"delays": delays };
}

// Explicit Preferences declarations keep older Theos SDK headers -Werror safe.
@interface PSListController (PengPreferencesCompatibility)
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end

@interface PDAssetPreviewController : UIViewController
@property(nonatomic, copy) NSArray<UIImage *> *frames;
@property(nonatomic, copy) NSArray<NSNumber *> *delays;
@property(nonatomic) double danceSize;
@property(nonatomic) double speed;
@property(nonatomic, strong) UIImageView *imageView;
@property(nonatomic, strong) CADisplayLink *displayLink;
@property(nonatomic) CFTimeInterval startedAt;
- (void)tick:(CADisplayLink *)link;
- (void)closePreview;
@end

@implementation PDAssetPreviewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"舞者预览";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closePreview)];
    self.imageView = [[UIImageView alloc] initWithImage:self.frames.firstObject];
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.imageView];
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.secondaryLabelColor;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.text = [NSString stringWithFormat:@"实际大小 %.1f pt · %.2f 倍速度\n%@",
        self.danceSize, self.speed, self.frames.count > 1 ?
        @"按 GIF 各帧延时循环播放；不足 20ms 的帧按 100ms 播放。" : @"静态图片不受速度影响。"];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [self.imageView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.imageView.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor constant:-35],
        [self.imageView.widthAnchor constraintEqualToConstant:self.danceSize],
        [self.imageView.heightAnchor constraintEqualToConstant:self.danceSize],
        [label.topAnchor constraintEqualToAnchor:self.imageView.bottomAnchor constant:32],
        [label.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [label.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.frames.count > 1) {
        self.startedAt = CACurrentMediaTime();
        self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.displayLink invalidate];
    self.displayLink = nil;
}
- (void)tick:(CADisplayLink *)link {
    double total = 0;
    for (NSNumber *delay in self.delays) total += delay.doubleValue;
    if (total <= 0 || !isfinite(total)) return;
    double position = fmod(fmax(0, link.timestamp - self.startedAt) * self.speed, total);
    NSUInteger chosen = self.frames.count - 1;
    for (NSUInteger index = 0; index < self.delays.count; index++) {
        position -= self.delays[index].doubleValue;
        if (position < 0) { chosen = index; break; }
    }
    self.imageView.image = self.frames[chosen];
}
- (void)closePreview { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

@interface PengIslandDancePrefsController : PSListController <PHPickerViewControllerDelegate>
@property(nonatomic, copy) NSArray *pdSpecifiers;
@property(nonatomic, strong) dispatch_queue_t assetQueue;
@property(nonatomic) BOOL performingOperation;
- (NSArray *)specifiers;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (void)importAsset;
- (void)previewAsset;
- (void)resetAsset;
- (void)showMessage:(NSString *)message;
- (void)processStagedPath:(NSString *)path expectsGIF:(BOOL)expectsGIF;
- (void)finishImportWithError:(NSError *)error;
@end

@implementation PengIslandDancePrefsController
- (instancetype)init {
    self = [super init];
    if (self) _assetQueue = dispatch_queue_create("com.penggg.islanddance.import", DISPATCH_QUEUE_SERIAL);
    return self;
}
- (NSArray *)specifiers {
    if (!self.pdSpecifiers) self.pdSpecifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return self.pdSpecifiers;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"鹏的灵动岛跳舞";
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    id value = PDReadPrefs()[key];
    if ([key isEqualToString:@"Enabled"]) return [value isKindOfClass:[NSNumber class]] ? @([value boolValue]) : @YES;
    if ([key isEqualToString:@"Size"]) return @(PDNumber(value, 26, 12, 48));
    if ([key isEqualToString:@"Speed"]) return @(PDNumber(value, 1, 0.25, 3));
    return value ?: [specifier propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self setPreferenceValue:value specifier:specifier]; });
        return;
    }
    NSString *key = [specifier propertyForKey:@"key"];
    if ([key isEqualToString:@"Enabled"]) value = @([value boolValue]);
    else if ([key isEqualToString:@"Size"]) value = @(PDNumber(value, 26, 12, 48));
    else if ([key isEqualToString:@"Speed"]) value = @(PDNumber(value, 1, 0.25, 3));
    else return;
    NSMutableDictionary *prefs = [PDReadPrefs() mutableCopy];
    prefs[key] = value;
    NSError *error = nil;
    if (!PDWritePrefs(prefs, &error)) {
        [self reloadSpecifiers];
        [self showMessage:[NSString stringWithFormat:@"保存失败：%@", error.localizedDescription]];
    }
}
- (void)showMessage:(NSString *)message {
    NSAssert(NSThread.isMainThread, @"UI must be on main thread");
    if (!self.viewIfLoaded.window) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"鹏的灵动岛跳舞"
                                  message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *presenter = self;
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    if (presenter.isBeingDismissed) {
        id<UIViewControllerTransitionCoordinator> transition = presenter.transitionCoordinator;
        if (transition) {
            [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
                [self showMessage:message];
            }];
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self showMessage:message]; });
        }
        return;
    }
    if (![presenter isKindOfClass:[UIAlertController class]])
        [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)importAsset {
    if (self.performingOperation || self.presentedViewController) return;
    self.performingOperation = YES;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.imagesFilter;
    configuration.selectionLimit = 1;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    picker.modalPresentationStyle = UIModalPresentationFormSheet;
    // Form sheets adapt correctly on iPad; a popover source is supplied as well
    // if a presentation environment changes the requested presentation style.
    picker.popoverPresentationController.sourceView = self.view;
    picker.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                               CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self picker:picker didFinishPicking:results]; });
        return;
    }
    [picker dismissViewControllerAnimated:YES completion:^{
        PHPickerResult *result = results.firstObject;
        if (!result) { self.performingOperation = NO; return; }
        self.navigationItem.prompt = @"正在复制并安全检查素材…";
        NSItemProvider *provider = result.itemProvider;
        BOOL expectsGIF = [provider hasItemConformingToTypeIdentifier:UTTypeGIF.identifier];
        NSString *identifier = expectsGIF ? UTTypeGIF.identifier : nil;
        if (!identifier) {
            for (NSString *candidate in provider.registeredTypeIdentifiers) {
                if ([[UTType typeWithIdentifier:candidate] conformsToType:UTTypeImage]) {
                    identifier = candidate;
                    break;
                }
            }
        }
        if (!identifier) {
            [self finishImportWithError:PDError(@"相册未提供原始图片文件；不会使用 UIImage 或首帧转换替代。")];
            return;
        }
        dispatch_async(self.assetQueue, ^{
            [provider loadFileRepresentationForTypeIdentifier:identifier
               completionHandler:^(NSURL *url, NSError *providerError) {
                @autoreleasepool {
                    NSError *copyError = providerError;
                    NSString *staged = url ? PDCopyProviderFile(url, &copyError) : nil;
                    // The provider's URL is no longer used after this callback.
                    if (!staged) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self finishImportWithError:copyError ?: PDError(@"无法取得原始图片；旧舞者未更改。")];
                        });
                        return;
                    }
                    [self processStagedPath:staged expectsGIF:expectsGIF];
                }
            }];
        });
    }];
}
- (void)processStagedPath:(NSString *)path expectsGIF:(BOOL)expectsGIF {
    dispatch_async(self.assetQueue, ^{
        @autoreleasepool {
            NSError *error = nil;
            NSDictionary *inspection = PDInspectAsset(path, NO, &error);
            if (inspection && expectsGIF && ![inspection[@"gif"] boolValue]) {
                inspection = nil;
                error = PDError(@"相册未返回 GIF 原始格式；已拒绝静态替代文件，旧舞者未更改。");
            }
            if (!inspection) {
                [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
                dispatch_async(dispatch_get_main_queue(), ^{ [self finishImportWithError:error]; });
                return;
            }
            NSString *filename = [NSString stringWithFormat:@"asset-%@.%@", NSUUID.UUID.UUIDString,
                                  [inspection[@"gif"] boolValue] ? @"gif" : @"img"];
            NSString *destination = [PDAssetDirectory stringByAppendingPathComponent:filename];
            if (rename(path.fileSystemRepresentation, destination.fileSystemRepresentation) != 0) {
                error = PDError(@"无法原子保存素材；旧舞者未更改。");
                [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
                dispatch_async(dispatch_get_main_queue(), ^{ [self finishImportWithError:error]; });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                NSMutableDictionary *prefs = [PDReadPrefs() mutableCopy];
                id oldPath = prefs[@"AssetPath"];
                prefs[@"AssetPath"] = destination;
                NSError *saveError = nil;
                if (!PDWritePrefs(prefs, &saveError)) {
                    [[NSFileManager defaultManager] removeItemAtPath:destination error:NULL];
                    [self finishImportWithError:saveError];
                    return;
                }
                PDRemoveOldAsset(oldPath);
                self.performingOperation = NO;
                self.navigationItem.prompt = nil;
                [self showMessage:[inspection[@"gif"] boolValue] ?
                    @"已保留 GIF 原始文件并通知灵动岛刷新，可点“预览”查看当前大小和速度。" :
                    @"已导入原始图片并通知灵动岛刷新。静态图片不受速度影响。"];
            });
        }
    });
}
- (void)finishImportWithError:(NSError *)error {
    NSAssert(NSThread.isMainThread, @"UI must be on main thread");
    self.performingOperation = NO;
    self.navigationItem.prompt = nil;
    [self showMessage:[NSString stringWithFormat:@"导入失败：%@", error.localizedDescription ?: @"未知错误；旧舞者未更改。"]];
}
- (void)previewAsset {
    if (self.performingOperation || self.presentedViewController) return;
    NSDictionary *prefs = PDReadPrefs();
    NSString *path = prefs[@"AssetPath"];
    if (!PDIsManagedPath(path)) {
        [self showMessage:@"当前使用默认跳舞小人，由 SpringBoard 运行时绘制。此面板仅预览已导入的 GIF / 图片，请到灵动岛查看默认舞者。"];
        return;
    }
    self.performingOperation = YES;
    self.navigationItem.prompt = @"正在生成受限尺寸预览…";
    double size = PDNumber(prefs[@"Size"], 26, 12, 48);
    double speed = PDNumber(prefs[@"Speed"], 1, 0.25, 3);
    dispatch_async(self.assetQueue, ^{
        @autoreleasepool {
            NSError *error = nil;
            NSDictionary *inspection = PDInspectAsset(path, YES, &error);
            dispatch_async(dispatch_get_main_queue(), ^{
                self.performingOperation = NO;
                self.navigationItem.prompt = nil;
                if (!inspection) {
                    [self showMessage:[NSString stringWithFormat:@"预览失败：%@", error.localizedDescription]];
                    return;
                }
                if (!self.viewIfLoaded.window || self.presentedViewController) return;
                PDAssetPreviewController *preview = [[PDAssetPreviewController alloc] init];
                preview.frames = inspection[@"frames"];
                preview.delays = inspection[@"delays"];
                preview.danceSize = size;
                preview.speed = speed;
                UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:preview];
                navigation.modalPresentationStyle = UIModalPresentationFormSheet;
                navigation.preferredContentSize = CGSizeMake(420, 360);
                navigation.popoverPresentationController.sourceView = self.view;
                navigation.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                               CGRectGetMidY(self.view.bounds), 1, 1);
                [self presentViewController:navigation animated:YES completion:nil];
            });
        }
    });
}
- (void)resetAsset {
    if (self.performingOperation || self.presentedViewController) return;
    UIAlertController *confirmation = [UIAlertController alertControllerWithTitle:@"恢复默认跳舞小人？"
        message:@"仅清空自定义图片 / GIF；保留启用、大小和速度设置。默认舞者由运行时绘制。"
        preferredStyle:UIAlertControllerStyleActionSheet];
    [confirmation addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive
        handler:^(__unused UIAlertAction *action) {
            NSMutableDictionary *prefs = [PDReadPrefs() mutableCopy];
            id oldPath = prefs[@"AssetPath"];
            [prefs removeObjectForKey:@"AssetPath"];
            NSError *error = nil;
            if (!PDWritePrefs(prefs, &error)) {
                [self showMessage:[NSString stringWithFormat:@"恢复失败：%@", error.localizedDescription]];
                return;
            }
            PDRemoveOldAsset(oldPath);
            // Wait until the action sheet has completed its own dismissal.
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showMessage:@"已恢复默认跳舞小人，启用、大小和速度设置保持不变。"];
            });
        }]];
    [confirmation addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    confirmation.popoverPresentationController.sourceView = self.view;
    confirmation.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                      CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:confirmation animated:YES completion:nil];
}
@end
