#!/usr/bin/env python3
"""Read-only scoped source inventory. Does NOT seal, upload, commit or use credentials."""
import argparse,hashlib,json,pathlib,re
WORKFLOW='.github/workflows/icon-dance.yml'
SKIP={'.theos','packages','release','__pycache__','.git'}
ALLOWED={'Makefile','control','.gitignore','LICENSE'}
SUFFIX={'.xm','.h','.m','.plist','.py','.sh','.md','.json','.yaml'}
def require(ok,msg):
    if not ok:raise ValueError(msg)
def inventory(repo):
    repo=pathlib.Path(repo).resolve(strict=True);files=[]
    for base in [repo/'IconDance',repo/WORKFLOW]:
        require(base.exists(),'missing scoped source '+str(base))
        require(not base.is_symlink(),'scoped root symlink')
        for path in sorted(base.rglob('*')) if base.is_dir() else [base]:
            rel=path.relative_to(repo); name=rel.as_posix()
            if any(x in SKIP for x in rel.parts):continue
            require(not path.is_symlink(),'symlink prohibited: '+name)
            if path.is_dir():continue
            # Generated artwork is built by deterministic reviewed source, never uploaded as source.
            if name in {'IconDance/prefs/icon.png','IconDance/prefs/icon@2x.png','IconDance/prefs/icon@3x.png','IconDance/IconDance-icon.png'}:continue
            require(name==WORKFLOW or (name.startswith('IconDance/') and (path.name in ALLOWED or path.suffix in SUFFIX)),'unapproved/private/binary source: '+name)
            data=path.read_bytes();data.decode('utf-8');require(len(data)<1_000_000,'oversized source')
            require(not re.search(rb'(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{30,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY)',data),'possible secret: '+name)
            files.append({'path':name,'size':len(data),'sha256':hashlib.sha256(data).hexdigest()})
    files.sort(key=lambda x:x['path']);require(files and files[-1]['path'].startswith('IconDance/'),'empty source')
    canonical=json.dumps(files,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()
    return {'repository':'Jsxl-png/ji-shi-xing-le','files':files,'source_sha256':hashlib.sha256(canonical).hexdigest(),'uploaded':False,'sealed':False}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('repo');a=p.parse_args()
    try:print(json.dumps(inventory(a.repo),ensure_ascii=False,sort_keys=True,indent=2))
    except (ValueError,OSError,UnicodeError) as e:p.exit(2,str(e)+'\n')
