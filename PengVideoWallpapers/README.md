# 鹏的视频壁纸 · PengVideoWallpapers 0.1.0

GPL-3.0-only; Eneko derivative/reference with kissalexandra and NSSpiral
attribution retained in [THIRD_PARTY.md](THIRD_PARTY.md) and full [LICENSE](LICENSE).

## Scope and safety

Experimental SpringBoard-only home and lock-screen video wallpaper. The master
switch is OFF on a new configuration. Home and lock selections, enables, sound
switches (OFF) and volumes (0.35) are independent. Import only videos explicitly
selected with Photos or Files; there is no bundled video or personal media.
Library location is `/var/mobile/Library/Preferences/com.penggg.videowallpapers.media`;
it is user data, never staged into a package and never rewritten to `/var/jb`.
Poster selection should save only on explicit confirmation; deleting an asset
must clear both matching selections without touching unrelated files.

The runtime uses private `SBIconController` / `CSCoverSheetViewController` hooks.
Availability, mounting order, screen-off/AOD notifications, background audio,
sandbox access, Preferences loading and injection differ by iOS and jailbreak.
The target for initial device testing is iPhone 14 Pro, iOS 16.3,
Dopamine/RootHide. **Minimum deployment 15.0 is not a claim that every device,
iOS version or jailbreak works.** TrollStore/Bootstrap alone do not establish
SpringBoard injection. No Control Center, notification or Settings wallpaper
scope. No global native-layer hiding, root permission scripts or automatic
installation. Device lifecycle, audio and power behaviour remain device-test
obligations; static checks and successful compilation cannot establish them.

## Genuine native builds

Use a clean macOS checkout with a real Xcode toolchain, GNU make, dpkg, xz and
ldid. The workflow uses the established `macos-15-intel` runner and records its
actual default Xcode/clang; it does not guess an installed Xcode app path. A
compiler whose output fails the exact arm64e ABI/signature gates is rejected.
The dedicated candidate workflow lives outside this project until approved;
when reviewed, install it as `.github/workflows/peng-videowallpapers.yml`.
Rootless uses official `theos/theos` at
`8167f59de02fd32cf45b16bfcb1330dfa5c9974c`; RootHide uses official
`roothide/theos` at `958fea4f779943505b15b93c88bb4db8d97b346d`.
Each uses its own clean native scheme, checked-out recursive submodule pins,
SDK source `theos/sdks` at `0222fd5413cf4b9af096f37b4621afa2688572f7`
(`iPhoneOS16.5.sdk` directory), and genuine Xcode clang. Actual SDKSettings and
compiler versions are recorded, not inferred solely from the directory name.
Host image/Homebrew drift means this is not a byte-reproducibility promise.

After cloning the text-only source, generate the icon before source checks or
tests. `Preferences/Resources/icon.png` is an ignored **generated resource**,
not a tracked source file; the unchanged Python generator is the artwork source.
Its deterministic output is 5271 bytes, 120×120 RGBA PNG, SHA-256
`a26771961a773119fedb9918b4c1791b27dc21934853ba537023316ef8f39af2`.
Every workflow source/native/assemble/release phase generates it, then runs
`--check` before `verify_source.py`; `before-all` also generates and checks it
for direct Theos builds. PNG byte/structure and packaged-resource validation
remain mandatory. Do not upload PNG/bytecode as tracked source, and do not
replace the generator with prebuilt binary data. `.gitignore` covers generated
outputs only; if a PNG was tracked previously, remove that tracked entry before
publishing the text-only source (ignore rules alone do not untrack files).

From this directory, for ONE scheme in its own clean checkout/toolchain:

```sh
export PYTHONDONTWRITEBYTECODE=1
python3 -B build-support/generate_icon.py
python3 -B build-support/generate_icon.py --check
python3 -B build-support/verify_source.py
python3 -B tests/test_build.py -v
python3 -O -B tests/test_build.py -v
python3 -B tests/test_media_contract.py
python3 -O -B tests/test_media_contract.py
python3 build-support/prepare_variant.py --scheme rootless  # or roothide
# THEOS must be the matching independently pinned native toolchain.
gmake clean THEOS_PACKAGE_SCHEME=rootless
gmake package FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_SCHEME=rootless
# Workflow normalizes archive ownership/compression only, NEVER binary bytes.
python3 build-support/verify_deb.py packages/com.penggg.videowallpapers_0.1.0_iphoneos-arm64.deb --scheme rootless
```

Makefiles compile real `Runtime/Tweak.xm`, `Shared/PVWShared.m`, preferences root,
media controllers and media store; missing source fails. Both native packages
contain arm64 and ABI-v2 arm64e slices, minimum iOS exactly 15.0, signatures and
scheme-native install names. Package architecture is `iphoneos-arm64` for
rootless (`/var/jb` prefix), `iphoneos-arm64e` for RootHide (no `/var/jb` prefix).
No rootless-to-RootHide conversion, subtype patch, relabelled DEB or build
failure waiver is allowed. Dependencies are matching-environment
`mobilesubstrate (>= 0.9.5000)`, `preferenceloader`, `firmware (>= 15.0)`; package
architecture is not interchangeable even though both include both CPU slices.

## Gates and publication

The candidate is an offline file only until the parent completes exact source
review and uploads it **last**, after the completed project tree. In accordance
with the user's publication authorization, a matching `main` push then builds
and publishes only after source tests, both native jobs and strict dual assembly
all succeed. `workflow_dispatch` defaults to `publish=false`; an explicit
`publish=true` may also publish on this repository's main branch. No new
GitHub Environment approval loop is assumed. Permissions are read-only except
for the gated release job. The build agent never uploads or triggers this file.

New tag prefix: `peng-videowallpapers-build-`, with run number and attempt to
avoid old project/tag collisions. Existing tags are immutable. Release is an
experimental prerelease with exactly **four** assets:

1. `com.penggg.videowallpapers_0.1.0_iphoneos-arm64.deb`
2. `com.penggg.videowallpapers_0.1.0_iphoneos-arm64e.deb`
3. `build-info.json` (source commit, both toolchains and both DEB SHA-256 hashes)
4. `SHA256SUMS` (exactly the three preceding bare filenames)

The icon is bundled and validated, not a fifth asset. An unpublished draft is
created; all uploaded asset bytes are downloaded and verified before publishing.
Any failure before the final publish keeps the release as a draft; publication
API/confirmation failures are errors, never silently reported as success.
Existing tag or
release is refused, never clobbered. Source and native evidence are separate:
unit fixtures test validators, not real compiled artifacts. The release notes
must state remaining device validation honestly.

## Device acceptance checklist (not executed by offline tests)

- Fresh install leaves native wallpaper and UI unchanged; master OFF by default.
- Independent lock/home enable, selection, mute and volume survive Settings exit.
- Photos/Files import, oversized/invalid input rejection, true frame thumbnails,
  preview, default first usable poster, poster cancel/save and deletion clearing
  both matching scenes; no unrelated-file deletion or orphan staging writes.
- Rapid scene changes, application transitions, screen off/AOD, respring, missing
  assets and corrupt manifest fail closed; only owned layers/players removed.
- Silent looping remains visual across audio interruptions; only visible scene
  may be audible; no continuing offscreen/AOD playback or accumulating observers.
- Test both real jailbreak schemes independently, matching dependencies and
  actual SpringBoard injection. No all-device or all-iOS support claim.
