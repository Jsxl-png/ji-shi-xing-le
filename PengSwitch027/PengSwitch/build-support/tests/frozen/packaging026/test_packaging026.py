#!/usr/bin/env python3
"""Synthetic static adapter tests only; no gate PASS, DEB creation or native code.
A named in-memory gate API fixture supplies expected exports while the real gate
is independently authored. It is NEVER written/imported by production tools.
"""
import ast, hashlib, importlib.util, io, json, pathlib, re, struct, sys, tarfile, tempfile, types
sys.dont_write_bytecode = True
HERE=pathlib.Path(__file__).resolve().parent
ROOT=HERE.parent/'packaging-candidate'
LEGACY_TESTS=pathlib.Path('/var/minis/workspace/switch025-work/validation025')
sys.path.insert(0,str(ROOT))
import verify_features023 as legacy

def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec); sys.modules[name]=module
    spec.loader.exec_module(module); return module

# Deliberately explicit test double, not a source-gate implementation/fallback.
gate=types.ModuleType('verify_features026')
gate.__dict__.update({k:v for k,v in vars(legacy).items() if not k.startswith('__')})
gate.KEYS23=list(legacy.KEYS)+['v_voidvortex','v_suntrailbear','m_dotline','m_softsquare','m_dualring','v_ringmorph']
gate.DESCRIPTION23='可自定义全局开关的动态效果，支持23款内置主题、图片/GIF和ON/OFF独立拇指大小调节。'
gate.VALIDATION_SCOPE='FINAL23-source-contracts'
def forbidden_source_gate(*args): raise RuntimeError('Test double cannot verify source')
gate.verify=forbidden_source_gate
sys.modules['verify_features026']=gate
deb=load('verify_deb',ROOT/'verify_deb.py')
assembly=load('assembly026_test',ROOT/'build-support/assemble_release.py')
rows=[]; positives=[]
def reject(label,callback,reason=None):
    try: callback()
    except (AssertionError,ValueError,KeyError,struct.error) as error:
        if reason is not None: assert reason in str(error),(label,str(error),reason)
        rows.append({'name':label,'rejected':True,'reason':str(error)}); return
    raise AssertionError('Unexpected acceptance: '+label)

def cmd(command,text):
    start=24 if command==0xc else 12
    size=(start+len(text)+1+7)//8*8
    return struct.pack('<III',command,size,start)+bytes(start-12)+text.encode()+bytes(size-start-len(text))
def marker_set(name):
    return list(dict.fromkeys(deb.COMMON+(legacy.PREF_SELECTORS+legacy.PREF_DECORATION_MARKERS+
        ['PSPrefsController','PSPreviewSwitch','PSPreviewRenderer','_OBJC_CLASS_$_PSViewController',
         'beginTrackingWithTouch:withEvent:','endTrackingWithTouch:withEvent:','cancelTrackingWithEvent:']
        if name=='PengSwitchPrefs' else ['PSRuntimeRenderer','nativeValueChanged:','scheduleRefresh'])))
def fixture(name,scheme,change=None,raw_subtype=0x80000002):
    slices=[]
    for index,subtype in enumerate((0,raw_subtype)):
        commands=struct.pack('<6I',0x32,24,2,15<<16,16<<16,0)+cmd(0xc,legacy.variant_contract(scheme)['sandy_load'])
        if scheme=='rootless': commands+=cmd(0x8000001c,'/var/jb/usr/lib')
        markers=marker_set(name)
        if change and change[0]==index:
            _,old,new=change; assert markers.count(old)==1
            markers=[new if m==old else m for m in markers]
        strings=b'\0'.join(m.encode() for m in markers if m is not None)+b'\0'
        slices.append(struct.pack('<8I',0xfeedfacf,0x100000c,subtype,6,3 if scheme=='rootless' else 2,len(commands),0,0)+commands+strings)
    offset=48; header=struct.pack('>II',0xcafebabe,2)
    for subtype,thin in zip((0,raw_subtype),slices):
        header+=struct.pack('>5I',0x100000c,subtype,offset,len(thin),0);offset+=len(thin)
    return header+b''.join(slices)

# Independent frozen-source derivation: literals and ObjC method metadata, not
# hypothetical static-inline names. No user media/attachments are accessed.
renderer=(ROOT/'PSRenderer.h').read_text()
simple=(ROOT/'PSSimpleThemes.h').read_text()
ring=(ROOT/'PSRingMorphTheme.h').read_text()
source=renderer+simple+ring+(ROOT/'PSTheme20.h').read_text()
selectors=set()
for match in re.finditer(r'^-\s*\([^)]*\)\s*(\w+)([^;{]*)(?:;|\{)',renderer,re.M):
    tail=match.group(1)+match.group(2)
    parts=re.findall(r'(\w+)\s*:',tail)
    selectors.add(''.join(p+':' for p in parts) if parts else match.group(1))
