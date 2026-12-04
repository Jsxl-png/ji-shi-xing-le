#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <mach/mach.h>

typedef CGImageRef (*PMCapture)(void);
typedef CFTypeRef (*PMSurfaceCreate)(CFDictionaryRef);
typedef int (*PMSurfaceLock)(CFTypeRef, uint32_t, uint32_t *);
typedef void *(*PMSurfaceBase)(CFTypeRef);
typedef void (*PMRenderDisplay)(mach_port_t, CFStringRef, CFTypeRef, int, int);
static PMSurfaceCreate PMCreate;
static PMSurfaceLock PMLockSurface, PMUnlockSurface;
static PMSurfaceBase PMBase;
static PMRenderDisplay PMRender;
static BOOL PMIsLocked(void) {
    Class cls=NSClassFromString(@"SBLockScreenManager");
    SEL shared=NSSelectorFromString(@"sharedInstance"), locked=NSSelectorFromString(@"isUILocked");
    if (![cls respondsToSelector:shared]) return YES;
    id manager=((id (*)(id,SEL))objc_msgSend)(cls,shared);
    if (![manager respondsToSelector:locked]) return YES;
    return ((BOOL (*)(id,SEL))objc_msgSend)(manager,locked);
}
static CGImageRef PMRenderCapture(void) {
    if(!PMCreate||!PMRender||!PMLockSurface||!PMUnlockSurface||!PMBase) return NULL;
    CGSize size=UIScreen.mainScreen.nativeBounds.size;
    size_t width=(size_t)size.width,height=(size_t)size.height;
    size_t row=(width*4+63)&~(size_t)63;
    NSDictionary *options=@{@"IOSurfaceWidth":@(width),@"IOSurfaceHeight":@(height),@"IOSurfaceBytesPerElement":@4,@"IOSurfaceBytesPerRow":@(row),@"IOSurfaceAllocSize":@(row*height),@"IOSurfacePixelFormat":@(0x42475241)};
    CFTypeRef surface=PMCreate((__bridge CFDictionaryRef)options);
    if(!surface) return NULL;
    PMRender(0,CFSTR("LCD"),surface,0,0);
    CGImageRef result=NULL;
    if(PMLockSurface(surface,1,NULL)==0){
        void *base=PMBase(surface);
        CGColorSpaceRef color=CGColorSpaceCreateDeviceRGB();
        NSData *bytes=base?[NSData dataWithBytes:base length:row*height]:nil;
        CGDataProviderRef provider=bytes?CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes):NULL;
        if(provider){ result=CGImageCreate(width,height,8,32,row,color,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst,provider,NULL,NO,kCGRenderingIntentDefault); CGDataProviderRelease(provider); }
        CGColorSpaceRelease(color);
        PMUnlockSurface(surface,1,NULL);
    }
    CFRelease(surface);
    return result;
}
static PMCapture PMFindCapture(void) {
    PMCapture capture=(PMCapture)dlsym(RTLD_DEFAULT,"UIGetScreenImage");
    if(capture) return capture;
    dlopen("/System/Library/Frameworks/IOSurface.framework/IOSurface",RTLD_LAZY);
    PMCreate=(PMSurfaceCreate)dlsym(RTLD_DEFAULT,"IOSurfaceCreate");
    PMLockSurface=(PMSurfaceLock)dlsym(RTLD_DEFAULT,"IOSurfaceLock");
    PMUnlockSurface=(PMSurfaceLock)dlsym(RTLD_DEFAULT,"IOSurfaceUnlock");
    PMBase=(PMSurfaceBase)dlsym(RTLD_DEFAULT,"IOSurfaceGetBaseAddress");
    PMRender=(PMRenderDisplay)dlsym(RTLD_DEFAULT,"CARenderServerRenderDisplay");
    return PMCreate&&PMLockSurface&&PMUnlockSurface&&PMBase&&PMRender?PMRenderCapture:NULL;
}
@interface PMWindow : UIWindow
@end
@implementation PMWindow
- (BOOL)canBecomeKeyWindow { return NO; }
@end
@interface PMManager : NSObject
@property(nonatomic,strong) PMWindow *window;
@property(nonatomic,strong) UIImageView *image;
@property(nonatomic,strong) UILabel *message;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic) CGFloat zoom;
@property(nonatomic) PMCapture capture;
@property(nonatomic) BOOL busy;
+ (instancetype)shared;
- (void)reload;
@end
@implementation PMManager
+ (instancetype)shared { static PMManager *m; static dispatch_once_t once; dispatch_once(&once, ^{ m=[PMManager new]; }); return m; }
- (void)stop {
    [self.timer invalidate]; self.timer=nil;
    self.window.hidden=YES; self.window.rootViewController=nil;
    self.window=nil; self.image=nil; self.message=nil;
}
- (void)reload {
    [self stop];
    CFPreferencesAppSynchronize(CFSTR("com.penggg.magnifier"));
    NSDictionary *d=CFBridgingRelease(CFPreferencesCopyMultiple(NULL,CFSTR("com.penggg.magnifier"),kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
    if (![d[@"enabled"] boolValue] || PMIsLocked()) return;
    self.zoom=MAX(1.2,MIN(5,[d[@"zoom"] doubleValue]?:2));
    CGFloat size=MAX(90,MIN(240,[d[@"diameter"] doubleValue]?:150));
    CGFloat fps=MAX(1,MIN(10,[d[@"fps"] doubleValue]?:5));
    self.capture=PMFindCapture();
    CGRect screen=UIScreen.mainScreen.bounds;
    PMWindow *w=[[PMWindow alloc] initWithFrame:CGRectMake(25,120,size,size)];
    w.windowLevel=UIWindowLevelAlert+100; w.backgroundColor=UIColor.blackColor;
    w.layer.cornerRadius=size/2; w.layer.masksToBounds=YES;
    w.layer.borderWidth=3; w.layer.borderColor=UIColor.systemBlueColor.CGColor;
    UIViewController *vc=[UIViewController new]; w.rootViewController=vc;
    vc.view.frame=w.bounds;
    UIImageView *iv=[[UIImageView alloc] initWithFrame:w.bounds];
    iv.contentMode=UIViewContentModeScaleAspectFill; iv.clipsToBounds=YES;
    [vc.view addSubview:iv]; self.image=iv;
    UILabel *label=[[UILabel alloc] initWithFrame:CGRectInset(w.bounds,12,12)];
    label.numberOfLines=0; label.textAlignment=NSTextAlignmentCenter;
    label.font=[UIFont systemFontOfSize:12]; label.textColor=UIColor.whiteColor;
    label.text=self.capture?@"放大镜\n鹏gg":@"当前系统不支持取景\n长按隐藏\n鹏gg";
    [vc.view addSubview:label]; self.message=label;
    UIView *cross=[[UIView alloc] initWithFrame:CGRectMake(size/2-2,size/2-2,4,4)];
    cross.backgroundColor=UIColor.systemRedColor; cross.layer.cornerRadius=2;
    cross.userInteractionEnabled=NO; [vc.view addSubview:cross];
    [vc.view addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [vc.view addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hide:)]];
    self.window=w; w.hidden=NO;
    if (CGRectGetMaxY(w.frame)>CGRectGetHeight(screen)) w.center=CGPointMake(100,200);
    if(self.capture) self.timer=[NSTimer scheduledTimerWithTimeInterval:1.0/fps target:self selector:@selector(tick:) userInfo:nil repeats:YES];
}
- (void)pan:(UIPanGestureRecognizer *)g {
    CGPoint t=[g translationInView:self.window];
    CGPoint c=self.window.center; CGRect b=UIScreen.mainScreen.bounds;
    CGFloat r=self.window.bounds.size.width/2;
    self.window.center=CGPointMake(MAX(r,MIN(b.size.width-r,c.x+t.x)),MAX(r,MIN(b.size.height-r,c.y+t.y)));
    [g setTranslation:CGPointZero inView:self.window];
}
- (void)hide:(UILongPressGestureRecognizer *)g { if(g.state==UIGestureRecognizerStateBegan) [self stop]; }
- (void)tick:(NSTimer *)timer {
    if(self.busy||!self.capture||!self.window) return;
    if(PMIsLocked()){ [self stop]; return; }
    self.busy=YES;
    PMWindow *w=self.window; w.hidden=YES; [CATransaction flush];
    // Allow compositor a frame without the lens, avoiding recursive capture.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.025*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(self.window!=w || PMIsLocked()){ w.hidden=YES; self.busy=NO; return; }
        CGImageRef full=self.capture();
        if(full){
            CGRect screen=UIScreen.mainScreen.bounds;
            CGFloat sx=(CGFloat)CGImageGetWidth(full)/screen.size.width;
            CGFloat sy=(CGFloat)CGImageGetHeight(full)/screen.size.height;
            CGFloat side=w.bounds.size.width/self.zoom;
            CGPoint c=w.center;
            CGRect rect=CGRectMake((c.x-side/2)*sx,(c.y-side/2)*sy,side*sx,side*sy);
            rect=CGRectIntersection(rect,CGRectMake(0,0,CGImageGetWidth(full),CGImageGetHeight(full)));
            CGImageRef crop=CGRectIsEmpty(rect)?NULL:CGImageCreateWithImageInRect(full,rect);
            if(crop){ self.image.image=[UIImage imageWithCGImage:crop]; CGImageRelease(crop); self.message.hidden=YES; }
            CGImageRelease(full);
        } else { self.message.hidden=NO; self.message.text=@"取景失败\n长按隐藏\n鹏gg"; }
        w.hidden=NO; self.busy=NO;
    });
}
@end
static void PMChanged(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info){ dispatch_async(dispatch_get_main_queue(), ^{ [[PMManager shared] reload]; }); }
static void PMLock(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info){ dispatch_async(dispatch_get_main_queue(), ^{ [[PMManager shared] stop]; }); }
__attribute__((constructor)) static void PMInit(void){
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PMChanged,CFSTR("com.penggg.magnifier/changed"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PMLock,CFSTR("com.apple.springboard.lockcomplete"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,PMChanged,CFSTR("com.apple.springboard.lockstate"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{ [[PMManager shared] reload]; });
    }
}
