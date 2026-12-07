#!/usr/bin/env python3
"""Read-only official public release download + exact SHA/native revalidation; no token."""
import argparse,hashlib,json,pathlib,sys,urllib.parse,urllib.request
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import require,TAG
from prepare_publication import ASSETS,REPOSITORY,prepare

def fetch(url,limit):
    request=urllib.request.Request(url,headers={'Accept':'application/vnd.github+json','User-Agent':'IconDance-public-verifier'})
    with urllib.request.urlopen(request,timeout=60) as response:
        require(response.status==200,'public download status')
        data=response.read(limit+1);require(len(data)<=limit,'public response oversized');return data

def download(directory,commit,source_sha):
    # Reject caller-controlled identities before any networking or directory writes.
    import re
    require(re.fullmatch('[0-9a-f]{40}',commit) is not None,'exact reviewed commit')
    require(re.fullmatch('[0-9a-f]{64}',source_sha) is not None,'exact authorized source SHA')
    out=pathlib.Path(directory);require(not out.exists(),'fresh output directory required')
    base='https://api.github.com/repos/'+REPOSITORY
    tag=json.loads(fetch(base+'/git/ref/tags/'+TAG,2_000_000))['object']
    require(tag.get('type')=='commit' and tag.get('sha')==commit,'public tag commit mismatch')
    release=json.loads(fetch(base+'/releases/tags/'+TAG,2_000_000))
    require(release.get('tag_name')==TAG and release.get('draft') is False and release.get('prerelease') is True,'public release identity/state')
    assets=release.get('assets',[])
    require(len(assets)==4 and {a['name'] for a in assets}==set(ASSETS),'exact four public assets')
    require(len({a.get('id') for a in assets})==4,'duplicate public asset IDs')
    downloaded={}
    for a in assets:
        name=a['name'];url='https://github.com/'+REPOSITORY+'/releases/download/'+TAG+'/'+name
        require(a.get('browser_download_url')==url and a.get('state')=='uploaded','official completed asset only')
        data=fetch(url,40_000_000);require(len(data)==a.get('size'),'public asset size mismatch')
        digest='sha256:'+hashlib.sha256(data).hexdigest()
        if a.get('digest') is not None:require(a['digest']==digest,'official GitHub digest mismatch')
        downloaded[name]=data
    out.mkdir(parents=True)
    for name,data in downloaded.items():(out/name).write_bytes(data)
    report=prepare(out,TAG,commit,source_sha)
    print(json.dumps({'public_download_verified':True,'tag':TAG,'commit':commit,'assets':report['assets']},ensure_ascii=False,sort_keys=True))
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for n in ('directory','commit','source-sha'):p.add_argument('--'+n,required=True)
    a=p.parse_args();download(a.directory,a.commit,a.source_sha)
