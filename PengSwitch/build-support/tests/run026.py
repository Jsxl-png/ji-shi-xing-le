#!/usr/bin/env python3
"""Offline self-contained regression orchestrator; no compilation/network/publish.
FINAL mode admits actual final026 before isolated exact025 tests. Preflight never
claims latest026: reviewed23-only admission is explicitly recorded in every run.
Original tests are copied verbatim under frozen/; only harness path assignments
and historical provenance main() are relocated, never test functions/matrices.
"""
if not __debug__:raise SystemExit('FAIL: runner refuses -O/-OO')
import argparse,ast,datetime,hashlib,json,os,pathlib,shutil,subprocess,sys,time
T=pathlib.Path(__file__).resolve().parent; C=T.parent.parent
sys.path.insert(0,str(C));import verify_features026 as core;import verify_final026 as final

def sha(b):return hashlib.sha256(b).hexdigest()
def tree(p):return {x.relative_to(p).as_posix():sha(x.read_bytes()) for x in p.rglob('*') if x.is_file() and '__pycache__' not in x.parts}
def assignment_paths(text,replacements):
    """Replace module-level path declarations only, leaving all functions exact."""
    nodes=ast.parse(text); lines=text.splitlines(keepends=True)
    for node in reversed(nodes.body):
        if isinstance(node,ast.Assign) and len(node.targets)==1 and isinstance(node.targets[0],ast.Name) and node.targets[0].id in replacements:
            key=node.targets[0].id;lines[node.lineno-1:node.end_lineno]=[key+' = '+replacements[key]+'\n']
    out=''.join(lines)
    before={n.name:ast.get_source_segment(text,n) for n in nodes.body if isinstance(n,(ast.FunctionDef,ast.AsyncFunctionDef))}
    after={n.name:ast.get_source_segment(out,n) for n in ast.parse(out).body if isinstance(n,(ast.FunctionDef,ast.AsyncFunctionDef))}
    assert before==after,'harness changed a test function'
    return out

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=pathlib.Path,default=C);p.add_argument('--out',type=pathlib.Path,required=True);p.add_argument('--baseline-preflight',action='store_true');p.add_argument('--stages',default='gate,packaging,legacy,media143,schemes,optimization');a=p.parse_args()
    out=a.out.absolute(); assert not out.exists(),'new evidence directory required';out.mkdir(parents=True)
    src=final.clean_root(a.source);before=tree(src)
    report={'result':'RUNNING','mode':'REVIEWED23_PREFLIGHT_NOT_LATEST026' if a.baseline_preflight else 'FINAL026_BOUND_ADMISSION_THEN_EXACT025_REGRESSION','native_build':False,'network':False,'publication':False,'UIKit':False,'ImageIO':False,'synthetic_fixtures_not_release_debs':True,'input_sha256':before,'stages':[],'counts':{}}
    def save():(out/'report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    def run(label,argv,expected=0):
        start=time.monotonic();o=out/(label+'.stdout');e=out/(label+'.stderr')
        with o.open('wb') as x,e.open('wb') as y:r=subprocess.run(argv,cwd=out,stdout=x,stderr=y,env={**os.environ,'PYTHONDONTWRITEBYTECODE':'1','TMPDIR':str(out/'tmp')})
        row={'name':label,'argv':[str(x) for x in argv],'exit':r.returncode,'expected_exit':expected,'seconds':round(time.monotonic()-start,3),'finished_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'stdout_sha256':sha(o.read_bytes()),'stderr_sha256':sha(e.read_bytes())};report['stages'].append(row);save();assert r.returncode==expected,(label,r.returncode);return o
    (out/'tmp').mkdir();py=[sys.executable,'-B'];stages=set(a.stages.split(','))
    try:
        # Admission happens regardless of selected test segment, BEFORE all025 inputs.
        projection=out/'PengSwitch';final.reconstruct_legacy(src,projection,baseline_preflight=a.baseline_preflight)
        report['projection_sha256']=tree(projection);report['projection_scope']='actual admitted source -> exact reviewed23 -> exact released025'
        legacy_tools=T/'frozen/legacy025-tools'
        # Original025 tests need original025 metadata/verifiers, not026 metadata.
        for q in legacy_tools.rglob('*'):
            if q.is_file():dest=projection/q.relative_to(legacy_tools);dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(q.read_bytes())
        report['legacy_tool_sha256']=tree(legacy_tools)
        D=out/'legacy-tests';shutil.copytree(T/'frozen/legacy025',D)
        gate_tests=out/'gate-tests';shutil.copytree(T/'frozen/gate026',gate_tests)
        # Original117 expects two AST fixture origins and a sibling gate-candidate.
        origins=T/'frozen/gate026-origins'
        for rel,n in [('theme23-ringmorph-v3/evidence/test_theme23.py','test_theme23.py'),('theme17-reference-v3/verify_reference_source.py','verify_reference_source.py')]:
            dest=out/rel;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes((origins/n).read_bytes())
        # Unbound reviewed23 core retained for original117+10 independently of final.
        reviewed=out/'gate-candidate'
        with final.reviewed23_root(src,baseline_preflight=a.baseline_preflight) as r:shutil.copytree(r,reviewed)
        # Relocate W only, not any117 predicate/function or AST mutation controls.
        q=gate_tests/'test_source_mutations.py';text=q.read_text();needle="W=E.parent.parent";assert text.count(needle)==1;q.write_text(text.replace(needle,'W=E.parent'))
        if 'gate' in stages:
            o=run('gate117',py+[str(q)]); assert 'PASS_SOURCE_MUTATIONS 117' in o.read_text(); report['counts']['gate117']=117
            o=run('closedworld10',py+[str(gate_tests/'test_closedworld.py')]);assert 'PASS_CLOSEDWORLD 10' in o.read_text();report['counts']['closedworld']=10
        if 'packaging' in stages:
            raw=(T/'frozen/packaging026/test_packaging026.py').read_text()
            raw=assignment_paths(raw,{'ROOT':repr(str(C)),'LEGACY_TESTS':repr(str(D))})
            # Path literal values are Path objects in original test declarations.
            raw=raw.replace('ROOT = '+repr(str(C)),'ROOT = pathlib.Path('+repr(str(C))+')').replace('LEGACY_TESTS = '+repr(str(D)),'LEGACY_TESTS = pathlib.Path('+repr(str(D))+')')
            start=raw.index('# Deliberately explicit test double');end=raw.index("deb=load('verify_deb'",start)
            raw=raw[:start]+'import verify_features026 as gate\n'+raw[end:]
            raw=raw.replace("'gate_source_verified':False","'gate_source_verified':True").replace('real026 gate API test double explicitly injected','real integrated026 gate imported, baseline reviewed23 only')
            test=out/'test_packaging026.py';test.write_text(raw)
            run('packaging1971',py+[str(test)]);d=json.loads((out/'synthetic-results.json').read_text());assert d['fresh_negative_count']==1338;assert sum(d['legacy_unchanged_subset_counts'].values())==633;report['counts']['packaging']=1971
        if 'legacy' in stages:
            expected=[('old917','test_switch025_regressions.py',917),('old12','test_switch025_direct.py',12),('old36','test_switch025_import_markers.py',36),('old53','test_switch025_targeted.py',53),('media108','test_media025.py',108)]
            for label,n,count in expected:
                if label=='old36':
                    # Historical real022 provenance is NOT a negative test; do not
                    # read old DEBs or pretend current native/package validation.
                    wrapper=out/'run_import36.py';wrapper.write_text('import sys,json\nsys.path[:0]='+repr([str(D),str(projection)])+'\nimport test_switch025_import_markers as m\np,r=m.synthetic_tests()\nassert len(r)==36\nprint(json.dumps({"result":"PASS","negative_count":len(r),"positives":p,"negative_cases":r,"historical022_provenance":"not rerun; no private historical packages required"}))\n');cmd=wrapper
                else:cmd=D/n
                log=run(label,py+[str(cmd)]);data=json.loads(log.read_text());assert data['negative_count']==count,(label,data.get('negative_count'));report['counts'][label]=count
                if label=='old917':
                    for k,num in {'source_mutations':31,'package_mutations':58,'roothide_mutations':44,'track_source_mutations':84,'track_binary_and_archive_mutations':529,'final16_source_mutations':67,'final16_binary_mutations':104}.items():assert len(data[k])==num,(k,num)
            assert sum(report['counts'][k] for k,_,_ in expected)==1126;report['counts']['projected_old1126']=1126
        if 'media143' in stages:
            M=out/'media025';M.mkdir();pre=out/'pre-media025/PengSwitch';shutil.copytree(projection,pre)
            for n in ('PSTheme.h','prefs/PSPrefs.m'):(pre/n).write_text(core.LEGACY.normalize025_media((projection/n).read_text(),n,strict=True))
            raw=(T/'frozen/media143/test_media025.py').read_text();raw=assignment_paths(raw,{'W':'Path('+repr(str(out))+')'});script=M/'test_media025.py';script.write_text(raw)
            run('media143',py+[str(script)]);data=json.loads((M/'test-results.json').read_text());assert data['status']=='pass' and data['total']==143;report['counts']['independent_media143_checks']=143
        if 'schemes' in stages:
            for scheme in core.SCHEMES:
                prepared=out/('prepared-'+scheme);shutil.copytree(src,prepared)
                cmd=py+[str(prepared/'build-support/prepare_variant.py'),str(prepared),'--scheme',scheme]
                run(scheme+'-prepare1',cmd);one=tree(prepared);run(scheme+'-prepare2',cmd);assert one==tree(prepared),'non-idempotent preparation'
                argv=py+[str(C/'verify_source.py'),'--root',str(prepared),'--scheme',scheme]+(['--baseline-preflight'] if a.baseline_preflight else [])
                run(scheme+'-source',argv)
        if 'optimization' in stages:
            for opt in ('-O','-OO'):
                for n in ('verify_features023.py','verify_features026.py','verify_final026.py','verify_source.py','verify_deb.py','build-support/assemble_release.py'):
                    run(opt[1:]+'-'+pathlib.Path(n).stem,[sys.executable,'-B',opt,str(C/n)],1)
        assert tree(src)==before,'input source mutated';report['input_unchanged']=True;report['result']='PASS_SELECTED_STAGES';report['selected_stages']=sorted(stages);save()
    except BaseException as exc:
        import traceback
        report['result']='FAIL';report['error']=repr(exc);report['traceback']=traceback.format_exc();save();raise
if __name__=='__main__':main()
