// IslandDance — 鹏gg — com.penggg.islanddance
// ARC; SpringBoard only. Link UIKit, QuartzCore, ImageIO, CoreGraphics.
// Verified declarations: donato-fiore/iOS-Runtime-Headers 16.0 + 16.5.
// There is no verified 16.3 dump in this deliverable: probe BOTH real families.
// 16.0 uses MRUSession*, 16.5 uses MRUActivity*. No guessed context enum.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <notify.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <math.h>
#import <string.h>
#import <stdint.h>

static NSString *const IDPrefs = @"/var/mobile/Library/Preferences/com.penggg.islanddance.plist";
static NSString *const IDAssetDir = @"/var/mobile/Library/Preferences/PengIslandDance";
static BOOL IDEnabled = YES, IDUnlocked = NO, IDDisplayOn = NO, IDReady = NO;
static CGFloat IDSize = 26, IDSpeed = 1;
static uint64_t IDGeneration;
static dispatch_queue_t IDDecodeQueue;
static bool IDDidLaunch, IDScanPending;
static uint64_t IDCurrentGeneration(void) { return __atomic_load_n(&IDGeneration, __ATOMIC_RELAXED); }
static uint64_t IDNextGeneration(void) { return __atomic_add_fetch(&IDGeneration, 1, __ATOMIC_RELAXED); }
static char IDStateKey, IDOwnerKey;
static int IDLockToken = -1, IDDisplayToken = -1, IDReloadToken = -1;

static id IDGet(id object, const char *name) {
    SEL selector = sel_registerName(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}
static BOOL IDIs(id object, const char *name) {
    Class cls = objc_lookUpClass(name);
    return object && cls && [object isKindOfClass:cls];
}
static BOOL IDDescendant(UIView *view, UIView *ancestor) {
    for (NSUInteger n = 0; view && n < 32; n++, view = view.superview)
        if (view == ancestor) return YES;
    return NO;
}
static CGFloat IDNumber(id value, CGFloat fallback, CGFloat low, CGFloat high) {
    if (![value respondsToSelector:@selector(doubleValue)]) return fallback;
    double x = [value doubleValue];
    return isfinite(x) ? MAX(low, MIN(high, x)) : fallback;
}

@interface IDAsset : NSObject
@property(nonatomic, copy) NSArray<UIImage *> *frames;
@property(nonatomic, copy) NSArray<NSNumber *> *ends;
@property(nonatomic) NSTimeInterval duration;
@end
@implementation IDAsset
@end
static IDAsset *IDCurrentAsset;

@interface IDOwner : NSObject
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, weak) UIView *trailing;
@end
@implementation IDOwner
@end

@class IDState;
@interface IDDanceView : UIView
@property(nonatomic, strong) UIImage *image;
@property(nonatomic) double phase;
@end
@implementation IDDanceView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
        self.contentMode = UIViewContentModeRedraw;
        self.clipsToBounds = YES;
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    (void)rect;
    if (self.image) {
        CGSize a = self.image.size, b = self.bounds.size;
        if (a.width <= 0 || a.height <= 0) return;
        CGFloat s = MIN(b.width / a.width, b.height / a.height);
        CGRect r = CGRectMake((b.width-a.width*s)/2, (b.height-a.height*s)/2, a.width*s, a.height*s);
        [self.image drawInRect:r];
        return;
    }
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextScaleCTM(c, self.bounds.size.width / 32.0, self.bounds.size.height / 32.0);
    double t = self.phase * 2 * M_PI, sway = sin(t) * 2.1, hop = fabs(sin(t)) * 1.5;
    CGFloat x = 16 + sway, y = 13 - hop;
    CGContextSetRGBStrokeColor(c, .36, 1, .78, 1);
    CGContextSetRGBFillColor(c, .36, 1, .78, 1);
    CGContextSetLineWidth(c, 2.2);
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    CGContextFillEllipseInRect(c, CGRectMake(x-2.8, y-7, 5.6, 5.6));
    CGContextMoveToPoint(c, x, y);
    CGContextAddLineToPoint(c, 16-sway*.4, 21-hop);
    CGContextMoveToPoint(c, x, y+1);
    CGContextAddLineToPoint(c, 9, 15+sin(t)*4);
    CGContextAddLineToPoint(c, 5.5, 10+sin(t)*4);
    CGContextMoveToPoint(c, x, y+1);
    CGContextAddLineToPoint(c, 23, 15-sin(t)*4);
    CGContextAddLineToPoint(c, 26.5, 10-sin(t)*4);
    CGContextMoveToPoint(c, 16-sway*.4, 21-hop);
    CGContextAddLineToPoint(c, 11+sway, 25);
    CGContextAddLineToPoint(c, 8+sway, 29-hop);
    CGContextMoveToPoint(c, 16-sway*.4, 21-hop);
    CGContextAddLineToPoint(c, 21+sway, 25-hop);
    CGContextAddLineToPoint(c, 25+sway, 28);
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
}
@end

