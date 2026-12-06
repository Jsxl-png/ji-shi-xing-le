#!/usr/bin/env python3
"""Source/resource regression checks only: NOT an Objective-C build or device test."""
import hashlib
import importlib.util
import pathlib
import plistlib
import re
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent
STORE = (ROOT/'PMStore.m').read_text()
UI = (ROOT/'PMPrefsController.m').read_text()
SCENES = ('notification','notificationOptions','notificationClear','lock','home','control')

class PrefsContractTests(unittest.TestCase):
    def test_six_scenes_exact(self):
        body = STORE.split('NSArray<NSString *> *PMScenes(void) {',1)[1].split('}',1)[0]
        self.assertEqual(tuple(re.findall(r'@"([A-Za-z]+)"',body)),SCENES)

    def test_defaults_and_keys(self):
        defaults = STORE.split('NSDictionary *PMDefaults(void) {',1)[1].split('static BOOL PMOwnedPath',1)[0]
        for text in ('@"Enabled":@NO','PMKey(s,@"Enabled")] = @NO','PMKey(s,@"VideoPath")] = @""',
                     'PMKey(s,@"SoundEnabled")] = @NO','PMKey(s,@"Volume")] = @0.5','PMKey(s,@"Library")] = @[]'):
            self.assertIn(text,defaults)

    def test_new_identity(self):
        info = plistlib.loads((ROOT/'Info.plist').read_bytes())
        self.assertEqual(info['CFBundleIdentifier'],'com.penggg.motionwallpaper.prefs')
        self.assertEqual(info['CFBundleExecutable'],'PengMotionWallpaperPrefs')
        self.assertEqual(info['NSPrincipalClass'],'PMPrefsController')
        self.assertEqual(info['MinimumOSVersion'],'15.0')
        self.assertIn('com.penggg.motionwallpaper/preferences.changed',STORE)
        self.assertNotIn('com.penggg.lockvideo',STORE+UI)
        self.assertNotIn('com.penggg.videowallpaper',STORE+UI)

    def test_native_scene_controls(self):
        self.assertIn('return 7;',UI)
        # Six scene sections retain four controls each. The global section
        # adds only the user-triggered read-only diagnostic row beneath Enabled.
        self.assertIn('section == 0 ? 2 : 4',UI)
        self.assertIn('if (!index.section && index.row == 1)',UI)
        self.assertIn('cell.textLabel.text = @"运行诊断"',UI)
        self.assertIn('cell.detailTextLabel.text = self.diagnosticRequest ? @"正在请求…" : @"只读检查"',UI)
        self.assertIn('if (!index.section && index.row == 1) { [self runDiagnostics]; return; }',UI)
        self.assertIn('- (void)runDiagnostics',UI)
        for text in ('UISwitch','UISlider','UITableViewStyleInsetGrouped','PMKey(scene,@"Volume")','视频素材库'):
            self.assertIn(text,UI)

    def test_modern_pickers(self):
        self.assertIn('PHPickerFilter.videosFilter',UI)
        self.assertIn('initForOpeningContentTypes:@[UTTypeMovie] asCopy:YES',UI)
        self.assertIn('startAccessingSecurityScopedResource',UI)
        self.assertIn('stopAccessingSecurityScopedResource',UI)
        self.assertIn('coordinateReadingItemAtURL',UI)
        self.assertNotIn('UIImagePickerController',UI)

    def test_secure_copy(self):
        for text in ('O_NOFOLLOW','O_EXCL','S_ISREG','fsync(output)','1024LL*1024*1024','NSUUID.UUID.UUIDString','loadTracksWithMediaType:AVMediaTypeVideo'):
            self.assertIn(text,STORE)
        self.assertIn('strcmp(target,"private/var")',STORE)
        self.assertIn('strcmp(target,"/private/var")',STORE)

    def test_persistence_uses_daemon_transaction(self):
        body = STORE.split('+ (BOOL)write:',1)[1].split('+ (BOOL)readable:',1)[0]
        self.assertIn('CFPreferencesSetMultiple',body)
        self.assertIn('CFPreferencesSynchronize',body)
        self.assertLess(body.index('CFPreferencesSynchronize'),body.index('CFNotificationCenterPostNotification'))
        self.assertNotIn('writeToFile:',body)
        self.assertIn('设置文件已损坏，未覆盖原文件',STORE)

    def test_deletion_commit_before_unlink(self):
        body = STORE.split('+ (BOOL)removePaths:',1)[1].split('+ (void)importURL:',1)[0]
        self.assertLess(body.index('[self write:changes'),body.index('PMUnlinkOwned(path)'))
        self.assertIn('PMReferences(values)',body)
        self.assertIn('[referenced containsObject:path]',body)
        refs = STORE.split('static NSSet<NSString *> *PMReferences',1)[1].split('@implementation',1)[0]
        self.assertIn('PMScenes()',refs)
        self.assertIn('@"VideoPath"',refs)
        self.assertIn('@"Library"',refs)

    def test_import_does_not_enable_scenes(self):
        body = STORE.split('+ (void)importURL:',1)[1]
        commit = body.split('[self write:',1)[1].split('error:&commitError',1)[0]
        self.assertIn('@"Library"',commit)
        self.assertIn('@"VideoPath"',commit)
        self.assertNotIn('Enabled',commit)
        # A failed commit/rollback can be ambiguous. Keep the owned copy;
        # never unlink potentially referenced media after attempting to commit.
        after_commit = body.split('BOOL committed = [self write:',1)[1]
        self.assertIn('if (!committed && !commitError)',after_commit)
        self.assertIn('finish(commitError)',after_commit)
        self.assertNotIn('PMUnlinkOwned',after_commit)

    def test_main_thread_and_lifecycle(self):
        self.assertIn('dispatch_async(dispatch_get_main_queue()',STORE)
        self.assertIn('NSCAssert(NSThread.isMainThread',UI)
        self.assertIn('presentationNavigation',UI)
        self.assertIn('[self.player pause]',UI)
        self.assertIn('removeObserver:self forKeyPath:@"status"',UI)
        for forbidden in ('UIScreen.mainScreen','%ctor','loadValuesAsynchronouslyForKeys','documentTypes:', 'UIWebView'):
            self.assertNotIn(forbidden,STORE+UI)

    def test_no_hardcoded_scheme(self):
        make = (ROOT/'Makefile').read_text()
        self.assertIn('THEOS_PACKAGE_SCHEME ?= rootless',make)
        self.assertIn('arm64 arm64e',make)
        self.assertIn('iphone:clang:16.5:15.0',make)
        self.assertNotIn('THEOS_PACKAGE_SCHEME :=',make)

    def test_original_icons_reproducible(self):
        spec = importlib.util.spec_from_file_location('original_icon', ROOT/'generate_icon.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for name,size in [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)]:
            data = (ROOT/'Resources'/name).read_bytes()
            self.assertEqual(struct.unpack('>II',data[16:24]),(size,size))
            self.assertEqual(data,module.icon_png(size))
            print(name,hashlib.sha256(data).hexdigest())

    def test_clean_build_icons_and_external_store_icon(self):
        # Match CI: only 29/58/87px belong to the bundle; the 512px
        # release asset is built at an explicitly separate output path.
        spec = importlib.util.spec_from_file_location('clean_original_icon', ROOT/'generate_icon.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as tmp:
            source = pathlib.Path(tmp)/'source'
            prefs = source/'prefs'
            prefs.mkdir(parents=True)
            (prefs/'generate_icon.py').write_bytes((ROOT/'generate_icon.py').read_bytes())
            store = pathlib.Path(tmp)/'release'/'PengMotionWallpaper-icon.png'
            self.assertFalse((prefs/'Resources').exists())
            subprocess.run([sys.executable, str(ROOT.parent/'build-support/prepare_icons.py'),
                            '--source',str(source),'--store-icon',str(store)],
                           check=True,capture_output=True)
            expected = [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)]
            self.assertEqual({p.name for p in (prefs/'Resources').iterdir()},
                             {name for name,_ in expected})
            for path,size in [(prefs/'Resources'/name,size) for name,size in expected]+[(store,512)]:
                data = path.read_bytes()
                self.assertEqual(struct.unpack('>II',data[16:24]),(size,size))
                self.assertEqual(data,module.icon_png(size))
                print(path.name,hashlib.sha256(data).hexdigest())
            self.assertFalse((prefs/'Resources'/'PengMotionWallpaper-icon.png').exists())

if __name__ == '__main__':
    unittest.main(verbosity=2)
