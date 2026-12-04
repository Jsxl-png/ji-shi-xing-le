#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
@interface PMRootListController : PSListController
@end
@implementation PMRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
@end