@interface IDState : NSObject
@property(nonatomic, weak) UIView *wave;
@property(nonatomic, strong) IDOwner *owner;
@property(nonatomic, strong) IDDanceView *dance;
@property(nonatomic) CGFloat requestedAlpha;
@property(nonatomic) BOOL suppressing, internalAlpha;
@property(nonatomic) NSTimeInterval clock;
@property(nonatomic) NSUInteger frameIndex;
- (BOOL)refresh;
- (void)restore;
- (void)advance:(NSTimeInterval)delta;
@end

@interface IDRuntime : NSObject
@property(nonatomic, strong) NSHashTable<IDState *> *states;
@property(nonatomic, strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval lastTime;
@property(nonatomic) BOOL refreshing;
+ (instancetype)shared;
- (void)refresh;
- (void)tick:(CADisplayLink *)link;
@end

// This is called only for the exact waveform/trailing pair obtained from a
// verified now-playing controller/root. It never discovers views by text/size.
static BOOL IDCompact(IDState *s) {
    UIView *w = s.wave, *trailing = s.owner.trailing;
    if (!w || !trailing || !w.window || w.window != trailing.window ||
        !IDDescendant(w, trailing)) return NO;
    UIViewController *vc = s.owner.controller;
    SEL expanded = sel_registerName("isExpanded");
    if (vc && [vc respondsToSelector:expanded] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(vc, expanded)) return NO;
    UIView *container = nil;
    for (UIView *v = trailing; v; v = v.superview) {
        if (IDIs(v, "SBSystemApertureContainerView")) { container = v; break; }
    }
    // Positive aperture ancestry is mandatory; CC/lock-screen roots fail here.
    // Height guard also rejects expanded presentations when no controller exists.
    if (!container || container.bounds.size.width < 110 ||
        container.bounds.size.height < 15 || container.bounds.size.height > 52 ||
        trailing.bounds.size.width < 2 || trailing.bounds.size.width > 80 ||
        trailing.bounds.size.height < 2 || trailing.bounds.size.height > 52) return NO;
    CGRect box = [w convertRect:w.bounds toView:container];
    // Physical right side, not linguistic trailing (RTL does not change hardware).
    if (CGRectGetMidX(box) <= CGRectGetMidX(container.bounds)) return NO;
    if (!isfinite(box.origin.x) || !isfinite(box.origin.y) ||
        box.size.width < 1 || box.size.height < 1) return NO;
    if (w.hidden || s.requestedAlpha <= .01) return NO;
    for (UIView *v = w.superview; v; v = v.superview)
        if (v.hidden || v.alpha <= .01) return NO;
    return YES;
}

@implementation IDState
- (void)restore {
    [self.dance removeFromSuperview];
    if (self.suppressing) {
        self.suppressing = NO;
        self.internalAlpha = YES;
        self.wave.alpha = self.requestedAlpha;
        self.internalAlpha = NO;
    }
}
- (BOOL)refresh {
    UIView *w = self.wave;
    if (!IDEnabled || !IDUnlocked || !IDDisplayOn || !IDCompact(self)) {
        [self restore];
        return NO;
    }
    if (!self.dance) self.dance = [[IDDanceView alloc] initWithFrame:CGRectZero];
    // Host only in the verified compact trailing accessory, never in the
    // alpha-zero waveform or an arbitrarily small intermediate wrapper.
    UIView *parent = self.owner.trailing;
    if (!parent || parent == w) { [self restore]; return NO; }
    CGRect slot = [w convertRect:w.bounds toView:parent];
    CGRect safe = parent.bounds;
    if (CGRectIsNull(safe) || CGRectIsEmpty(safe) ||
        !isfinite(safe.origin.x) || !isfinite(safe.origin.y) ||
        !isfinite(safe.size.width) || !isfinite(safe.size.height)) { [self restore]; return NO; }
    CGFloat side = MIN(IDSize, MIN(safe.size.width, safe.size.height));
    if (!isfinite(side) || side < 2) { [self restore]; return NO; }
    // Anchor at the original waveform's center, but allow growth throughout
    // the trailing slot. Clamp all four edges inside that dedicated slot.
    CGFloat x = MAX(CGRectGetMinX(safe), MIN(CGRectGetMaxX(safe)-side, CGRectGetMidX(slot)-side/2));
    CGFloat y = MAX(CGRectGetMinY(safe), MIN(CGRectGetMaxY(safe)-side, CGRectGetMidY(slot)-side/2));
    self.dance.frame = CGRectMake(x, y, side, side);
    self.dance.alpha = self.requestedAlpha;
    if (self.dance.superview != parent) [parent addSubview:self.dance];
    if (!self.suppressing || w.alpha != 0) {
        self.suppressing = YES;
        self.internalAlpha = YES;
        w.alpha = 0;
        self.internalAlpha = NO;
    }
    [self advance:0];
    return !IDCurrentAsset || IDCurrentAsset.frames.count > 1;
}
- (void)advance:(NSTimeInterval)delta {
    self.clock += delta * IDSpeed;
    IDAsset *asset = IDCurrentAsset;
    UIImage *image = nil;
    if (asset.frames.count) {
        NSUInteger index = 0;
        if (asset.frames.count > 1 && asset.duration > 0) {
            double t = fmod(self.clock, asset.duration);
            // Original per-frame durations, not UIImage animatedImage's uniform timing.
            NSUInteger low = 0, high = asset.ends.count;
            while (low < high) {
                NSUInteger mid = low + (high-low)/2;
                if (t < asset.ends[mid].doubleValue) high = mid; else low = mid+1;
            }
            index = MIN(low, asset.frames.count-1);
        }
        image = asset.frames[index];
        if (self.dance.image == image) return;
    }
    self.dance.image = image;
    self.dance.phase = self.clock * 1.4;
    [self.dance setNeedsDisplay];
}
- (void)dealloc {
    // associated state is released with its waveform on UIKit's main thread.
    [self.dance removeFromSuperview];
}
@end

@implementation IDRuntime
+ (instancetype)shared {
    static IDRuntime *runtime;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ runtime = [IDRuntime new]; runtime.states = [NSHashTable weakObjectsHashTable]; });
    return runtime;
}
- (void)refresh {
    if (!IDReady || ![NSThread isMainThread] || self.refreshing) return;
    self.refreshing = YES;
    BOOL animate = NO;
    for (IDState *state in self.states.allObjects) animate |= [state refresh];
    if (animate && !self.link) {
        self.lastTime = 0;
        self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        self.link.preferredFramesPerSecond = 30;
        [self.link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    } else if (!animate && self.link) {
        [self.link invalidate]; self.link = nil; self.lastTime = 0;
    }
    self.refreshing = NO;
}
- (void)tick:(CADisplayLink *)link {
    NSTimeInterval delta = self.lastTime ? MAX(0, link.timestamp-self.lastTime) : 0;
    self.lastTime = link.timestamp;
    BOOL animate = NO;
    for (IDState *state in self.states.allObjects) {
        if (!IDEnabled || !IDUnlocked || !IDDisplayOn || !IDCompact(state)) { [state restore]; continue; }
        [state advance:delta];
        animate |= !IDCurrentAsset || IDCurrentAsset.frames.count > 1;
    }
    if (!animate) { [self.link invalidate]; self.link = nil; self.lastTime = 0; }
}
@end

// Decode input is restricted to direct-child managed import files. No URLs,
// directory enumeration, unlimited ImageIO caches, or arbitrary user paths.
// Bound GIF structure before ImageIO enumerates frame tables. The policy is
// identical to prefs: 32 MiB, <=120 frames, <=8192/axis, <=32M canvas pixels.
static BOOL IDPreflightGIF(NSData *data, uint64_t *canvasWidth, uint64_t *canvasHeight) {
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger length = data.length;
    if (length < 6 || (memcmp(b, "GIF87a", 6) && memcmp(b, "GIF89a", 6))) return YES;
    if (length < 13) return NO;
    uint64_t w = b[6] | ((uint64_t)b[7] << 8), h = b[8] | ((uint64_t)b[9] << 8);
    if (!w || !h || w > 8192 || h > 8192) return NO;
    *canvasWidth = w; *canvasHeight = h;
    NSUInteger p = 13, frames = 0;
    if (b[10] & 0x80) p += 3U * (1U << ((b[10] & 7) + 1));
    while (p < length) {
        uint8_t tag = b[p++];
        if (tag == 0x3B) return frames > 0;
        if (tag == 0x21) {
            if (p >= length) return NO;
            p++;
        } else if (tag == 0x2C) {
            if (length-p < 9) return NO;
            uint64_t x = b[p] | ((uint64_t)b[p+1] << 8), y = b[p+2] | ((uint64_t)b[p+3] << 8);
            uint64_t fw = b[p+4] | ((uint64_t)b[p+5] << 8), fh = b[p+6] | ((uint64_t)b[p+7] << 8);
            uint8_t packed = b[p+8]; p += 9;
            if (++frames > 120 || !fw || !fh || x+fw > w || y+fh > h || w*h*frames > 32000000ULL) return NO;
            if (packed & 0x80) p += 3U * (1U << ((packed & 7) + 1));
            if (p >= length) return NO;
            p++;
        } else return NO;
        BOOL ended = NO;
        while (p < length) {
            NSUInteger size = b[p++];
            if (!size) { ended = YES; break; }
            if (size > length-p) return NO;
            p += size;
        }
        if (!ended) return NO;
    }
    return NO;
}

// Accept legacy fixed names and prefs' immutable asset-UUID.{gif,img} files.
// openat + O_NOFOLLOW protects both the managed directory and the leaf file.
static int IDOpenAsset(NSString *path) {
    if (![path isKindOfClass:[NSString class]] ||
        ![path isEqualToString:path.stringByStandardizingPath] ||
        ![path.stringByDeletingLastPathComponent isEqualToString:IDAssetDir]) return -1;
    NSString *name = path.lastPathComponent;
    NSString *stem = name.stringByDeletingPathExtension;
    BOOL ext = [name.pathExtension isEqualToString:@"gif"] || [name.pathExtension isEqualToString:@"img"];
    BOOL legacy = [stem isEqualToString:@"asset"];
    BOOL uuid = [stem hasPrefix:@"asset-"] && stem.length == 42 &&
        [[NSUUID alloc] initWithUUIDString:[stem substringFromIndex:6]] != nil;
    if (!ext || (!legacy && !uuid)) return -1;
    int directory = open(IDAssetDir.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (directory < 0) return -1;
    int fd = openat(directory, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    close(directory);
    return fd;
}

static IDAsset *IDDecode(NSString *path, uint64_t generation) {
    int fd = IDOpenAsset(path);
    if (fd < 0) return nil;
    struct stat st;
    const size_t maxFile = 32 * 1024 * 1024;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 || (uint64_t)st.st_size > maxFile) {
        close(fd); return nil;
    }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
    size_t offset = 0;
    while (offset < data.length) {
        ssize_t n = read(fd, (uint8_t *)data.mutableBytes + offset, data.length-offset);
        if (n <= 0) { close(fd); return nil; }
        offset += (size_t)n;
    }
    close(fd);
    uint64_t canvasWidth = 0, canvasHeight = 0;
    if (!IDPreflightGIF(data, &canvasWidth, &canvasHeight)) return nil;
    NSDictionary *sourceOptions = @{ (__bridge NSString *)kCGImageSourceShouldCache: @NO };
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)sourceOptions);
    if (!source) return nil;
    IDAsset *asset = nil;
    CFStringRef type = CGImageSourceGetType(source);
    BOOL gif = type && CFEqual(type, CFSTR("com.compuserve.gif"));
    size_t count = CGImageSourceGetCount(source);
    if (count == 0 || count > 120 || (!gif && count != 1)) { CFRelease(source); return nil; }
    NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<NSNumber *> *ends = [NSMutableArray arrayWithCapacity:count];
    size_t memory = 0;
    double duration = 0;
    BOOL valid = YES;
    for (size_t i = 0; i < count; i++) {
        @autoreleasepool {
            if (IDCurrentGeneration() != generation) { valid = NO; break; }
            NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, i, NULL));
            id rawWidth = properties[(__bridge NSString *)kCGImagePropertyPixelWidth];
            id rawHeight = properties[(__bridge NSString *)kCGImagePropertyPixelHeight];
            double width = [rawWidth isKindOfClass:[NSNumber class]] ? [rawWidth doubleValue] : 0;
            double height = [rawHeight isKindOfClass:[NSNumber class]] ? [rawHeight doubleValue] : 0;
            if (!isfinite(width) || !isfinite(height) || width < 1 || height < 1 ||
                width > 8192 || height > 8192 || floor(width) != width || floor(height) != height) { valid = NO; break; }
            canvasWidth = MAX(canvasWidth, (uint64_t)width);
            canvasHeight = MAX(canvasHeight, (uint64_t)height);
            if (canvasWidth*canvasHeight*count > 32000000ULL) { valid = NO; break; }
            double delay = .1;
            if (gif) {
                NSDictionary *g = properties[(__bridge NSString *)kCGImagePropertyGIFDictionary];
                NSNumber *n = g[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime] ?: g[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
                // Match prefs/browser convention for absent/zero/tiny GIF delays.
                if (n && isfinite(n.doubleValue) && n.doubleValue >= .02) delay = n.doubleValue;
            }
            NSDictionary *options = @{
                (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
                (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @144,
                (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
                (__bridge NSString *)kCGImageSourceShouldCache: @NO
            };
            CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)options);
            if (!thumbnail) { valid = NO; break; }
            size_t w = CGImageGetWidth(thumbnail), h = CGImageGetHeight(thumbnail);
            size_t bytes = w*h*4;
            if (!w || !h || w > 144 || h > 144 || memory+bytes > 12*1024*1024) {
                CGImageRelease(thumbnail); valid = NO; break;
            }
            CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
            CGContextRef bitmap = CGBitmapContextCreate(NULL, w, h, 8, w*4, color,
                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGColorSpaceRelease(color);
            if (!bitmap) { CGImageRelease(thumbnail); valid = NO; break; }
            CGContextDrawImage(bitmap, CGRectMake(0, 0, w, h), thumbnail);
            CGImageRef decoded = CGBitmapContextCreateImage(bitmap);
            CGContextRelease(bitmap);
            CGImageRelease(thumbnail);
            if (!decoded) { valid = NO; break; }
            UIImage *image = [UIImage imageWithCGImage:decoded scale:1 orientation:UIImageOrientationUp];
            CGImageRelease(decoded);
            if (!image) { valid = NO; break; }
            memory += bytes;
            duration += delay;
            if (!isfinite(duration)) { valid = NO; break; }
            [frames addObject:image];
            [ends addObject:@(duration)];
        }
    }
    if (valid && frames.count == count) {
        asset = [IDAsset new]; asset.frames = frames; asset.ends = ends; asset.duration = duration;
    }
    CFRelease(source);
    return asset;
}

static void IDReload(void) {
    if (!IDReady) return;
    NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:IDPrefs];
    id enabled = p[@"Enabled"];
    IDEnabled = [enabled respondsToSelector:@selector(boolValue)] ? [enabled boolValue] : YES;
    IDSize = IDNumber(p[@"Size"], 26, 12, 48);
    IDSpeed = IDNumber(p[@"Speed"], 1, .25, 3);
    uint64_t generation = IDNextGeneration();
    NSString *path = [p[@"AssetPath"] isKindOfClass:[NSString class]] ? [p[@"AssetPath"] copy] : nil;
    // Drop the previous decoded asset before loading another. Invalid/removed
    // imports revert to the built-in dancer, never to a stale imported picture.
    IDCurrentAsset = nil;
    for (IDState *state in [IDRuntime shared].states.allObjects) {
        state.clock = 0; state.dance.image = nil;
    }
    [[IDRuntime shared] refresh];
    if (!IDEnabled || !path.length) return;
    dispatch_async(IDDecodeQueue, ^{
        @autoreleasepool {
            if (IDCurrentGeneration() != generation) return;
            IDAsset *asset = IDDecode(path, generation);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (IDCurrentGeneration() != generation) return;
                IDCurrentAsset = asset;
                for (IDState *state in [IDRuntime shared].states.allObjects) state.clock = 0;
                [[IDRuntime shared] refresh];
            });
        }
    });
}

