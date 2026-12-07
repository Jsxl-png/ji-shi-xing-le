#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import "IDShared.h"

// Private selectors are read-only and capability-gated. Never change icon/model/layout.
static id IDObject(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    return object && [object respondsToSelector:sel] ? ((id(*)(id,SEL))objc_msgSend)(object,sel) : nil;
}
static BOOL IDBool(id object, NSString *name, BOOL fallback) {
    SEL sel = NSSelectorFromString(name);
    return object && [object respondsToSelector:sel] ? ((BOOL(*)(id,SEL))objc_msgSend)(object,sel) : fallback;
}
static double IDNumber(CFStringRef key, double fallback, double low, double high) {
    CFPropertyListRef raw = CFPreferencesCopyValue(key, ID_PREFS_DOMAIN, CFSTR("mobile"), kCFPreferencesAnyHost);
    double value = fallback;
    if (raw && CFGetTypeID(raw) == CFNumberGetTypeID()) CFNumberGetValue((CFNumberRef)raw,kCFNumberDoubleType,&value);
    if (raw) CFRelease(raw);
    return isfinite(value) ? fmax(low,fmin(high,value)) : fallback;
}
static BOOL IDPreference(CFStringRef key) {
    CFPropertyListRef raw = CFPreferencesCopyValue(key, ID_PREFS_DOMAIN, CFSTR("mobile"), kCFPreferencesAnyHost);
    BOOL value = raw && CFGetTypeID(raw) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)raw);
    if (raw) CFRelease(raw);
    return value;
}
static CGPoint IDPoint(CGFloat x, CGFloat y) { return CGPointMake(x,y); }
static CGPoint IDMix(CGPoint a, CGPoint b, CGFloat t) { return IDPoint(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t); }
static CGPoint IDBone(CGPoint p, CGFloat length, CGFloat angle) { return IDPoint(p.x+sin(angle)*length,p.y+cos(angle)*length); }
static BOOL IDFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width>0 && rect.size.height>0 && rect.size.width<=16384 && rect.size.height<=16384;
}
static BOOL IDFiniteGeometry(CGRect bounds, UIEdgeInsets insets) {
    return IDFiniteRect(bounds) && isfinite(insets.top) && isfinite(insets.bottom) &&
        isfinite(insets.left) && isfinite(insets.right) && insets.top>=0 && insets.bottom>=0 &&
        insets.left>=0 && insets.right>=0 && insets.top+insets.bottom<bounds.size.height &&
        insets.left+insets.right<bounds.size.width;
}
// Only a manual request has a finite retry lease; duplicate events never renew it.
static const CFTimeInterval IDStartWaitLimit=12.0;
static const NSUInteger IDStartAttemptLimit=30;
static const CFTimeInterval IDStartRetryDelay=0.4;

@class IDDanceController;
@interface IDStage : UIView
@property(nonatomic,strong) CAGradientLayer *backdrop;
@property(nonatomic,strong) UIButton *closeButton;
@property(nonatomic,copy) void (^onClose)(void);
@property(nonatomic,copy) void (^onDetach)(void);
@end
@implementation IDStage
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        self.clipsToBounds=YES;
        // Opaque synthetic blurred-wallpaper-like backdrop: no widget/private screen capture.
        self.backgroundColor=[UIColor colorWithRed:0.04 green:0.09 blue:0.13 alpha:1];
        _backdrop=[CAGradientLayer layer];
        _backdrop.colors=@[(id)[UIColor colorWithRed:0.24 green:0.47 blue:0.54 alpha:1].CGColor,
                           (id)[UIColor colorWithRed:0.14 green:0.25 blue:0.28 alpha:1].CGColor,
                           (id)[UIColor colorWithRed:0.025 green:0.05 blue:0.10 alpha:1].CGColor];
        _backdrop.locations=@[@0,@0.48,@1];
        [self.layer addSublayer:_backdrop];
        _closeButton=[UIButton buttonWithType:UIButtonTypeSystem];
        [_closeButton setTitle:@"停止跳舞 · 关闭" forState:UIControlStateNormal];
        [_closeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        _closeButton.backgroundColor=[UIColor colorWithWhite:0 alpha:0.65];
        _closeButton.layer.cornerRadius=24;
        _closeButton.titleLabel.font=[UIFont boldSystemFontOfSize:17];
        _closeButton.accessibilityLabel=@"停止桌面图标跳舞并恢复桌面";
        [_closeButton addTarget:self action:@selector(close:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_closeButton];
        self.accessibilityViewIsModal=YES;
        self.accessibilityLabel=@"桌面图标人形舞蹈";
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!IDFiniteGeometry(self.bounds,self.safeAreaInsets)) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _backdrop.frame=self.bounds; [CATransaction commit];
    CGFloat width=MIN(260,MAX(160,self.bounds.size.width-48));
    _closeButton.frame=CGRectMake((self.bounds.size.width-width)/2,
        MAX(0,self.bounds.size.height-self.safeAreaInsets.bottom-76),width,48);
}
- (void)close:(id)sender { if (_onClose) _onClose(); }
- (BOOL)accessibilityPerformEscape { if (_onClose) _onClose(); return YES; }
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window && _onDetach) _onDetach(); }
@end

