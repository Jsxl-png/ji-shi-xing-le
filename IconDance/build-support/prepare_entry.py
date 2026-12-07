#!/usr/bin/env python3
"""Stage a scheme-neutral PreferenceLoader entry without editing prefs-owned source."""
import argparse,pathlib,plistlib,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
from verify_source import ROOT,check_entry

def entry():
    p=plistlib.loads((ROOT/'prefs/entry.plist').read_bytes());check_entry(p,source=True)
    p['entry'].update(icon='icon.png',isController=True);check_entry(p);return p
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('destination');a=p.parse_args();dest=pathlib.Path(a.destination);dest.write_bytes(plistlib.dumps(entry(),sort_keys=False))
