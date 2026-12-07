#!/usr/bin/env python3
"""Assemble two verified native PengMotionWallpaper artifacts without running package code.

Each input directory must contain exactly one architecture-named .deb, the common
512px PengMotionWallpaper-icon.png and SHA256SUMS covering just those two files. Manifest
names are restricted to these immediate files: no directories, links, arbitrary
paths or shell evaluation. The output must not exist; it is committed only after
both artifacts, their hashes, package identities and icon bytes pass validation.
This stdlib-only metadata/transport gate does NOT replace verify_deb.py's Mach-O,
linkage, payload and profile checks, which CI runs before upload AND publication.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import struct
import tarfile
import tempfile
import zlib

ARCHITECTURES = {'rootless': 'iphoneos-arm64', 'roothide': 'iphoneos-arm64e'}
PACKAGE = 'com.penggg.motionwallpaper'
VERSION = '0.1.4'
ICON = 'PengMotionWallpaper-icon.png'
MANIFEST = 'SHA256SUMS'
SAFE_NAME = re.compile(r'[A-Za-z0-9][A-Za-z0-9._+~\-]*')
HASH_LINE = re.compile(r'([0-9a-fA-F]{64}) [ *]([A-Za-z0-9][A-Za-z0-9._+~\-]*)')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def check_icon(data):
    require(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Store icon must be PNG')
    position, first, ended = 8, True, False
    while position < len(data):
        require(position + 12 <= len(data), 'Truncated PNG chunk')
        size = struct.unpack_from('>I', data, position)[0]
        kind = data[position + 4:position + 8]
        end = position + size + 12
        require(end <= len(data), 'Truncated PNG chunk data')
        payload = data[position + 8:end - 4]
        crc = struct.unpack_from('>I', data, end - 4)[0]
        require(zlib.crc32(kind + payload) & 0xffffffff == crc, 'PNG CRC mismatch')
        if first:
            require(kind == b'IHDR' and size == 13, 'PNG requires initial IHDR')
            require(struct.unpack_from('>II', payload) == (512, 512), 'Store icon must be 512x512')
            first = False
        else:
            require(kind != b'IHDR', 'Duplicate PNG IHDR')
        position = end
        if kind == b'IEND':
            require(size == 0 and position == len(data), 'Invalid PNG ending')
            ended = True
            break
    require(ended, 'PNG has no IEND')


def deb_control(path):
    """Read ar/control.tar in memory, never extract files or invoke maintainer code."""
    require(0 < path.stat().st_size <= 64 * 1024 * 1024, 'Invalid DEB size')
    data = path.read_bytes()
    require(data.startswith(b'!<arch>\n'), 'DEB is not an ar archive')
    members, position = {}, 8
    while position < len(data):
        require(position + 60 <= len(data), 'Truncated DEB ar header')
        header = data[position:position + 60]
        require(header[58:60] == b'`\n', 'Invalid DEB ar header')
        name = header[:16].decode('ascii').strip().removesuffix('/')
        size_text = header[48:58].decode('ascii').strip()
        require(size_text.isdecimal(), 'Invalid DEB ar size')
        size = int(size_text)
        start, end = position + 60, position + 60 + size
        require(end <= len(data) and name not in members, 'Invalid/duplicate DEB ar member')
        members[name] = data[start:end]
        position = end + size % 2
        require(position <= len(data), 'Missing DEB ar padding')
    require(members.get('debian-binary') == b'2.0\n', 'Unsupported DEB format')
    controls = [name for name in members if name in ('control.tar', 'control.tar.gz', 'control.tar.xz', 'control.tar.bz2')]
    payloads = [name for name in members if name in ('data.tar', 'data.tar.gz', 'data.tar.xz', 'data.tar.bz2')]
    require(len(members) == 3 and len(controls) == len(payloads) == 1, 'DEB requires exactly control and data archives')
    require(bool(members[payloads[0]]), 'DEB data archive is empty')
    control_data, names = None, set()
    with tarfile.open(fileobj=io.BytesIO(members[controls[0]]), mode='r|*') as archive:
        for index, member in enumerate(archive):
            require(index < 32 and member.size <= 1024 * 1024, 'Excessive DEB control archive')
            name = member.name
            while name.startswith('./'):
                name = name[2:]
            name = name.rstrip('/')
            require(not name.startswith('/') and '..' not in PurePosixPath(name).parts, 'Unsafe control archive path')
            require(name not in names and (member.isfile() or member.isdir()), 'Invalid control archive member')
            names.add(name)
            if name == 'control':
                require(member.isfile() and member.size <= 65536, 'Invalid DEB control file')
                control_data = archive.extractfile(member).read()
    require(control_data is not None, 'DEB control file missing')
    fields, current = {}, None
    for line in control_data.decode('utf-8').splitlines():
        if line.startswith((' ', '\t')):
            require(current is not None, 'Orphan control continuation')
            fields[current] += '\n' + line
        elif line:
            key, separator, value = line.partition(':')
            key = key.lower()
            require(separator and key not in fields and re.fullmatch(r'[a-z][a-z0-9-]*', key), 'Invalid/duplicate control field')
            fields[key], current = value.strip(), key
    return fields


def read_artifact(directory, scheme):
    directory = Path(directory)
    require(not directory.is_symlink() and directory.is_dir(), 'Missing/linked ' + scheme + ' artifact directory')
    files = list(directory.iterdir())
    require(len(files) == 3 and all(not p.is_symlink() and p.is_file() for p in files), 'Artifact must contain exactly three regular files: ' + scheme)
    names = {p.name for p in files}
    debs = [p for p in files if p.suffix == '.deb' and SAFE_NAME.fullmatch(p.name)]
    require(len(debs) == 1 and names == {debs[0].name, ICON, MANIFEST}, 'Unexpected artifact file layout: ' + scheme)
    deb = debs[0]
    require(deb.name == f'{PACKAGE}_{VERSION}_{ARCHITECTURES[scheme]}.deb', 'Exact candidate DEB filename required: ' + scheme)
    manifest = directory / MANIFEST
    require(manifest.stat().st_size <= 4096, 'Oversized artifact manifest')
    entries = {}
    for line in manifest.read_text(encoding='ascii').splitlines():
        match = HASH_LINE.fullmatch(line)
        require(match is not None, 'Invalid/unsafe SHA256SUMS line')
        digest, name = match.groups()
        require(name in {deb.name, ICON} and name not in entries, 'Unexpected/duplicate manifest filename')
        entries[name] = digest.lower()
    require(set(entries) == {deb.name, ICON}, 'Manifest must cover exactly DEB and PNG')
    for name, digest in entries.items():
        require(sha256(directory / name) == digest, 'Artifact SHA256 mismatch: ' + scheme)
    icon_path = directory / ICON
    require(0 < icon_path.stat().st_size <= 4 * 1024 * 1024, 'Invalid store icon size')
    icon = icon_path.read_bytes()
    check_icon(icon)
    fields = deb_control(deb)
    require(fields.get('package') == PACKAGE and fields.get('version') == VERSION, 'Unexpected package identity/version')
    require(fields.get('architecture') == ARCHITECTURES[scheme], 'Native DEB architecture mismatch: ' + scheme)
    return {'directory': directory.resolve(), 'deb': deb, 'icon': icon, 'hashes': entries}


def assemble(rootless, roothide, output):
    artifacts = {scheme: read_artifact(path, scheme) for scheme, path in [('rootless', rootless), ('roothide', roothide)]}
    require(artifacts['rootless']['directory'] != artifacts['roothide']['directory'], 'Two isolated artifact directories required')
    require(artifacts['rootless']['icon'] == artifacts['roothide']['icon'], 'Store icon bytes differ between native variants')
    names = [artifact['deb'].name for artifact in artifacts.values()]
    require(len(set(names)) == 2, 'Two distinct native DEB filenames required')
    output = Path(output).absolute()
    require(not output.exists() and not output.is_symlink(), 'Output must not already exist')
    import sys
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
    from verify_deb import check
    for scheme, artifact in artifacts.items():
        check(artifact['deb'],scheme=scheme,store_icon=artifact['directory']/ICON)
    for artifact in artifacts.values():
        require(artifact['directory'] not in output.resolve().parents, 'Output must be outside input artifact directories')
    output.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix='.peng-release-', dir=output.parent))
    try:
        for artifact in artifacts.values():
            destination = staging / artifact['deb'].name
            shutil.copyfile(artifact['deb'], destination)
            require(sha256(destination) == artifact['hashes'][destination.name], 'DEB changed during assembly')
        (staging / ICON).write_bytes(artifacts['rootless']['icon'])
        hashes = {name: sha256(staging / name) for name in sorted(names + [ICON])}
        (staging / MANIFEST).write_text(''.join(digest + '  ' + name + '\n' for name, digest in hashes.items()), encoding='ascii')
        for path in staging.iterdir():
            path.chmod(0o644)
        staging.chmod(0o755)
        os.rename(staging, output)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return {'package': PACKAGE, 'version': VERSION, 'architectures': ARCHITECTURES, 'sha256': hashes}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rootless', required=True, help='Downloaded PengMotionWallpaper-rootless artifact directory')
    parser.add_argument('--roothide', required=True, help='Downloaded PengMotionWallpaper-roothide artifact directory')
    parser.add_argument('--output', required=True, help='New flat release directory (must not exist)')
    args = parser.parse_args()
    try:
        report = assemble(args.rootless, args.roothide, args.output)
    except (ValueError, OSError, tarfile.TarError, EOFError) as error:
        parser.exit(1, 'Release assembly rejected: ' + str(error) + '\n')
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