@interface IDDanceController : NSObject
@property(nonatomic,weak) UIViewController *home;
@property(nonatomic) BOOL homeVisible;
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL autoStart;
@property(nonatomic) BOOL requested;
@property(nonatomic) BOOL manualRequest;
@property(nonatomic) BOOL userStopped;
@property(nonatomic) BOOL bootstrapped;
@property(nonatomic) BOOL stopping;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL startPending;
@property(nonatomic) CFTimeInterval startDeadline;
@property(nonatomic) NSUInteger startAttempts;
@property(nonatomic) CGFloat speed;
@property(nonatomic) CGFloat scale;
@property(nonatomic,strong) IDStage *stage;
@property(nonatomic,strong) CADisplayLink *displayLink;
@property(nonatomic,strong) NSArray<UIImage *> *snapshots;
@property(nonatomic,strong) NSArray<CALayer *> *tiles;
@property(nonatomic) CFTimeInterval lastTime;
@property(nonatomic) CFTimeInterval startedAt;
@property(nonatomic) double phase;
@property(nonatomic) NSUInteger frameCounter;
@property(nonatomic) CGRect startingBounds;
+ (instancetype)shared;
- (void)bootstrap;
- (void)preferencesChanged;
- (void)manualStart;
- (void)stopExplicitly:(BOOL)explicitStop;
- (void)homeAppeared:(UIViewController *)home;
- (void)homeDisappeared:(UIViewController *)home;
- (void)scheduleStart;
- (void)tick:(CADisplayLink *)link;
@end

