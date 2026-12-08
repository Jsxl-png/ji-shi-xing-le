"""ONE-TIME binding utility for explicitly parent-reviewed 345 art amendments.
Not called by verify(). Does not discover/approve source or permit either/or pins.
"""
from pathlib import Path
import ast,difflib,hashlib,importlib.util,json


def bind_reviewed_amendments(candidate, reviewed_root, approved_shas, checker_path):
    """Freeze exact parent-approved Theme+Renderer; require real source checker.

    Caller must explicitly supply both complete reviewed final source SHA256s
    and a standalone `check_user_art(source_texts)` checker, reviewed separately.
    All other protected runtime/legacy bytes must match original core pins.
    Returns manifest. This intentionally fails until BOTH changed files exist.
    """
    if not __debug__:
        raise SystemExit('FAIL: reviewed binding requires assertions; -O/-OO forbidden')
    candidate=Path(candidate).resolve(); reviewed_root=Path(reviewed_root).resolve()
    checker_path=Path(checker_path).resolve()
    allowed={'PSTheme.h','PSRenderer.h'}
    assert set(approved_shas)==allowed, 'explicit complete Theme and Renderer reviewed SHAs required'
    sha=lambda raw:hashlib.sha256(raw).hexdigest()
    adapter=candidate/'verify_features026.py'; code=adapter.read_text()
    marker='USER_ART_BINDING_SHA256 = None'
    assert code.count(marker)==1 and not (candidate/'verify026_userart.json').exists(), 'bind once, no implicit rebinding'
    data=json.loads((candidate/'verify026_deltas.json').read_text())
    source={n:(reviewed_root/n).read_bytes() for n in data['files']}
    core={n:(candidate/n).read_bytes() for n in data['files']}
    for n,raw in core.items():assert sha(raw)==data['files'][n]['current_sha256'],('candidate must still be exact audited23 core',n)
    for n,raw in source.items():
        if n in allowed:
            assert sha(raw)==approved_shas[n] and raw!=core[n], ('exact reviewed NEW source required',n)
        else:assert raw==core[n], ('user-art amendment cannot change other protected sources',n)
    checker=checker_path.read_bytes()
    assert any(isinstance(n,ast.FunctionDef) and n.name=='check_user_art' for n in ast.parse(checker).body), 'dedicated actual source art checker required'
    spec=importlib.util.spec_from_file_location('_reviewed026_art_binding_checker',checker_path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    module.check_user_art({n:b.decode() for n,b in source.items()})
    binding={'format':1,'scope':'explicit reviewed user345 art -> audited23 core -> frozen025','checker_sha256':sha(checker),'display_overrides':{'sharingan3':'双月·回旋瞳','mangekyo3':'折扇·万花筒','mangekyo6':'棘环·万花筒'},'files':{}}
    for n in sorted(allowed):
        raw,old=source[n],core[n];a=raw.decode().splitlines(keepends=True);b=old.decode().splitlines(keepends=True)
        e={'current_sha256':sha(raw),'current_bytes':len(raw),'legacy_sha256':sha(old),'legacy_bytes':len(old),'hunks':[]}
        for group in difflib.SequenceMatcher(None,a,b,autojunk=False).get_grouped_opcodes(3):
            i,j=group[0][1],group[-1][2];k,l=group[0][3],group[-1][4]
            now=''.join(a[i:j]);prior=''.join(b[k:l]);assert now and raw.decode().count(now)==1
            e['hunks'].append({'offset':len(''.join(a[:i]).encode()),'current':now,'released':prior})
        assert e['hunks'];binding['files'][n]=e
        chunks=[];cursor=0
        for h in e['hunks']:
            pos=h['offset'];now=h['current'].encode();assert pos>=cursor and raw[pos:pos+len(now)]==now
            chunks.extend((raw[cursor:pos],h['released'].encode()));cursor=pos+len(now)
        assert b''.join(chunks)+raw[cursor:]==old, ('entire audited23 source recovery',n)
    raw=(json.dumps(binding,ensure_ascii=False,sort_keys=True,indent=2)+'\n').encode(); digest=sha(raw)
    # No input authoring here: byte-for-byte copy only explicitly approved files.
    (candidate/'verify026_userart.py').write_bytes(checker)
    (candidate/'verify026_userart.json').write_bytes(raw)
    for n in allowed:(candidate/n).write_bytes(source[n])
    adapter.write_text(code.replace(marker,'USER_ART_BINDING_SHA256 = '+repr(digest)))
    return {'binding_sha256':digest,'binding_bytes':len(raw),'approved_source_sha256':approved_shas,'checker_sha256':sha(checker),'status':'BOUND_EXACT_REVIEWED_AMENDMENT_RERUN_ALL_SOURCE_TESTS'}
