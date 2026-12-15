#!/usr/bin/env python3
"""0.2.2 static source contracts; never executes UIKit or packaged Mach-O code."""
import ast
import hashlib
import importlib.util
import math
import pathlib
import re
import struct
import zlib

KEYS = ['purple', 'blue', 'red', 'pink', 'green', 'aurora', 'sunset', 'sakura',
        'nebula', 'firefly', 'rainbow', 'coral', 'sharingan3', 'mangekyo3',
        'mangekyo6', 'icecrystal', 'amberpulse', 'mintglass', 'liquid27']
NEW_NAMES = {'icecrystal': '冰蓝水晶', 'amberpulse': '琥珀脉冲', 'mintglass': '薄荷玻璃', 'liquid27': 'iOS 27 · 液态玻璃'}
FROZEN = {'Tweak.xm': 'fed4bda42340b8e78d12388853bb2d6dcc8a3b2e0879481f5ad97618102898b5',
          'PSGlobalAccess.h': 'fb2ec7761fe08decfb600fec0e1a3b39c9d7c934129cdfd91a7d1dff461f3971'}
PREF_SELECTORS = ['thumbSizeChanged:', 'thumbSizeCommitted:', 'resetThumbSize:',
                  'themeSelectionMenu', 'themeMenuThumbnail:', 'applyThemeSelection:',
                  'addThumbScaleSliderForState:to:', 'setShowsMenuAsPrimaryAction:',
                  'setMenu:', 'actionWithTitle:image:identifier:handler:']
SOURCE_ICON = 'file:///var/jb/Library/PreferenceBundles/PengSwitchPrefs.bundle/icon.png'
STORE_ICON_RE = r'https://github\.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-switch-build-[1-9][0-9]*/PengSwitch-icon\.png'
DESCRIPTION = '可自定义全局开关的动态效果，支持19款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'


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
    spec = importlib.util.spec_from_file_location('_pengswitch_owned_icon022', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    assert module.ICON_STYLE == 'purple-toggle-v1'
    assert module.SETTINGS_ICONS == [('icon.png', 29), ('icon@2x.png', 58), ('icon@3x.png', 87)]
    return module


def verify(root):
    root = pathlib.Path(root)
    for name, digest in FROZEN.items():
        assert hashlib.sha256((root / name).read_bytes()).hexdigest() == digest, ('0.2.1 frozen safety source', name)
    theme = (root / 'PSTheme.h').read_text()
    renderer = (root / 'PSRenderer.h').read_text()
    prefs = (root / 'prefs/PSPrefs.m').read_text()
    assert re.findall(r'@"([a-z0-9]+)"', block(theme, 'PSThemeNames(void)')) == KEYS, '19 ordered theme keys'
    names = block(theme, 'PSThemeDisplayNames(void)')
    pairs = re.findall(r'@"([a-z0-9]+)"\s*:\s*@"([^"\n]+)"', names)
    assert len(pairs) == 19 and set(dict(pairs)) == set(KEYS), '19 shared readable names'
    for key, name in NEW_NAMES.items():
        assert dict(pairs)[key] == name
        require(theme, [f'if ([theme isEqualToString:@"{key}"]) return'], 'new palettes')
    prefs_names = block(prefs, 'static NSString *PSThemeDisplayName(')
    if 'PSThemeDisplayNames()' not in prefs_names:
        assert dict(re.findall(r'@"([a-z0-9]+)"\s*:\s*@"([^"\n]+)"', prefs_names)) == dict(pairs), 'prefs names must match shared canonical 19-name map'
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
                   'UIMenuElementStateOn', 'UIMenuElementStateOff', 'children:actions'], '19 native menu UIActions')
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
    print('PASS: 0.2.2 static contracts: 19 shared themes/native menu, independent 60–180% ON/OFF sizes and absence-only migration, fixed nominal geometry, 2x2 materials, frozen 021 safety sources, deterministic original icons. UIKit/device NOT tested.')


if __name__ == '__main__':
    import sys
    verify(pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent)