// Only evaluated on the main thread after lifecycle initialization.
static BOOL IDLocked(void) {
    id manager=IDObject((id)objc_getClass("SBLockScreenManager"),@"sharedInstance");
    return IDBool(manager,@"isUILocked",YES); // Unknown lock API fails closed.
}
@implementation IDDanceController
+ (instancetype)shared {
    NSAssert(NSThread.isMainThread,@"IconDance main-thread only");
    static IDDanceController *controller;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controller=[IDDanceController new]; });
    return controller;
}
- (void)bootstrap {
    if (_bootstrapped) return;
    _bootstrapped=YES;
    [self preferencesChanged];
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationWillTerminateNotification,UIApplicationDidReceiveMemoryWarningNotification,
         UIAccessibilityReduceMotionStatusDidChangeNotification,UIAccessibilityVoiceOverStatusDidChangeNotification,
         UIApplicationWillChangeStatusBarOrientationNotification]) {
        [nc addObserver:self selector:@selector(unsafeNotification:) name:name object:nil];
    }
    for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,
         UIApplicationWillEnterForegroundNotification,UIApplicationDidBecomeActiveNotification,
         UIWindowDidBecomeKeyNotification,UIWindowDidResignKeyNotification]) {
        [nc addObserver:self selector:@selector(visibilityNotification:) name:name object:nil];
    }
}
- (void)unsafeNotification:(NSNotification *)notification {
    if (NSThread.isMainThread) [self stopExplicitly:NO];
    else dispatch_async(dispatch_get_main_queue(),^{ [self stopExplicitly:NO]; });
}
- (BOOL)pendingSafetyAllowsStart {
    if (!_enabled || IDLocked() || UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsVoiceOverRunning() ||
        _home.presentedViewController) return NO;
    id controller=IDObject((id)objc_getClass("SBIconController"),@"sharedInstance");
    id manager=IDObject(controller,@"iconManager");
    return manager && !IDBool(manager,@"isEditing",YES) && !IDBool(controller,@"isShowingHomeScreenOverlay",NO);
}
- (void)visibilityNotification:(NSNotification *)notification {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ [self visibilityNotification:notification]; }); return;
    }
    BOOL windowEvent=[notification.name isEqualToString:UIWindowDidBecomeKeyNotification] ||
        [notification.name isEqualToString:UIWindowDidResignKeyNotification];
    // A foreign key window is never evidence that Home became visible. Do not set homeVisible here.
    if (windowEvent && (!_home.isViewLoaded || notification.object!=_home.view.window)) return;
    BOOL losing=[notification.name isEqualToString:UIApplicationWillResignActiveNotification] ||
        [notification.name isEqualToString:UIApplicationDidEnterBackgroundNotification] ||
        [notification.name isEqualToString:UIWindowDidResignKeyNotification];
    if (losing && (!_requested || !_manualRequest || _stage || ![self pendingSafetyAllowsStart])) {
        [self stopExplicitly:NO]; return;
    }
    if (_requested && _manualRequest) [self scheduleStart];
}
- (BOOL)safeHome {
    UIViewController *home=_home;
    if (!_bootstrapped || !_enabled || !_homeVisible || !home.isViewLoaded || !home.view.window ||
        home.view.window.hidden || home.view.hidden || home.view.alpha<0.99 ||
        !home.view.window.isKeyWindow || home.presentedViewController ||
        !IDFiniteGeometry(home.view.bounds,home.view.safeAreaInsets) ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsVoiceOverRunning() || IDLocked()) return NO;
    id controller=IDObject((id)objc_getClass("SBIconController"),@"sharedInstance");
    id manager=IDObject(controller,@"iconManager");
    if (!manager || IDBool(manager,@"isEditing",YES)) return NO;
    // Additional overlays such as search/app library must not be covered.
    if (IDBool(controller,@"isShowingHomeScreenOverlay",NO)) return NO;
    return YES;
}
- (void)preferencesChanged {
    if (!CFPreferencesSynchronize(ID_PREFS_DOMAIN, CFSTR("mobile"), kCFPreferencesAnyHost)) {
        _enabled=NO; _autoStart=NO;
        [self stopExplicitly:NO]; // Fail closed; never run from stale values.
        return;
    }
    BOOL wasEnabled=_enabled;
    BOOL oldAuto=_autoStart;
    CGFloat oldSpeed=_speed,oldScale=_scale;
    _enabled=IDPreference(ID_KEY_ENABLED);
    _autoStart=IDPreference(ID_KEY_AUTOSTART);
    _speed=IDNumber(ID_KEY_SPEED,ID_DEFAULT_SPEED,ID_MIN_SPEED,ID_MAX_SPEED);
    _scale=IDNumber(ID_KEY_SCALE,ID_DEFAULT_SCALE,ID_MIN_SCALE,ID_MAX_SCALE);
    if (!_enabled) { [self stopExplicitly:NO]; _userStopped=NO; return; }
    if (_stage && (oldSpeed!=_speed || oldScale!=_scale)) [self stopExplicitly:NO];
    if (!_autoStart && !_manualRequest && _requested) [self stopExplicitly:NO];
    if ((!wasEnabled || (!oldAuto && _autoStart)) && _autoStart && !_userStopped) {
        _requested=YES; [self scheduleStart];
    }
}
- (void)manualStart {
    [self bootstrap];
    // Start cannot bypass Enabled, including an out-of-order Darwin delivery.
    [self preferencesChanged];
    if (!_enabled) return;
    _userStopped=NO;
    if (_stage) return;
    if (!_requested || !_manualRequest) {
        ++_generation; _startPending=NO; _startAttempts=0;
        _startDeadline=CACurrentMediaTime()+IDStartWaitLimit;
    }
    _manualRequest=YES; _requested=YES; [self scheduleStart];
}
- (void)homeAppeared:(UIViewController *)home {
    [self bootstrap]; _home=home; _homeVisible=YES;
    if (_autoStart && !_userStopped && !_stage && !_manualRequest) _requested=YES;
    [self scheduleStart];
}
- (void)homeDisappeared:(UIViewController *)home {
    if (_home!=home) return;
    _homeVisible=NO;
    // A running overlay must go away. Only an unconsumed, bounded manual lease survives
    // ordinary Home disappearance; page/edit/launch/folder/rotation/lock hooks still cancel it.
    if (_requested && _manualRequest && !_stage && [self pendingSafetyAllowsStart]) [self scheduleStart];
    else [self stopExplicitly:NO];
}
- (void)scheduleStart {
    NSAssert(NSThread.isMainThread,@"IconDance scheduling main-thread only");
    if (!_requested || !_enabled || _stage) return;
    if (_manualRequest && (CACurrentMediaTime()>=_startDeadline || _startAttempts>=IDStartAttemptLimit)) {
        [self stopExplicitly:YES]; return; // Timeout is latched, not renewed by visibility/AutoStart.
    }
    if (_startPending || (!_manualRequest && !_homeVisible)) return;
    NSUInteger token=_generation;
    _startPending=YES;
    __weak IDDanceController *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(IDStartRetryDelay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        IDDanceController *self=weakSelf;
        // A stale callback must not clear the pending flag belonging to a newer Start.
        if (!self || token!=self.generation) return;
        self.startPending=NO;
        if (!self.requested || !self.enabled || self.stage) return;
        if (self.manualRequest) {
            if (CACurrentMediaTime()>=self.startDeadline || self.startAttempts>=IDStartAttemptLimit) {
                [self stopExplicitly:YES]; return;
            }
            ++self.startAttempts;
            if (![self pendingSafetyAllowsStart]) { [self stopExplicitly:NO]; return; }
        }
        if ([self safeHome]) [self beginDance];
        else if (self.manualRequest) [self scheduleStart];
        else [self stopExplicitly:NO]; // AutoStart remains appearance-driven, not a perpetual retry.
    });
}
- (void)stopExplicitly:(BOOL)explicitStop {
    NSAssert(NSThread.isMainThread,@"IconDance teardown main-thread only");
    if (_stopping) return;
    _stopping=YES; ++_generation; _requested=NO; _manualRequest=NO;
    _startPending=NO; _startDeadline=0; _startAttempts=0;
    if (explicitStop) _userStopped=YES;
    [_displayLink invalidate]; _displayLink=nil;
    _stage.onDetach=nil; _stage.onClose=nil;
    [_stage removeFromSuperview]; _stage=nil;
    _tiles=nil; _snapshots=nil; _lastTime=0; _phase=0; _frameCounter=0;
    _stopping=NO;
}
// Bounded DFS: visible application icon art only; never labels, badges, widgets or folders.
- (NSArray<UIImage *> *)collectIcons:(UIView *)root {
    Class iconClass=objc_getClass("SBIconView");
    if (!iconClass) return @[];
    NSMutableArray<UIView *> *stack=[NSMutableArray arrayWithObject:root];
    NSMutableArray<UIImage *> *images=[NSMutableArray array];
    NSUInteger visited=0;
    while (stack.count && visited++<2048 && images.count<32) {
        UIView *view=stack.lastObject; [stack removeLastObject];
        if (view==_stage || view.hidden || view.alpha<0.9 || !view.window) continue;
        CGRect visibleRect=[view convertRect:view.bounds toView:root];
        if (!CGRectIntersectsRect(root.bounds,visibleRect)) continue;
        if ([view isKindOfClass:iconClass]) {
            id icon=IDObject(view,@"icon");
            if (!IDBool(icon,@"isApplicationIcon",NO)) continue;
            UIView *art=IDObject(view,@"_iconImageView");
            if (![art isKindOfClass:UIView.class] || art.hidden || art.alpha<0.9 ||
                !IDFiniteRect(art.bounds) || art.bounds.size.width<8 || art.bounds.size.height<8 ||
                art.bounds.size.width>180 || art.bounds.size.height>180) continue;
            CGRect rect=[art convertRect:art.bounds toView:root];
            if (!CGRectContainsRect(CGRectInset(root.bounds,2,2),rect)) continue;
            BOOL clipped=NO;
            for (UIView *parent=art.superview;parent && parent!=root;parent=parent.superview) {
                if (parent.hidden || parent.alpha<0.9 ||
                    (parent.clipsToBounds && !CGRectContainsRect(parent.bounds,[art convertRect:art.bounds toView:parent]))) {
                    clipped=YES; break;
                }
                if ([parent isKindOfClass:UIScrollView.class]) {
                    UIScrollView *scroll=(UIScrollView *)parent;
                    if (scroll.dragging || scroll.decelerating || scroll.tracking) { clipped=YES; break; }
                }
            }
            if (clipped) continue;
            UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
            format.scale=1; format.opaque=NO;
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64,64) format:format];
            UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                CGContextScaleCTM(context.CGContext,64/art.bounds.size.width,64/art.bounds.size.height);
                CGContextTranslateCTM(context.CGContext,-art.bounds.origin.x,-art.bounds.origin.y);
                [art.layer renderInContext:context.CGContext];
            }];
            if (image.CGImage) [images addObject:image];
            continue;
        }
        // Reverse traversal so the first page's art follows stable view order.
        for (UIView *child in view.subviews.reverseObjectEnumerator) {
            if (stack.count>=2048) break;
            [stack addObject:child];
        }
    }
    return images;
}
- (void)beginDance {
    if (_stage || ![self safeHome]) return;
    UIView *host=_home.view;
    NSArray<UIImage *> *images=[self collectIcons:host];
    if (images.count<4 || ![self safeHome]) { [self stopExplicitly:YES]; return; }
    _snapshots=images;
    _stage=[[IDStage alloc] initWithFrame:host.bounds];
    __weak IDDanceController *weakSelf=self;
    _stage.onClose=^{ [weakSelf stopExplicitly:YES]; };
    _stage.onDetach=^{ [weakSelf stopExplicitly:NO]; };
    NSMutableArray<CALayer *> *tiles=[NSMutableArray arrayWithCapacity:114];
    for (NSUInteger index=0;index<114;index++) {
        CALayer *tile=[CALayer layer];
        tile.contents=(id)images[index%images.count].CGImage;
        tile.contentsGravity=kCAGravityResizeAspect;
        tile.magnificationFilter=kCAFilterLinear;
        tile.masksToBounds=YES;
        [_stage.layer addSublayer:tile]; [tiles addObject:tile];
    }
    _tiles=tiles;
    // Keep close control above all tiles (UIView layers otherwise preceded the tiles).
    [_stage bringSubviewToFront:_stage.closeButton];
    _startingBounds=host.bounds; _phase=0; _lastTime=0; _frameCounter=0;
    _startedAt=CACurrentMediaTime();
    [host addSubview:_stage]; [_stage setNeedsLayout]; [_stage layoutIfNeeded];
    ++_generation; _requested=NO; _manualRequest=NO;
    _startPending=NO; _startDeadline=0; _startAttempts=0;
    _displayLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    _displayLink.preferredFramesPerSecond=30;
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)place:(CGPoint)point index:(NSUInteger *)index unit:(CGFloat)unit center:(CGPoint)center size:(CGFloat)size {
    if (*index>=_tiles.count) return;
    CALayer *tile=_tiles[(*index)++];
    tile.bounds=CGRectMake(0,0,size,size);
    tile.position=IDPoint(center.x+point.x*unit,center.y+point.y*unit);
    tile.cornerRadius=size*0.22;
}
- (void)lineFrom:(CGPoint)a to:(CGPoint)b count:(NSUInteger)count index:(NSUInteger *)index unit:(CGFloat)unit center:(CGPoint)center size:(CGFloat)size {
    for (NSUInteger n=0;n<count;n++)
        [self place:IDMix(a,b,(CGFloat)n/(count-1)) index:index unit:unit center:center size:size];
}
- (void)tick:(CADisplayLink *)link {
    @autoreleasepool {
        if (!_stage || ![self safeHome] || _stage.superview!=_home.view ||
            !CGRectEqualToRect(_startingBounds,_home.view.bounds) || !_stage.window) {
            [self stopExplicitly:NO]; return;
        }
        if (!isfinite(link.timestamp) || !isfinite(_startedAt) || !isfinite(_lastTime) || !isfinite(_phase) ||
            !isfinite(_speed) || !isfinite(_scale) || !IDFiniteGeometry(_stage.bounds,_stage.safeAreaInsets)) {
            [self stopExplicitly:NO]; return;
        }
        // 60-second hard cap; manual stop is latched against AutoStart.
        if (link.timestamp-_startedAt>=60.0 || ++_frameCounter>1800) { [self stopExplicitly:YES]; return; }
        CFTimeInterval delta=_lastTime ? MIN(0.1,MAX(0,link.timestamp-_lastTime)) : 1.0/30.0;
        _lastTime=link.timestamp; _phase+=delta*_speed*2.7;
        double t=_phase;
        CGFloat w=_stage.bounds.size.width,h=_stage.bounds.size.height;
        CGFloat usable=h-_stage.safeAreaInsets.top-_stage.safeAreaInsets.bottom-100;
        if (w<160 || usable<200) { [self stopExplicitly:NO]; return; }
        CGFloat unit=MIN(w/4.4,usable/5.4)*_scale;
        unit=MIN(unit,MIN(w/3.6,usable/4.5));
        CGFloat size=MAX(6,unit*0.165);
        CGPoint center=IDPoint(w*0.5,_stage.safeAreaInsets.top+usable*0.51);
        CGFloat lean=0.10*sin(t*0.5),bob=0.035*sin(t*2);
        CGPoint neck=IDPoint(lean,-0.90+bob),hip=IDPoint(-lean*0.5,0.10+bob);
        CGPoint leftShoulder=IDPoint(neck.x-0.34,neck.y+0.03);
        CGPoint rightShoulder=IDPoint(neck.x+0.34,neck.y+0.03);
        // Outward upper-arm lift, independently bending elbows. No rigid wiggle effect.
        CGPoint leftElbow=IDBone(leftShoulder,0.64,-0.40-0.65*(0.5+0.5*sin(t)));
        CGPoint rightElbow=IDBone(rightShoulder,0.64,0.40+0.65*(0.5+0.5*sin(t+M_PI)));
        CGPoint leftHand=IDBone(leftElbow,0.60,-0.18+0.90*sin(t+0.65));
        CGPoint rightHand=IDBone(rightElbow,0.60,0.18+0.90*sin(t+M_PI+0.65));
        CGPoint leftHip=IDPoint(hip.x-0.15,hip.y),rightHip=IDPoint(hip.x+0.15,hip.y);
        CGPoint leftKnee=IDBone(leftHip,0.77,-0.20+0.22*sin(t+0.3));
        CGPoint rightKnee=IDBone(rightHip,0.77,0.20+0.22*sin(t+M_PI+0.3));
        CGPoint leftFoot=IDBone(leftKnee,0.73,-0.14+0.32*sin(t+0.9));
        CGPoint rightFoot=IDBone(rightKnee,0.73,0.14+0.32*sin(t+M_PI+0.9));
        NSUInteger index=0;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        for (NSUInteger n=0;n<20;n++) {
            CGFloat angle=n*2*M_PI/20;
            [self place:IDPoint(neck.x+0.31*cos(angle),neck.y-0.38+0.32*sin(angle))
                  index:&index unit:unit center:center size:size];
        }
        [self lineFrom:leftShoulder to:rightShoulder count:10 index:&index unit:unit center:center size:size];
        [self lineFrom:neck to:hip count:12 index:&index unit:unit center:center size:size];
        [self lineFrom:leftShoulder to:leftElbow count:8 index:&index unit:unit center:center size:size];
        [self lineFrom:leftElbow to:leftHand count:8 index:&index unit:unit center:center size:size];
        [self lineFrom:rightShoulder to:rightElbow count:8 index:&index unit:unit center:center size:size];
        [self lineFrom:rightElbow to:rightHand count:8 index:&index unit:unit center:center size:size];
        [self lineFrom:leftHip to:leftKnee count:10 index:&index unit:unit center:center size:size];
        [self lineFrom:leftKnee to:leftFoot count:10 index:&index unit:unit center:center size:size];
        [self lineFrom:rightHip to:rightKnee count:10 index:&index unit:unit center:center size:size];
        [self lineFrom:rightKnee to:rightFoot count:10 index:&index unit:unit center:center size:size];
        [CATransaction commit];
    }
}
@end

