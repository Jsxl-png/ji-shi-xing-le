#!/usr/bin/env python3
"""Final16 SOURCE mutations and SYNTHETIC marker fixtures; no UIKit/native run."""
import pathlib
import shutil
import sys

SOURCE = pathlib.Path(__file__).resolve().parent.parent / 'PengSwitch'
sys.path.insert(0, str(SOURCE))
import verify_features023 as features
import verify_deb as deb


def final16_source_tests(work, expect_reject):
    root = work / 'final16-source'
    shutil.copytree(SOURCE, root, ignore=shutil.ignore_patterns('__pycache__', '.theos', 'packages', 'generated'))
    rows = []
    def run():
        theme = (root / 'PSTheme.h').read_text()
        renderer = (root / 'PSRenderer.h').read_text()
        prefs = (root / 'prefs/PSPrefs.m').read_text()
        features.verify_preserved_baseline(root)
        features.verify_tracks023(theme, renderer)
        features.verify_video_source023(root, theme, renderer)
        features.verify_removed_theme_scope(theme, prefs)
    run()
    cases = []
    for key in features.THEME_KEYS:
        filename = 'PSVideoThemes.h' if key in features.VIDEO_KEYS else 'PSTheme.h'
        cases.append(('inventory_' + key, filename, '@"' + key + '"', '@"missing_final16"'))
    for name in ['Spectral', 'Bird', 'SunMoon', 'Cloud', 'Sunset', 'Coral', 'Nebula', 'Ice']:
        old = 'PSVideo' + name + 'Track(CGContextRef c, BOOL on) {'
        cases.append(('static_scene_' + name, 'PSVideoThemes.h', old, old + ' return;'))
    for key, kind in features.TRACK_KINDS.items():
        cases.append(('motion_' + key, 'PSTheme.h', 'return @"' + kind + '";', 'return @"inactive";'))
    cases += [
        ('catalog_video_append_missing', 'PSTheme.h', 'arrayByAddingObjectsFromArray:PSVideoThemeNames()', 'arrayByAddingObjectsFromArray:@[]'),
        ('canonical_map_merge_missing', 'PSTheme.h', '[names addEntriesFromDictionary:PSVideoThemeDisplayNames()];', '// lost merge'),
        ('canonical_map_return_wrong', 'PSTheme.h', 'return [names copy];', 'return @{};'),
        ('video_unknown_admitted', 'PSVideoThemes.h', 'if (!PSIsVideoTheme(theme)) return nil;', 'if (NO) return nil;'),
        ('video_unsafe_screen_scale', 'PSVideoThemes.h', 'format.scale=2;', 'format.scale=UIScreen.mainScreen.scale;'),
        ('video_wrong_nominal_thumb', 'PSVideoThemes.h', 'thumb?CGSizeMake(27,27):CGSizeMake(51,31)', 'thumb?CGSizeMake(28,28):CGSizeMake(51,31)'),
        ('video_wrong_nominal_track', 'PSVideoThemes.h', 'thumb?CGSizeMake(27,27):CGSizeMake(51,31)', 'thumb?CGSizeMake(27,27):CGSizeMake(52,31)'),
        ('video_opaque_image', 'PSVideoThemes.h', 'format.opaque=NO;', 'format.opaque=YES;'),
        ('video_io', 'PSVideoThemes.h', 'CGContextRef c=rc.CGContext;', 'CGContextRef c=rc.CGContext; open("asset",0);'),
        ('video_cache', 'PSVideoThemes.h', 'CGContextRef c=rc.CGContext;', 'CGContextRef c=rc.CGContext; NSCache *extra;'),
        ('video_loop_speed_constant', 'PSRenderer.h', 'animation.timeOffset=speed*phase;', 'animation.timeOffset=2.4*phase;'),
        ('video_loop_not_installed', 'PSRenderer.h', '[layer addAnimation:animation forKey:key];', '// no actual loop'),
        ('video_loop_nonstable_key', 'PSRenderer.h', '[layer addAnimation:animation forKey:key];', '[layer addAnimation:animation forKey:NSUUID.UUID.UUIDString];'),
        ('video_bird_budget', 'PSRenderer.h', 'i<3;i++) {\n            NSString *role=', 'i<30;i++) {\n            NSString *role='),
        ('video_celestial_budget', 'PSRenderer.h', 'i<3;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.pearl.', 'i<30;i++) PSFXShape(fx,[NSString stringWithFormat:@"v.pearl.'),
        ('video_off_not_subdued', 'PSRenderer.h', 'fx.opacity=PSKeepsCustomAppearance(theme) ? 1 : (on ? .92 : .60);', 'fx.opacity=PSKeepsCustomAppearance(theme) ? 1 : .92;'),
        ('video_unsafe_custom_image_swap', 'PSRenderer.h', '[self.tracks[index] addSublayer:fx];', 'self.tracks[index].contents=nil; [self.tracks[index] addSublayer:fx];'),
        ('static_base_not_loaded', 'PSRenderer.h', 'UIImage *image=PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin);', 'UIImage *image=nil;'),
        ('art_vector_scale', 'PSRenderer.h', 'shape.contentsScale=2;', 'shape.contentsScale=3;'),
        ('hero_missing', 'prefs/PSPrefs.m', '[self addNavigationHero];', '// no header'),
        ('hero_not_first', 'prefs/PSPrefs.m', '[self addNavigationHero];\n    UIStackView *previewThemeRow', 'UIStackView *extra = [self card];\n    [self addNavigationHero];\n    UIStackView *previewThemeRow'),
        ('hero_borrowed_image', 'prefs/PSPrefs.m', 'initWithImage:PSNavigationEmblem()', 'initWithImage:[UIImage imageNamed:@"reference"]'),
        ('hero_custom_font', 'prefs/PSPrefs.m', 'headline.font = [[UIFontMetrics', 'headline.font = [UIFont fontWithName:@"third-party" size:29]; headline.font = [[UIFontMetrics'),
        ('hero_original_copy', 'prefs/PSPrefs.m', '@"轻触之间，\\n动感随心流转。"', '@"来自参考的标题"'),
        ('global_navigation_appearance', 'prefs/PSPrefs.m', 'self.navigationItem.standardAppearance = appearance;', '[UINavigationBar appearance].standardAppearance = appearance;'),
        ('shared_navigation_appearance', 'prefs/PSPrefs.m', 'self.navigationItem.scrollEdgeAppearance = appearance;', 'self.navigationController.navigationBar.scrollEdgeAppearance = appearance;'),
    ]
    for name, filename, old, new in cases:
        path = root / filename
        original = path.read_text()
        assert old in original, ('Final16 mutation no longer matches reviewed implementation', name, old)
        try:
            path.write_text(original.replace(old, new, 1))
            expect_reject('final16_' + name, run, rows)
        finally:
            path.write_text(original)
    path = root / 'PSVideoThemes.h'
    original = path.read_bytes()
    try:
        path.write_bytes(original + b'\xff')
        expect_reject('final16_header_invalid_utf8', run, rows)
        path.unlink()
        expect_reject('final16_required_header_missing', run, rows)
    finally:
        path.write_bytes(original)
    run()
    return rows


def final16_binary_tests(work, suite):
    rows = []
    for scheme in features.SCHEMES:
        for name in ('PengSwitch.dylib', 'PengSwitchPrefs'):
            markers = list(features.VIDEO_KEYS)
            if name == 'PengSwitchPrefs':
                markers += features.PREF_DECORATION_MARKERS
            original = suite.macho(name, scheme=scheme)
            deb.fatcheck(original, name, scheme)
            for marker in markers:
                suite.expect_reject(f'final16_{scheme}_{name}_arm64e_{marker}',
                    lambda m=marker, n=name, s=scheme: deb.fatcheck(suite.macho(n, scheme=s, second_missing=m), n, s), rows)
                needle = b'\0' + marker.encode() + b'\0'
                assert original.count(needle) == 2
                changed = original.replace(needle, b'\0!' + needle[2:], 1)
                suite.expect_reject(f'final16_{scheme}_{name}_arm64_{marker}',
                    lambda b=changed, n=name, s=scheme: deb.fatcheck(b, n, s), rows)
    return rows
