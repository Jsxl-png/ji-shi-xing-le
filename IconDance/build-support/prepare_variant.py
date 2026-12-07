#!/usr/bin/env python3
"""Metadata preparation ONLY. Must compile each scheme in separate clean checkouts."""
import argparse,json,pathlib,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import ARCH, check_control, require

def prepare(source,scheme):
    require(scheme in ARCH,'unsupported native scheme')
    root=pathlib.Path(source).resolve(strict=True); path=root/'control'
    require(not path.is_symlink(),'symlink control')
    text=path.read_text()
    baseline=text.replace('Architecture: iphoneos-arm64e\n','Architecture: iphoneos-arm64\n')
    check_control(baseline,'rootless')
    require(scheme=='roothide' or text==baseline,'use fresh rootless baseline')
    updated=baseline.replace('Architecture: iphoneos-arm64\n','Architecture: '+ARCH[scheme]+'\n')
    check_control(updated,scheme)
    if text!=updated: path.write_text(updated)
    return {'scheme':scheme,'architecture':ARCH[scheme],'native_build_required':True,'binary_conversion':False}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('source');p.add_argument('--scheme',choices=ARCH,required=True);a=p.parse_args()
    try: print(json.dumps(prepare(a.source,a.scheme),sort_keys=True))
    except (ValueError,OSError) as e:p.exit(2,str(e)+'\n')