static void IDOnMain(dispatch_block_t work) {
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(),work);
}
static void IDStopForTransition(void) { IDOnMain(^{ [[IDDanceController shared] stopExplicitly:NO]; }); }
static void IDDarwin(CFNotificationCenterRef center, void *observer, CFStringRef name,
                     const void *object, CFDictionaryRef userInfo) {
    BOOL stop=CFEqual(name,ID_STOP_NOTIFICATION);
    BOOL start=CFEqual(name,ID_START_NOTIFICATION);
    // Darwin callbacks can arrive on an arbitrary thread. No UIKit on that thread.
    IDOnMain(^{
        IDDanceController *controller=[IDDanceController shared];
        if (stop) [controller stopExplicitly:YES];
        else if (start) [controller manualStart];
        else [controller preferencesChanged];
    });
}

%group IDHomeHooks
%hook SBHomeScreenViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    IDOnMain(^{ [[IDDanceController shared] homeAppeared:(UIViewController *)self]; });
}
- (void)viewWillDisappear:(BOOL)animated {
    IDOnMain(^{ [[IDDanceController shared] homeDisappeared:(UIViewController *)self]; });
    %orig;
}
- (void)viewDidDisappear:(BOOL)animated {
    IDOnMain(^{ [[IDDanceController shared] homeDisappeared:(UIViewController *)self]; });
    %orig;
}
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id)coordinator {
    IDStopForTransition(); %orig;
}
%end
%end
%group IDEditHooks
%hook SBHIconManager
- (void)setEditing:(BOOL)editing { if (editing) IDStopForTransition(); %orig; }
%end
%end
%group IDFeedbackHooks
%hook SBHIconManager
// MTACS iOS17 dump declares an object, not NSInteger; install only for exact ABI.
- (void)setEditing:(BOOL)editing withFeedbackBehavior:(id)behavior {
    if (editing) IDStopForTransition(); %orig;
}
%end
%end
%group IDPageHooks
%hook SBIconScrollView
- (void)setContentOffset:(CGPoint)offset {
    // Stop BEFORE page content moves; no delegate replacement or gesture interference.
    if (!CGPointEqualToPoint(((UIScrollView *)self).contentOffset,offset)) IDStopForTransition();
    %orig;
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    if (!CGPointEqualToPoint(((UIScrollView *)self).contentOffset,offset)) IDStopForTransition();
    %orig;
}
%end
%end
%group IDLockHooks
%hook SBLockScreenManager
- (void)lockUIFromSource:(int)source withOptions:(id)options {
    IDStopForTransition(); %orig;
}
- (void)lockUIFromSource:(int)source withOptions:(id)options completion:(id)completion {
    IDStopForTransition(); %orig;
}
%end
%end
%group IDTransitionHooks
%hook SBIconController
- (void)iconManager:(id)manager willPrepareIconViewForLaunch:(id)iconView {
    IDStopForTransition(); %orig;
}
- (void)rootFolderController:(id)controller transitionWillBegin:(id)transition {
    IDStopForTransition(); %orig;
}
- (void)iconManager:(id)manager willOpenFolder:(id)folder {
    IDStopForTransition(); %orig;
}
%end
%end

