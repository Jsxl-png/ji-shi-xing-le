#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
static inline NSArray<NSString *> *PSReferenceThemeNames(void) {
 static NSArray *ids; static dispatch_once_t once;
 dispatch_once(&once, ^{ ids=@[@"ref_pixel",@"ref_circuit",@"ref_orbit",@"ref_vinyl",@"ref_cat",@"ref_ion",@"ref_lens",@"ref_iris",@"ref_bunny",@"ref_dots",@"ref_onoff",@"ref_yesno",@"ref_square",@"ref_liquid",@"ref_teeth",@"ref_crystal",@"ref_tunnel"]; }); return ids;
}
static inline NSDictionary<NSString *,NSString *> *PSReferenceThemeDisplayNames(void) {
 return @{@"ref_pixel":@"像素表情",@"ref_circuit":@"机械电路",@"ref_orbit":@"双环轨道",@"ref_vinyl":@"黑胶唱针",@"ref_cat":@"猫咪醒了",@"ref_ion":@"离子涡轮",@"ref_lens":@"引力透镜",@"ref_iris":@"仿生视窗",@"ref_bunny":@"草莓小兔",@"ref_dots":@"双色圆点",@"ref_onoff":@"ON / OFF",@"ref_yesno":@"YES / NO",@"ref_square":@"方形拨片",@"ref_liquid":@"蓝色液滴",@"ref_teeth":@"动态牙齿",@"ref_crystal":@"悬浮晶核",@"ref_tunnel":@"跃迁隧道"};
}
static inline NSDictionary<NSString *,NSString *> *PSReferenceThemeDescriptions(void) {
 return @{@"ref_pixel":@"翻滚变脸与扫光",@"ref_circuit":@"电路点亮与旋钮回弹",@"ref_orbit":@"彩带交错，珠光流动",@"ref_vinyl":@"唱片旋转，音柱升起",@"ref_cat":@"睁眼与猫爪联动",@"ref_ion":@"十叶转子与能量灯",@"ref_lens":@"星环与弯曲光带",@"ref_iris":@"翠绿虹膜展开，橙色眯眼闭合",@"ref_bunny":@"轻跳眨眼，花朵变草莓",@"ref_dots":@"粉绿渐变与圆心缩放",@"ref_onoff":@"视频同款细黑轨道、加大圆钮与双色字标",@"ref_yesno":@"浮雕圆钮与红绿切换",@"ref_square":@"斜线与圆环切换",@"ref_liquid":@"轻点拉伸与液滴散开；拖动、长按仍需真机验证",@"ref_teeth":@"轻点开合，开启后旋转",@"ref_crystal":@"晶体旋转与脉冲",@"ref_tunnel":@"光框向外飞驰"};
}
static inline NSString *PSReferenceThemeDescription(NSString *t) {
 return [t isKindOfClass:NSString.class] ? PSReferenceThemeDescriptions()[t] : nil;
}
static inline BOOL PSIsReferenceTheme(NSString *t) {
 return [t isKindOfClass:NSString.class] && [t hasPrefix:@"ref_"] && [PSReferenceThemeNames() containsObject:t];
}
static inline UIColor *PSReferenceRGB(NSUInteger rgb,CGFloat alpha) {
 return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:alpha];
}
static inline NSString *PSReferenceThemeMotionKind(NSString *t) {
 return PSIsReferenceTheme(t) ? [@"reference17." stringByAppendingString:t] : nil;
}
#import "PSReferenceRaster.h"
#import "PSReferenceMotion.h"
