#!/usr/bin/env python3
"""Validate exact dual-native artifacts and bind to reviewed source/commit; no writes."""
import argparse,hashlib,json,pathlib,re,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import require,TAG,check_png
from verify_deb import check
from source_preflight import inventory
REPOSITORY='Jsxl-png/ji-shi-xing-le'
DEBS={'rootless':'com.penggg.icondance_0.1.0-1_iphoneos-arm64.deb','roothide':'com.penggg.icondance_0.1.0-1_iphoneos-arm64e.deb'}
ASSETS=(*DEBS.values(),'IconDance-icon.png','SHA256SUMS')
def prepare(directory,tag,commit,source_sha):
    root=pathlib.Path(directory).resolve(strict=True)
    require(tag==TAG,'fixed release tag required')
    require(re.fullmatch('[0-9a-f]{40}',commit) is not None,'exact full commit required')
    require(re.fullmatch('[0-9a-f]{64}',source_sha) is not None,'exact reviewed source SHA required')
    require(inventory(pathlib.Path(__file__).resolve().parents[2])['source_sha256']==source_sha,'reviewed source SHA mismatch')
    require({x.name for x in root.iterdir()}==set(ASSETS),'exact four release assets')
    for name in ASSETS:require((root/name).is_file() and not (root/name).is_symlink(),'regular release files only')
    expected=''.join(hashlib.sha256((root/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in ASSETS[:-1])
    require((root/'SHA256SUMS').read_text()==expected,'exact SHA256SUMS content/order')
    check_png((root/'IconDance-icon.png').read_bytes(),512)
    reports={scheme:check(root/name,scheme,root/'IconDance-icon.png') for scheme,name in DEBS.items()}
    return {'repository':REPOSITORY,'tag':tag,'commit':commit,'source_sha256':source_sha,'assets':{n:{'bytes':(root/n).stat().st_size,'sha256':hashlib.sha256((root/n).read_bytes()).hexdigest()} for n in ASSETS},'verified_native':reports}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for n in ('directory','tag','commit','source-sha','output'):p.add_argument('--'+n,required=True)
    a=p.parse_args();result=prepare(a.directory,a.tag,a.commit,a.source_sha);pathlib.Path(a.output).write_text(json.dumps(result,ensure_ascii=False,sort_keys=True,indent=2)+'\n')
