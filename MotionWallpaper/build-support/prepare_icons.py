#!/usr/bin/env python3
"""Use prefs' original pure-Python artwork; keep the store icon outside the DEB."""
import argparse, pathlib, sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import ROOT, ICONS, icon_generator, png

def prepare(store_icon,source=ROOT):
    source=pathlib.Path(source).resolve(); generator=icon_generator(source)
    resources=source/'prefs/Resources'; resources.mkdir(exist_ok=True)
    for name,size in ICONS:
        data=generator.icon_png(size); png(data,size); (resources/name).write_bytes(data)
    output=pathlib.Path(store_icon); output.parent.mkdir(parents=True,exist_ok=True)
    data=generator.icon_png(512); png(data,512); output.write_bytes(data)
    return str(output)
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__); p.add_argument('--store-icon',required=True); p.add_argument('--source',default=str(ROOT)); a=p.parse_args(); print(prepare(a.store_icon,a.source))
