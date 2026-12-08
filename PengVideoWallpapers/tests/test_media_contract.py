#!/usr/bin/env python3
"""Source-sensitive regression assertions + explicit Python models; NOT Apple execution."""
import math
import re
import unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
SHARED = (ROOT / 'Shared/PVWShared.m').read_text()
STORE = (ROOT / 'Preferences/PVWMediaStore.m').read_text()
UI = (ROOT / 'Preferences/PVWMediaControllers.m').read_text()
MINIMUM = float(re.search(r'PVWMinimumDuration\s*=\s*([0-9.]+)', SHARED)[1])
MAXIMUM = float(re.search(r'PVWMaximumDimension\s*=\s*([0-9.]+)', SHARED)[1])
PREPARE = STORE.split('static BOOL PVWPrepareAsset(', 1)[1].split('static NSData *PVWPosterData', 1)[0]

def dimensions(tracks):
    """Explicit mathematical model of raw + transformed rectangle constraints."""
    if not 1 <= len(tracks) <= 16:
        return False
    for (w, h), (a, b, c, d, tx, ty) in tracks:
        if not all(math.isfinite(x) for x in (w,h,a,b,c,d,tx,ty)) or not (1 <= w <= MAXIMUM and 1 <= h <= MAXIMUM):
            return False
        points = [(a*x+c*y+tx, b*x+d*y+ty) for x,y in ((0,0),(w,0),(0,h),(w,h))]
        xs, ys = zip(*points)
        ew, eh = max(xs)-min(xs), max(ys)-min(ys)
        if not all(math.isfinite(x) for p in points for x in p) or not (1 <= ew <= MAXIMUM and 1 <= eh <= MAXIMUM):
            return False
    return True

I = (1,0,0,1,0,0)
class MediaContract(unittest.TestCase):
    def test_same_minimum_for_import_and_reader(self):
        self.assertEqual(MINIMUM, .001)
        self.assertIn('duration<PVWMinimumDuration', PREPARE)
        self.assertIn('PVWNumberInRange(item[@"Duration"],PVWMinimumDuration,PVWMaximumDuration)', SHARED)
        self.assertFalse(math.isfinite(.0005) and .0005 >= MINIMUM)
        self.assertTrue(.001 >= MINIMUM)
    def test_writer_and_reader_share_validator(self):
        self.assertIn('return PVWValidatedEntries(doc[@"Entries"],error);', SHARED)
        write = STORE.split('static BOOL PVWWriteEntries(', 1)[1].split('static BOOL PVWSnapshot', 1)[0]
        self.assertLess(write.index('PVWValidatedEntries(entries,error)'), write.index('dataWithPropertyList:'))
        self.assertIn('if(!checked)return NO;', write)
        self.assertIn('@"Entries":checked', write)
    def test_all_tracks_bounded_before_access(self):
        self.assertIn('for(AVAssetTrack *track in tracks)', PREPARE)
        self.assertIn('tracks.count>16', PREPARE)
        self.assertLess(PREPARE.index('PVWLoadKeys(track,@[@"naturalSize",@"preferredTransform"],deadline,error)'), PREPARE.index('CGSize raw=track.naturalSize'))
        self.assertIn('raw.width>PVWMaximumDimension', PREPARE)
        self.assertIn('raw.height>PVWMaximumDimension', PREPARE)
    def test_single_total_metadata_deadline(self):
        self.assertEqual(PREPARE.count('dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC)'), 1)
        self.assertEqual(PREPARE.count(',deadline,error)'), 2)
        self.assertIn('dispatch_semaphore_wait(ready,deadline)', STORE)
        self.assertIn('[asset cancelLoading];return NO;', PREPARE)
    def test_downscale_cannot_hide_8k(self):
        self.assertFalse(dimensions([((8192,8192),(.25,0,0,.25,0,0))]))
    def test_bad_second_track_is_rejected(self):
        self.assertFalse(dimensions([((1920,1080),I),((8192,8192),(.25,0,0,.25,0,0))]))
    def test_rotation_uses_rectangle_not_size_vector(self):
        self.assertIn('CGRectApplyAffineTransform((CGRect){CGPointZero,raw},transform)', PREPARE)
        self.assertNotIn('CGSizeApplyAffineTransform', STORE)
        self.assertTrue(dimensions([((1920,1080),(0,1,-1,0,1080,0))]))
    def test_nonfinite_and_enlarged_transforms_rejected(self):
        self.assertFalse(dimensions([((1920,1080),(math.nan,0,0,1,0,0))]))
        self.assertFalse(dimensions([((4096,4096),(2,0,0,2,0,0))]))
        self.assertFalse(dimensions([((0,1080),I)]))
        self.assertFalse(dimensions([]))
        self.assertTrue(dimensions([((4096,4096),I)]))
    def test_nonregular_open_cannot_block_before_stat(self):
        self.assertIn('O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK', STORE)
        self.assertIn('O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK', SHARED)
    def test_no_synchronous_ui_video_frame_decoder(self):
        self.assertNotIn('copyCGImageAtTime:', UI)
        self.assertIn('generateCGImagesAsynchronouslyForTimes:', UI)
        self.assertIn('8 * NSEC_PER_SEC', UI)
    def test_renderer_permit_released_only_on_terminal(self):
        renderer = UI.split('@implementation PVWFrameRenderer',1)[1].split('@interface PVWPosterController',1)[0]
        self.assertEqual(renderer.count('self.activeRequest = nil;'), 1)
        self.assertNotIn('self.activeRequest = nil;', renderer.split('dispatch_after(',1)[1])
        self.assertIn('__weak PVWFrameRequest *weakRequest', renderer)
    def test_poster_save_uses_same_track_gate(self):
        self.assertIn('PVWPrepareAsset(asset,NULL,&error)', STORE)
        self.assertIn('PVWPrepareAsset(asset,&presentationSize,&error)', STORE)

if __name__ == '__main__':
    unittest.main(verbosity=2)
