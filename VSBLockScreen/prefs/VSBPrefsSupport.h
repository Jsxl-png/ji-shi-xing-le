#import <UIKit/UIKit.h>
#import "../VSBShared.h"

// All preferences and media work is serialized here; completion/UI runs on main.
FOUNDATION_EXPORT dispatch_queue_t VSBPrefsQueue(void);
FOUNDATION_EXPORT NSMutableDictionary *VSBEditablePrefs(void);
FOUNDATION_EXPORT void VSBMessage(UIViewController *controller, NSString *title, NSString *message);
FOUNDATION_EXPORT BOOL VSBRemoveMedia(NSString *path, NSString *identifier);

@interface VSBImport : NSObject
+ (instancetype)begin:(void (^)(BOOL success, NSString *message))completion;
// Synchronous staging: provider-owned URLs must not escape their callback.
- (void)receiveURL:(NSURL *)url error:(NSError *)error scoped:(BOOL)scoped;
- (void)attachProgress:(NSProgress *)progress;
- (void)cancel;
@end
