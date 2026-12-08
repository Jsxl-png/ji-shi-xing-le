// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// A nil selection handler opens the management library; otherwise row taps select
/// an existing asset. Library actions never silently alter the selected wallpaper.
@interface PVWMediaLibraryController : UITableViewController
- (instancetype)initWithSelectionHandler:(void (^ _Nullable)(NSDictionary *entry))handler;
@end

/// Extracts a real local video frame. Save is the only operation that commits it.
@interface PVWPosterController : UIViewController
- (instancetype)initWithEntry:(NSDictionary *)entry completion:(void (^ _Nullable)(void))completion;
@end
NS_ASSUME_NONNULL_END
