#import <Preferences/PSListController.h>
#import <PhotosUI/PhotosUI.h>

@interface PVRootListController : PSListController <PHPickerViewControllerDelegate>
- (void)showLockLibrary;
- (void)showHomeLibrary;
- (void)showControlLibrary;
@end
