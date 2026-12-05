#!/usr/bin/env python3
"""0.2.1 source regression helpers; these do not execute UIKit or Objective-C."""
import math, re

KEYS = ['purple','blue','red','pink','green','aurora','sunset','sakura',
        'nebula','firefly','rainbow','coral','sharingan3','mangekyo3','mangekyo6']

def verify(root):
    theme = (root/'PSTheme.h').read_text()
    renderer = (root/'PSRenderer.h').read_text()
    prefs = (root/'prefs/PSPrefs.m').read_text()
    names = theme.split('PSThemeNames(void)',1)[1].split('}',1)[0]
    assert re.findall(r'@"([a-z0-9]+)"', names) == KEYS, '15 canonical theme keys/order'
    mapping = prefs.split('PSThemeDisplayName(',1)[1].split('\n}',1)[0]
    assert set(re.findall(r'@"([a-z0-9]+)"\s*:', mapping)) == set(KEYS), '15 readable display names'
    helper = theme.split('PSThumbScale(',1)[1].split('\n}',1)[0]
    for marker in ['NSNumber.class', 'doubleValue', '1.0', 'isfinite(scale)', 'MIN(1.4, MAX(0.6, scale))']:
        assert marker in helper, ('thumb scale contract',marker)
    assert '@"thumbScale":@1.0' in prefs, 'default scale 100%'
    for marker in ['thumbScaleSlider.minimumValue = 60', 'thumbScaleSlider.maximumValue = 140',
                   'thumbSizeChanged:', 'thumbSizeCommitted:', 'resetThumbSize:',
                   'if (!sender.isTracking)', 'round(PSThumbScale(', '[self saveValue:@1.0 key:@"thumbScale"]']:
        assert marker in prefs, ('scale UI/commit',marker)
    scale = renderer.split('CGFloat thumbSide=',1)[1].split('[self loadState:on];',1)[0]
    for marker in ['27.0*PSThumbScale(prefs)', 'self.thumb.bounds=thumbBounds',
                   'self.spin.bounds=thumbBounds', 'self.spin.position=thumbCenter',
                   'self.spin.cornerRadius=thumbSide/2.0', 'for (CALayer *layer in self.thumbs)',
                   'layer.bounds=thumbBounds; layer.position=thumbCenter;']:
        assert marker in 'CGFloat thumbSide='+scale, ('both state layers scaled',marker)
    for bad in ['self.root.', 'self.track.', 'removeAnimation', 'open(', 'imageKeys=', 'motionKey=']:
        assert bad not in scale, ('visual-only size update',bad)
    assert 'spin.frame' not in renderer and '_spin.frame' not in renderer, 'rotating layer uses bounds+position'
    assert 'mustSettle=!self.configured || reconfigured' in renderer
    assert 'if (thumb && eyeTheme)' in theme
    for key in KEYS[-3:]:
        assert f'if ([theme isEqualToString:@"{key}"]) return' in theme, ('new palette',key)
    for marker in ['i<3', 'i<12', 'radius=i%2 ? 4.7 : 10.5', 'eyeTheme && !on', 'else if (thumb)']:
        assert marker in theme, ('eye motif contracts',marker)
    # Retain pre-existing resource bounds and unsafe-path exclusions.
    for marker in ['count<=120', 'w>4096', 'h>4096', 'w*h>16000000',
                   'totalPixels>96000000', 'st.st_size<=16*1024*1024',
                   'cache.totalCostLimit=24*1024*1024', 'cache.countLimit=48', 'O_NOFOLLOW']:
        assert re.search(re.escape(marker) + r'(?![0-9])', theme), ('image safety budget',marker)
    refresh = prefs.split('- (void)refreshPreview {',1)[1].split('\n}',1)[0]
    assert 'preview[@"thumbScale"]' in refresh
    for bad in ['setOn:', 'previewSwitch.on =', 'PSWritePrefs(', 'saveValue:']:
        assert bad not in refresh, ('independent preview',bad)
    assert 'direction < 0 ? (index + themes.count - 1) % themes.count : (index + 1) % themes.count' in prefs
    assert '[self saveValue:themes[next] key:@"theme"]' in prefs
    for marker in ['self.themesExpanded = NO', 'self.themeGridContainer.hidden = YES',
                   'allThemes = PSThemeNames()', 'i < allThemes.count; i += 2',
                   'j < MIN(i + 2, allThemes.count)', 'row.arrangedSubviews.count == 1',
                   'self.themeGridButtons[key] = button', 'UIAccessibilityTraitSelected',
                   'button.selected = selected', 'name.adjustsFontForContentSizeCategory = YES']:
        assert marker in prefs, ('inline all-theme gallery',marker)
    expand = prefs.split('- (void)toggleThemeGallery:',1)[1].split('\n}',1)[0]
    for marker in ['self.themesExpanded = !self.themesExpanded',
                   'self.themeGridContainer.hidden = !self.themesExpanded',
                   '@"收起全部主题"', '@"展开全部15款"']:
        assert marker in expand, marker
    for bad in ['PSWritePrefs(', 'saveValue:', '[self refresh]', 'setOn:']:
        assert bad not in expand, ('expansion is only transient view state',bad)
    direct = prefs.split('- (void)galleryThemeTapped:',1)[1].split('\n}',1)[0]
    assert '[PSThemeNames() containsObject:theme]' in direct
    assert '[self saveValue:theme key:@"theme"]; [self refresh];' in direct
    for bad in ['themesExpanded =', 'PSDeleteAsset(', 'setOn:', 'key:@"enabled"']:
        assert bad not in direct, ('direct selection preserves independent state',bad)
    cells = [(i,j) for i in range(0,15,2) for j in range(i,min(i+2,15))]
    assert [j for i,j in cells] == list(range(15))
    # Numeric reference model ONLY: checks specified range/step/wrap invariants.
    def clamp(value):
        v = float(value) if isinstance(value,(int,float)) else 1.0
        return min(1.4,max(.6,v)) if math.isfinite(v) else 1.0
    for value, expected in [(None,1), ('0.7',1), ({},1), (math.nan,1),
                            (math.inf,1), (-math.inf,1), (-3,.6), (4,1.4),
                            (.6,.6),(1,1),(1.4,1.4),(True,1),(False,.6)]:
        assert clamp(value) == expected
    steps = {math.floor(clamp(i/1000)*20+.5)*5 for i in range(600,1401)}
    assert steps == set(range(60,141,5))
    for i in range(15):
        assert ((i+1)%15-1)%15 == i and ((i+14)%15+1)%15 == i
    for percent in steps:
        side=27*percent/100
        assert math.isclose(side/2-side/2,0)
        assert 16.2-1e-8 <= side <= 37.8+1e-8
    print('PASS: 0.2.1 size/default/dual-state layer contracts, 15 keys/palettes, independent preview, safe image budgets; numeric reference models only.')
