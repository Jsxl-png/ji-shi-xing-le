#import "IDPrefsController.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static CFStringRef const IDDomain = CFSTR("com.penggg.icondance");
// Explicit mobile / AnyHost tuple: identical in Settings and SpringBoard.
static CFStringRef const IDUser = CFSTR("mobile");
static CFStringRef const IDChanged = CFSTR("com.penggg.icondance/preferences.changed");
static CFStringRef const IDStart = CFSTR("com.penggg.icondance/start");
static CFStringRef const IDStop = CFSTR("com.penggg.icondance/stop");

static NSNumber *IDDefault(NSString *key) {
    if ([key isEqualToString:@"Enabled"] || [key isEqualToString:@"AutoStart"]) return @NO;
    if ([key isEqualToString:@"Speed"] || [key isEqualToString:@"Scale"]) return @1.0;
    return nil;
}

static NSNumber *IDNormalize(NSString *key, id value) {
    NSNumber *fallback = IDDefault(key);
    if (!fallback || ![value isKindOfClass:[NSNumber class]]) return fallback;
    if ([key isEqualToString:@"Enabled"] || [key isEqualToString:@"AutoStart"])
        return @([value boolValue]);
    double number = [value doubleValue];
    if (!isfinite(number)) return fallback;
    double lower = [key isEqualToString:@"Speed"] ? 0.25 : 0.6;
    double upper = [key isEqualToString:@"Speed"] ? 2.0 : 1.4;
    return @(fmax(lower, fmin(upper, number)));
}

static NSNumber *IDRead(NSString *key) {
    CFPropertyListRef raw = CFPreferencesCopyValue((__bridge CFStringRef)key,
                                                  IDDomain, IDUser, kCFPreferencesAnyHost);
    NSNumber *result = IDNormalize(key, (__bridge id)raw);
    // IDNormalize always creates a fresh NSNumber or uses a literal, never returns raw.
    if (raw) CFRelease(raw);
    return result;
}

static void IDPost(CFStringRef name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         name, NULL, NULL, true);
}

static BOOL IDWrite(NSDictionary *values) {
    for (NSString *key in values) {
        NSNumber *value = IDNormalize(key, values[key]);
        if (!value) return NO;
        CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFNumberRef)value,
                              IDDomain, IDUser, kCFPreferencesAnyHost);
    }
    if (!CFPreferencesSynchronize(IDDomain, IDUser, kCFPreferencesAnyHost)) return NO;
    // Verify actual stored properties, not normalized defaults (which can mask a failure).
    for (NSString *key in values) {
        CFPropertyListRef raw = CFPreferencesCopyValue((__bridge CFStringRef)key,
                                                      IDDomain, IDUser, kCFPreferencesAnyHost);
        BOOL matches = raw && CFEqual(raw, (__bridge CFTypeRef)IDNormalize(key, values[key]));
        if (raw) CFRelease(raw);
        if (!matches) return NO;
    }
    return YES;
}

@implementation IDPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
#if __has_feature(objc_arc)
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
#else
        _specifiers = [[self loadSpecifiersFromPlistName:@"Root" target:self] retain];
#endif
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    CFPreferencesSynchronize(IDDomain, IDUser, kCFPreferencesAnyHost);
    [self reloadSpecifiers];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    return IDRead([specifier propertyForKey:@"key"]);
}

- (void)showMessage:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    NSNumber *normalized = IDNormalize(key, value);
    if (!normalized) return;
    BOOL saved = IDWrite(@{key: normalized});
    // A user's disable request must stop the overlay even if storage is unavailable.
    if ([key isEqualToString:@"Enabled"] && ![normalized boolValue]) IDPost(IDStop);
    if (saved) {
        IDPost(IDChanged);
    } else {
        [self reloadSpecifiers];
        [self showMessage:@"设置未能写入或校验失败。请稍后重试；无需重启桌面。" title:@"未保存"];
    }
}

- (void)startDance {
    if (!CFPreferencesSynchronize(IDDomain, IDUser, kCFPreferencesAnyHost)) {
        [self showMessage:@"无法同步设置，请稍后重试。" title:@"暂时无法开始"];
        return;
    }
    if (![IDRead(@"Enabled") boolValue]) {
        [self showMessage:@"请先打开「启用」，再点「开始跳舞」。回到主屏幕后，在支持的桌面状态下开始显示。" title:@"先启用再开始"];
        return;
    }
    IDPost(IDStart);
    [self showMessage:@"开始请求已发送，请返回主屏幕查看。若桌面正锁定或编辑中，将不会展示。使用图标前请先到这里点「停止跳舞」。" title:@"开始请求已发送"];
}

- (void)stopDance {
    // Never gate stop on Enabled, synchronization, or write permissions.
    IDPost(IDStop);
}

- (void)confirmReset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认设置？"
        message:@"将关闭启用与自动开始，速度和大小恢复为 1，并发送停止请求。不会重启桌面。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive
        handler:^(__unused UIAlertAction *action) {
            BOOL saved = IDWrite(@{@"Enabled": @NO, @"AutoStart": @NO, @"Speed": @1.0, @"Scale": @1.0});
            IDPost(IDStop);
            if (saved) IDPost(IDChanged);
            [self reloadSpecifiers];
            if (!saved) [self showMessage:@"已发送停止请求，但默认设置未能完整写入或校验失败。请稍后重试。" title:@"未完整保存"];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
