#!/usr/bin/env python3
"""Set the built package's storefront Icon URL to its own versioned release asset.
Only edits the extracted DEBIAN/control; the source uses an installed local fallback.
"""
import argparse, pathlib, re

REPOSITORY = 'Jsxl-png/ji-shi-xing-le'
ASSET = 'PengMotionWallpaper-icon.png'

def store_icon_url(repository, tag):
    if repository != REPOSITORY or not re.fullmatch(r'peng-motionwallpaper-build-[1-9][0-9]*', tag):
        raise ValueError('Unexpected release repository or tag')
    return f'https://github.com/{repository}/releases/download/{tag}/{ASSET}'

def prepare(control, repository, tag):
    control = pathlib.Path(control)
    text = control.read_text()
    if 'Package: com.penggg.motionwallpaper' not in text.splitlines():
        raise ValueError('Not the expected package control file')
    url = store_icon_url(repository, tag)
    lines = [line for line in text.splitlines() if not line.startswith('Icon:')]
    control.write_text('\n'.join(lines) + '\nIcon: ' + url + '\n')
    return url

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('control')
    parser.add_argument('--repository', required=True)
    parser.add_argument('--tag', required=True)
    args = parser.parse_args()
    print('Storefront icon: ' + prepare(args.control, args.repository, args.tag))
