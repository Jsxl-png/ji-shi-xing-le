#!/usr/bin/env python3
"""SOURCE-ONLY final23 admission + exact inverse projection to frozen released025.

Actual source semantics run BEFORE any normalization. Exact hashes are an outer
closed-world admission boundary, not a substitute for the source/callee checks.
The historical verifier is never patched, rebound, or made to accept raw final23.
"""
if not __debug__:
    raise SystemExit('FAIL: source verification requires assertions; Python -O/-OO forbidden')
import contextlib
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import tempfile

HERE = Path(__file__).resolve().parent
LEGACY_SHA256 = '525e18f3fa4b690188f84ba7e83086f46a8bcc6362c80814408d87f63b92d100'
DELTA_SHA256 = '79c1170483e953e52783f25f44b9f616ea32d64d3f489a796b61c92350debc72'
# A later explicitly reviewed 3/4/5 art amendment is a SECOND exact inverse.
# None means the historical audited23 core ONLY, never either/or source admission.
USER_ART_BINDING_SHA256 = None

def _sha(raw): return hashlib.sha256(raw).hexdigest()
def _load_legacy():
    path = HERE/'verify_features023.py'
    assert _sha(path.read_bytes()) == LEGACY_SHA256, 'untouched released025 legacy module SHA'
    spec = importlib.util.spec_from_file_location('_pengswitch_frozen025_gate', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

LEGACY = _load_legacy()
# Reexport API without rebinding any variable inside the imported frozen module.
for _name in dir(LEGACY):
    if not _name.startswith('_'):
        globals()[_name] = getattr(LEGACY, _name)

THEME_KEYS = list(LEGACY.KEYS) + ['v_voidvortex','v_suntrailbear','m_dotline','m_softsquare','m_dualring','v_ringmorph']
KEYS = THEME_KEYS
# Packaging compatibility aliases; frozen LEGACY exports remain untouched.
KEYS23 = KEYS
THEME_COUNT = 23
VIDEO_KEYS = list(LEGACY.VIDEO_KEYS) + ['v_voidvortex','v_suntrailbear','v_ringmorph']
SIMPLE_KEYS026 = ['m_dotline','m_softsquare','m_dualring']
DESCRIPTION = '可自定义全局开关的动态效果，支持23款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'
DESCRIPTION23 = DESCRIPTION
VALIDATION_SCOPE = 'FINAL23-026-SOURCE-ONLY-exact-projection-to-frozen025'
DISPLAY_NAMES = dict(LEGACY.DISPLAY_NAMES, v_voidvortex='虚空旋涡·雷', v_suntrailbear='星月拖尾·蓝', m_dotline='点线·极简', m_softsquare='方圆·留白', m_dualring='双环·素色', v_ringmorph='双环流转')
VIDEO_ANIMATION_KEYS026 = sorted(['ps.track.video.voidvortex.'+x for x in ('arc','outline','energy','core')] + ['ps.track.video.suntrail.'+x for x in ('starDrift','starTwinkle','trailTravel','trailFade','sheen')])
SIMPLE_ANIMATION_KEYS026 = sorted('ps.simple.'+x for x in ('dotline.thumb.on.write','dotline.thumb.off.ink','dotline.track.on.sweep','dotline.track.off.dashes','softsquare.thumb.on.scale','softsquare.thumb.off.yaw','softsquare.track.on.jade','softsquare.track.off.dash','dualring.thumb.on.nod','dualring.thumb.off.orbit','dualring.track.on.rail','dualring.track.off.pinch'))
RING_ANIMATION_KEYS026 = ['ps.ring.path','ps.ring.width','ps.ring.small','ps.ring.done']
DELEGATE_BINARY_MARKERS026 = ['ps.flow.serial','ps.flow.state','ps.ring.serial','ps.ring.state']
TRACK_KINDS026 = ['video.voidvortex','video.suntrailblue','video.ringmorph','simple.dotline','simple.softsquare','simple.dualring']
TRACK_BINARY_MARKERS026 = TRACK_KINDS026 + VIDEO_ANIMATION_KEYS026 + SIMPLE_ANIMATION_KEYS026 + RING_ANIMATION_KEYS026 + DELEGATE_BINARY_MARKERS026
# Old TRACK_BINARY_MARKERS / VIDEO_ANIMATION_KEYS above are unchanged reexports.

def _data():
    raw = (HERE/'verify026_deltas.json').read_bytes()
    assert _sha(raw) == DELTA_SHA256, '026 approved delta data SHA'
    data = json.loads(raw)
    assert data['format'] == 1 and data['legacy_module_sha256'] == LEGACY_SHA256
    return data


def _read_actual(root, data):
    root = Path(root).resolve()
    assert root.is_dir(), 'source root missing'
    out = {}
    for name in data['files']:
        path = root/name
        assert path.is_file() and not path.is_symlink(), ('missing/nonregular/symlink protected input', name)
        assert all(not p.is_symlink() for p in path.parents if p != root.parent), ('symlink parent',name)
        out[name] = path.read_bytes()
    source_suffixes = ('.h','.hh','.hpp','.xm','.x','.m','.mm','.c','.cc','.cpp')
    expected = {n for n in data['files'] if Path(n).suffix in source_suffixes}
    actual = {p.relative_to(root).as_posix() for p in root.rglob('*') if p.is_file() and p.suffix in source_suffixes}
    assert actual == expected, ('unknown/deleted runtime source file',sorted(actual ^ expected))
    return out


def _binding():
    path = HERE/'verify026_userart.json'
    if USER_ART_BINDING_SHA256 is None:
        assert not path.exists(), 'unbound user-art data must not be silently accepted'
        return None
    raw = path.read_bytes()
    assert _sha(raw) == USER_ART_BINDING_SHA256, 'reviewed user-art binding SHA'
    data = json.loads(raw)
    assert data['format'] == 1 and set(data['files']) == {'PSTheme.h','PSRenderer.h'}, 'only reviewed 345 art surfaces'
    core = _data()
    for name,entry in data['files'].items():
        assert entry['legacy_sha256'] == core['files'][name]['current_sha256'], ('art inverse must recover audited23 exact source',name)
        assert entry['legacy_bytes'] == core['files'][name]['current_bytes'] and entry['hunks']
    assert set(data['display_overrides']) == {'sharingan3','mangekyo3','mangekyo6'}
    return data


def _inverse(name, raw, entry):
    binding = _binding()
    if binding and name in binding['files']:
        raw = _exact_inverse(name,raw,binding['files'][name])
    return _exact_inverse(name,raw,entry)


def _exact_inverse(name, raw, entry):
    assert len(raw) == entry['current_bytes'] and _sha(raw) == entry['current_sha256'], ('026 exact approved source SHA/size', name)
    if entry.get('introduced026'):
        assert not entry['hunks'], ('introduced source unexpectedly has inverse hunks',name)
        return None
    cursor = 0; chunks = []
    for hunk in entry['hunks']:
        now = hunk['current'].encode(); old = hunk['released'].encode(); pos = hunk['offset']
        assert now and raw.count(now) == 1, ('missing/deleted/duplicate approved hunk',name,pos)
        assert pos >= cursor and raw[pos:pos+len(now)] == now, ('extra/overlapping/reordered/unknown hunk',name,pos)
        chunks.extend((raw[cursor:pos],old)); cursor = pos+len(now)
    recovered = b''.join(chunks)+raw[cursor:]
    assert len(recovered) == entry['legacy_bytes'] and _sha(recovered) == entry['legacy_sha256'], ('full recovered released025 SHA/size',name)
    return recovered


def verify_actual(root):
    """Verify mutable actual SOURCE bytes (no projection or legacy call)."""
    from verify026_semantics import check_actual
    data = _data(); source = _read_actual(root,data)
    text = {n:b.decode('utf-8',errors='strict') for n,b in source.items()}
    binding = _binding()
    if binding:
        checker = HERE/'verify026_userart.py'
        assert _sha(checker.read_bytes()) == binding['checker_sha256'], 'reviewed art semantic checker SHA'
        spec = importlib.util.spec_from_file_location('_pengswitch_reviewed026_art',checker)
        module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
        module.check_user_art(text)
    semantic = check_actual(text, KEYS, DISPLAY_NAMES)
    projected = {n:_inverse(n,b,data['files'][n]) for n,b in source.items()}
    return source, projected, semantic


def reconstruct_legacy(root, dest):
    """Admit actual026; materialize verified projection at NEW dest; run old gate.

    Destination must not exist and must not lie inside input. Whole current
    sources and each exact contextual inverse hunk are checked before copying.
    Only reviewed inverse files are changed, introduced source headers removed.
    """
    root = Path(root).resolve(); dest = Path(dest).resolve()
    assert not dest.exists() and not dest.is_symlink(), 'projection destination must not exist'
    assert dest != root and root not in dest.parents, 'projection must not modify input'
    source, projected, semantic = verify_actual(root)
    # Never follow source-tree symlinks while materializing a private tree.
    assert not any(p.is_symlink() for p in root.rglob('*')), 'projection rejects symlinks'
    try:
        shutil.copytree(root,dest,ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
        for name, recovered in projected.items():
            if recovered is None: (dest/name).unlink()
            else: (dest/name).write_bytes(recovered)
        # Detect source mutation during copying rather than validate stale bytes.
        assert all((root/n).read_bytes()==b for n,b in source.items()), 'input changed during projection'
        assert all(b is None or (dest/n).read_bytes()==b for n,b in projected.items())
        LEGACY.verify(dest)
    except BaseException:
        if dest.exists(): shutil.rmtree(dest)
        raise
    return dest


@contextlib.contextmanager
def normalized_root(root):
    """Yield a private already-validated legacy projection; always remove it."""
    with tempfile.TemporaryDirectory(prefix='pengswitch026-source-') as temp:
        yield reconstruct_legacy(root,Path(temp)/'PengSwitch')


def verify(root):
    with normalized_root(root):
        pass
    print('PASS ('+VALIDATION_SCOPE+'): actual23 semantic admission + exact inverse hunks + recovered025 full SHA + untouched released025 gate. Source-only; UIKit/CA/package NOT tested.')


from verify026_bind import bind_reviewed_amendments
_bound_art = _binding()
if _bound_art:
    DISPLAY_NAMES.update(_bound_art['display_overrides'])


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root',nargs='?',type=Path,default=HERE)
    parser.add_argument('--root',dest='named_root',type=Path)
    args = parser.parse_args()
    verify(args.named_root or args.root)
