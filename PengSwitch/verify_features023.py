#!/usr/bin/env python3
"""0.2.3 static source contracts; never executes UIKit or packaged Mach-O code."""
import ast
import hashlib
import importlib.util
import math
import pathlib
import re
import struct
import zlib

THEME_KEYS = ['purple', 'blue', 'sharingan3', 'mangekyo3', 'mangekyo6', 'liquid27', 'susanoo', 'nightguy', 'v_susanoonight', 'v_crowdove', 'v_sunmoon', 'v_rainbowcloud', 'v_sunset', 'v_coral', 'v_nebula', 'v_icecrystal']
RETAINED_KEYS = ['purple', 'blue', 'sharingan3', 'mangekyo3', 'mangekyo6', 'liquid27', 'susanoo', 'nightguy']
VIDEO_KEYS = ['v_susanoonight', 'v_crowdove', 'v_sunmoon', 'v_rainbowcloud', 'v_sunset', 'v_coral', 'v_nebula', 'v_icecrystal']
KEYS = THEME_KEYS
THEME_COUNT = len(THEME_KEYS)
VALIDATION_SCOPE = 'FINAL16-source-contracts'
REMOVED_KEYS = ['red', 'pink', 'green', 'aurora', 'sunset', 'sakura', 'nebula', 'firefly', 'rainbow', 'coral', 'icecrystal', 'amberpulse', 'mintglass']
DISPLAY_NAMES = {'purple': '写轮风·紫', 'blue': '写轮风·蓝', 'sharingan3': '写轮眼·三勾玉', 'mangekyo3': '万花筒·三刃', 'mangekyo6': '万花筒·六芒', 'liquid27': 'iOS 27 · 液态玻璃', 'susanoo': '须佐', 'nightguy': '夜凯', 'v_susanoonight': '须佐与夜凯·联动', 'v_crowdove': '鸦影与白羽', 'v_sunmoon': '日月星珠', 'v_rainbowcloud': '彩虹云·流动', 'v_sunset': '日落·流动', 'v_coral': '荧光珊瑚·流动', 'v_nebula': '星云·流动', 'v_icecrystal': '冰晶·流动'}
NEW_NAMES = {'susanoo': '须佐', 'nightguy': '夜凯', 'liquid27': 'iOS 27 · 液态玻璃'}
FROZEN = {'Tweak.xm': 'fed4bda42340b8e78d12388853bb2d6dcc8a3b2e0879481f5ad97618102898b5',
          'PSGlobalAccess.h': 'fb2ec7761fe08decfb600fec0e1a3b39c9d7c934129cdfd91a7d1dff461f3971'}
PREF_SELECTORS = ['thumbSizeChanged:', 'thumbSizeCommitted:', 'resetThumbSize:',
                  'themeSelectionMenu', 'themeMenuThumbnail:', 'applyThemeSelection:',
                  'addThumbScaleSliderForState:to:', 'setShowsMenuAsPrimaryAction:',
                  'setMenu:', 'actionWithTitle:image:identifier:handler:']
PREF_DECORATION_MARKERS = ['PSHeaderBackdrop', 'addNavigationHero', 'PengSwitchNavigationHero', 'PSInformationFooter',
                           'CFBundleShortVersionString', 'setStandardAppearance:', 'setScrollEdgeAppearance:', 'setCompactAppearance:']
SOURCE_ICON = 'file:///var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png'
STORE_ICON_RE = r'https://github\.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-switch-build-[1-9][0-9]*/PengSwitch-icon\.png'
DESCRIPTION = f'可自定义全局开关的动态效果，支持{THEME_COUNT}款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'


SCHEMES = ('rootless', 'roothide')
REAL_USER_PATHS = ('/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist',
                   '/var/mobile/Library/Application Support/PengSwitch')
THEOS_COMMIT = '958fea4f779943505b15b93c88bb4db8d97b346d'


def variant_contract(scheme='rootless'):
    assert scheme in SCHEMES, ('Unsupported package scheme; no rootful fallback', scheme)
    hidden = scheme == 'roothide'
    return {'scheme': scheme, 'architecture': 'iphoneos-arm64e' if hidden else 'iphoneos-arm64',
            'prefix': '' if hidden else 'var/jb/',
            'sandy_load': '@loader_path/.jbroot/usr/lib/libsandy.dylib' if hidden else '@rpath/libsandy.dylib',
            'entry_icon': 'icon.png' if hidden else '/var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png',
            'profile_paths': tuple('/rootfs' + p for p in REAL_USER_PATHS) if hidden else REAL_USER_PATHS}


def verify_profile(profile, scheme='rootless'):
    contract = variant_contract(scheme)
    assert set(profile) == {'AllowedProcesses', 'Extensions'}, 'No extra libSandy profile scope'
    assert profile['AllowedProcesses'] == ['*']
    extensions = profile['Extensions']
    assert len(extensions) == 2
    assert {x['path'] for x in extensions} == set(contract['profile_paths']), ('Scheme-specific profile paths', scheme)
    assert all(set(x) == {'type', 'extension_class', 'path'} and x['type'] == 'file' and
               x['extension_class'] == 'com.apple.app-sandbox.read' for x in extensions), 'Exactly two read-only file scopes'


def verify_entry(entry, scheme='rootless'):
    assert entry['detail'] == 'PSPrefsController' and entry['bundle'] == 'PengSwitchPrefs'
    assert entry['isController'] is True and entry['cell'] == 'PSLinkCell'
    assert 'bundlePath' not in entry, 'No hardcoded/random PreferenceLoader bundle root'
    assert entry['icon'] == variant_contract(scheme)['entry_icon'], ('Scheme-specific PreferenceLoader icon', scheme)


def block(text, marker):
    """Extract one balanced C/ObjC body, ignoring braces in literals/comments."""
    start = text.index(marker)
    start = text.index('{', start)
    tokens = re.finditer(r'//[^\n]*|/\*.*?\*/|@?"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]', text[start:], re.S)
    depth = 0
    for token in tokens:
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if not depth:
                return text[start: start + token.end()]
    raise AssertionError(('Unbalanced body', marker))


def require(text, markers, contract):
    for marker in markers:
        assert marker in text, (contract, marker)


def reject(text, markers, contract):
    for marker in markers:
        assert marker not in text, (contract, marker)


def scale_reference(prefs, on):
    """Specification model ONLY, not execution of the Objective-C helper."""
    key = 'thumbScaleOn' if on else 'thumbScaleOff'
    value = prefs[key] if key in prefs else prefs.get('thumbScale', 1.0)
    value = float(value) if isinstance(value, (int, float)) else 1.0
    return min(1.8, max(.6, value)) if math.isfinite(value) else 1.0


def verify_png(data, size):
    assert data[:8] == b'\x89PNG\r\n\x1a\n' and len(data) > 100, 'Real PNG required'
    offset = 8
    chunks = []
    compressed = bytearray()
    while offset < len(data):
        assert offset + 12 <= len(data), 'Truncated PNG chunk'
        length = struct.unpack('>I', data[offset:offset + 4])[0]
        kind = data[offset + 4:offset + 8]
        end = offset + 12 + length
        assert end <= len(data), 'Truncated PNG data'
        payload = data[offset + 8:end - 4]
        crc = struct.unpack('>I', data[end - 4:end])[0]
        assert zlib.crc32(kind + payload) & 0xffffffff == crc, 'PNG CRC'
        chunks.append(kind)
        if kind == b'IHDR':
            assert len(chunks) == 1 and payload == struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0), 'PNG dimensions/RGBA'
        if kind == b'IDAT':
            compressed.extend(payload)
        offset = end
        if kind == b'IEND':
            assert not payload and offset == len(data), 'Trailing PNG data'
            break
    assert chunks[0] == b'IHDR' and chunks[-1] == b'IEND' and b'IDAT' in chunks
    decoder = zlib.decompressobj()
    expected = size * (1 + 4 * size)
    raw = decoder.decompress(bytes(compressed), expected + 1)
    assert len(raw) == expected and decoder.eof and not decoder.unused_data and not decoder.unconsumed_tail, 'PNG decode length'
    assert all(raw[row * (1 + 4 * size)] <= 4 for row in range(size)), 'Invalid PNG filter'


