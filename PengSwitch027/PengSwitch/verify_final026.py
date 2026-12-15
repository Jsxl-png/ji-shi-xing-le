#!/usr/bin/env python3
"""Outer FINAL026 admission. UNBOUND is never a final release source PASS.
Reviewed final bytes -> reviewed23 -> exact025 -> UNMODIFIED legacy verify().
This module never authorizes sources, writes AUTH, compiles, or accesses network.
"""
if not __debug__:
    raise SystemExit('FAIL: final026 requires assertions; -O/-OO forbidden')
import contextlib, hashlib, importlib.util, json, plistlib, re, shutil, tempfile
from pathlib import Path
import verify_features026 as core
HERE=Path(__file__).resolve().parent
FINAL026_BINDING_SHA256 = '4c3a842918f0de0379212c24c0b1b52438e1b2c15126714522f24d8f58b8bf22'
REQUIRED={'PSTheme.h','PSRenderer.h','PSTheme20.h','prefs/PSPrefs.m'}
ALLOWED=REQUIRED|{'PSVideoThemes.h'}
SEMANTIC_SECTIONS={'eyes345','tracks345','suntrail19','native_preview','lifecycle'}

def sha(raw): return hashlib.sha256(raw).hexdigest()
def clean_root(root):
    p=Path(root).absolute()
    assert not any(x.is_symlink() for x in (p,*p.parents)), 'symlink source root/ancestor'
    assert p.is_dir() and not any(x.is_symlink() for x in p.rglob('*')), 'source symlink forbidden'
    return p.resolve()
def _checker(path, digest, text):
    assert path.is_file() and not path.is_symlink() and sha(path.read_bytes())==digest, 'reviewed final semantic checker SHA'
    spec=importlib.util.spec_from_file_location('_reviewed_final026_semantics',path)
    m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    result=m.check_final026(text)
    assert isinstance(result,dict) and set(result)==SEMANTIC_SECTIONS, 'checker must report all actual final geometry/lifecycle sections'
    assert all(result[k] for k in SEMANTIC_SECTIONS), 'actual final semantic checks failed'
    return result

def binding():
    path=HERE/'verify_final026_binding.json'
    assert FINAL026_BINDING_SHA256 is not None, 'UNBOUND_FINAL026: explicit parent-reviewed final SHA+semantic checker+markers required'
    assert path.is_file() and not path.is_symlink(), 'missing final026 binding'
    raw=path.read_bytes(); assert sha(raw)==FINAL026_BINDING_SHA256, 'final026 manifest SHA'
    d=json.loads(raw); assert d['format']==1 and d['scope']=='final026-to-reviewed23-to-exact025'
    assert REQUIRED<=set(d['files'])<=ALLOWED and len(d['files']) in (4,5), 'only explicit four/five final runtime files'
    assert set(d['protected_sha256'])==set(core._data()['files']), 'all protected source bytes must be bound'
    for n,e in d['files'].items():
        old=core._data()['files'][n]
        assert e['legacy_sha256']==old['current_sha256'] and e['legacy_bytes']==old['current_bytes'] and e['hunks'], ('inverse must recover reviewed23',n)
        assert e['current_sha256']!=e['legacy_sha256'], ('old/unchanged final source not admitted',n)
        assert d['protected_sha256'][n]==e['current_sha256']
    for n,e in core._data()['files'].items():
        if n not in d['files']: assert d['protected_sha256'][n]==e['current_sha256'], ('extra protected delta',n)
    markers=d['binary_markers']; assert markers and len(markers)==len(set(markers))
    assert all(isinstance(m,str) and m and '\0' not in m and not re.search(r'PS\w+\(',m) for m in markers), 'surviving literal/ObjC selector markers only'
    return d

