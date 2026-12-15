#!/usr/bin/env python3
"""0.2.3 extra source mutations + SYNTHETIC per-slice/dual-variant fixtures.

No UIKit execution, device measurement, compiled-release or visual claim.
"""
import contextlib
import io
import pathlib
import shutil
import sys
import tarfile

SOURCE = pathlib.Path(__file__).resolve().parent.parent / 'PengSwitch'
sys.path.insert(0, str(SOURCE))
import verify_features023 as features
import verify_deb as deb


def track_tests(work, expect_reject):
    root = work / 'track-source'
    shutil.copytree(SOURCE, root, ignore=shutil.ignore_patterns('__pycache__', '.theos', 'packages', 'generated'))
    def run():
        features.verify_preserved_baseline(root)
        features.verify_tracks023((root / 'PSTheme.h').read_text(), (root / 'PSRenderer.h').read_text())
    run()
    rows = []
    cases = [
        ('newtheme_order', 'PSTheme.h', '@"liquid27", @"susanoo", @"nightguy"', '@"liquid27", @"nightguy", @"susanoo"'),
        ('retained_order_changed', 'PSTheme.h', '@"purple", @"blue", @"sharingan3"', '@"blue", @"purple", @"sharingan3"'),
        ('newtheme_missing', 'PSTheme.h', '@"liquid27", @"susanoo", @"nightguy"', '@"liquid27", @"susanoo"'),
        ('new_display_name', 'PSTheme.h', '@"nightguy":@"夜凯"', '@"nightguy":@"凯"'),
        ('old_palette_changed', 'PSTheme.h', 'PSColor(.55,.025,.055)', 'PSColor(.56,.025,.055)'),
        ('eye_thumb_drawing_changed', 'PSTheme.h', 'radius=i%2 ? 4.7 : 10.5', 'radius=i%2 ? 4.8 : 10.5'),
        ('unrelated_static_visual_changed', 'PSTheme.h', 'radius:10.5 startAngle:1.08*M_PI', 'radius:10.6 startAngle:1.08*M_PI'),
        ('new_static_guard_leaks_old', 'PSTheme.h', 'if (spectralTheme || gateTheme)', 'if (spectralTheme || gateTheme || eyeTheme)'),
        ('prefs_extra_setting', 'prefs/PSPrefs.m', '@"enabled":@NO', '@"enabled":@YES'),
        ('prefs_unrelated_ui_change', 'prefs/PSPrefs.m', '@"开关预览"', '@"新版开关预览"'),
        ('menu_map_not_only_append', 'prefs/PSPrefs.m', 'return PSThemeDisplayNames()[theme] ?: theme;', 'return @"紫色";'),
        ('wrong_kind_eye', 'PSTheme.h', 'return @"chakra";', 'return @"electric";'),
        ('kind_other_themes_enabled', 'PSTheme.h', 'return @"video.flow";\n    return nil;', 'return @"video.flow";\n    return @"chakra";'),
        ('origin_claims_all_custom', 'PSTheme.h', '*customOrigin=(custom!=nil)', '*customOrigin=YES'),
        ('origin_invalid_name_not_decode', 'PSTheme.h', '*customOrigin=(custom!=nil)', '*customOrigin=PSValidAssetName(preferences[slot])'),
        ('origin_ignores_valid_custom', 'PSTheme.h', 'if (custom) return custom;', 'if (NO) return custom;'),
        ('resolver_fallback_changed', 'PSTheme.h', 'cost:51*31*16', 'cost:51*31*8'),
        ('resolver_wrapper_bypassed', 'PSTheme.h', 'return PSResolvedImageWithOrigin(preferences,on,thumb,NULL);', 'return PSThemeImage(PSSelectedTheme(preferences),on,thumb);'),
        ('png_maxframe_relaxed', 'PSTheme.h', 'count>120', 'count>121'),
        ('image_open_follow_symlink', 'PSTheme.h', 'O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK', 'O_RDONLY|O_CLOEXEC|O_NONBLOCK'),
        ('gif_totalpixel_budget_relaxed', 'PSTheme.h', 'total>96000000', 'total>192000000'),
        ('scale_legacy_present_fallback', 'PSTheme.h', 'if (!n) return PSThumbScale(prefs);', 'if (!n || ![n isKindOfClass:NSNumber.class]) return PSThumbScale(prefs);'),
        ('origin_wrong_state', 'PSRenderer.h', 'self.trackCustomOrigins[index]=@(customOrigin);', 'self.trackCustomOrigins[1-index]=@(customOrigin);'),
        ('origin_not_from_decode', 'PSRenderer.h', 'PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin)', 'PSResolvedImageWithOrigin(self.preferences,on,NO,NULL)'),
        ('valid_custom_overlaid', 'PSRenderer.h', '!kind || [self.trackCustomOrigins[index] boolValue] ||', '!kind || NO ||'),
        ('wrong_state_custom_origin', 'PSRenderer.h', '!kind || [self.trackCustomOrigins[index] boolValue] ||', '!kind || [self.trackCustomOrigins[1-index] boolValue] ||'),
        ('missing_active_gate', 'PSRenderer.h', 'BOOL run=self.lastActive && self.lastEnabled', 'BOOL run=self.lastEnabled'),
        ('missing_enabled_gate', 'PSRenderer.h', 'BOOL run=self.lastActive && self.lastEnabled', 'BOOL run=self.lastActive'),
        ('missing_reduce_gate', 'PSRenderer.h', '&& !self.reducedMotion &&', '&&'),
        ('missing_continuous_gate', 'PSRenderer.h', 'PSBool(self.preferences,@"continuous",YES)', 'YES'),
        ('outgoing_hidden_always_runs', 'PSRenderer.h', 'BOOL visible=self.transitioning || i==(self.lastOn ? 1u : 0u);', 'BOOL visible=YES;'),
        ('track_ignores_visible', 'PSRenderer.h', 'updateTrackEffectsForState:i run:run && visible speed:speed', 'updateTrackEffectsForState:i run:run speed:speed'),
        ('track_ignores_run', 'PSRenderer.h', 'if (!run || self.root.hidden || !kind ||', 'if (self.root.hidden || !kind ||'),
        ('missing_hidden_gate', 'PSRenderer.h', 'if (!run || self.root.hidden || !kind ||', 'if (!run || !kind ||'),
        ('hidden_callback_missing_cleanup', 'PSRenderer.h', '[self.trackEffectsOwner clearTrackEffects];', '// keep hidden track effects'),
        ('hidden_callback_no_super', 'PSRenderer.h', '[super setHidden:hidden];', '// ignore native hidden state'),
        ('detach_callback_no_super', 'PSRenderer.h', '[super removeFromSuperlayer];', '// never detach'),
        ('owner_not_weak', 'PSRenderer.h', '@property(nonatomic,weak) PS_RENDERER_CLASS *trackEffectsOwner;', '@property(nonatomic,strong) PS_RENDERER_CLASS *trackEffectsOwner;'),
        ('track_constant_speed', 'PSRenderer.h', 'PSAnimateTrackEffects(fx,kind,speed);', 'PSAnimateTrackEffects(fx,kind,2.4);'),
        ('motion_key_loses_state', 'PSRenderer.h', 'theme,(unsigned long)index,(double)speed', 'theme,(unsigned long)0,(double)speed'),
        ('motion_key_loses_speed', 'PSRenderer.h', 'theme,(unsigned long)index,(double)speed', 'theme,(unsigned long)index,(double)2.4'),
        ('stable_phase_removed', 'PSRenderer.h', 'if ([self.trackEffectKeys[index] isEqual:key] && self.trackEffects[index]!=NSNull.null) return;', '// restart on every layout'),
        ('wrong_parent_root', 'PSRenderer.h', '[self.tracks[index] addSublayer:fx];', '[self.root addSublayer:fx];'),
        ('wrong_state_parent', 'PSRenderer.h', '[self.tracks[index] addSublayer:fx];', '[self.tracks[1-index] addSublayer:fx];'),
        ('track_off_treated_on', 'PSRenderer.h', 'PSCreateTrackEffects(theme,index==1)', 'PSCreateTrackEffects(theme,YES)'),
        ('fx_not_clipped', 'PSRenderer.h', 'fx.cornerRadius=15.5; fx.masksToBounds=YES;', 'fx.cornerRadius=15.5; fx.masksToBounds=NO;'),
        ('fx_off_not_subdued', 'PSRenderer.h', 'fx.opacity=on ? .92 : .40', 'fx.opacity=.92'),
        ('cleanup_child_animations_missing', 'PSRenderer.h', 'for (CALayer *child in fx.sublayers) [child removeAllAnimations];', '// keep child animation'),
        ('cleanup_subtree_missing', 'PSRenderer.h', '[fx removeAllAnimations]; [fx removeFromSuperlayer];', '[fx removeAllAnimations];'),
        ('cleanup_key_not_reset', 'PSRenderer.h', 'self.trackEffects[index]=NSNull.null; self.trackEffectKeys[index]=NSNull.null;', 'self.trackEffects[index]=NSNull.null;'),
        ('discard_hidden_keeps_effect', 'PSRenderer.h', '[self clearTrackEffectsForState:hidden]; self.trackCustomOrigins[hidden]=@NO;', 'self.trackCustomOrigins[hidden]=@NO;'),
        ('stop_keeps_effects', 'PSRenderer.h', 'self.motionKey=nil;\n    [self clearTrackEffects];', 'self.motionKey=nil;'),
        ('theme_change_keeps_effect', 'PSRenderer.h', '[self settle]; [self clearTrackEffects]; self.imageKeys=[keys copy];', '[self settle]; self.imageKeys=[keys copy];'),
        ('loop_disk_probe', 'PSRenderer.h', '- (void)updateLoops {', '- (void)updateLoops { PSSafeImage(self.preferences[@"trackOn"]);'),
        ('new_timer', 'PSRenderer.h', '- (void)updateLoops {', '- (void)updateLoops { NSTimer *timer;'),
        ('new_framework', 'PSRenderer.h', '#import "PSTheme.h"', '#import "PSTheme.h"\n#import <Metal/Metal.h>'),
        ('nominal_transition_changed', 'PSRenderer.h', 'move.duration=.25;', 'move.duration=.3;'),
        ('native_rtl_changed', 'PSRenderer.h', 'BOOL right=self.lastOn != self.lastRTL;', 'BOOL right=self.lastOn;'),
        ('gif_phase_restart', 'PSRenderer.h', 'if ([layer animationForKey:@"ps.frames"]) return;', '// restart GIF every loop'),
        ('native_zorder_changed', 'PSRenderer.h', '_root.zPosition=1000;', '_root.zPosition=-1;'),
        ('layer_budget_increased', 'PSRenderer.h', 'for (NSUInteger i=0;i<4;i++) {\n            UIColor *fire=', 'for (NSUInteger i=0;i<40;i++) {\n            UIColor *fire='),
        ('track_path_motion_removed', 'PSRenderer.h', 'CAKeyframeAnimation animationWithKeyPath:@"path"', 'CAKeyframeAnimation animationWithKeyPath:@"opacity"'),
        ('no_actual_track_animation', 'PSRenderer.h', '[shape addAnimation:animation forKey:key];', '// no real animation'),
        ('footer_not_identified', 'prefs/PSPrefs.m', '@"PSInformationFooter"', '@"PSOtherFooter"'),
        ('footer_not_centered', 'prefs/PSPrefs.m', 'label.textAlignment = NSTextAlignmentCenter;', 'label.textAlignment = NSTextAlignmentLeft;'),
        ('footer_wrong_bundle', 'prefs/PSPrefs.m', '[NSBundle bundleForClass:self.class]', 'NSBundle.mainBundle'),
        ('footer_hardcoded_version', 'prefs/PSPrefs.m', '[preferencesBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]', '@"0.2.3"'),
        ('footer_wrong_version_key', 'prefs/PSPrefs.m', 'objectForInfoDictionaryKey:@"CFBundleShortVersionString"', 'objectForInfoDictionaryKey:@"CFBundleVersion"'),
        ('footer_after_content_violation', 'prefs/PSPrefs.m', '[self.stack addArrangedSubview:footer];', '[self.stack addArrangedSubview:footer]; [self.stack addArrangedSubview:previewThemeRow];'),
        ('navbar_branding_reintroduced', 'prefs/PSPrefs.m', 'self.title = @"";', 'self.title = @"鹏的动态开关";'),
        ('hero_reintroduced', 'prefs/PSPrefs.m', '[self addNavigationHero];', '[self addNavigationHero]; UIStackView *hero = [self card];'),
    ]
    for removed in features.REMOVED_KEYS:
        cases.append(('deleted_theme_selectable_' + removed, 'PSTheme.h', '@"liquid27", @"susanoo", @"nightguy"', '@"liquid27", @"susanoo", @"nightguy", @"' + removed + '"'))
    for name, filename, old, new in cases:
        path = root / filename
        original = path.read_text()
        assert old in original, ('Track mutation no longer matches actual implementation', name, old)
        try:
            path.write_text(original.replace(old, new))
            expect_reject('track_' + name, run, rows)
        finally:
            path.write_text(original)
    run()
    return rows


