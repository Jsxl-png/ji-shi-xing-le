#!/usr/bin/env python3
"""Offline final publication allowlist/hash gate. Never publishes or runs DEB code."""
import argparse, hashlib, json, pathlib, re

REPOSITORY='Jsxl-png/ji-shi-xing-le'
TAG_RE=r'peng-motionwallpaper-build-6'
PROTECTED_COMMIT='9986a3449d09c0ac2a777a786c2886a2ca6ab806'
PROTECTED_COMMITS={PROTECTED_COMMIT,'19b4193d2191346fc389a87b447323c178e629fa',
                   '9886ed8ce9aeda48b05593f7f6d2468514408d4b',
                   '93594c8f80e5e75bd3f717cd1d1aad24a6ff0004',
                   'af0e3c211b38bd008dbda8e04512966d6047ddc2'}
ASSETS=('com.penggg.motionwallpaper_0.1.5_iphoneos-arm64.deb',
        'com.penggg.motionwallpaper_0.1.5_iphoneos-arm64e.deb',
        'PengMotionWallpaper-icon.png','SHA256SUMS')

def require(ok,message):
    if not ok: raise ValueError(message)

def prepare(directory,tag,commit):
    require(re.fullmatch(TAG_RE,tag) is not None,'unexpected MotionWallpaper release tag')
    require(re.fullmatch(r'[0-9a-f]{40}',commit) is not None,'exact Git commit SHA required')
    require(commit not in PROTECTED_COMMITS,'immutable build1..build5 commits cannot be republished as diagnostic build6')
    root=pathlib.Path(directory)
    require(root.is_dir() and not root.is_symlink(),'regular release directory required')
    files=list(root.iterdir())
    require({p.name for p in files}==set(ASSETS) and all(p.is_file() and not p.is_symlink() for p in files),'exactly two native DEBs + original PNG + SHA256SUMS required')
    hashes={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    lines=(root/'SHA256SUMS').read_text(encoding='ascii').splitlines(); sums={}
    for line in lines:
        m=re.fullmatch(r'([0-9a-f]{64})  ([A-Za-z0-9._+~-]+)',line)
        require(m is not None and m[2] not in sums,'invalid/duplicate publication checksum line')
        sums[m[2]]=m[1]
    require(set(sums)==set(ASSETS)-{'SHA256SUMS'},'manifest must cover exactly two DEBs and original PNG')
    require(all(hashes[n]==h for n,h in sums.items()),'publication checksum mismatch')
    return {'repository':REPOSITORY,'tag':tag,'commit':commit,'assets':{name:{'sha256':hashes[name],'bytes':(root/name).stat().st_size} for name in ASSETS}}

def main():
    p=argparse.ArgumentParser(description=__doc__); p.add_argument('--directory',required=True); p.add_argument('--tag',required=True); p.add_argument('--commit',required=True); p.add_argument('--output',required=True); a=p.parse_args()
    result=prepare(a.directory,a.tag,a.commit); pathlib.Path(a.output).write_text(json.dumps(result,indent=2)+'\n'); print(json.dumps({'publication_allowlist':'PASS','tag':a.tag,'commit':a.commit,'asset_count':4}))
if __name__=='__main__': main()
