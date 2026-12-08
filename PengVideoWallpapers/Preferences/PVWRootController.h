// SPDX-License-Identifier: GPL-3.0-only
#import <Preferences/PSViewController.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// Native Preferences entry point; configuration is always written via PVWShared.
@interface PVWRootController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@end
NS_ASSUME_NONNULL_END
