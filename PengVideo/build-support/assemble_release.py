#!/usr/bin/env python3
"""Only assemble exactly two separately verified native DEBs; no conversion."""
import argparse, hashlib, json, pathlib, re, shutil, sys, tempfile, os
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_deb import check
from verify_source import require
p=argparse.ArgumentParser(); p.add_argument('--rootless',required=True); p.add_argument('--roothide',required=True); p.add_argument('--output',required=True); a=p.parse_args()
out=pathlib.Path(a.output).absolute(); require(not out.exists(),'new output directory required')
inputs=[pathlib.Path(a.rootless).resolve(),pathlib.Path(a.roothide).resolve()]; require(inputs[0]!=inputs[1],'two isolated artifacts required')
require(all(root.is_dir() and not root.is_symlink() for root in inputs), 'both native artifact directories required')
require(all(len(list(root.glob('*.deb'))) == 1 for root in inputs), 'both native schemes require exactly one DEB')
reports={}; selected=[]
for scheme,root in zip(('rootless','roothide'),inputs):
    files=list(root.iterdir()); require(all(x.is_file() and not x.is_symlink() for x in files),'only regular artifact files')
    debs=list(root.glob('*.deb')); require(len(debs)==1,'exactly one native package per artifact')
    require({x.name for x in files}=={debs[0].name,'SHA256SUMS','verification.json'},'unexpected artifact files')
    lines=(root/'SHA256SUMS').read_text().splitlines(); require(len(lines)==1,'one checksum per native artifact')
    m=re.fullmatch(r'([a-f0-9]{64})  ([A-Za-z0-9._+~-]+)',lines[0]); require(m and m[2]==debs[0].name,'unsafe checksum manifest')
    require(hashlib.sha256(debs[0].read_bytes()).hexdigest()==m[1],'artifact hash mismatch')
    reports[scheme]=check(debs[0],scheme=scheme); selected.append(debs[0])
require(selected[0].name!=selected[1].name,'native package names must differ')
out.parent.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(dir=out.parent) as t:
    stage=pathlib.Path(t)/'release'; stage.mkdir()
    for source in selected: shutil.copyfile(source,stage/source.name)
    (stage/'verification.json').write_text(json.dumps(reports,indent=2)+'\n')
    (stage/'SHA256SUMS').write_text(''.join(hashlib.sha256((stage/x.name).read_bytes()).hexdigest()+'  '+x.name+'\n' for x in selected))
    os.rename(stage,out)
print(json.dumps({'assembled':True,'schemes':list(reports),'device_tested':False}))