def _scheme_sources(root, scheme):
    """Verify exact prepare_variant representation, invert ONLY two layout files.
    No content replacement, relaxed plist normalization, or source-pin bypass.
    """
    assert scheme in core.SCHEMES
    source=core._read_actual(root,core._data())
    for name,kind in [('layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist','entry'),('layout/Library/libSandy/PengSwitch_ReadOnly.plist','profile')]:
        raw=source[name]; item=plistlib.loads(raw)
        if kind=='entry': core.verify_entry(item['entry'],scheme)
        else: core.verify_profile(item,scheme)
        if scheme=='roothide':
            if kind=='entry': item['entry']['icon']=core.variant_contract('rootless')['entry_icon']
            else:
                for e in item['Extensions']: e['path']=e['path'].removeprefix('/rootfs')
            layouts=json.loads((HERE/'verify026_scheme_layout.json').read_text())
            recovered=layouts[name].encode('utf-8')
            assert sha(recovered)==core._data()['files'][name]['current_sha256'], ('exact reviewed23 layout fixture SHA',name)
            expected=plistlib.loads(recovered)
            if kind=='entry': expected['entry']['icon']='icon.png'
            else:
                for e in expected['Extensions']:e['path']='/rootfs'+e['path']
            assert plistlib.dumps(expected,fmt=plistlib.FMT_XML,sort_keys=False)==raw, ('unknown prepared layout bytes',name)
            source[name]=recovered
    return source

def admit(root,scheme='rootless'):
    root=clean_root(root); d=binding(); source=_scheme_sources(root,scheme)
    # Actual FINAL026 geometry/lifecycle must run BEFORE ANY runtime inverse.
    semantic=_checker(HERE/'verify_final026_semantics.py',d['checker_sha256'],{n:b.decode('utf-8') for n,b in source.items()})
    for n,b in source.items(): assert sha(b)==d['protected_sha256'][n], ('unknown/stale/final source SHA',n)
    recovered={n:core._exact_inverse(n,b,d['files'][n]) if n in d['files'] else b for n,b in source.items()}
    assert all(sha(b)==core._data()['files'][n]['current_sha256'] for n,b in recovered.items()), 'whole reviewed23 recovery'
    return source,recovered,semantic

@contextlib.contextmanager
def reviewed23_root(root,scheme='rootless',baseline_preflight=False):
    root=clean_root(root)
    if baseline_preflight:
        assert FINAL026_BINDING_SHA256 is None and not (HERE/'verify_final026_binding.json').exists(), 'baseline preflight unavailable after final binding'
        source=_scheme_sources(root,scheme); recovered=source
        assert all(sha(b)==core._data()['files'][n]['current_sha256'] for n,b in source.items()), 'baseline preflight accepts reviewed23 ONLY, not draft/final'
    else:source,recovered,_=admit(root,scheme)
    before={p.relative_to(root).as_posix():sha(p.read_bytes()) for p in root.rglob('*') if p.is_file()}
    with tempfile.TemporaryDirectory(prefix='final026-reviewed23-') as tmp:
        dest=Path(tmp)/'reviewed23'; shutil.copytree(root,dest,ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
        for n,b in recovered.items():(dest/n).write_bytes(b)
        core.verify_actual(dest)
        assert before=={p.relative_to(root).as_posix():sha(p.read_bytes()) for p in root.rglob('*') if p.is_file()}, 'input mutation during admission'
        yield dest

def reconstruct_legacy(root,dest,scheme='rootless',baseline_preflight=False):
    root=clean_root(root); dest=Path(dest).absolute()
    assert not dest.exists() and not dest.is_symlink() and root!=dest and root not in dest.parents, 'new external projection destination required'
    assert not any(p.is_symlink() for p in dest.parents), 'symlink destination ancestor'
    with reviewed23_root(root,scheme,baseline_preflight) as reviewed:
        return core.reconstruct_legacy(reviewed,dest)

def verify(root,scheme='rootless',baseline_preflight=False):
    with reviewed23_root(root,scheme,baseline_preflight) as reviewed:core.verify(reviewed)
    scope='UNBOUND_REVIEWED23_PREFLIGHT_NOT_FINAL026' if baseline_preflight else 'FINAL026_ACTUAL_SEMANTICS_EXACT23_EXACT025_UNTOUCHED_LEGACY'
    print('PASS ('+scope+'): SOURCE ONLY; no native/build/package/device/publication claim')

if __name__=='__main__':
    import argparse
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('root',nargs='?',type=Path,default=HERE);p.add_argument('--root',dest='named_root',type=Path);p.add_argument('--scheme',choices=core.SCHEMES,default='rootless');p.add_argument('--baseline-preflight',action='store_true');a=p.parse_args()
    verify(a.named_root or a.root,a.scheme,a.baseline_preflight)