def icon_module(root):
    """Import our reviewed source generator, NEVER code from an extracted deb.

    Top-level imports are stdlib-only; only literals/functions and a guarded CLI
    are permitted. Source is trusted project code, not an arbitrary-code sandbox.
    """
    path = pathlib.Path(root) / 'prefs/generate_icon.py'
    tree = ast.parse(path.read_text())
    for node in tree.body:
        if isinstance(node, ast.Import):
            assert all(x.name in {'argparse', 'math', 'pathlib', 'struct', 'zlib'} for x in node.names), 'Pure Python stdlib icon generator'
        elif isinstance(node, ast.Assign):
            ast.literal_eval(node.value)
        elif isinstance(node, ast.Expr):
            assert isinstance(node.value, ast.Constant) and isinstance(node.value.value, str)
        elif isinstance(node, ast.If):
            assert ast.unparse(node.test) == "__name__ == '__main__'", 'Guard icon CLI side effects'
        else:
            assert isinstance(node, ast.FunctionDef), 'Unexpected icon module top-level side effect'
    spec = importlib.util.spec_from_file_location('_pengswitch_owned_icon023', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    assert module.ICON_STYLE == 'purple-toggle-v1'
    assert module.SETTINGS_ICONS == [('icon.png', 29), ('icon@2x.png', 58), ('icon@3x.png', 87)]
    return module


# RELEASED022 body digests: explicit baseline, never from the candidate source.
FROZEN_THEME_BODIES = {'PSReadPreferences(void)': 'eff206b8d9c03018da79d0a7e82751a51b0ad54c994fe76dcd06429979092814', 'PSBool(NSDictionary': '798de75e40f3c24e444d4f333e2e3de8c36e532c1940fe8f82d2559699bc7854', 'PSSpeed(NSDictionary': 'db9f0a37b0efa8790d7ce1abc90125d7a0c34facf70c9bb51a8fbaf5b05c684e', 'PSThumbScale(NSDictionary': '6885f67532bc218ae826d5c65c108a9ec70e23d104d6b6d0fe3d9d8360dbd16a', 'PSThumbScaleForState(NSDictionary': 'fda58d0a10be903071ffd74b56ceadcc7d843be76d90648ecfe9e5a78d198901', 'PSSelectedTheme(NSDictionary': 'b349aa0438762122bb3d95aa015617f6c18d6e640c5bcdd3e167d974bd28920c', 'PSColor(CGFloat': '407274693006baf808d3414ed1d7fd4500a388c87c3835b6d51bb07035f75b55', 'PSImageCache(void)': '38e2642285830bbbc12410efc3fd1a3838d044343552f35b47827a4aad2d4de2', 'PSClearImageCache(void)': '47833431806bde05a0878d1960b3b5a232679085f2faaf816c0637f73af81f7e', 'PSValidAssetName(NSString': 'd6076bfaa709763a7c61b85569a139d73b44dfded004c79f9b0000dc9d4abfb7', 'PSSafeImage(NSString': 'fc685002004bd04daeef35462da58c43c6cddeab8a124e722d8b18e370531fd3'}
FROZEN_RENDERER_BODIES = {'- (void)setFramesForLayer:': 'e5b10157d0d8f9ca7ff6ebc7818c8a08a9c913ae74af75220410b4d95c9f65df', '- (void)settle {': 'a251f8a23c1f23371c29a99789e900e772889d5420265b37974036cd6d38173d', '- (void)invalidateImages {': 'c35c26dddb6de9f4d887a2a4cd2017cd2c62b946e0afd4882fa5b8e60339ea38', '- (void)animationDidStop:': 'b955b4149ded7d9ee7beb7942863023b491220064d7b93d3cc855ca111b68f51'}
FROZEN_OLD_THEME_IMAGE = 'cf21a55e4fc90a282bc3235a321aaea6caac8115600095fcde4cdebc72987007'
FROZEN_OLD_PALETTE = 'cc086f92d2ab98fe4f365924a2f67906d89888e729cc5d18279160bf4af3ef76'
FROZEN_OLD_DISPLAY_NAMES = '2dbac08a37082c17d273af7660e2e8b6df2eb5fc9cc60ef2d319159fb7b2b28b'
SUPERSEDED_PREFS022_SHA = 'a86dca2d44a17cd5caa0226c391e539195198036f35c556694664b8410e8b25c'
FROZEN_EXTRA_FILES = {'prefs/generate_icon.py': 'b7fa4b9303bf8fce99c824cd04eea2e0986e650909d24a2c02a3c16885ec2b5c', 'PengSwitch.plist': 'c6b6446bf8c3cfe09f098be0207c03259688fbff7f07e72b2c28592ea92baa36', 'prefs/Root.plist': 'f7cc5b9f9d33c565eb566c836aa6c67c59b6ce3579de6d2df8adecec1d33a1f2'}
FROZEN_NATIVE_APPLY_PREFIX = 'cb94e2e5579d4f24b6723ce70c40ee173944dbe04a2334d9c193ca0a426e287f'
FROZEN_NATIVE_GEOMETRY = 'c14fdd1c5c083070e30aca6c66957f67022b2f87007811b891e462d29ce645a3'
FROZEN_NATIVE_TRANSITIONS = '4a506a3487bdccaab12e7937c719d9a206c86c9e6ba8e66252a582905516d06f'
FROZEN_OLD_RESOLVER = 'e3a3ec582774f5d6fe8e0185f22fc424029d5f43275e923dc4ee01a7f5af2f83'
FROZEN_RENDERER_ADAPTED = {'- (instancetype)init {': 'b67d8317aaca97988ca961a0044c47236bc2603570135d3729bf96cfedb3d511', '- (void)loadState:(BOOL)on {': '7f2fd869776f55ca61a3289460f5add7657c99da7a56acdcfc95192b12e50664', '- (void)updateLoops {': '68835cf478587828e7b8c75fdca82d72478993f275f89019452b6e2417b42e39', '- (void)discardHiddenState {': '0bbb2a06e2cb8a5c2bf22867d1a9cc6d4b79258a006e9629126d316cf9d5e27a', '- (void)stop {': 'a2cb197def4803db22dad3716aca49a0a1c54fb1826ddf3fc022367ec01fde4d'}
TRACK_KINDS = {'sharingan3': 'chakra', 'mangekyo3': 'triblade', 'mangekyo6': 'electric', 'susanoo': 'spectral', 'nightguy': 'eightgate', 'v_susanoonight': 'video.armor', 'v_crowdove': 'video.birds', 'v_sunmoon': 'video.celestial', 'v_rainbowcloud': 'video.cloud', 'v_sunset': 'video.sunset', 'v_coral': 'video.coral', 'v_nebula': 'video.nebula', 'v_icecrystal': 'video.ice'}
TRACK_ANIMATION_KEYS = ['ps.track.current', 'ps.track.orbit', 'ps.track.blades', 'ps.track.arc', 'ps.track.spark', 'ps.track.ribs', 'ps.track.armor', 'ps.track.flame', 'ps.track.embers']
VIDEO_ANIMATION_KEYS = ['ps.track.video.armor', 'ps.track.video.bubbles', 'ps.track.video.cloud', 'ps.track.video.coral', 'ps.track.video.crystal', 'ps.track.video.current', 'ps.track.video.energy', 'ps.track.video.feather', 'ps.track.video.flight', 'ps.track.video.flockFade', 'ps.track.video.frost', 'ps.track.video.horizon', 'ps.track.video.jelly', 'ps.track.video.moon', 'ps.track.video.pearls', 'ps.track.video.planet', 'ps.track.video.rainbow', 'ps.track.video.ribs', 'ps.track.video.snow', 'ps.track.video.stars', 'ps.track.video.sunRays', 'ps.track.video.sunrise', 'ps.track.video.swim', 'ps.track.video.wings']
TRACK_SELECTORS = ['updateTrackEffectsForState:run:speed:', 'clearTrackEffectsForState:', 'clearTrackEffects']
TRACK_BINARY_MARKERS = ['PengSwitch.TrackFX.'] + list(TRACK_KINDS.values()) + TRACK_ANIMATION_KEYS + VIDEO_ANIMATION_KEYS + TRACK_SELECTORS + ['lineDashPhase', 'strokeStart', 'strokeEnd', 'path']
TRACK_LIMITS = {'chakra': (4, 3), 'triblade': (5, 4), 'electric': (4, 3), 'spectral': (7, 8), 'eightgate': (6, 5), 'video.armor': (7, 8), 'video.birds': (6, 11), 'video.celestial': (7, 6), 'video.cloud': (6, 5), 'video.sunset': (6, 5), 'video.coral': (7, 8), 'video.nebula': (7, 6), 'video.ice': (7, 9)}
REVIEWED_TRACK_BODIES = {'PSFXShape(CALayer': '16c556ea37ce3f172d3a1bbc96d23b84b8f9be59ae60a92bffa075bc40ab0984', 'PSFXOrbitPath(void)': 'bed88dae944bddad010297831e618642658b58dd823134e72301e51461856815', 'PSFXFlamePath(NSUInteger': '86c69c1d47d6e3ec8ec4b1ef9fc07b2becac4a0787f199139d1f12fe67eaac6b', 'PSVPlaced(UIBezierPath': '97afae35fd9573355d4944099570d7c92d506b15ede43ab7b8610f604ff8d5ec', 'PSVBirdPath(BOOL': '358df942a45e247134c351ac1c6be64df24069907d8cb6d36468c735bb3c9fba', 'PSVWavePath(NSUInteger': '2efaec62f8853775382c147e8cd2c2169e4ec0650958108838551a9311a05645', 'PSVJellyPath(BOOL': 'fe83662fbaa0cfe685dbb47d8c1554539d0bb34a4c8be48aca1f86929843535a', 'PSVSnowPath(CGFloat': 'c3e6570f94eafc94087d739e4573f5c2e3e38c4a333834c0628e6a4a3d81789a', 'PSVStarPath(CGFloat': 'f39d5fd441e88d03785cf6cb8f0430e44fcdc94e3bd9a28710dc2d1490a951e1', 'PSBuildVideoTrackScene(CALayer': '43a626c0c0bf6abb7f0e4e039b5da5c44bf39fa0967e9ff8251e305627d5cfb8', 'PSCreateTrackEffects(NSString': '6e03ca2a88fb461abf45d5b9407e4d175490fc73edd40a6a2401dd1d3ee095f4', 'PSVBasic(NSString': '7b5ee1421e5635ac7f690adfb6a610a0ba92c6c8f4e9f6ad18b8e095eccfc292', 'PSVFrames(NSString': 'e860d1ee7c2942efcd9cd11b25821d6a5f8791b2564ba5d8460a5f9464d30147', 'PSVLoop(CALayer': '186b1f1dca850e226d8d479780d3015d2cdd711773ef215dc31dcaddef455c8b', 'PSAnimateVideoTrackEffects(CALayer': 'f66e035b34c5c4af3590b4e913b15c1e10de7253313eb08d2cd9b2eed7767215', 'PSAnimateTrackEffects(CALayer': 'a3ac8d174a0fb0076685c503980dc5414a9340077434439d3f166dbd01dd6b96'}


def sha256_text(text):
    return hashlib.sha256(text.encode()).hexdigest()


def without_added_names(text):
    """Only the exact two appended map entries may differ from RELEASED022."""
    added = r',\s*@"susanoo":@"须佐",\s*@"nightguy":@"夜凯"'
    result, count = re.subn(added, '', text)
    assert count == 1, 'Exactly two appended Chinese display-map entries'
    return result


FROZEN_PREFS_NORMALIZED = '18d6ccad6ab2aaae430d208971b2e2d22075eae3ffe13c3709d092d57cbee45a'


def verify_preserved_baseline(root):
    root = pathlib.Path(root)
    theme = (root / 'PSTheme.h').read_text()
    renderer = (root / 'PSRenderer.h').read_text()
    for name, digest in FROZEN_EXTRA_FILES.items():
        assert hashlib.sha256((root / name).read_bytes()).hexdigest() == digest, ('RELEASED022 frozen asset/filter', name)
    prefs = (root / 'prefs/PSPrefs.m').read_text()
    verify_prefs_scope023(prefs)
    for marker, digest in FROZEN_THEME_BODIES.items():
        assert sha256_text(block(theme, marker)) == digest, ('RELEASED022 unchanged safe I/O/decode/cache/budget/scale/helper body', marker)
    for marker, digest in FROZEN_RENDERER_BODIES.items():
        assert sha256_text(block(renderer, marker)) == digest, ('RELEASED022 native/GIF/settle transition body', marker)
    # The overlay additions are removed individually; this is NOT a hash of
    # an assumed-unchanged whole old renderer. Preserve native/GIF integration.
    init = block(renderer, '- (instancetype)init {')
    init = init.replace('        PS_TRACK_ROOT_CLASS *decorationRoot=[PS_TRACK_ROOT_CLASS layer];\n        decorationRoot.trackEffectsOwner=self;\n        _root=decorationRoot;', '        _root=[CALayer layer];', 1)
    for line in ['        _trackEffects=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];\n',
                 '        _trackEffectKeys=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];\n',
                 '        _trackCustomOrigins=[NSMutableArray arrayWithObjects:@NO,@NO,nil];\n']:
        assert init.count(line) == 1
        init = init.replace(line, '', 1)
    load = block(renderer, '- (void)loadState:(BOOL)on {')
    load = load.replace('        BOOL customOrigin=NO;\n        UIImage *image=PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin);\n        self.trackCustomOrigins[index]=@(customOrigin);',
                        '        UIImage *image=PSResolvedImage(self.preferences,on,NO);', 1)
    loops = block(renderer, '- (void)updateLoops {').replace('        [self updateTrackEffectsForState:i run:run && visible speed:speed];\n', '', 1)
    hidden = block(renderer, '- (void)discardHiddenState {').replace('    [self clearTrackEffectsForState:hidden]; self.trackCustomOrigins[hidden]=@NO;\n', '', 1)
    stop = block(renderer, '- (void)stop {').replace('    [self clearTrackEffects];\n', '', 1)
    for marker, body in zip(FROZEN_RENDERER_ADAPTED, [init, load, loops, hidden, stop]):
        assert sha256_text(body) == FROZEN_RENDERER_ADAPTED[marker], ('Released native hierarchy/GIF/breathe/rotate integration unchanged except explicit overlay additions', marker)
    assert dict(re.findall(r'@"([a-z0-9_]+)"\s*:\s*@"([^"\n]+)"', block(theme, 'PSThemeDisplayNames(void)'))) == {k: DISPLAY_NAMES[k] for k in RETAINED_KEYS}, 'Exact retained display map'
    palette = block(theme, 'PSPalette(NSString').replace('    if (PSIsVideoTheme(theme)) return PSVideoThemePalette(theme,YES);\n', '', 1)
    palette = re.sub(r'^    if \(\[theme isEqualToString:@"(?:susanoo|nightguy)"\]\) return @\[[^\n]+\];\n', '', palette, flags=re.M)
    assert sha256_text(palette) == FROZEN_OLD_PALETTE, 'All nineteen original palettes byte-identical'
    image = block(theme, 'PSThemeImage(NSString').replace('    if (PSIsVideoTheme(theme)) return PSVideoThemeImage(theme,on,thumb);\n', '', 1)
    # Strip ONLY the two new-theme additions. The entire remaining 0.2.2 draw
    # body, including old13/14/15 thumbs and all sixteen unrelated themes, hashes
    # back to the explicit released reference. Guards are independently locked.
    start = image.index('        BOOL spectralTheme=')
    end = image.index('        // New themes retain their material identity', start)
    extra = image[start:end]
    require(extra, ['BOOL spectralTheme=[theme isEqualToString:@"susanoo"];',
                    'BOOL gateTheme=[theme isEqualToString:@"nightguy"];',
                    'if (spectralTheme || gateTheme)'], 'new-theme-only color guard')
    image = image[:start] + image[end:]
    marker = 'if (spectralTheme || gateTheme)'
    added_draw = block(image, marker)
    image = image.replace(marker + ' ' + added_draw + ' else if (iceTheme)', 'if (iceTheme)', 1)
    assert sha256_text(image) == FROZEN_OLD_THEME_IMAGE, 'Whole released old19 static draw body (including all old eye thumbs) unchanged'
    apply = block(renderer, 'animated:(BOOL)animated {')
    fixed = apply[apply.index('    NSAssert('):apply.index('    [CATransaction begin]')]
    assert sha256_text(fixed) == FROZEN_NATIVE_APPLY_PREFIX, 'Native bounds/transition/active/reduced-motion admission unchanged'
    fixed = apply[apply.index('    self.lastOn=on;'):apply.index('    [self loadState:on];')]
    assert sha256_text(fixed) == FROZEN_NATIVE_GEOMETRY, 'Native position/RTL/parent geometry/state thumb scaling unchanged'
    fixed = apply[apply.index('    if (canAnimate) {'):]
    assert sha256_text(fixed) == FROZEN_NATIVE_TRANSITIONS, 'Native interruption/presentation/fade/delegate/position behavior unchanged'
    for source, expected in [(theme, ['<UIKit/UIKit.h>', '<ImageIO/ImageIO.h>', '<QuartzCore/QuartzCore.h>', '"PSGlobalAccess.h"', '"PSVideoThemes.h"']),
                             (renderer, ['<UIKit/UIKit.h>', '<QuartzCore/QuartzCore.h>', '"PSTheme.h"'])]:
        assert re.findall(r'^#import\s+([^\n]+)', source, re.M) == expected, 'No new framework or private import'
    reject(theme + renderer, ['NSTimer', 'CADisplayLink', 'dispatch_source_create', 'scheduledTimer', 'UIView alloc',
                              'UIGlassEffect', 'CAFilter', 'dlopen(', 'shouldRasterize=YES', 'shouldRasterize = YES'], 'No timers/display links/views/private frameworks/rasterization')


def verify_tracks023(theme, renderer):
    """Strict SOURCE-only overlay contracts; not UIKit execution or rendered proof."""
    assert re.findall(r'@"([a-z0-9_]+)"', block(theme, 'PSThemeNames(void)')) == RETAINED_KEYS, 'Exact explicitly reviewed menu keys; deleted theme IDs stay invalid'
    kind = block(theme, 'PSTrackMotionKind(NSString')
    pairs = re.findall(r'if \(\[theme isEqualToString:@"([a-z0-9_]+)"\]\) return @"([a-z0-9.]+)";', kind)
    assert pairs == list(TRACK_KINDS.items()) and kind.strip().endswith('return nil;\n}'), 'Exactly thirteen builtin moving tracks; nil for other/unknown themes'
    origin = block(theme, 'PSResolvedImageWithOrigin(NSDictionary')
    require(origin, ['NSString *slot=thumb ? (on ? @"thumbOn" : @"thumbOff") : (on ? @"trackOn" : @"trackOff");',
                     'UIImage *custom=PSSafeImage(preferences[slot]);',
                     'if (customOrigin) *customOrigin=(custom!=nil);', 'if (custom) return custom;',
                     'PSSelectedTheme(preferences)', 'PSThemeImage(theme,on,thumb)', 'cost:51*31*16'], 'One safe decode captures actual valid PNG/JPEG/GIF provenance and invalid fallback')
    assert origin.count('PSSafeImage(') == 1
    unchanged = origin.replace('    if (customOrigin) *customOrigin=(custom!=nil);\n', '', 1)
    assert sha256_text(unchanged) == FROZEN_OLD_RESOLVER, 'Released resolver unchanged except the decoded-origin output'
    assert origin.index('*customOrigin=(custom!=nil)') < origin.index('if (custom) return custom;') < origin.index('PSThemeImage(')
    wrapper = block(theme, 'PSResolvedImage(NSDictionary')
    assert wrapper == '{\n    return PSResolvedImageWithOrigin(preferences,on,thumb,NULL);\n}', 'Legacy resolver remains one safe provenance wrapper'
    # Runtime contracts below are filled only after reviewing the actual overlay
    # implementation, never inferred from synthetic binaries or an older build.
    verify_track_runtime023(theme, renderer)


def verify_track_runtime023(theme, renderer):
    hidden_callback = block(renderer, '- (void)setHidden:(BOOL)hidden {')
    detached = block(renderer, '- (void)removeFromSuperlayer {')
    require(renderer, ['#define PS_TRACK_ROOT_CLASS PS_FX_JOIN(PS_RENDERER_CLASS,TrackRoot)',
                       '@interface PS_TRACK_ROOT_CLASS : CALayer',
                       '@property(nonatomic,weak) PS_RENDERER_CLASS *trackEffectsOwner;',
                       'decorationRoot.trackEffectsOwner=self;'], 'isolated per-binary decoration layer with weak cleanup owner')
    require(hidden_callback, ['[super setHidden:hidden];', 'if (!hidden || !self.trackEffectsOwner) return;',
                              '[self.trackEffectsOwner clearTrackEffects];'], 'runtime drag/native hides clear overlay without touching native handlers')
    require(detached, ['if (self.trackEffectsOwner)', '[self.trackEffectsOwner clearTrackEffects];',
                       '[super removeFromSuperlayer];'], 'decoration detach removes track animations')
    assert detached.index('clearTrackEffects') < detached.index('[super removeFromSuperlayer]')
    maker = block(renderer, 'PSCreateTrackEffects(NSString')
    animate = block(renderer, 'PSAnimateTrackEffects(CALayer')
    loops = block(renderer, '- (void)updateLoops {')
    update = block(renderer, '- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed {')
    clear = block(renderer, '- (void)clearTrackEffectsForState:(NSUInteger)index {')
    clear_all = block(renderer, '- (void)clearTrackEffects {')
    load = block(renderer, '- (void)loadState:(BOOL)on {')
    hidden = block(renderer, '- (void)discardHiddenState {')
    stop = block(renderer, '- (void)stop {')
    apply = block(renderer, 'animated:(BOOL)animated {')
    require(maker, ['NSString *kind=PSTrackMotionKind(theme); if (!kind) return nil;',
                    'fx.frame=CGRectMake(0,0,51,31)', 'fx.cornerRadius=15.5; fx.masksToBounds=YES;',
                    'fx.opacity=on ? .92 : .40', '@"PengSwitch.TrackFX."'], 'bounded original ON/OFF clipped vector track tree')
    require(animate, ['animationWithKeyPath:@"position"', 'animationWithKeyPath:@"path"',
                      'animationWithKeyPath:@"transform.rotation.z"', 'animationWithKeyPath:@"lineDashPhase"',
                      'animationWithKeyPath:@"strokeEnd"', 'animationWithKeyPath:@"strokeStart"',
                      'animation.duration=speed; animation.repeatCount=HUGE_VALF;',
                      '[shape addAnimation:animation forKey:key]'], 'real current/orbit/rotation/path-morph/stroke animations, not just breathe')
    assert set(re.findall(r'@"(ps\.track\.[a-z]+)"', animate)) == set(TRACK_ANIMATION_KEYS), 'Nine stable original track animation keys'
    require(load, ['if (self.trackImages[index]==NSNull.null)', 'BOOL customOrigin=NO;',
                   'PSResolvedImageWithOrigin(self.preferences,on,NO,&customOrigin)',
                   'self.trackCustomOrigins[index]=@(customOrigin);',
                   'UIImage *image=PSResolvedImage(self.preferences,on,YES);'], 'state-specific actual provenance captured only at image load')
    require(loops, ['BOOL run=self.lastActive && self.lastEnabled && !self.reducedMotion &&',
                    'PSBool(self.preferences,@"continuous",YES)', 'CGFloat speed=PSSpeed(self.preferences);',
                    'BOOL visible=self.transitioning || i==(self.lastOn ? 1u : 0u);',
                    '[self updateTrackEffectsForState:i run:run && visible speed:speed];'], 'active/enabled/reduce/continuous/current-or-crossfade gates and clamped speed')
    require(update, ['if (!run || self.root.hidden || !kind || [self.trackCustomOrigins[index] boolValue] ||',
                     'self.trackImages[index]==NSNull.null)', '[self clearTrackEffectsForState:index]; return;',
                     '@"%@:%lu:%.6f",theme,(unsigned long)index,(double)speed',
                     'if ([self.trackEffectKeys[index] isEqual:key] && self.trackEffects[index]!=NSNull.null) return;',
                     'CALayer *fx=PSCreateTrackEffects(theme,index==1)',
                     '[self.tracks[index] addSublayer:fx];', 'PSAnimateTrackEffects(fx,kind,speed);'], 'valid per-state custom track suppresses all builtin overlays; stable phase and theme/state/speed identity')
    assert update.index('if (!run || self.root.hidden || !kind') < update.index('isEqual:key') < update.index('PSCreateTrackEffects(') < update.index('PSAnimateTrackEffects(')
    reject(update, ['@"rotate"', '@"thumbScale', '[self.track addSublayer:', '[self.root addSublayer:',
                    '[self.spin addSublayer:', '[self.thumb addSublayer:'], 'track key and parenting independent of thumb settings/native placement')
    require(clear, ['for (CALayer *child in fx.sublayers) [child removeAllAnimations];',
                    '[fx removeAllAnimations]; [fx removeFromSuperlayer];',
                    'self.trackEffects[index]=NSNull.null; self.trackEffectKeys[index]=NSNull.null;'], 'stop removes own animation tree and restores untouched static image')
    require(clear_all, ['for (NSUInteger i=0;i<2;i++) [self clearTrackEffectsForState:i];'], 'both-state cleanup')
    require(hidden, ['[self clearTrackEffectsForState:hidden]; self.trackCustomOrigins[hidden]=@NO;'], 'discard outgoing hidden state tree/provenance')
    require(stop, ['[self clearTrackEffects];'], 'stop and invalidate remove all effects')
    changed = block(apply, 'if (imagesChanged)')
    require(changed, ['[self settle]; [self clearTrackEffects]; self.imageKeys=[keys copy];',
                      'self.trackCustomOrigins[i]=@NO;', 'self.trackImages[i]=NSNull.null;'], 'asset/theme changes invalidate overlay+origin before reload')
    # No layout/animation-loop disk probe or decode is permitted. The single
    # resolver call above is guarded by an unloaded image sentinel.
    for body in (loops, update, clear, clear_all, hidden, animate, maker):
        reject(body, ['PSSafeImage(', 'PSResolvedImage(', 'PSResolvedImageWithOrigin(', 'PSOpenGlobalReadOnly(',
                      'open(', 'openat(', 'fstat(', 'fileExistsAtPath:', 'CGImageSource', 'dataWithContentsOf'], 'no I/O/decode/probe in track update/animation/cleanup')
    for marker, digest in REVIEWED_TRACK_BODIES.items():
        assert sha256_text(block(renderer, marker)) == digest, ('Reviewed bounded vector/animation implementation; re-review required before changing', marker)
    # Body digests bind the explicit layer/CAAnimation-object accounting table.
    # Armor has one CAAnimationGroup plus its two child animations (counted).
    assert len(TRACK_LIMITS) == 13 and max(x[0] for x in TRACK_LIMITS.values()) == 7 and max(x[1] for x in TRACK_LIMITS.values()) == 11
    # At rest retain one state; crossing can hold only the two state slots.
    require(renderer, ['_trackEffects=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];',
                       '_trackEffectKeys=[NSMutableArray arrayWithObjects:NSNull.null,NSNull.null,nil];',
                       '_trackCustomOrigins=[NSMutableArray arrayWithObjects:@NO,@NO,nil];'], 'exactly two bounded state slots')



def verify_prefs_art023(prefs, art):
    """Freeze only independently read original decorative code, not other controls."""
    assert sha256_text(art) == '0e854dc2f194acbd16d71642fedc5e659927fbb58db60b7b937f0981dc65ecc9', 'Reviewed text-free original artwork regions'
    hero = block(prefs, '- (void)addNavigationHero {')
    assert sha256_text(hero) == '50b1b127f99007af907af1175266caa07a6756eae6d0556ab15ae896cace126d', 'Reviewed original hero layout/copy/system typography'
    nav = prefs[prefs.index('    UINavigationBarAppearance *appearance'):prefs.index('    self.prefs = PSReadPrefs();')]
    assert sha256_text(nav) == '5ac664c318153b5af26a8eee4421f780524225443b142783dbab4df74c720e23', 'Reviewed navigationItem-only appearance'
    reject(art + hero + nav, ['PSSafeImage(', 'PSReadPrefs(', 'saveValue:', 'open(', 'URLSession', 'imageNamed:', 'fontWithName:'], 'pure original decoration; no extra IO/settings/assets')


def verify_prefs_scope023(prefs):
    """Only menu pruning/new IDs and explicit branding-to-footer may differ."""
    names = block(prefs, 'static NSString *PSThemeDisplayName(')
    assert names.strip().endswith('return PSThemeDisplayNames()[theme] ?: theme;\n}'), 'Prefs display names must directly use the canonical shared catalogue'
    body = block(prefs, '- (void)viewDidLoad {')
    require(body, ['self.title = @"";', 'UIStackView *general = [self card];',
                   'to:general];', 'footer.accessibilityIdentifier = @"PSInformationFooter";',
                   'footer.axis = UILayoutConstraintAxisVertical;',
                   'NSBundle *preferencesBundle = [NSBundle bundleForClass:self.class];',
                   '[preferencesBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]',
                   '[versionValue isKindOfClass:NSString.class]',
                   '[NSString stringWithFormat:@"版本 %@", version]',
                   'label.textAlignment = NSTextAlignmentCenter;',
                   'for (UILabel *label in @[footerTitle, footerAuthor, footerVersion, footerMotto, footerOriginal])',
                   '[footer addArrangedSubview:label];', '[self.stack addArrangedSubview:footer];'], 'empty navbar, main control intact, bottom-center branding/version from current bundle')
    require(body, ['[self addNavigationHero];', 'UINavigationBarAppearance *appearance = [UINavigationBarAppearance new];',
                   'appearance.backgroundImage = PSNavigationBackground();',
                   'self.navigationItem.standardAppearance = appearance;', 'self.navigationItem.scrollEdgeAppearance = appearance;',
                   'self.navigationItem.compactAppearance = appearance;'], 'local navigation appearance and original header')
    assert body.index('[self addNavigationHero];') < body.index('UIStackView *general'), 'hero precedes master switch'
    reject(prefs, ['[UINavigationBar appearance]', 'appearanceWhenContainedIn', 'navigationController.navigationBar.standardAppearance',
                   'navigationController.navigationBar.scrollEdgeAppearance', 'navigationController.navigationBar.compactAppearance',
                   'imageNamed:', 'fontWithName:', 'CGFontCreateWith', 'CTFontManagerRegister'], 'no global navigation or borrowed assets/fonts')
    reject(body, ['UIStackView *hero', '[hero addArrangedSubview:', 'to:hero]', '@"版本 0.', '@"Version 0.'], 'branding stays in footer, not on controls')
    hero = block(prefs, '- (void)addNavigationHero {')
    require(hero, ['PSHeaderBackdrop *hero', '@"PengSwitchNavigationHero"', 'PSNavigationEmblem()',
                   '@"轻触之间，\\n动感随心流转。"', '[self.stack addArrangedSubview:hero];', 'adjustsFontForContentSizeCategory = YES'], 'original adaptive navigation hero')
    start = body.index('    // Branding belongs at the scroll-content bottom, never over the controls.')
    end = body.index('    [self refresh];', start)
    footer = body[start:end]
    assert re.findall(r'\[self\.stack addArrangedSubview:([^;]+);', body)[-1] == 'footer]', 'Footer is the final scroll-content child after all controls/disclaimers'
    assert footer.count('[self.stack addArrangedSubview:') == 1
    require(footer, ['@"鹏的动态开关"', '@"作者 鹏gg  ·  原创动态主题"', '@"PENG SWITCH  /  ORIGINAL"'], 'all requested branding is contained at content bottom')
    normalized = prefs.replace(names, '{__DISPLAY_NAMES__}', 1)
    start = normalized.index('    // Branding belongs at the scroll-content bottom, never over the controls.')
    end = normalized.index('    [self refresh];', start)
    normalized = normalized[:start] + normalized[end:]
    normalized = normalized.replace('    self.title = @""; // Full branding and version are centered in the bottom footer.', '    self.title = @"";', 1)
    # Normalize ONLY separately reviewed decorative regions. All remaining
    # helpers/controls/native preview/import/security methods retain RELEASED022.
    art_start = normalized.index('// Text-free artwork behind original copy;')
    art_end = normalized.index('static NSArray<NSString *> *PSAssetKeys', art_start)
    verify_prefs_art023(prefs, normalized[art_start:art_end])
    normalized = normalized[:art_start] + normalized[art_end:]
    normalized = normalized.replace('- (void)addNavigationHero;\n', '', 1)
    hero_marker = '- (void)addNavigationHero '
    hero_full = hero_marker + hero + '\n'
    assert normalized.count(hero_full) == 1
    normalized = normalized.replace(hero_full, '', 1)
    nav_start = normalized.index('    UINavigationBarAppearance *appearance')
    nav_end = normalized.index('    self.prefs = PSReadPrefs();', nav_start)
    normalized = normalized[:nav_start] + normalized[nav_end:]
    normalized = normalized.replace('    [self addNavigationHero];\n', '', 1)
    assert sha256_text(normalized) == FROZEN_PREFS_NORMALIZED, 'Released prefs controls/helpers/security unchanged outside explicitly reviewed canonical names, navigation/header, footer and empty title regions'


def verify_video_source023(root, theme, renderer):
    """Review-bound static art contract; no UIKit rendering/neutral-base claim."""
    path = pathlib.Path(root) / 'PSVideoThemes.h'
    assert path.is_file() and not path.is_symlink(), 'Required new regular UTF-8 video artwork header'
    video = path.read_text(encoding='utf-8', errors='strict')
    assert re.findall(r'^#import\s+([^\n]+)', video, re.M) == ['<UIKit/UIKit.h>', '<QuartzCore/QuartzCore.h>']
    assert re.findall(r'@"([a-z0-9_]+)"', block(video, 'PSVideoThemeNames(void)')) == VIDEO_KEYS, 'Eight exact ordered appended IDs'
    pairs = re.findall(r'@"([a-z0-9_]+)"\s*:\s*@"([^"\n]+)"', block(video, 'PSVideoThemeDisplayNames(void)'))
    assert len(pairs) == 8 and dict(pairs) == {k: DISPLAY_NAMES[k] for k in VIDEO_KEYS}, 'Eight original canonical names'
    require(block(video, 'PSIsVideoTheme(NSString'), ['isKindOfClass:NSString.class', '[PSVideoThemeNames() containsObject:theme]'], 'nil/unknown video IDs rejected')
    palette = block(video, 'PSVideoThemePalette(NSString')
    image = block(video, 'PSVideoThemeImage(NSString')
    for body in (palette, image):
        require(body, ['if (!PSIsVideoTheme(theme)) return nil;'], 'unknown video IDs produce no art')
    require(palette, ['return @[PSVideoColor(a,1), PSVideoColor(b,1)];'], 'two state-specific colors')
    require(image, ['thumb?CGSizeMake(27,27):CGSizeMake(51,31)', 'format.scale=2;', 'format.opaque=NO;',
                    'if (thumb)', 'PSVideoThemePalette(theme,on)', 'cornerRadius:size.height/2', 'CGContextRestoreGState(c);'], 'bounded 2x transparent complete static variants')
    for name in ['Spectral', 'Bird', 'SunMoon', 'Cloud', 'Sunset', 'Coral', 'Nebula', 'Ice']:
        require(image, ['PSVideo' + name + 'Track(c,on);'], 'eight recognizable static track scenes')
    require(image, ['PSVideoSpectralThumb(c,on)', 'PSVideoBirdThumb(c,on)', 'PSVideoSunMoonThumb(c,on)',
                    'PSVideoGlassThumb(c,on?', 'PSVideoIceThumb(c,on)'], 'original rotating thumb variants')
    require(theme, ['#import "PSVideoThemes.h"', 'arrayByAddingObjectsFromArray:PSVideoThemeNames()',
                    'addEntriesFromDictionary:PSVideoThemeDisplayNames()',
                    'if (PSIsVideoTheme(theme)) return PSVideoThemeImage(theme,on,thumb);'], 'actual shared catalogue/art integration')
    require(block(theme, 'PSThemeDisplayNames(void)'), ['[names addEntriesFromDictionary:PSVideoThemeDisplayNames()];', 'return [names copy];'], 'shared canonical map actually returned')
    functions = re.findall(r'^static inline [^\n]*?\b(PS\w+)\(', video, re.M)
    assert len(functions) == len(set(functions)) == 32 and all(n.startswith('PSVideo') or n == 'PSIsVideoTheme' for n in functions), '32 namespaced header-only functions'
    reject(video, ['#import "PSTheme.h"', 'UIScreen', 'imageNamed:', 'imageWithContentsOfFile:', 'dataWithContentsOf',
                   'NSCache', 'NSFileManager', 'NSURL', 'open(', 'openat(', 'PSSafeImage(', 'CAAnimation', 'CALayer layer',
                   'NSTimer', 'CADisplayLink', 'UIFont', 'dispatch_'], 'original vector-only artwork; no I/O/cache/loop/screen/assets/fonts')
    # Every scene/helper was independently read; digest prevents an unreviewed
    # extra branch/path/loop escaping the explicit interface/geometry checks.
    assert sha256_text(video) == '76bc390a982c2777ff1b61576dae5b1c9c92423fce726fbff838e2536177af67', 'Reviewed original eight-scene static art (not reference-pixel or UIKit proof)'
    video_motion = block(renderer, 'PSAnimateVideoTrackEffects(CALayer')
    assert sorted(set(re.findall(r'@"(ps\.track\.video\.[A-Za-z]+)"', video_motion))) == VIDEO_ANIMATION_KEYS, '24 stable keyed video animations'
    require(block(renderer, 'PSVLoop(CALayer'), ['animation.duration=speed;', 'animation.repeatCount=HUGE_VALF;',
                                             '[layer addAnimation:animation forKey:key];'], 'actual video loops use clamped speed and persistent keys')
    # Complete static scenes intentionally remain underneath the ornaments.
    # No imaginary neutral-image helper or runtime image-swap is asserted.
    update = block(renderer, '- (void)updateTrackEffectsForState:(NSUInteger)index run:(BOOL)run speed:(CGFloat)speed {')
    clear = block(renderer, '- (void)clearTrackEffectsForState:(NSUInteger)index {')
    reject(update + clear, ['.contents=', '.contents =', 'PSVideoThemeImage(', 'PSThemeImage('], 'overlays never replace custom/stopped static images')


def selected_theme_reference(value):
    """Specification only; actual Objective-C helper body is frozen separately."""
    return value if isinstance(value, str) and value in THEME_KEYS else 'purple'


def verify_removed_theme_scope(theme, prefs):
    assert re.findall(r'@"([a-z0-9_]+)"', block(theme, 'PSThemeNames(void)')) == RETAINED_KEYS
    require(block(theme, 'PSThemeNames(void)'), ['arrayByAddingObjectsFromArray:PSVideoThemeNames()'], 'append exactly eight original video themes')
    names = RETAINED_KEYS + VIDEO_KEYS
    assert names == THEME_KEYS and not (set(names) & set(REMOVED_KEYS))
    for removed in REMOVED_KEYS:
        assert selected_theme_reference(removed) == 'purple'
    for valid in THEME_KEYS:
        assert selected_theme_reference(valid) == valid
    assert selected_theme_reference(None) == selected_theme_reference({}) == 'purple'
    require(block(theme, 'PSSelectedTheme(NSDictionary'), ['[PSThemeNames() containsObject:t] ? t : @"purple"'], 'all removed/invalid saved theme IDs fall back to purple')
    require(block(prefs, '- (void)refresh {'), ['NSString *theme = PSSelectedTheme(self.prefs);'], 'saved removed IDs show purple in menu/thumbnail/index')
    require(block(prefs, '- (UIMenu *)themeSelectionMenu {'), ['for (NSString *theme in PSThemeNames())', '(unsigned long)PSThemeNames().count'], 'native menu uses explicit dynamic theme count')


def verify(root):
    root = pathlib.Path(root)
    for name, digest in FROZEN.items():
        assert hashlib.sha256((root / name).read_bytes()).hexdigest() == digest, ('0.2.1 frozen safety source', name)
    verify_preserved_baseline(root)
    theme = (root / 'PSTheme.h').read_text()
    renderer = (root / 'PSRenderer.h').read_text()
    prefs = (root / 'prefs/PSPrefs.m').read_text()
    assert re.findall(r'@"([a-z0-9_]+)"', block(theme, 'PSThemeNames(void)')) == RETAINED_KEYS, 'ordered final-scope theme keys'
    names = block(theme, 'PSThemeDisplayNames(void)')
    retained_pairs = re.findall(r'@"([a-z0-9_]+)"\s*:\s*@"([^"\n]+)"', names)
    video = (root / 'PSVideoThemes.h').read_text(encoding='utf-8', errors='strict')
    video_pairs = re.findall(r'@"([a-z0-9_]+)"\s*:\s*@"([^"\n]+)"', block(video, 'PSVideoThemeDisplayNames(void)'))
    pairs = retained_pairs + video_pairs
    require(names, ['[names addEntriesFromDictionary:PSVideoThemeDisplayNames()];', 'return [names copy];'], 'single canonical catalogue merges eight original video names')
    assert len(pairs) == THEME_COUNT and dict(pairs) == DISPLAY_NAMES, 'Exact final sixteen canonical readable names'
    for key, name in NEW_NAMES.items():
        assert dict(pairs)[key] == name
        require(theme, [f'if ([theme isEqualToString:@"{key}"]) return'], 'new palettes')
    prefs_names = block(prefs, 'static NSString *PSThemeDisplayName(')
    require(prefs_names, ['return PSThemeDisplayNames()[theme] ?: theme;'], 'prefs reads canonical final16 names directly')
    legacy = block(theme, 'PSThumbScale(NSDictionary')
    state = block(theme, 'PSThumbScaleForState(NSDictionary')
    for helper in (legacy, state):
        require(helper, ['NSNumber.class', 'doubleValue', '1.0', 'isfinite(scale)', 'MIN(1.8, MAX(0.6, scale))'], '60–180% finite clamp')
    require(state, ['prefs[on ? @"thumbScaleOn" : @"thumbScaleOff"]', 'if (!n) return PSThumbScale(prefs);'], 'absence-only legacy fallback')
    assert state.index('if (!n)') < state.index('NSNumber.class'), 'Invalid present overrides must NOT fallback'
    defaults = block(prefs, 'static NSDictionary *PSDefaults(void)')
    require(defaults, ['@"thumbScale":@1.0'], 'legacy/default 100%')
    reject(defaults, ['@"thumbScaleOn"', '@"thumbScaleOff"'], 'defaults must preserve missing-key migration')
    # Sizes belong only to the two artwork layers, never their nominal parents.
    start = renderer.index('CGFloat thumbSide=')
    sizes = renderer[renderer.rfind('for (NSUInteger i=0;i<2;i++) {', 0, start):renderer.index('[self loadState:on];', start)]
    require(sizes, ['i<2', '27.0*PSThumbScaleForState(prefs,i==1)', 'CALayer *layer=self.thumbs[i]',
                    'layer.bounds=CGRectMake(0,0,thumbSide,thumbSide)', 'layer.position=CGPointMake(13.5,13.5)',
                    'layer.cornerRadius=thumbSide/2.0'], 'independent state artwork bounds/corners')
    reject(sizes, ['self.root.', 'self.track.', 'self.thumb.', 'self.spin.', 'removeAnimation', 'open(', 'imageKeys=', 'motionKey='], 'visual-only size update')
    require(renderer, ['_root.bounds=CGRectMake(0,0,51,31)', '_thumb.bounds=CGRectMake(0,0,27,27)',
                       '_spin.position=CGPointMake(13.5,13.5)', '_spin.bounds=_thumb.bounds', '_thumb.masksToBounds=NO', '_spin.masksToBounds=NO',
                       'self.root.bounds=CGRectMake(0,0,51,31)', 'mustSettle=!self.configured || reconfigured'], 'nominal geometry and transition safety')
    reject(renderer, ['spin.frame', '_spin.frame', 'hitTest:', 'pointInside:', 'userInteractionEnabled='], 'no renderer geometry/hitbox changes')
    require(theme, ['BOOL liquidTheme=[theme isEqualToString:@"liquid27"]', 'else if (liquidTheme)',
                    'Original system-like approximation, not Apple artwork or live refraction.',
                    'UIBezierPath *crescent=', 'UIBezierPath *reflection='], 'original liquid27 visual approximation')
    reject(theme, ['UIGlassEffect', '_UIBackdropView', 'CAFilter', 'dlopen('], 'no new-OS/private liquid API dependency')
    require(theme, ['if (thumb && eyeTheme)', 'i<3', 'i<12', 'radius=i%2 ? 4.7 : 10.5', 'eyeTheme && !on', 'else if (thumb)'], 'preserved original eye themes')
    for marker in ['count<=120', 'w>4096', 'h>4096', 'w*h>16000000', 'totalPixels>96000000',
                   'st.st_size<=16*1024*1024', 'cache.totalCostLimit=24*1024*1024', 'cache.countLimit=48', 'O_NOFOLLOW']:
        assert re.search(re.escape(marker) + r'(?![0-9])', theme), ('image safety budget', marker)
    require(prefs, ['previewThemeRow.axis = UILayoutConstraintAxisHorizontal',
                    'previewThemeRow.distribution = UIStackViewDistributionFillEqually',
                    'livePreview = [self cardToParent:previewThemeRow]', 'themes = [self cardToParent:previewThemeRow]',
                    'self.themeSelectorButton.showsMenuAsPrimaryAction = YES',
                    'self.themeSelectorButton.menu = [self themeSelectionMenu]'], 'equal-width preview plus native theme menu')
    reject(prefs, ['toggleThemeGallery:', 'galleryThemeTapped:', 'previousThemeTapped:', 'nextThemeTapped:',
                   'themeGridContainer', 'themesExpanded'], 'no inline gallery or previous/next navigation')
    menu = block(prefs, '- (UIMenu *)themeSelectionMenu {')
    require(menu, ['for (NSString *theme in PSThemeNames())', 'UIAction actionWithTitle:PSThemeDisplayName(theme)',
                   'image:[self themeMenuThumbnail:theme]', 'identifier:theme', 'applyThemeSelection:theme',
                   'UIMenuElementStateOn', 'UIMenuElementStateOff', 'children:actions'], '16 native menu UIActions')
    selection = block(prefs, '- (void)applyThemeSelection:(NSString *)theme {')
    require(selection, ['[PSThemeNames() containsObject:theme]', '[self saveValue:theme key:@"theme"]', '[self refresh]'], 'validated theme selection')
    refresh = block(prefs, '- (void)refreshPreview {')
    require(refresh, ['for (NSString *key in self.thumbScaleSliders)', 'preview[key]', 'PSThumbScaleForState('], 'two-state preview snapshots')
    for method in (refresh, selection, menu):
        reject(method, ['setOn:', 'previewSwitch.on =', 'PSWritePrefs(', 'PSDeleteAsset(', 'key:@"enabled"'], 'independent preview and master/assets')
    reject(refresh, ['saveValue:'], 'preview-only snapshot')
    slider = block(prefs, '- (void)addThumbScaleSliderForState:(BOOL)on to:(UIStackView *)parent {')
    require(slider, ['on ? @"thumbScaleOn" : @"thumbScaleOff"', 'slider.minimumValue = 60',
                     'slider.maximumValue = 180', 'slider.value = 100', 'slider.accessibilityIdentifier = key',
                     'self.thumbScaleSliders[key] = slider', 'reset.accessibilityIdentifier = key',
                     'thumbSizeChanged:', 'thumbSizeCommitted:', 'resetThumbSize:', 'UIControlEventTouchCancel'], 'independent sliders and reset bindings')
    require(prefs, ['[self addThumbScaleSliderForState:YES to:motion]', '[self addThumbScaleSliderForState:NO to:motion]'], 'both ON/OFF sliders')
    changed = block(prefs, '- (void)thumbSizeChanged:(UISlider *)sender {')
    require(changed, ['if (!sender.isTracking)', '[self thumbSizeCommitted:sender]', '[self refreshPreview]'], 'touch preview and VoiceOver commits')
    committed = block(prefs, '- (void)thumbSizeCommitted:(UISlider *)sender {')
    require(committed, ['sender.accessibilityIdentifier', 'self.thumbScaleSliders[key] != sender',
                        'round(scale * 20.0) * 5.0', '[self saveValue:@(percent / 100.0) key:key]'], 'per-key 5% commits')
    reset = block(prefs, '- (void)resetThumbSize:(UIButton *)sender {')
    require(reset, ['sender.accessibilityIdentifier', 'self.thumbScaleSliders[key]', 'slider.value = 100',
                    '[self saveValue:@1.0 key:key]'], 'per-key reset to 100%')
    for method in (changed, committed, reset):
        reject(method, ['key:@"thumbScale"', 'key:@"enabled"', 'setOn:', 'PSDeleteAsset('], 'no cross-state/legacy/master mutation')
    asset_keys = re.findall(r'@"([^"]+)"', block(prefs, 'PSAssetKeys(void)'))
    assert asset_keys == ['thumbOn', 'thumbOff', 'trackOn', 'trackOff'], 'material order'
    require(prefs, ['@[@"ON · 拇指",@"OFF · 拇指",@"ON · 轨道",@"OFF · 轨道"]',
                    'i < PSAssetKeys().count; i += 2', 'j < MIN(i + 2, PSAssetKeys().count)',
                    'assetRow.axis = UILayoutConstraintAxisHorizontal',
                    'assetRow.distribution = UIStackViewDistributionFillEqually',
                    '[self addAsset:PSAssetKeys()[j] title:titles[j] to:assetRow]'], 'four material cards in two equal-width rows')
    module = icon_module(root)
    for name, size in module.SETTINGS_ICONS:
        data = module.icon_png(size)
        verify_png(data, size)
        assert data == module.icon_png(size), ('deterministic icon generator', name)
        generated = root / 'prefs/generated' / name
        if generated.exists():
            assert generated.read_bytes() == data, ('stale or unrelated generated icon', name)
    generator = (root / 'prefs/generate_icon.py').read_text()
    require(generator, ["icon_png(512)", "--store-icon", "if __name__ == '__main__':"], 'optional same-artwork 512px external store icon')
    store = (root / 'build-support/prepare_store_icon.py').read_text()
    require(store, ["Jsxl-png/ji-shi-xing-le", "PengSwitch-icon.png", "peng-switch-build-[1-9][0-9]*",
                    'https://github.com/', 'control.write_text(', "if __name__ == '__main__':"], 'extracted-control storefront URL preparation')
    # Reference models exercise absence/invalid distinction and independent migration.
    cases = [({}, (1, 1)), ({'thumbScale': 1.7}, (1.7, 1.7)),
             ({'thumbScale': 1.7, 'thumbScaleOn': .7}, (.7, 1.7)),
             ({'thumbScale': 1.7, 'thumbScaleOff': 1.2}, (1.7, 1.2)),
             ({'thumbScaleOn': -5, 'thumbScaleOff': 9}, (.6, 1.8))]
    for invalid in [None, '0.7', {}, [], math.nan, math.inf, -math.inf]:
        cases.append(({'thumbScale': 1.7, 'thumbScaleOn': invalid}, (1, 1.7)))
        cases.append(({'thumbScale': 1.7, 'thumbScaleOff': invalid}, (1.7, 1)))
    for values, expected in cases:
        assert (scale_reference(values, True), scale_reference(values, False)) == expected
    steps = {math.floor(scale_reference({'thumbScaleOn': i / 1000}, True) * 20 + .5) * 5 for i in range(600, 1801)}
    assert steps == set(range(60, 181, 5))
    assert math.isclose(27 * 1.8, 48.6) and math.isclose(27 * .6, 16.2)
    verify_tracks023(theme, renderer)
    verify_video_source023(root, theme, renderer)
    verify_removed_theme_scope(theme, prefs)
    print(f'PASS ({VALIDATION_SCOPE}): 0.2.3 static contracts: {THEME_COUNT} shared themes/native menu, independent 60–180% ON/OFF sizes and absence-only migration, fixed nominal geometry, 2x2 materials, frozen 021 safety sources, deterministic original icons. UIKit/device NOT tested.')


if __name__ == '__main__':
    import sys
    verify(pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent)
