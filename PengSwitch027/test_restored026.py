#!/usr/bin/env python3
"""Compare 026 native interaction and 028 animation code with release snapshots."""
from pathlib import Path
import hashlib
if not __debug__: raise RuntimeError('Requires assertions')
base=Path(__file__).resolve().parent/'PengSwitch'
# 0.2.8 build 11: 69422f4, all 17 themes and final animation dispatch.
refs={'PSReferenceData.h': 'aff57526ecb40bc2cc9c3bc1c6e581892578cb379db8996cb7f5aead54e5c182',
 'PSReferenceMotion.h': '066eed081077622c76be76e84c7dbdeee9c352bbb67c0a148a65ace72e1121b1',
 'PSReferenceRaster.h': '792f45a38c30455d651fe6d3b5025688f8162cdb414246cbc2ea0badce532749',
 'PSReferenceRenderer.inc': '7ad40d716f40bf5c808eb36cf15e46ac329dd52f33ad25df17233246df8f9356',
 'PSReferenceThemes.h': '1b58fdddc77faeb59d672817f848c3315cdcc623a4556d72f9116daaa150295a'}
for name, expected in refs.items():
    assert hashlib.sha256((base/name).read_bytes()).hexdigest()==expected,name
renderer=(base/'PSRenderer.h').read_text()
start='    [self syncRingScene]; // Static on initial entry'
assert hashlib.sha256(renderer[renderer.index(start):].encode()).hexdigest()=='d2123edbb70548583b64e7afdf24f165e5f44b4c6ae906d55d477b61643c4973'
print('PASS: 028 artwork, part motions, position, fades, reversal and completion unchanged for themes 24-40')
# For original themes reference17 is false; specialize only those two branches.
# The previous checks pin the exact bytes inclusive of both new branches.
sections=[('Tweak.xm',
  '@interface PSDecoration : NSObject',
  'static void PSRequestPreferences(BOOL force) {',
  'cd5e23f3d95a90b57f6c4d9ec512493fdaf221d4e77cfc809c865b811768c300'),
 ('Tweak.xm',
  '// Native setters can synchronously',
  '%ctor {',
  'c83ec89332aa5506b4b1909b0dbf926ba874b04f5971b0a6be5270d092e84ae8'),
 ('PSRenderer.h',
  '    BOOL ringMorph=PSIsRingMorphTheme(PSSelectedTheme(self.preferences));',
  '- (void)discardHiddenState {',
  'fa0017edf04a9be676ffaa127e52bb2e2f661fe99702509acc9ca691b6f47353'),
 ('PSRenderer.h',
  '    BOOL imagesChanged=',
  '    [self loadState:on];',
  '6a64dea850a7d1d9903f72e33b905f73148108047cd4b590ccb404aa72b633a2'),
 ('PSRenderer.h',
  '    [self syncRingScene]; // Static on initial entry',
  '    [self updateLoops];\n',
  'cf29c942ebcfad1aac06b274b48c47351a389ed524f04c360d9da993f730ad04')]
for name, begin, end, digest in sections:
    source=(base/name).read_text().replace('PengSwitchCoreDecoration','PSDecoration').replace('PengSwitchCoreRenderer','PSRuntimeRenderer')
    i=source.index(begin); j=source.index(end,i)
    block=source[i:j]
    if begin==start:
        block=block.replace('        if(reference17)move.duration=PSRefTime(referenceTheme,PSSpeed(prefs));\n','')
        block=block.replace('fade.duration=reference17?PSRefTime(referenceTheme,PSSpeed(prefs)):.25;', 'fade.duration=.25;')
    assert hashlib.sha256(block.encode()).hexdigest()==digest,(name,begin)
print('PASS: 5 original 026 blocks: queue, tracking and hooks, idle rotation, motion eligibility and legacy position/fades')
