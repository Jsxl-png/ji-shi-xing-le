#!/usr/bin/env python3
"""Twelve independent 024 source mutations; no native/visual/device claim."""
import pathlib,shutil,tempfile,json
import test_switch025_regressions as s
CASES = [
 ('width64', 'PSTheme.h', 'return CGSizeMake(PSUsesWideTrack(theme) ? 64 : 51,31);', 'return CGSizeMake(PSUsesWideTrack(theme) ? 63 : 51,31);'),
 ('wide_predicate_leaks17', 'PSTheme.h', 'return [theme isEqualToString:@"v_susanoonight"];', 'return [theme isEqualToString:@"v_susanoonight"] || [theme isEqualToString:@"v_mintflow"];'),
 ('custom_predicate_leaks15', 'PSTheme.h', 'return PSUsesWideTrack(theme) || [theme isEqualToString:@"v_mintflow"];', 'return YES;'),
 ('tracking_hides_custom', 'Tweak.xm', 'root.hidden=(tracking && !keepCustom) || control.hidden || control.alpha<=0;', 'root.hidden=tracking || control.hidden || control.alpha<=0;'),
 ('tracking_native_result_ignored', 'Tweak.xm', '@try { result=%orig; } @finally { if (keepCustom) PSEndNativeMutation(self,depth); }', '@try { result=YES; } @finally { if (keepCustom) PSEndNativeMutation(self,depth); }'),
 ('opaque_underlay', 'PSRenderer.h', '[PSVideoThemePalette(PSSelectedTheme(prefs),on).firstObject colorWithAlphaComponent:1].CGColor : NULL;', '[PSVideoThemePalette(PSSelectedTheme(prefs),on).firstObject colorWithAlphaComponent:.5].CGColor : NULL;'),
 ('disabled_cover_dimmed', 'PSRenderer.h', 'self.root.opacity=keepCustom ? 1 : (enabled ? 1 : .45);', 'self.root.opacity=enabled ? 1 : .45;'),
 ('neutral_restore_lost', 'PSRenderer.h', 'UIImage *first=image.images.firstObject ?: image;\n        self.tracks[index].contents=first.CGImage ? (__bridge id)first.CGImage : nil;\n    }\n    for (CALayer *child', 'UIImage *first=image.images.firstObject ?: image;\n        self.tracks[index].contents=nil;\n    }\n    for (CALayer *child'),
 ('neutral_static_fallback_lost', 'PSRenderer.h', 'if (PSKeepsCustomAppearance(theme) && !base.CGImage) return;', 'if (NO) return;'),
 ('custom_origin_overlaid', 'PSRenderer.h', 'if (PSKeepsCustomAppearance(theme) && !customOrigin) {', 'if (PSKeepsCustomAppearance(theme)) {'),
 ('rtl_custom_image_mirrored', 'PSRenderer.h', 'BOOL mirror=keepCustom && rtl && ![self.trackCustomOrigins[i] boolValue];', 'BOOL mirror=keepCustom && rtl;'),
 ('static_flow_neutral_double_foreground', 'PSVideoThemes.h', 'static inline void PSVideoFlowBase(CGContextRef c, BOOL on) {', 'static inline void PSVideoFlowBase(CGContextRef c, BOOL on) { PSVideoFlowLinePath(0,on);'),
]
def main():
 s.run_source(s.SOURCE) # fresh positive immediately before this subset
 rows=[]
 with tempfile.TemporaryDirectory(prefix='pengswitch024-direct-') as temp:
  root=pathlib.Path(temp)/'source'
  shutil.copytree(s.SOURCE,root,ignore=shutil.ignore_patterns('__pycache__','.theos','packages','generated'))
  s.run_source(root)
  for name,filename,old,new in CASES:
   path=root/filename;original=path.read_text()
   count=original.count(old)
   assert count==(2 if name=='tracking_native_result_ignored' else 1), ('Exact mutation anchor',name,count)
   try:
    path.write_text(original.replace(old,new,1))
    s.expect_reject('direct024_'+name,lambda:s.run_source(root),rows)
   finally:path.write_text(original)
  s.run_source(root)
 assert len(rows)==12
 print(json.dumps({'result':'PASS','positive_controls':3,'negative_count':12,'mutations':rows,'compiled_release_tested':False,'device_tested':False},indent=2))
if __name__=='__main__':main()
