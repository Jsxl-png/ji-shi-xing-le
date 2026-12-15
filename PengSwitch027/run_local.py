#!/usr/bin/env python3
"""Run the local 027 preflight in a new temporary directory. No install, network, or signing."""
import json, os, shutil, sys, subprocess, tempfile
from pathlib import Path
if not __debug__: raise RuntimeError('Assertions required')
base=Path(__file__).resolve().parent
os.chdir(base)
src=base/'PengSwitch'
py=[sys.executable,'-B']
os.environ['PYTHONDONTWRITEBYTECODE']='1'
def run(*cmd,cwd=base):
    subprocess.run(list(cmd),cwd=cwd,check=True)
run(*py,'verify_source027.py')
run(*py,'test_theme_thumb_rotation.py')
run(*py,'test_negative027.py')
run(*py,'test_restored026.py')
with tempfile.TemporaryDirectory(prefix='ps027-check-') as root:
    dest=Path(root)
    cxx=os.getenv('CXX') or shutil.which('clang++-16') or shutil.which('clang++') or 'c++'
    for name in ('test_layout_art','test_committed_transition'):
        run(cxx,'-std=c++17','-Wall','-Wextra','-Werror','-IPengSwitch',name+'.cpp','-o',dest/name)
        run(dest/name,cwd=src)
    for scheme in ('rootless','roothide'):
        tree=dest/scheme
        shutil.copytree(src,tree)
        prep=py+[str(src/'build-support/prepare_variant.py'),str(tree),'--scheme',scheme]
        result=json.loads(subprocess.check_output(prep))
        expected={'control','layout/Library/PreferenceLoader/Preferences/PengSwitchPrefs.plist','layout/Library/libSandy/PengSwitch_ReadOnly.plist'} if scheme=='roothide' else set()
        assert set(result['modified'])==expected, result['modified']
        run(*py,'verify_source027.py','--scheme',scheme,tree)
        assert json.loads(subprocess.check_output(prep))['modified']==[]
        run(*py,'verify_source027.py','--scheme',scheme,tree)
        run(*py,'verify_combined.py',tree)
print('PASS: local preflight; no iOS link, package, install, or device execution')
