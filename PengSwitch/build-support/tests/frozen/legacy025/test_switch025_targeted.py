#!/usr/bin/env python3
"""New025 focused source negatives; actual final CLI contracts, no native build."""
import json,pathlib,shutil,tempfile
import test_switch025_regressions as s
PREF_CASES = [
 ('master_removed','prefs/PSPrefs.m','[self addToggle:@"enabled" title:@"启用动态开关"','[self addToggle:@"other" title:@"启用动态开关"'),
 ('master_duplicated','prefs/PSPrefs.m','[self addToggle:@"enabled" title:@"启用动态开关"','[self addToggle:@"enabled" title:@"启用动态开关" subtitle:@"duplicate" to:content]; [self addToggle:@"enabled" title:@"启用动态开关"'),
 ('master_outside_hero','prefs/PSPrefs.m','to:content];','to:self.stack];'),
 ('master_subtitle_changed','prefs/PSPrefs.m','subtitle:@"默认关闭；开启后应用于允许加载插件的 App 中常见标准 UISwitch"','subtitle:@"默认开启"'),
 ('master_before_detail','prefs/PSPrefs.m','[content addArrangedSubview:detail];','// detail moved behind master'),
 ('standalone_general_card','prefs/PSPrefs.m','[self addNavigationHero];','[self addNavigationHero]; UIStackView *general = [self card];'),
 ('footer_identity_brand_lost','prefs/PSPrefs.m','@"鹏的动态开关 · 版本 %@"','@"版本 %@"'),
 ('footer_identity_hardcoded','prefs/PSPrefs.m','[NSString stringWithFormat:@"鹏的动态开关 · 版本 %@", version]','@"鹏的动态开关 · 版本 0.2.5"'),
 ('footer_identity_bundle','prefs/PSPrefs.m','[NSBundle bundleForClass:self.class]','NSBundle.mainBundle'),
 ('footer_identity_build_not_version','prefs/PSPrefs.m','objectForInfoDictionaryKey:@"CFBundleShortVersionString"','objectForInfoDictionaryKey:@"CFBundleVersion"'),
 ('footer_identity_multiline','prefs/PSPrefs.m','footerVersion.numberOfLines = 1;','footerVersion.numberOfLines = 0;'),
 ('footer_identity_no_fit','prefs/PSPrefs.m','footerVersion.adjustsFontSizeToFitWidth = YES;','footerVersion.adjustsFontSizeToFitWidth = NO;'),
 ('footer_identity_scale','prefs/PSPrefs.m','footerVersion.minimumScaleFactor = .65;','footerVersion.minimumScaleFactor = 1;'),
 ('footer_identity_identifier','prefs/PSPrefs.m','@"PengSwitchFooterIdentity"','@"PengSwitchOtherIdentity"'),
 ('footer_identity_not_last','prefs/PSPrefs.m','@[footerMotto, footerOriginal, footerVersion]','@[footerVersion, footerMotto, footerOriginal]'),
 ('footer_not_final_child','prefs/PSPrefs.m','[self.stack addArrangedSubview:footer];','[self.stack addArrangedSubview:footer]; [self.stack addArrangedSubview:previewThemeRow];'),
 ('footer_author_returns','prefs/PSPrefs.m','UILabel *footerMotto =','UILabel *footerAuthor = [self label:@"作者 鹏gg" size:12 color:PSPurple()]; UILabel *footerMotto ='),
 ('footer_title_returns','prefs/PSPrefs.m','UILabel *footerMotto =','UILabel *footerTitle = [self label:@"鹏的动态开关" size:23 color:UIColor.whiteColor]; UILabel *footerMotto ='),
 ('footer_motto_lost','prefs/PSPrefs.m','@"让每一次切换，都有自己的光。"','@""'),
 ('footer_original_lost','prefs/PSPrefs.m','@"PENG SWITCH  /  ORIGINAL"','@""'),
 ('version024_rejected','control','Version: 0.2.5','Version: 0.2.4'),
 ('build7_rejected','prefs/Info.plist','<string>8</string>','<string>7</string>'),
]
RUNTIME_CASES = json.loads(pathlib.Path(__file__).with_name('runtime025-negative-cases.json').read_text())
assert len(RUNTIME_CASES)==31, '31 explicitly reviewed025 motion/gate/line-cycle negatives'

def main():
    s.run_source(s.SOURCE)
    rows=[]
    with tempfile.TemporaryDirectory(prefix='pengswitch025-targeted-') as tmp:
        root=pathlib.Path(tmp)/'source'
        shutil.copytree(s.SOURCE,root,ignore=shutil.ignore_patterns('__pycache__','.theos','packages','generated'))
        s.run_source(root)
        for name,filename,old,new in PREF_CASES+RUNTIME_CASES:
            path=root/filename; original=path.read_text()
            assert original.count(old)>=1, ('025 exact mutation anchor',name,old)
            try:
                path.write_text(original.replace(old,new,1))
                s.expect_reject('new025_'+name,lambda:s.run_source(root),rows)
            finally:path.write_text(original)
        s.run_source(root)
    assert len(PREF_CASES)==22
    assert len(rows)==len(PREF_CASES)+len(RUNTIME_CASES)
    print(json.dumps({'result':'PASS','positive_controls':3,'prefs_negative_count':22,'runtime_negative_count':len(RUNTIME_CASES),'negative_count':len(rows),'mutations':rows,'compiled_release_tested':False,'UIKit_executed':False,'device_tested':False},ensure_ascii=False,indent=2))
if __name__=='__main__':main()
