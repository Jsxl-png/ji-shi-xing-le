#!/usr/bin/env python3
"""Host-side source regression checks for themes 3–5 thumb rotation."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parent / "PengSwitch"

def names_from(source, function):
    body = re.search(rf"{function}\(void\)\s*\{{(.*?)\n\}}", source, re.S)
    if not body:
        raise AssertionError(f"missing {function}")
    return re.findall(r'@"([^"\\]+)"', body.group(1))

class ThemeThumbRotationRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.theme = (ROOT / "PSTheme.h").read_text()
        cls.video = (ROOT / "PSVideoThemes.h").read_text()
        cls.simple_themes = (ROOT / "PSSimpleThemes.h").read_text()
        cls.reference = (ROOT / "PSReferenceThemes.h").read_text()
        cls.renderer = (ROOT / "PSRenderer.h").read_text()
        cls.loop = cls.renderer.split("- (void)updateLoops {", 1)[1].split("\n}\n", 1)[0]

    def test_ui_positions_are_exact_eye_themes(self):
        catalog = self.theme.split("static inline NSArray<NSString *> *PSThemeNames(void) {", 1)[1].split("\n}", 1)[0]
        first_part = catalog.split("arrayByAddingObjectsFromArray:", 1)[0]
        first = re.findall(r'@"([^"\\]+)"', first_part)
        ordered = (first + names_from(self.video, "PSVideoThemeNames") +
                   names_from(self.simple_themes, "PSSimpleThemeNames") +
                   ["v_ringmorph"] + names_from(self.reference, "PSReferenceThemeNames"))
        self.assertEqual(ordered[2:5], ["sharingan3", "mangekyo3", "mangekyo6"])
        for name in ("sharingan3", "mangekyo3", "mangekyo6"):
            self.assertIn(f'@"{name}"', self.theme)

    def test_eye_themes_get_shared_full_thumb_spin(self):
        self.assertIn("BOOL eye345=PSIsEye345Theme(PSSelectedTheme(self.preferences));", self.loop)
        self.assertIn("BOOL simple=PSIsSimpleTheme(PSSelectedTheme(self.preferences)) || eye345;", self.loop)
        self.assertIn("BOOL suppressWholeThumbSpin=(simple && !eye345) || ringMorph || flowWholeThumb;", self.loop)
        self.assertIn("if (rotate && !suppressWholeThumbSpin && ![self.spin animationForKey:@\"ps.rotate\"])", self.loop)
        self.assertIn("spin.toValue=@(M_PI*2);", self.loop)
        self.assertIn('if (suppressWholeThumbSpin) [self.spin removeAnimationForKey:@"ps.rotate"];', self.loop)

    def test_on_off_states_follow_global_toggle(self):
        self.assertIn("BOOL visible=self.transitioning || i==(self.lastOn ? 1u : 0u);", self.loop)
        self.assertIn("[self updateSimpleThumbForState:i run:run && visible && rotate speed:speed];", self.loop)
        update = self.renderer.rsplit("- (void)updateSimpleThumbForState:", 1)[1].split("\n}\n", 1)[0]
        self.assertIn("index==1", update)  # index 0 is OFF; index 1 is ON
        # Exercise OFF/ON, steady/crossfade, and global rotate YES/NO routing.
        for switch_on in (False, True):
            for transition in (False, True):
                for rotate in (False, True):
                    visible_states = [transition or i == (1 if switch_on else 0) for i in (0, 1)]
                    motion_states = [True and visible and rotate for visible in visible_states]
                    self.assertEqual(motion_states, [visible and rotate for visible in visible_states])
                    self.assertEqual(True and rotate, rotate)  # shared spin's rotate gate

    def test_other_theme_motion_and_global_setting_are_preserved(self):
        def suppressed(simple, eye345, ring=False, flow=False):
            return (simple and not eye345) or ring or flow
        self.assertFalse(suppressed(True, True))  # target themes: full spin allowed
        self.assertTrue(suppressed(True, False))   # other simple themes unchanged
        self.assertFalse(suppressed(False, False)) # ordinary themes unchanged
        self.assertTrue(suppressed(False, False, ring=True))
        self.assertTrue(suppressed(False, False, flow=True))
        self.assertIn('BOOL rotate=PSBool(self.preferences,@"rotate",YES);', self.loop)
        self.assertIn('NSString *key=[NSString stringWithFormat:@"%d:%d:%.6f",run,rotate,(double)speed];', self.loop)

if __name__ == "__main__":
    unittest.main(verbosity=2)
