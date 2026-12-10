#import "VSBRootListController.h"
#import "VSBLibraryViewController.h"
#import "VSBPrefsSupport.h"

@interface VSBRootListController ()
@property (nonatomic, copy) NSDictionary *cachedPrefs;
@property (nonatomic, strong) VSBImport *importJob;
@property (nonatomic) NSUInteger prefsGeneration;
@end

@implementation VSBRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; [self refreshPrefs];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) [self.importJob cancel];
}
- (void)dealloc { [_importJob cancel]; }
- (void)refreshPrefs {
    NSUInteger token = ++self.prefsGeneration;
    dispatch_async(VSBPrefsQueue(), ^{
        NSDictionary *prefs = VSBEditablePrefs();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.prefsGeneration) return;
            self.cachedPrefs = prefs; [self reloadSpecifiers];
        });
    });
}
- (id)readPrefValue:(PSSpecifier *)specifier {
    id key = [specifier propertyForKey:@"key"];
    if ([key isEqual:@"enabled"] || [key isEqual:@"soundEnabled"]) return @(VSBBool(self.cachedPrefs[key], NO));
    if ([key isEqual:@"volume"]) return @(VSBVolume(self.cachedPrefs[key]));
    return nil;
}
- (void)setPrefValue:(id)value forSpecifier:(PSSpecifier *)specifier {
    id key = [specifier propertyForKey:@"key"];
    if (![@[@"enabled", @"soundEnabled", @"volume"] containsObject:key ?: @""]) return;
    id sanitized = [key isEqual:@"volume"] ? @(VSBVolume(value)) : @(VSBBool(value, NO));
    NSUInteger token = ++self.prefsGeneration;
    NSMutableDictionary *cached = [self.cachedPrefs mutableCopy] ?: [NSMutableDictionary dictionary];
    cached[key] = sanitized; self.cachedPrefs = cached;
    dispatch_async(VSBPrefsQueue(), ^{
        NSMutableDictionary *prefs = VSBEditablePrefs(); prefs[key] = sanitized;
        BOOL saved = VSBSavePrefs(prefs);
        NSDictionary *actual = saved ? prefs : VSBEditablePrefs();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token == self.prefsGeneration) { self.cachedPrefs = actual; [self reloadSpecifiers]; }
            if (!saved) VSBMessage(self, @"保存失败", @"设置未能写入，已恢复磁盘中的值。");
        });
    });
}
- (void)openVideoLibrary {
    if (self.importJob) { VSBMessage(self, @"正在导入", @"请等待完成，或先取消导入。"); return; }
    [self.navigationController pushViewController:[[VSBLibraryViewController alloc] initWithStyle:UITableViewStyleInsetGrouped] animated:YES];
}
- (BOOL)canImport {
    if (self.importJob) { VSBMessage(self, @"正在导入", @"一次只能导入一个视频。可用右上角按钮取消。"); return NO; }
    return self.presentedViewController == nil;
}
- (void)anchorPicker:(UIViewController *)picker {
    picker.popoverPresentationController.sourceView = self.view;
    picker.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    picker.popoverPresentationController.permittedArrowDirections = 0;
}
- (void)importFromPhotos {
    if (![self canImport]) return;
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.filter = PHPickerFilter.videosFilter; cfg.selectionLimit = 1;
    cfg.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    picker.delegate = self; [self anchorPicker:picker];
    [self presentViewController:picker animated:YES completion:nil];
}
- (VSBImport *)beginImport {
    __weak typeof(self) weakSelf = self;
    VSBImport *job = [VSBImport begin:^(BOOL success, NSString *message) {
        VSBRootListController *vc = weakSelf;
        vc.importJob = nil; vc.navigationItem.rightBarButtonItem = nil; vc.title = @"VSBLockScreen";
        [vc refreshPrefs]; VSBMessage(vc, success ? @"导入完成" : @"导入未完成", message);
    }];
    if (!job) { VSBMessage(self, @"正在导入", @"另一个导入任务尚未完成。"); return nil; }
    self.importJob = job; self.title = @"正在导入…";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消导入" style:UIBarButtonItemStylePlain target:self action:@selector(cancelImport)];
    return job;
}
- (void)cancelImport { [self.importJob cancel]; }
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    PHPickerResult *item = results.firstObject;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!item) return;
        VSBImport *job = [self beginImport]; if (!job) return;
        NSProgress *progress = [item.itemProvider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            // COPY finishes here, before this temporary URL's lifetime ends.
            [job receiveURL:url error:error scoped:NO];
        }];
        [job attachProgress:progress];
    }];
}
- (void)importFromFiles {
    if (![self canImport]) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeMovie] asCopy:NO];
    picker.delegate = self; picker.allowsMultipleSelection = NO; [self anchorPicker:picker];
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject; if (!url) return;
    // Wait for dismissal so failure feedback cannot collide with the picker.
    [controller dismissViewControllerAnimated:YES completion:^{
        VSBImport *job = [self beginImport]; if (!job) return;
        dispatch_async(VSBPrefsQueue(), ^{ [job receiveURL:url error:nil scoped:YES]; });
    }];
}
@end
