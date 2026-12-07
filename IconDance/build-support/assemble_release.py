#!/usr/bin/env python3
"""Strict assembly from exact per-scheme outputs; no glob-selected arbitrary DEB."""
import argparse,hashlib,pathlib,shutil,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import require,check_png
from verify_deb import check
from prepare_publication import DEBS,ASSETS

def assemble(rootless,roothide,output):
    out=pathlib.Path(output);require(not out.exists(),'output must not exist')
    roots={'rootless':pathlib.Path(rootless),'roothide':pathlib.Path(roothide)}
    for scheme,root in roots.items():
        names=[DEBS[scheme],'IconDance-icon.png'];require({x.name for x in root.iterdir()}==set(names)|{'SHA256SUMS'},'exact native artifact contents')
        require(all((root/n).is_file() and not (root/n).is_symlink() for n in names+['SHA256SUMS']),'artifact regular files')
        expected=''.join(hashlib.sha256((root/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in names)
        require((root/'SHA256SUMS').read_text()==expected,'per-scheme artifact checksums')
        check(root/DEBS[scheme],scheme,root/'IconDance-icon.png')
    require((roots['rootless']/'IconDance-icon.png').read_bytes()==(roots['roothide']/'IconDance-icon.png').read_bytes(),'dual generated artwork mismatch')
    out.mkdir(parents=True)
    for scheme,root in roots.items():shutil.copyfile(root/DEBS[scheme],out/DEBS[scheme])
    shutil.copyfile(roots['rootless']/'IconDance-icon.png',out/'IconDance-icon.png')
    (out/'SHA256SUMS').write_text(''.join(hashlib.sha256((out/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in ASSETS[:-1]))
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for n in ('rootless','roothide','output'):p.add_argument('--'+n,required=True)
    a=p.parse_args();assemble(a.rootless,a.roothide,a.output)
