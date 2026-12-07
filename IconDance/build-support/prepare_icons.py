#!/usr/bin/env python3
"""Generate original settings/store artwork; no private images, no network."""
import argparse, pathlib, subprocess, sys, tempfile
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import ROOT, check_png

def prepare(store):
    with tempfile.TemporaryDirectory(prefix='icondance-art-') as temp:
        subprocess.run([sys.executable,str(ROOT/'prefs/generate_icon.py'),'--output-dir',temp],check=True)
        root=pathlib.Path(temp)
        for size,name in [(29,'icon.png'),(58,'icon@2x.png'),(87,'icon@3x.png')]:
            data=(root/f'icon{size}.png').read_bytes();check_png(data,size);(ROOT/'prefs'/name).write_bytes(data)
        data=(root/'icon512.png').read_bytes();check_png(data,512)
        (ROOT/'IconDance-icon.png').write_bytes(data)
        store=pathlib.Path(store);store.parent.mkdir(parents=True,exist_ok=True);store.write_bytes(data)
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--store-icon',required=True);a=p.parse_args();prepare(a.store_icon)
