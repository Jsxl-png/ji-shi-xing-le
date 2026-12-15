#!/usr/bin/env python3
"""Authorized source/synthetic-only final validation. Never compiles or uploads."""
if not __debug__:raise RuntimeError('Validation refuses Python optimization; assertions are mandatory')
import datetime,hashlib,json,os,pathlib,shutil,subprocess,sys,time,traceback
D=pathlib.Path(__file__).resolve().parent;W=D.parent;P=W/'PengSwitch'
STAGES=[]; TMP=D/'tmp'; TMP.mkdir(exist_ok=True)
PROTECTED={'pre-media025':W/'pre-media025','old024':W.parent/'switch024-work/publication024-v2/snapshot/PengSwitch'}
report={'result':'BLOCKED','compilation':False,'clang_or_Logos_syntax':False,'seal':False,'upload':False,'CI':False,'UIKit_executed':False,'ImageIO_executed':False,'HEIC_real_device_verified':False,'synthetic_package_is_real_deb':False}
def digest(data):return hashlib.sha256(data).hexdigest()
def tree(root):
    paths=subprocess.check_output(['rg','--files','-uuu',str(root)],text=True).splitlines()
    return {str(pathlib.Path(n).relative_to(root)):digest(pathlib.Path(n).read_bytes()) for n in sorted(paths) if '__pycache__' not in pathlib.Path(n).parts and not pathlib.Path(n).is_symlink()}