literals=set(re.findall(r'@"([^"\n]+)"',source))
for marker in deb.TRACK_BINARY_MARKERS026:
    assert marker in literals|selectors,('Not actual surviving literal/selector',marker)
new19={'ps.track.video.suntrail.restBreath','ps.track.video.suntrail.lowerStart','ps.track.video.suntrail.lowerEnd','ps.track.video.suntrail.lowerFade'}
observed=set(re.findall(r'@"(ps\.track\.video\.(?:voidvortex|suntrail)\.[A-Za-z]+)"',source))
assert observed==set(deb.VIDEO_ANIMATION_KEYS026)|new19
assert len(deb.VIDEO_ANIMATION_KEYS026)==9 and len(observed)==13
assert {m for m in deb.SIMPLE_BINARY_MARKERS026 if m.startswith('ps.')}==set(re.findall(r'@"(ps\.simple\.[^"\n]+)"',simple))
assert len(deb.TRACK_BINARY_MARKERS026)==48 and len(set(deb.TRACK_BINARY_MARKERS026))==48
assert not (set(deb.TRACK_BINARY_MARKERS026)&set(legacy.TRACK_BINARY_MARKERS))
assert deb.TRACK_BINARY_MARKERS==legacy.TRACK_BINARY_MARKERS
assert len(legacy.VIDEO_ANIMATION_KEYS)==30
assert len(set(legacy.TRACK_ANIMATION_KEYS+legacy.VIDEO_ANIMATION_KEYS+['ps.breathe','ps.fade','ps.frames','ps.position','ps.rotate']))==44
assert {'ps.track.video.flow.length','ps.track.video.flow.fade'}<=set(deb.COMMON)

for scheme in legacy.SCHEMES:
    for name in ('PengSwitch.dylib','PengSwitchPrefs'):
        report=deb.fatcheck(fixture(name,scheme),name,scheme)
        assert report['per_slice_markers']; positives.append(scheme+'/'+name+'/raw-arm64e-0x80000002')
        for index,arch in enumerate(('arm64','arm64e')):
            for marker in deb.TRACK_BINARY_MARKERS026+gate.KEYS23[17:]:
                for label,replacement in [('missing',None),('prefixed','X'+marker),('suffixed',marker+'X')]:
                    reject(f'{scheme}/{name}/{arch}/{label}/{marker}',
                        lambda s=scheme,n=name,i=index,m=marker,r=replacement: deb.fatcheck(fixture(n,s,(i,m,r)),n,s),
                        'Missing exact per-slice feature/class/selector')

# Control requirements are tested without any ar/.deb construction.
url='https://github.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-switch-build-9/PengSwitch-icon.png'
for scheme in legacy.SCHEMES:
    fields=deb.parse_control((ROOT/'control').read_text())
    fields.update(Version='0.2.6',Architecture=legacy.variant_contract(scheme)['architecture'],Description=gate.DESCRIPTION23,Icon=url)
    deb.verify_control(fields,'peng-switch-build-9',scheme); positives.append(scheme+'/control-026-final23')
    for bad in ['0.2.5','0.2.6-1','0.2.6+9','0.2.60','0.2.7']:
        reject(scheme+'/wrong-version/'+bad,lambda b=bad,f=fields,s=scheme:deb.verify_control(dict(f,Version=b),scheme=s))
    for count in [16,17,18,19,20,22,24]:
        reject(scheme+'/wrong-description/'+str(count),lambda c=count,f=fields,s=scheme:deb.verify_control(dict(f,Description=gate.DESCRIPTION23.replace('23款',str(c)+'款')),scheme=s))
    reject(scheme+'/description-suffix',lambda f=fields,s=scheme:deb.verify_control(dict(f,Description=gate.DESCRIPTION23+'extra'),scheme=s))
    reject(scheme+'/wrong-tag',lambda f=fields,s=scheme:deb.verify_control(f,'peng-switch-build-8',s),'tag mismatch')
    reject(scheme+'/wrong-arch',lambda f=fields,s=scheme:deb.verify_control(dict(f,Architecture='iphoneos-arm'),scheme=s))

