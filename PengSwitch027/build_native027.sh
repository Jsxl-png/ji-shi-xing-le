#!/usr/bin/env bash
# Run from a clean checkout with native dependencies already installed.
set -euo pipefail
umask 022
cd "$(dirname "$0")"
BASE=$(pwd -P)
SCHEME=${1:?usage: bash build_native027.sh rootless_or_roothide new_output_directory}
OUT=${2:?output directory required}
case "$SCHEME" in
  rootless) ARCH=iphoneos-arm64; PREFIX=var/jb/; STUB=libsandy.tbd ;;
  roothide) ARCH=iphoneos-arm64e; PREFIX=''; STUB=libsandy-roothide.tbd ;;
  *) echo 'Unsupported scheme' >&2; exit 2 ;;
esac
[[ "$OUT" = /* && ! -e "$OUT" && ! -L "$OUT" ]] || { echo 'Use a fresh absolute output path' >&2; exit 2; }
[[ $(uname -s) == Darwin ]] || { echo 'Requires macOS, native Theos and Xcode' >&2; exit 2; }
: "${THEOS:?Set THEOS to the pinned Theos checkout}"
export THEOS_PACKAGE_SCHEME="$SCHEME" PYTHONDONTWRITEBYTECODE=1
export COPYFILE_DISABLE=1
TMPDIR=$(cd "${RUNNER_TEMP:-${TMPDIR:-/tmp}}" && pwd -P)
export TMPDIR
stage=$(mktemp -d "$TMPDIR/peng027.$SCHEME.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
for program in gmake xcrun ldid dpkg-deb python3 shasum; do command -v "$program"; done
cmp "PengSwitch/build-support/$STUB" "$THEOS/lib/iphone/$SCHEME/libsandy.tbd"
[[ -f "$THEOS/sdks/iPhoneOS16.5.sdk/SDKSettings.plist" ]]
python3 -B - "$SCHEME" "$stage" <<'PY'
import hashlib, os, sys
from pathlib import Path
from verify_deb027 import prepare
header = Path(os.environ['THEOS']) / 'include/libSandy.h'
assert hashlib.sha256(header.read_bytes()).hexdigest() == '5b1bf6902e5df9d63fd62221f842206afab895b6362f29d5f1e929debc39bc04'
prepare(sys.argv[1], Path(sys.argv[2]))
PY
cd "$stage/$SCHEME"
mkdir "$stage/result"
ICON="$stage/result/PengSwitch-icon.png"
python3 -B prefs/generate_icon.py --store-icon "$ICON"
gmake clean THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5
gmake package FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5 TARGET=iphone:clang:16.5:15.0 ARCHS='arm64 arm64e'
shopt -s nullglob
packages=(packages/*.deb)
[[ ${#packages[@]} -eq 1 && -f "${packages[0]}" && ! -L "${packages[0]}" ]] || { echo 'Require exactly one new package' >&2; exit 1; }
# This extraction is only for the freshly built, local Theos output. It is
# never used to inspect third-party packages. No release Icon URL is set.
root="$stage/unpacked"
dpkg-deb --raw-extract "${packages[0]}" "$root"
chmod 0644 "$root/${PREFIX}Library/libSandy/PengSwitch_ReadOnly.plist"
cd "$stage/result"
DEB="com.penggg.dynamicswitch_0.2.10_${ARCH}.deb"
dpkg-deb --root-owner-group -Zxz --build "$root" "$DEB"
# Validate against an independent, clean prepared tree, not .theos output.
python3 -B "$BASE/verify_deb027.py" --scheme "$SCHEME" "$DEB" --store-icon "$ICON" > verification.json
shasum -a 256 -- "$DEB" PengSwitch-icon.png verification.json > SHA256SUMS
shasum -a 256 -c SHA256SUMS
mkdir -p "$(dirname "$OUT")"
mkdir "$OUT"
cp "$DEB" PengSwitch-icon.png verification.json SHA256SUMS "$OUT/"
(cd "$OUT" && shasum -a 256 -c SHA256SUMS)
