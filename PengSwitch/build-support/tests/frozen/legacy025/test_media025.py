#!/usr/bin/env python3
"""64 direct-source mutations +32 specification +12 transaction models.

Neither the original nor mutated Objective-C is compiled/executed. Pure models
are not ImageIO, real HEIC normalization, pixel verification or a device test.
"""
if not __debug__:raise RuntimeError('Assertions mandatory')
import collections,hashlib,json,pathlib,sys
D=pathlib.Path(__file__).resolve().parent;P=D.parent/'PengSwitch'
sys.path.insert(0,str(P));import verify_features023 as v
import media_models

def rejected(callback,name):
    try:callback()
    except (AssertionError,ValueError):return
    raise AssertionError(('Missed source media negative',name))

def exact_media_admission(text, filename):
    # The public ledger admission is exact hunk restoration PLUS full-file SHA.
    # Unchanged regions (e.g. the retained160px literal) must also remain locked.
    restored=v.normalize025_media(text,filename,strict=True)
    assert v.sha256_text(restored)==v.APPROVED025_MEDIA_PRE_SHA[filename],('media bytes outside exact reviewed hunks',filename)
    assert v.sha256_text(text)==v.APPROVED025_MEDIA_FINAL_SHA[filename],('exact AUTH source SHA',filename)

def main():
    theme=(P/'PSTheme.h').read_text();prefs=(P/'prefs/PSPrefs.m').read_text()
    source={'PSTheme.h':theme,'prefs/PSPrefs.m':prefs}
    v.verify025_media_contracts(theme,prefs);v.verify025_media(P)
    exact_media_admission(theme,'PSTheme.h');exact_media_admission(prefs,'prefs/PSPrefs.m')
    rows=[]
    assert len(v.MEDIA025_CASES)==4*16
    assert collections.Counter(c[0] for c in v.MEDIA025_CASES)==dict.fromkeys(['format_and_budgets','bounded_io','heic_normalization','transaction_thumbnail_and_preservation'],16)
    for group,name,filename,body,old,new in v.MEDIA025_CASES:
        raw=source[filename];section=v.block(raw,body) if body else raw
        assert section.count(old)==1,(name,'mutation anchor must occur exactly once in actual body',section.count(old))
        changed=section.replace(old,new,1)
        assert changed!=section
        mutated=raw.replace(section,changed,1)
        candidate=dict(source);candidate[filename]=mutated
        rejected(lambda:v.verify025_media_contracts(candidate['PSTheme.h'],candidate['prefs/PSPrefs.m']),name)
        rejected(lambda:exact_media_admission(mutated,filename),name+'_exact_ledger')
        rows.append({'name':name,'group':group,'kind':'direct-source-only','rejected':True,'semantic_contract_rejected':True,'strict_exact_media_ledger_rejected':True})
    assert len(rows)==64
    models=media_models.run();assert models['negative_count']==32+4*3
    v.verify025_media_contracts(theme,prefs);v.verify025_media(P)
    exact_media_admission(theme,'PSTheme.h');exact_media_admission(prefs,'prefs/PSPrefs.m')
    print(json.dumps({'result':'PASS','source_positive_controls':4,'source_negative_count':64,'specification_model_negative_count':32,'transaction_model_negative_count':12,'negative_count':64+32+4*3,'expected_formula':'4*16+32+4*3=108','source_mutations':rows,'models':models,'compilation':False,'ObjC_executed':False,'UIKit_executed':False,'ImageIO_executed':False,'HEIC_real_device_verified':False},ensure_ascii=False,indent=2))
if __name__=='__main__':main()
