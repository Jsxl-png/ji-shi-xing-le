#pragma once
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface VSBRootListController : PSListController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@end
