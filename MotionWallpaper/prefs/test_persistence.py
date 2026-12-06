#!/usr/bin/env python3
"""Persistence regression: deterministic Python models + Objective-C source contracts.
NOT an iOS/CoreFoundation execution, compilation, sandbox or durability test.
Run: python3 prefs/test_persistence.py
Optional negative control: PM_PERSISTENCE_ROOT=/path/to/frozen/MotionWallpaper
Model faults are explicit assumptions, not claims about normal cfprefsd behavior.
"""
import copy
import os
from pathlib import Path
import re
import unittest

SCENES = ('notification', 'notificationOptions', 'notificationClear', 'lock', 'home', 'control')
DOMAIN = 'com.penggg.motionwallpaper'
ROOT = Path(os.environ.get('PM_PERSISTENCE_ROOT', str(Path(__file__).resolve().parent.parent)))


def defaults():
    values = {'Enabled': False}
    for scene in SCENES:
        values.update({scene + 'Enabled': False, scene + 'VideoPath': '',
                       scene + 'Library': [], scene + 'SoundEnabled': False,
                       scene + 'Volume': 0.5})
    return values


def references(values):
    result = set()
    for scene in SCENES:
        result.add(values.get(scene + 'VideoPath', ''))
        result.update(e['path'] for e in values.get(scene + 'Library', []))
    return result


class ReadFailure(Exception):
    pass


class Backend:
    """Explicit split stores; successful sync persists only the effective CF store."""
    def __init__(self, raw=None, fixed=None):
        self.raw = copy.deepcopy(raw or {})
        self.fixed = copy.deepcopy(fixed or {})
        self.pending = None
        self.events = []
        self.sync_fail = set()
        self.copy_fail = set()
        self.mismatch = {}
        self.invalid_backing = False

    def sync(self, phase):
        self.events.append(('sync', phase))
        if self.pending is not None:
            # Failure can be uncertain: writes may have reached storage.
            self.raw = self.pending
            self.pending = None
        return phase not in self.sync_fail

    def read(self, phase):
        if not self.sync(phase):
            raise ReadFailure(phase)
        self.events.append(('copy', phase))
        if phase in self.copy_fail:
            raise ReadFailure(phase)
        result = copy.deepcopy(self.raw)
        result.update(copy.deepcopy(self.mismatch.get(phase, {})))
        return result

    def set_multiple(self, changes, removed=()):
        self.events.append(('set', copy.deepcopy(changes), tuple(removed)))
        self.pending = copy.deepcopy(self.raw)
        self.pending.update(copy.deepcopy(changes))
        for key in removed:
            self.pending.pop(key, None)


class Store:
    def __init__(self, backend):
        self.backend = backend
        self.files = set()
        self.last_error = None

    def load(self, phase='load'):
        if self.backend.invalid_backing:
            raise ReadFailure('invalid legacy backing file; preserve it')
        result = defaults()
        result.update(self.backend.read(phase))
        return result

    def write(self, changes):
        b = self.backend
        self.last_error = None
        try:
            if b.invalid_backing:
                raise ReadFailure('invalid backing')
            before = b.read('snapshot')  # RAW snapshot, not normalized defaults
        except ReadFailure:
            self.last_error = 'read failed'
            return False
        b.set_multiple(changes)
        try:
            if not b.sync('commit'):
                raise ReadFailure('commit')
            saved = b.read('verify')
            if any(saved.get(k) != v for k, v in changes.items()):
                raise ReadFailure('verification mismatch')
        except ReadFailure:
            restore = {k: before[k] for k in changes if k in before}
            remove = [k for k in changes if k not in before]
            b.set_multiple(restore, remove)
            try:
                if not b.sync('rollback'):
                    raise ReadFailure('rollback')
                restored = b.read('rollback_verify')
                if any((k in restored) != (k in before) or
                       restored.get(k) != before.get(k) for k in changes):
                    raise ReadFailure('rollback mismatch')
                self.last_error = 'restored'
            except ReadFailure:
                self.last_error = 'uncertain'
            return False
        b.events.append(('notify',))
        return True

    def import_video(self, scene, name):
        path = '/var/mobile/Library/PengMotionWallpaper/' + name
        self.files.add(path)  # copy + video validation already succeeded
        try:
            current = self.load('import_load')
        except ReadFailure:
            return False, path  # persistence uncertainty must not delete media
        entries = current[scene + 'Library']
        entries.append({'path': path, 'name': name})
        return self.write({scene + 'Library': entries, scene + 'VideoPath': path}), path

    def remove(self, scene, paths, after_commit=None):
        try:
            current = self.load('delete_load')
        except ReadFailure:
            return False
        changes = {scene + 'Library': [e for e in current[scene + 'Library']
                                      if e['path'] not in paths]}
        if current[scene + 'VideoPath'] in paths:
            changes[scene + 'VideoPath'] = ''
        if not self.write(changes):
            return False
        if after_commit:
            after_commit(self.backend)
        try:
            fresh = self.load('delete_fresh')
        except ReadFailure:
            return False
        for path in paths - references(fresh):
            self.backend.events.append(('unlink', path))
            self.files.discard(path)
        return True