# Exercise the actual Info metadata loop AST in isolation: no package, no
# subprocess/extraction/generator. This is a static-fixture test, not verify_package.
tree=ast.parse((ROOT/'verify_deb.py').read_text())
package_fn=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='verify_package')
info_loop=next(n for n in ast.walk(package_fn) if isinstance(n,ast.For) and isinstance(n.iter,ast.Call) and isinstance(n.iter.func,ast.Attribute) and isinstance(n.iter.func.value,ast.Dict) and 'CFBundleVersion' in [ast.literal_eval(k) for k in n.iter.func.value.keys])
info=ast.literal_eval(info_loop.iter.func.value)
assert info['CFBundleShortVersionString']=='0.2.6' and info['CFBundleVersion']=='9'
metadata_code=compile(ast.fix_missing_locations(ast.Module(body=[info_loop],type_ignores=[])),'actual_Info_guard_AST','exec')
exec(metadata_code,{'info':info}); positives.append('actual-Info-loop-026-build9')
for key,bad_values in {'CFBundleShortVersionString':['0.2.5','0.2.6-1','0.2.60'], 'CFBundleVersion':['8','09','9.0',9,8]}.items():
    for value in bad_values:
        reject('Info/'+key+'/'+repr(value),lambda k=key,v=value:exec(metadata_code,{'info':dict(info,**{k:v})}))

# Actual source metadata comparisons, isolated without pretending a source PASS.
source_tree=ast.parse((ROOT/'verify_source.py').read_text())
source_info_checks=[n for n in source_tree.body if isinstance(n,ast.Assert) and isinstance(n.test,ast.Compare) and isinstance(n.test.left,ast.Subscript) and isinstance(n.test.left.value,ast.Name) and n.test.left.value.id=='info' and isinstance(n.test.left.slice,ast.Constant) and n.test.left.slice.value in ('CFBundleShortVersionString','CFBundleVersion')]
assert len(source_info_checks)==2
source_code=compile(ast.fix_missing_locations(ast.Module(body=source_info_checks,type_ignores=[])),'actual_source_metadata_AST','exec')
exec(source_code,{'info':info}); positives.append('actual-source-metadata-026-build9')
reject('source-Info-build8',lambda:exec(source_code,{'info':dict(info,CFBundleVersion='8')}))
reject('source-Info-oldversion',lambda:exec(source_code,{'info':dict(info,CFBundleShortVersionString='0.2.5')}))

# Reuse old safety subset FUNCTIONS and fixture builder verbatim, never main(),
# source_tests(), package_tests(), make_deb() or historical package/media readers.
sys.path.insert(0,str(LEGACY_TESTS))
suite=load('test_switch025_regressions',LEGACY_TESTS/'test_switch025_regressions.py')
tracks=load('test_switch025_tracks',LEGACY_TESTS/'test_switch025_tracks.py')
final16=load('test_switch025_final16',LEGACY_TESTS/'test_switch025_final16.py')
with tempfile.TemporaryDirectory(prefix='packaging026-static-') as temp:
    old_tracks=tracks.binary_and_archive_tests(pathlib.Path(temp),suite)
    old_video=final16.final16_binary_tests(pathlib.Path(temp),suite)
assert len(old_tracks)==529 and len(old_video)==104
assert all(r['rejected'] for r in old_tracks+old_video)
assert assembly.VERSION=='0.2.6'
reject('assembly-require-remains-active',lambda:assembly.require(False,'guard-active'),'guard-active')
reject('assembly-invalid-PNG',lambda:assembly.check_icon(b'not a PNG'),'must be PNG')
assert len(gate.KEYS23)==23
report={'result':'PASS','scope':'synthetic static packaging helpers ONLY; real026 gate API test double explicitly injected',
 'gate_source_verified':False,'real_cli_source_pass_claimed':False,'native_build':False,'real_deb_verified':False,'package_created':False,
 'fresh_positive_count':len(positives),'fresh_positives':positives,'fresh_negative_count':len(rows),'fresh_negatives':rows,
 'new_shared_markers':deb.TRACK_BINARY_MARKERS026,'new_video_animation_keys':deb.VIDEO_ANIMATION_KEYS026,
 'independent_marker_source_derivation':True,'matrix':'2 schemes x 2 Mach-O names x 2 slices, independently mutated',
 'legacy_unchanged_subset_counts':{'binary_archive_track':len(old_tracks),'video_prefs_decoration':len(old_video)},
 'legacy_unchanged_subset_negatives':old_tracks+old_video,
 'legacy_harness_sha256':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [LEGACY_TESTS/'test_switch025_regressions.py',LEGACY_TESTS/'test_switch025_tracks.py',LEGACY_TESTS/'test_switch025_final16.py']},
 'not_run':'Full 1126 harness creates synthetic .deb fixtures and runs source integration; prohibited / independently pending. Only exact unchanged safe binary/archive functions reused.',
 'metadata_test_kind':'actual comparison nodes/loop AST, not a real extracted Info.plist/package',
 'baseline_source_sha256':{n:hashlib.sha256((ROOT/n).read_bytes()).hexdigest() for n in ['PSRenderer.h','PSTheme.h','PSVideoThemes.h','PSRingMorphTheme.h','prefs/PSPrefs.m','prefs/generate_icon.py']}}
(HERE/'synthetic-results.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:v for k,v in report.items() if k not in ('fresh_negatives','legacy_unchanged_subset_negatives')},ensure_ascii=False,indent=2))