static void IDBind(UIView *root, UIViewController *controller) {
    if (!IDReady || !root || ![NSThread isMainThread]) return;
    UIView *trailing = IDGet(root, "trailingView");
    UIView *wave = IDGet(root, "waveformView");
    if (![trailing isKindOfClass:[UIView class]] || !IDIs(wave, "MRUWaveformView")) return;
    IDOwner *owner = objc_getAssociatedObject(root, &IDOwnerKey);
    if (!owner) { owner = [IDOwner new]; objc_setAssociatedObject(root, &IDOwnerKey, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    owner.root = root; owner.trailing = trailing;
    if (controller) owner.controller = controller;
    // The positive descendant check in refresh prevents hiding waveformView
    // while UIKit has reparented it into the expanded header or minimal bubble.
    IDState *state = objc_getAssociatedObject(wave, &IDStateKey);
    if (!state) {
        state = [IDState new]; state.wave = wave; state.requestedAlpha = wave.alpha;
        objc_setAssociatedObject(wave, &IDStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [[IDRuntime shared].states addObject:state];
    }
    state.owner = owner;
    [[IDRuntime shared] refresh];
}

// Local method addition is essential: inherited UIView implementations must
// never be method_setImplementation'd, which would hook every UIView globally.
static void IDReplace(Class cls, SEL selector, id block) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    IMP replacement = imp_implementationWithBlock(block);
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}
static void IDHookVoid(Class cls, const char *name, void (^after)(id)) {
    SEL sel = sel_registerName(name);
    IMP original = class_getMethodImplementation(cls, sel);
    if (!class_getInstanceMethod(cls, sel)) return;
    IDReplace(cls, sel, ^(id object) {
        ((void (*)(id, SEL))original)(object, sel);
        if (IDReady && [NSThread isMainThread]) after(object);
    });
}
static void IDHookVisibility(Class cls, BOOL waveClass) {
    SEL alphaSel = @selector(setAlpha:), hiddenSel = @selector(setHidden:);
    IMP alpha = class_getMethodImplementation(cls, alphaSel);
    IMP hidden = class_getMethodImplementation(cls, hiddenSel);
    IDReplace(cls, alphaSel, ^(UIView *view, CGFloat value) {
        IDState *s = waveClass ? objc_getAssociatedObject(view, &IDStateKey) : nil;
        if (s && !s.internalAlpha) {
            s.requestedAlpha = value;
            ((void (*)(id, SEL, CGFloat))alpha)(view, alphaSel, s.suppressing ? 0 : value);
        } else ((void (*)(id, SEL, CGFloat))alpha)(view, alphaSel, value);
        if (IDReady && (!s || !s.internalAlpha) && [NSThread isMainThread]) [[IDRuntime shared] refresh];
    });
    IDReplace(cls, hiddenSel, ^(UIView *view, BOOL value) {
        ((void (*)(id, SEL, BOOL))hidden)(view, hiddenSel, value);
        if (IDReady && [NSThread isMainThread]) [[IDRuntime shared] refresh];
    });
}

static void IDInstallHooks(void) {
    if (!IDReady) return;
    static NSMutableSet<NSString *> *installed;
    if (!installed) installed = [NSMutableSet set];
    const char *roots[] = { "MRUSessionNowPlayingView", "MRUActivityNowPlayingView" };
    for (size_t i = 0; i < sizeof(roots)/sizeof(roots[0]); i++) {
        const char *name = roots[i];
        Class cls = objc_lookUpClass(name);
        NSString *key = [NSString stringWithUTF8String:name];
        if (!cls || [installed containsObject:key]) continue;
        [installed addObject:key];
        IDHookVoid(cls, "layoutSubviews", ^(id root) { IDBind(root, nil); });
        IDHookVoid(cls, "didMoveToWindow", ^(id root) { IDBind(root, nil); });
        IDHookVoid(cls, "updateVisibilty", ^(id root) { IDBind(root, nil); }); // Apple's spelling.
        IDHookVisibility(cls, NO);
    }
    const char *controllers[] = { "MRUSessionNowPlayingViewController", "MRUActivityNowPlayingViewController" };
    for (size_t i = 0; i < sizeof(controllers)/sizeof(controllers[0]); i++) {
        const char *name = controllers[i];
        Class cls = objc_lookUpClass(name);
        NSString *key = [NSString stringWithUTF8String:name];
        if (!cls || [installed containsObject:key]) continue;
        [installed addObject:key];
        void (^bind)(id) = ^(id object) {
            UIViewController *vc = object;
            UIView *root = IDGet(vc, "viewIfLoaded");
            if (root) IDBind(root, vc); // Never force loadView during startup.
        };
        IDHookVoid(cls, "viewDidLayoutSubviews", bind);
        IDHookVoid(cls, "updateLayout", bind);
        IDHookVoid(cls, "updateWaveformVisibility", bind);
    }
    const char *views[] = { "MRUWaveformView", "MRUSessionAccessoryView", "MRUActivityAccessoryView", "SBSystemApertureContainerView" };
    for (size_t i = 0; i < sizeof(views)/sizeof(views[0]); i++) {
        const char *name = views[i];
        Class cls = objc_lookUpClass(name);
        NSString *key = [NSString stringWithUTF8String:name];
        if (!cls || [installed containsObject:key]) continue;
        [installed addObject:key];
        void (^refresh)(id) = ^(id object) { (void)object; [[IDRuntime shared] refresh]; };
        IDHookVoid(cls, "layoutSubviews", refresh);
        IDHookVoid(cls, "didMoveToWindow", refresh);
        IDHookVoid(cls, "didMoveToSuperview", refresh);
        if (strcmp(name, "MRUWaveformView") == 0) IDHookVoid(cls, "updateLayers", refresh);
        IDHookVisibility(cls, strcmp(name, "MRUWaveformView") == 0);
    }
}

static void IDReadVisibility(void) {
    if (!IDReady) return;
    uint64_t lock = 1, display = 0;
    IDUnlocked = IDLockToken >= 0 && notify_get_state(IDLockToken, &lock) == NOTIFY_STATUS_OK && lock == 0;
    IDDisplayOn = IDDisplayToken >= 0 && notify_get_state(IDDisplayToken, &display) == NOTIFY_STATUS_OK && display != 0;
    [[IDRuntime shared] refresh];
}
static void IDStart(void) {
    if (IDReady) return;
    // Reached after UIApplicationDidFinishLaunchingNotification, never in ctor.
    if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    IDReady = YES;
    IDDecodeQueue = dispatch_queue_create("com.penggg.islanddance.decode", DISPATCH_QUEUE_SERIAL);
    IDInstallHooks();
    IDReadVisibility();
    IDReload();
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
        object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            (void)note; IDNextGeneration(); IDCurrentAsset = nil;
            for (IDState *state in [IDRuntime shared].states.allObjects) state.dance.image = nil;
            [[IDRuntime shared] refresh];
        }];
    // Bounded retries for bundles whose ObjC classes are registered after launch.
    const int delays[] = { 1, 3, 10, 30 };
    for (size_t i = 0; i < sizeof(delays)/sizeof(delays[0]); i++) {
        int seconds = delays[i];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)seconds*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ IDInstallHooks(); });
    }
}
static void IDImageAdded(const struct mach_header *header, intptr_t slide) {
    (void)header; (void)slide;
    // dyld callback: no ObjC messaging, UIKit, class enumeration, or loader work.
    if (!__atomic_load_n(&IDDidLaunch, __ATOMIC_RELAXED) ||
        __atomic_exchange_n(&IDScanPending, true, __ATOMIC_RELAXED)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        __atomic_store_n(&IDScanPending, false, __ATOMIC_RELAXED);
        IDInstallHooks();
    });
}
__attribute__((constructor)) static void IDInitialize(void) {
    // Foundation notification registration + Darwin dispatch registrations only.
    // In particular: NO UIScreen, UIApplication singleton, image, font, color,
    // UIView, CADisplayLink, preference loading, or UI resource access here.
    @autoreleasepool {
        [[NSNotificationCenter defaultCenter] addObserverForName:@"UIApplicationDidFinishLaunchingNotification"
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                (void)note;
                __atomic_store_n(&IDDidLaunch, true, __ATOMIC_RELAXED);
                dispatch_async(dispatch_get_main_queue(), ^{ IDStart(); });
            }];
        notify_register_dispatch("com.penggg.islanddance/Reload", &IDReloadToken,
            dispatch_get_main_queue(), ^(int token) { (void)token; IDReload(); });
        notify_register_dispatch("com.apple.springboard.lockstate", &IDLockToken,
            dispatch_get_main_queue(), ^(int token) { (void)token; IDReadVisibility(); });
        notify_register_dispatch("com.apple.iokit.hid.displayStatus", &IDDisplayToken,
            dispatch_get_main_queue(), ^(int token) { (void)token; IDReadVisibility(); });
        _dyld_register_func_for_add_image(IDImageAdded);
    }
}
