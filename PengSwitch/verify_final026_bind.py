"""Parent-invoked one-time binder. NEVER invoked by verification or preflight.
No AUTH creation, no discovery-based approval, no old either/or fallback pins.
"""
if not __debug__:raise SystemExit('FAIL: final binding refuses -O/-OO')
from pathlib import Path
import difflib, hashlib, json, re
import verify_final026 as outer
import verify_features026 as core

def bind_final026_reviewed(tool_root, reviewed_root, approved_shas, checker_path,
                           approved_checker_sha256, binary_markers):
    """Explicit parent review required BEFORE call; binds one final source only.
    approved_shas: EXACT 4 or 5 changed full-file SHA256s, keys REQUIRED (+Video).
    checker_path: standalone reviewed check_final026(source_texts), returning all
    five real semantic sections. Its exact SHA must be independently supplied.
    binary_markers: reviewed final source literal/ObjC-selector strings, separate
    from immutable legacy and already-added026 collections; no inline C symbols.
    Writes only tool_root, copies exact reviewed inputs, returns audit record.
    Caller MUST rerun full regressions; return is not publication authorization.
    """
    T=outer.clean_root(tool_root); R=outer.clean_root(reviewed_root)
    assert T!=R and T not in R.parents and R not in T.parents
    assert outer.REQUIRED<=set(approved_shas)<=outer.ALLOWED and len(approved_shas) in (4,5)
    assert all(re.fullmatch('[0-9a-f]{64}',x) for x in [*approved_shas.values(),approved_checker_sha256])
    adapter=T/'verify_final026.py'; code=adapter.read_text(); token='FINAL026_BINDING_SHA256 = None'
    assert code.count(token)==1 and not (T/'verify_final026_binding.json').exists(), 'bind ONCE only'
    assert core.USER_ART_BINDING_SHA256 is None and not (T/'verify026_userart.json').exists(), 'old two-file art binding is NOT final admission'
    current=core._read_actual(R,core._data());base=core._read_actual(T,core._data())
    assert all(outer.sha(b)==core._data()['files'][n]['current_sha256'] for n,b in base.items()), 'tool root must be reviewed23 before first binding'
    changed={n for n in current if current[n]!=base[n]}
    assert changed==set(approved_shas), ('unknown delta or missing final amendment',changed^set(approved_shas))
    for n,h in approved_shas.items():assert outer.sha(current[n])==h, ('exact parent approved final source SHA',n)
    checker=Path(checker_path).absolute(); assert not checker.is_symlink()
    semantic=outer._checker(checker,approved_checker_sha256,{n:b.decode('utf-8') for n,b in current.items()})
    markers=list(binary_markers); assert markers and len(markers)==len(set(markers))
    source='\n'.join(b.decode('utf-8') for n,b in current.items() if Path(n).suffix in ('.h','.m','.xm'))
    literals=set(re.findall(r'@"([^"\n]+)"',source)); selectors=set()
    for m in re.finditer(r'^[-+]\s*\([^)]*\)\s*(\w+)([^;{]*)(?:;|\{)',source,re.M):
        tail=m.group(1)+m.group(2);p=re.findall(r'(\w+)\s*:',tail);selectors.add(''.join(x+':' for x in p) if p else m.group(1))
    assert set(markers)<=literals|selectors, 'no inline function names/non-surviving hypothetical markers'
    assert all('\0' not in m for m in markers)
    d={'format':1,'scope':'final026-to-reviewed23-to-exact025','checker_sha256':approved_checker_sha256,
       'protected_sha256':{n:outer.sha(b) for n,b in current.items()},'binary_markers':markers,'files':{}}
    for n in sorted(changed):
        raw,old=current[n],base[n]; a=raw.decode().splitlines(keepends=True);b=old.decode().splitlines(keepends=True)
        e={'current_sha256':outer.sha(raw),'current_bytes':len(raw),'legacy_sha256':outer.sha(old),'legacy_bytes':len(old),'hunks':[]}
        for group in difflib.SequenceMatcher(None,a,b,autojunk=False).get_grouped_opcodes(3):
            i,j=group[0][1],group[-1][2];k,l=group[0][3],group[-1][4]
            now=''.join(a[i:j]); prior=''.join(b[k:l]); assert now and raw.decode().count(now)==1
            e['hunks'].append({'offset':len(''.join(a[:i]).encode()),'current':now,'released':prior})
        assert e['hunks'] and core._exact_inverse(n,raw,e)==old, ('full-file exact inverse',n)
        d['files'][n]=e
    manifest=(json.dumps(d,ensure_ascii=False,sort_keys=True,indent=2)+'\n').encode();digest=outer.sha(manifest)
    # Recheck source/checker immediately before all commit writes.
    assert current==core._read_actual(R,core._data()) and outer.sha(checker.read_bytes())==approved_checker_sha256
    (T/'verify_final026_semantics.py').write_bytes(checker.read_bytes())
    (T/'verify_final026_binding.json').write_bytes(manifest)
    for n in changed:(T/n).write_bytes(current[n])
    adapter.write_text(code.replace(token,'FINAL026_BINDING_SHA256 = '+repr(digest)))
    return {'status':'BOUND_EXACT_PARENT_REVIEWED_FINAL026_RERUN_ALL_REQUIRED','binding_sha256':digest,
      'approved_source_sha256':approved_shas,'checker_sha256':approved_checker_sha256,'semantic':semantic,
      'binary_markers':markers,'AUTH_written':False,'release_authorized':False}