def save():
    report['stages']=STAGES
    (D/'validation-final.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    lines=['# PengSwitch 0.2.5 media validation', '', 'Result: '+report['result'], '','Compilation / clang / Logos / seal / upload / CI: **false**.', 'UIKit and ImageIO execution: **false**; real-device HEIC decoding **NOT verified**.', 'Synthetic package fixtures are not a real release DEB.', '']
    if 'counts' in report:lines+=['Counts: `'+json.dumps(report['counts'],ensure_ascii=False)+'`','']
    for s in STAGES:lines+=['- '+s['stage']+': exit '+str(s['exit'])+'; stdout SHA256 '+s['stdout_sha256']+'; stderr SHA256 '+s['stderr_sha256']]
    if 'error' in report:lines+=['','Blocker: '+report['error']]
    (D/'validation-final.md').write_text('\n'.join(lines)+'\n')
def run(stage,args,expected=0):
    out=D/(stage+'.stdout');err=D/(stage+'.stderr')
    if out.exists() or err.exists():raise RuntimeError('Refuse overwriting previous stage evidence '+stage)
    before=tree(P);t=time.monotonic()
    with out.open('wb') as a,err.open('wb') as b:r=subprocess.run(args,cwd=W,stdout=a,stderr=b,env={**os.environ,'PYTHONDONTWRITEBYTECODE':'1','TMPDIR':str(TMP)})
    item={'stage':stage,'argv':args,'cwd':str(W),'exit':r.returncode,'expected_exit':expected,'seconds':round(time.monotonic()-t,3),'finished_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'stdout':str(out),'stderr':str(err),'stdout_bytes':out.stat().st_size,'stderr_bytes':err.stat().st_size,'stdout_sha256':digest(out.read_bytes()),'stderr_sha256':digest(err.read_bytes()),'source_before_sha256':before,'source_after_sha256':tree(P)}
    STAGES.append(item);save()
    assert item['source_before_sha256']==item['source_after_sha256'],('Live source changed during stage',stage)
    assert r.returncode==expected,(stage,'unexpected exit',r.returncode)
    return out

def main():
    auth=json.loads((D/'finalAUTH.json').read_text())
    assert auth.get('authorized') is True and auth.get('scope')=='source-and-synthetic-only','Explicit parent finalAUTH required'
    media_path=W/'media025/media025-final.json'
    if not media_path.exists():media_path=W/'media025-final.json'
    media=json.loads(media_path.read_text());report['media_artifact']=str(media_path);report['media_artifact_sha256']=digest(media_path.read_bytes());report['authorization']=auth
    assert auth.get('media_final_sha256')==report['media_artifact_sha256'],'AUTH must bind exact media final JSON'
    for name,h in auth['source_sha256'].items():assert digest((P/name).read_bytes())==h,('AUTH source hash',name)
    assert set(auth['source_sha256'])=={'PSTheme.h','prefs/PSPrefs.m'},'AUTH must bind both media files'
    report['source_before_sha256']=tree(P)
    report['protected_before_sha256']={k:tree(p) for k,p in PROTECTED.items()}
    report['parent_old1018_review_sha256']=digest((W/'parent-validation-review.json').read_bytes())
    save()
    py=[sys.executable,'-B']
    run('direct-final',py+[str(P/'verify_features023.py')])
    run('source-final',py+[str(P/'verify_source.py'),'--scheme','rootless'])
    run('ledger-audit-final',py+[str(D/'audit025_media.py')])
    old={}
    for name,script in [('old917','test_switch025_regressions.py'),('old-direct12','test_switch025_direct.py'),('old-import36','test_switch025_import_markers.py'),('old-targeted53','test_switch025_targeted.py')]:
        out=run(name,py+[str(D/script)]);old[name]=json.loads(out.read_text())
    assert [old[k]['negative_count'] for k in old]==[917,12,36,53]
    o=old['old917']; expected={'source_mutations':31,'package_mutations':58,'roothide_mutations':44,'track_source_mutations':84,'track_binary_and_archive_mutations':529,'final16_source_mutations':67,'final16_binary_mutations':104}
    for k,n in expected.items():assert len(o[k])==n,(k,n)
    assert old['old-targeted53']['prefs_negative_count']==22 and old['old-targeted53']['runtime_negative_count']==31
    new=json.loads(run('media108',py+[str(D/'test_media025.py')]).read_text());assert new['negative_count']==108
    for name in ['verify_features023.py','verify_source.py','verify_deb.py']:
        run('optimization-refused-'+name[:-3],[sys.executable,'-B','-O',str(P/name)],1)
    fresh=[]
    for scheme in ('rootless','roothide'):
        root=D/('fresh-'+scheme)
        assert not root.exists(),('Fresh root must not already exist',root)
        shutil.copytree(P,root,ignore=shutil.ignore_patterns('__pycache__','generated','.theos','packages'))
        run('fresh-'+scheme+'-prepare1',py+[str(root/'build-support/prepare_variant.py'),str(root),'--scheme',scheme]);first=tree(root)
        run('fresh-'+scheme+'-prepare2',py+[str(root/'build-support/prepare_variant.py'),str(root),'--scheme',scheme]);second=tree(root)
        assert first==second,('prepare not idempotent',scheme)
        run('fresh-'+scheme+'-source',py+[str(root/'verify_source.py'),'--scheme',scheme])
        fresh.append({'scheme':scheme,'clean_copy':True,'prepare_idempotence':True,'source_sha256':second})
    report['fresh_schemes']=fresh
    report['source_after_sha256']=tree(P);assert report['source_before_sha256']==report['source_after_sha256']
    report['protected_after_sha256']={k:tree(p) for k,p in PROTECTED.items()}
    assert report['protected_before_sha256']==report['protected_after_sha256'],'Protected old evidence changed'
    report['protected_old_evidence_unchanged']=True
    report['counts']={'old':1018,'new_direct_source':64,'new_spec_models':32,'new_transaction_models':12,'new':108,'total_negative_cases':1126}
    report['count_formula']='31+58+44+84+529+67+104+12+36+22+31 + 4*16+32+4*3 =1126'
    report['result']='PASS';report['known_blockers']=[];save()
if __name__=='__main__':
    try:main()
    except Exception as e:
        report['error']=repr(e);report['traceback']=traceback.format_exc();save();raise