static BOOL IDFeedbackHasObjectABI(void) {
    Method method=class_getInstanceMethod(objc_getClass("SBHIconManager"),
        sel_registerName("setEditing:withFeedbackBehavior:"));
    if (!method || method_getNumberOfArguments(method)!=4) return NO;
    char result[8]={0},editing[8]={0},feedback[8]={0};
    method_getReturnType(method,result,sizeof(result));
    method_getArgumentType(method,2,editing,sizeof(editing));
    method_getArgumentType(method,3,feedback,sizeof(feedback));
    return result[0]=='v' && (editing[0]=='B' || editing[0]=='c') && feedback[0]=='@';
}

%ctor {
    // Hook registration and CF notification setup only. No mainScreen/window/view,
    // controller singleton, preferences-driven drawing, or UIKit work at dylib load.
    @autoreleasepool {
        if (objc_getClass("SBHomeScreenViewController")) { %init(IDHomeHooks); }
        if (objc_getClass("SBHIconManager")) { %init(IDEditHooks); }
        if (IDFeedbackHasObjectABI()) { %init(IDFeedbackHooks); }
        if (objc_getClass("SBIconScrollView")) { %init(IDPageHooks); }
        if (objc_getClass("SBLockScreenManager")) { %init(IDLockHooks); }
        if (objc_getClass("SBIconController")) { %init(IDTransitionHooks); }
        CFNotificationCenterRef center=CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center,NULL,IDDarwin,ID_PREFS_CHANGED,NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center,NULL,IDDarwin,ID_START_NOTIFICATION,NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center,NULL,IDDarwin,ID_STOP_NOTIFICATION,NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