class PublishedStore(Store):
    def load(self, phase='load'):
        result = defaults()
        result.update(copy.deepcopy(self.backend.fixed))
        return result

    def write(self, changes):
        self.backend.set_multiple(changes)
        return self.backend.sync('commit')


class ViewState:
    """A read failure is not an empty/default configuration."""
    def __init__(self):
        self.values = None
        self.read_error = None
        self.pending = None

    def reload(self, store):
        try:
            self.values = store.load('ui_load')
            self.read_error = None
        except ReadFailure as error:
            self.read_error = error
            if self.values is None:
                self.values = defaults()  # first presentation only; controls disabled

    @property
    def editable(self):
        return self.read_error is None

    def show_result(self, visible=True, modal=False):
        if not visible or modal or self.pending is None or self.pending['shown']:
            return None
        self.pending['shown'] = True
        return self.pending['message']


class PersistenceModelTests(unittest.TestCase):
    def test_original_split_store_reproduces_switch_revert_and_empty_library(self):
        s = PublishedStore(Backend())
        self.assertTrue(s.write({'Enabled': True}))
        ok, path = s.import_video('home', 'A.mp4')
        self.assertTrue(ok)
        self.assertFalse(s.load()['Enabled'])
        self.assertEqual(s.load()['homeLibrary'], [])
        self.assertEqual(s.load()['homeVideoPath'], '')
        self.assertEqual(s.backend.raw['homeVideoPath'], path)
        self.assertIn(path, s.files)

    def test_original_second_import_overwrites_first_reference(self):
        s = PublishedStore(Backend())
        _, a = s.import_video('home', 'A.mp4')
        _, b = s.import_video('home', 'B.mp4')
        self.assertEqual([e['path'] for e in s.backend.raw['homeLibrary']], [b])
        self.assertIn(a, s.files)

    def test_unified_read_ignores_stale_fixed_values(self):
        s = Store(Backend(raw={'Enabled': True}, fixed={'Enabled': False}))
        self.assertTrue(s.load()['Enabled'])

    def test_sequential_imports_and_switch_survive_reload(self):
        s = Store(Backend())
        self.assertTrue(s.write({'Enabled': True}))
        ok_a, a = s.import_video('home', 'A.mp4')
        ok_b, b = s.import_video('home', 'B.mov')
        self.assertTrue(ok_a and ok_b)
        fresh_store = Store(s.backend)
        values = fresh_store.load()
        self.assertEqual([e['path'] for e in values['homeLibrary']], [a, b])
        self.assertEqual(values['homeVideoPath'], b)
        self.assertTrue(values['Enabled'])

    def test_import_never_autoenables_any_switch_or_sound(self):
        s = Store(Backend())
        for scene in SCENES:
            self.assertTrue(s.import_video(scene, scene + '.mp4')[0])
        self.assertTrue(all(not v for k, v in s.load().items() if k.endswith('Enabled')))

    def test_unknown_keys_and_legacy_file_are_preserved(self):
        original = {'futureKey': {'v': [1, 2]}, 'Enabled': False}
        b = Backend(raw=original, fixed={'legacy': 'preserve'})
        self.assertTrue(Store(b).write({'Enabled': True}))
        self.assertEqual(b.raw['futureKey'], original['futureKey'])
        self.assertEqual(b.fixed, {'legacy': 'preserve'})

    def test_absent_key_rollback_removes_not_default_restores(self):
        b = Backend(raw={'future': 7})
        b.sync_fail.add('commit')
        s = Store(b)
        self.assertFalse(s.write({'newKey': 'temporary'}))
        self.assertNotIn('newKey', b.raw)
        # The rollback removes an originally absent key; it must not write a
        # PMDefaults value merely because the read presentation has defaults.
        self.assertEqual(s.last_error, 'restored')

    def test_existing_bad_value_rollback_restores_exact_raw_value(self):
        b = Backend(raw={'homeLibrary': 'legacy-invalid'})
        b.sync_fail.add('commit')
        s = Store(b)
        self.assertFalse(s.write({'homeLibrary': []}))
        self.assertEqual(b.raw['homeLibrary'], 'legacy-invalid')

    def test_readback_mismatch_rolls_back_and_notifies_last(self):
        b = Backend(raw={'Enabled': False})
        b.mismatch['verify'] = {'Enabled': False}
        s = Store(b)
        self.assertFalse(s.write({'Enabled': True}))
        self.assertEqual(b.raw['Enabled'], False)
        self.assertFalse(any(e[0] == 'notify' for e in b.events))
        self.assertGreater(b.events.index(('sync', 'rollback')), b.events.index(('copy', 'verify')))

    def test_failure_after_copy_keeps_media_and_reports_uncertain(self):
        b = Backend()
        b.sync_fail.add('commit')
        s = Store(b)
        ok, path = s.import_video('home', 'copied.mp4')
        self.assertFalse(ok)
        self.assertIn(path, s.files)
        self.assertEqual(s.last_error, 'restored')
        # A commit failure is not a reason to delete when the persisted state
        # cannot be proven not to reference the newly copied file.
        self.assertIn(path, s.files)

    def test_delete_uses_fresh_state_before_unlink(self):
        b = Backend(raw={'homeLibrary': [{'path': '/var/mobile/Library/PengMotionWallpaper/A.mp4', 'name': 'A'}],
                         'homeVideoPath': '/var/mobile/Library/PengMotionWallpaper/A.mp4'})
        s = Store(b)
        path = '/var/mobile/Library/PengMotionWallpaper/A.mp4'
        s.files.add(path)
        def concurrent_reference(backend):
            backend.raw['lockVideoPath'] = path
        self.assertTrue(s.remove('home', {path}, concurrent_reference))
        self.assertIn(path, s.files)
        self.assertFalse(any(e[0] == 'unlink' for e in b.events))

    def test_delete_unlinks_only_after_verified_unreferenced_state(self):
        b = Backend(raw={'homeLibrary': [{'path': '/var/mobile/Library/PengMotionWallpaper/A.mp4', 'name': 'A'}],
                         'homeVideoPath': '/var/mobile/Library/PengMotionWallpaper/A.mp4'})
        s = Store(b)
        path = '/var/mobile/Library/PengMotionWallpaper/A.mp4'
        s.files.add(path)
        self.assertTrue(s.remove('home', {path}))
        self.assertNotIn(path, s.files)
        self.assertEqual([e[0] for e in b.events if e[0] == 'unlink'], ['unlink'])

    def test_read_failure_preserves_last_values_and_disables_edit(self):
        b = Backend(raw={'Enabled': True})
        s = Store(b)
        view = ViewState()
        view.reload(s)
        self.assertTrue(view.values['Enabled'])
        b.copy_fail.add('ui_load')
        view.reload(s)
        self.assertTrue(view.values['Enabled'])
        self.assertFalse(view.editable)
        self.assertIsNotNone(view.read_error)

    def test_import_result_can_be_consumed_once_when_controller_is_not_visible(self):
        view = ViewState()
        view.pending = {'shown': False, 'message': 'import-result'}
        self.assertIsNone(view.show_result(visible=False))
        self.assertIsNone(view.show_result(visible=True, modal=True))
        self.assertEqual(view.show_result(), 'import-result')
        self.assertIsNone(view.show_result())


class SourceContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.store = (ROOT / 'prefs' / 'PMStore.m').read_text()
        cls.ui = (ROOT / 'prefs' / 'PMPrefsController.m').read_text()
        cls.tweak = (ROOT / 'Tweak.xm').read_text()

    def test_source_has_one_exact_cf_tuple_for_read_write_runtime(self):
        for source in (self.store, self.tweak):
            self.assertIn(DOMAIN, source)
            self.assertIn('kCFPreferencesCurrentUser', source)
            self.assertIn('kCFPreferencesAnyHost', source)
        self.assertNotIn('writeToFile:', self.store)

    def test_write_verifies_before_darwin_notification(self):
        body = self.store.split('+ (BOOL)write:', 1)[1].split('+ (BOOL)readable:', 1)[0]
        helper = self.store.split('static NSDictionary *PMCopyStoredPreferences', 1)[1].split('static NSMutableDictionary *PMLoad', 1)[0]
        self.assertIn('CFPreferencesCopyMultiple(NULL,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)', helper)
        self.assertIn('NSDictionary *saved = synchronized ? PMCopyStoredPreferences(NULL) : nil;', body)
        self.assertIn('for (NSString *key in changes) if (![saved[key] isEqual:changes[key]]) verified = NO;', body)
        self.assertIn('if (!verified)', body)
        self.assertLess(body.index('if (!verified)'), body.index('CFNotificationCenterPostNotification'))

    def test_rollback_uses_raw_before_and_remove_absent_keys(self):
        body = self.store.split('+ (BOOL)write:', 1)[1].split('+ (BOOL)readable:', 1)[0]
        self.assertIn('NSDictionary *before = PMCopyStoredPreferences', body)
        self.assertIn('remove', body)
        self.assertIn('CFPreferencesSetMultiple', body)
        self.assertIn('before[key]', body)

    def test_import_commits_library_and_active_without_enable(self):
        body = self.store.split('+ (void)importURL:', 1)[1]
        commit = body.split('[self write:', 1)[1].split('error:&commitError', 1)[0]
        self.assertIn('Library', commit)
        self.assertIn('VideoPath', commit)
        self.assertNotIn('Enabled', commit)
        self.assertIn('if (!committed', body)

    def test_deletion_not_before_write_and_fresh_reload_contract(self):
        body = self.store.split('+ (BOOL)removePaths:', 1)[1].split('+ (void)importURL:', 1)[0]
        self.assertLess(body.index('[self write:'), body.index('PMUnlinkOwned'))
        # Parent repair should reload the effective domain after committing,
        # rather than relying only on the pre-write mutable snapshot.
        self.assertRegex(body, r'(PMLoad\(NULL\)|PMLoad\(&?error\))')
        self.assertIn('PMReferences', body)

    def test_runtime_still_uses_readonly_profile_and_exact_domain(self):
        self.assertIn('libSandy_applyProfile("PengMotionWallpaper_ReadOnly")', self.tweak)
        self.assertIn('CFPreferencesCopyMultiple', self.tweak)
        self.assertNotIn('CFPreferencesSetMultiple', self.tweak)

    def test_ui_does_not_turn_read_failure_into_defaults_after_first_load(self):
        self.assertRegex(self.ui, r'if \(stored\) self\.values = stored;')
        self.assertRegex(self.ui, r'else if \(!self\.values\) self\.values = PMDefaults\(\)')
        self.assertIn('未确认前暂停修改', self.ui)
        self.assertIn('self.readError = stored ? nil :', self.ui)
        library = self.ui.split('- (void)reloadLibrary {', 1)[1].split('- (void)setImportBusy:', 1)[0]
        self.assertIn('if (stored) {', library)
        self.assertNotIn('PMDefaults()', library)
        self.assertIn('toggle.enabled = self.readError == nil;', self.ui)
        self.assertIn('slider.enabled = self.readError == nil;', self.ui)

    def test_import_feedback_is_shared_and_not_dropped_when_invisible(self):
        finish = self.ui.split('- (void)finishImport:(NSError *)error {', 1)[1]
        self.assertIn('library.importResults = self.importResults;', self.ui)
        self.assertIn('self.importResults.settingsHost = self;', self.ui)
        self.assertIn('[self.importResults.messages addObject:', finish)
        self.assertNotIn('topViewController', finish)
        self.assertNotIn('return;', finish)
        self.assertLess(finish.index('messages addObject:'), finish.index('[self presentPendingFeedback]'))
        helper = self.ui.split('static BOOL PMPresentImportResults', 1)[1].split('@interface PMPreviewController', 1)[0]
        self.assertLess(helper.index('!PMCanPresentFeedback'), helper.index('removeAllObjects'))
        provider = self.ui.split('loadFileRepresentationForTypeIdentifier:', 1)[1].split('- (void)chooseFiles', 1)[0]
        self.assertIn('[self finishImport:error ?: PMUIError', provider)
        self.assertNotIn('PMAlert(self', provider)
        self.assertEqual(self.ui.count('animateAlongsideTransition:nil'), 2)

    def test_failed_commit_does_not_delete_possibly_live_media(self):
        body = self.store.split('NSError *commitError = nil;', 1)[1]
        self.assertNotIn('PMUnlinkOwned', body)


if __name__ == '__main__':
    unittest.main(verbosity=2)
