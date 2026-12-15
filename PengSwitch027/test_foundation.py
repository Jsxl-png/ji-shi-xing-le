#!/usr/bin/env python3
"""Run production ID resolution + 68 scene lookups with Apple Foundation, not UIKit."""
from pathlib import Path
import subprocess, tempfile
p = Path(__file__).resolve().parent / 'PengSwitch'

def function(file, name):
    source = (p / file).read_text()
    start = source.index(name + '(')
    return source[source.rindex('static inline ',0,start):source.index('\n}',start)+2] + '\n'

code = '#import <Foundation/Foundation.h>\n#import <dispatch/dispatch.h>\n#include "PSReferenceData.h"\n#include <assert.h>\n'
for file, name in [('PSVideoThemes.h','PSVideoThemeNames'), ('PSSimpleThemes.h','PSSimpleThemeNames'),
                   ('PSReferenceThemes.h','PSReferenceThemeNames'), ('PSReferenceThemes.h','PSIsReferenceTheme'),
                   ('PSTheme.h','PSThemeNames'), ('PSTheme.h','PSSelectedTheme'), ('PSReferenceRaster.h','PSRefSceneFor')]:
    code += function(file, name)
code += r'''
int main(void) {
  @autoreleasepool {
    NSArray<NSString *> *themes = PSThemeNames();
    assert(themes.count == 40);
    int scenes = 0;
    for (NSUInteger i=0; i<themes.count; i++) {
      NSDictionary *saved = @{@"theme":themes[i], @"enabled":@YES};
      NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:saved format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
      NSDictionary *read = [NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL];
      NSString *key = PSSelectedTheme(read);
      assert([key isEqualToString:themes[i]] && PSIsReferenceTheme(key)==(i>=23));
      for (int k=0;k<4;k++) {
        const PSRefScene *s=PSRefSceneFor(key,k>=2,k%2);
        if (i<23) { assert(!s); continue; }
        assert(s==&PSRefScenes[4*(i-23)+k] && s->count>0);
        scenes++;
      }
    }
    assert(scenes==68);
    for (id bad in @[@{},@{@"theme":@24},@{@"theme":@"ref_fake"}]) assert([PSSelectedTheme(bad) isEqualToString:@"purple"]);
    puts("PASS: 40 binary plist round trips, 68 new scenes, 3 invalid cases (not UIKit)");
  }
}
'''
with tempfile.TemporaryDirectory() as td:
    f=Path(td)/'check.mm'; f.write_text(code)
    subprocess.run(['xcrun','--sdk','macosx','clang++','-std=c++17','-Os','-fobjc-arc','-fblocks','-I',p,f,'-framework','Foundation','-o',f.with_suffix('')],check=True)
    subprocess.run([f.with_suffix('')],check=True)