def binary_and_archive_tests(work, suite):
    """Check every new marker in BOTH slices, BOTH binaries, BOTH native schemes."""
    rows = []
    for scheme in features.SCHEMES:
        for name in ('PengSwitch.dylib', 'PengSwitchPrefs'):
            original = suite.macho(name, scheme=scheme)
            deb.fatcheck(original, name, scheme)
            for marker in ['susanoo', 'nightguy'] + features.TRACK_BINARY_MARKERS:
                suite.expect_reject(f'{scheme}_{name}_arm64e_track_marker_{marker}',
                    lambda m=marker, n=name, s=scheme: deb.fatcheck(suite.macho(n, scheme=s, second_missing=m), n, s), rows)
                needle = b'\0' + marker.encode() + b'\0'
                assert original.count(needle) == 2, ('One exact marker per synthetic slice', marker)
                changed = original.replace(needle, b'\0!' + needle[2:], 1)
                suite.expect_reject(f'{scheme}_{name}_arm64_track_marker_{marker}',
                    lambda b=changed, n=name, s=scheme: deb.fatcheck(b, n, s), rows)
        profile_name = features.variant_contract(scheme)['prefix'] + 'Library/libSandy/PengSwitch_ReadOnly.plist'
        def archive(root_members):
            stream = io.BytesIO()
            with tarfile.open(fileobj=stream, mode='w') as tar:
                for name, kind in root_members:
                    member = tarfile.TarInfo(name)
                    member.type = kind
                    member.mode = 0o755
                    if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                        member.linkname = '/tmp/illegal'
                    tar.addfile(member)
                profile = tarfile.TarInfo('./' + profile_name)
                profile.mode = 0o644; profile.size = 1
                tar.addfile(profile, io.BytesIO(b'x'))
            return stream.getvalue()
        assert deb.archive_members(archive([('.', tarfile.DIRTYPE)]), scheme) == 2
        assert deb.archive_members(archive([('./.', tarfile.DIRTYPE)]), scheme) == 2
        root_cases = [
            ('root_file', [('.', tarfile.REGTYPE)]),
            ('root_symlink', [('.', tarfile.SYMTYPE)]),
            ('root_hardlink', [('.', tarfile.LNKTYPE)]),
            ('root_device', [('.', tarfile.CHRTYPE)]),
            ('root_fifo', [('.', tarfile.FIFOTYPE)]),
            ('root_absolute', [('/', tarfile.DIRTYPE)]),
            ('root_absolute_varjb', [('/var/jb', tarfile.DIRTYPE)]),
            ('root_dotdot', [('./../escape', tarfile.DIRTYPE)]),
            ('root_duplicate_alias', [('.', tarfile.DIRTYPE), ('./.', tarfile.DIRTYPE)]),
            ('root_duplicate_nested_alias', [('.', tarfile.DIRTYPE), ('././.', tarfile.DIRTYPE)]),
            ('root_duplicate_exact', [('.', tarfile.DIRTYPE), ('.', tarfile.DIRTYPE)]),
        ]
        for label, members in root_cases:
            suite.expect_reject(scheme + '_' + label,
                lambda m=members, s=scheme: deb.archive_members(archive(m), s), rows)
    # 0.2.2 is explicitly rejected by the new verifier, NOT reported as 0.2.3.
    fields = deb.parse_control((SOURCE / 'control').read_text())
    fields['Icon'] = 'https://github.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-switch-build-123/PengSwitch-icon.png'
    for version in ('0.2.2', '0.2.1', '0.2.3-1'):
        suite.expect_reject('track_wrong_package_version_' + version,
            lambda v=version: deb.verify_control(dict(fields, Version=v)), rows)
    return rows
