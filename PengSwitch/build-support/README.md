# Native rootless / RootHide build preparation

The compatibility TARGET is iOS/iPadOS **15.0–17.3.1** on 64-bit iPhone/iPad
hardware that can actually run that OS and has working tweak injection.
Only ordinary rootless and native RootHide are in scope; no rootful or iOS 14.
There is no device whitelist. arm64 + arm64e and deployment minimum 15.0 stay
unchanged; do not add an upper firmware dependency that excludes 17.3.1.
The target is NOT all-device testing, jailbreak availability, or a 17.3.1 PASS.
Bootstrap/TrollStore alone are not global injection. Rootless and RootHide
dependencies must never be mixed. Only standard UIKit UISwitch is covered,
not every custom switch, web control or Control Center button.

## Prepare a clean source copy first

```sh
python3 build-support/prepare_variant.py SOURCE --scheme rootless
# OR, in a DIFFERENT clean source copy:
python3 build-support/prepare_variant.py SOURCE --scheme roothide
```

The helper never copies a source tree, builds, downloads dependencies, installs,
patches Mach-O files, changes runtime paths, or writes to a phone. The caller
must supply an isolated source copy, with no reused build/staging objects.

- `rootless`: validates and preserves the ordinary source baseline byte-for-byte:
  `Architecture: iphoneos-arm64`, the local `file:///var/jb/.../icon.png` control
  fallback, the absolute `/var/jb/.../icon.png` PreferenceLoader entry, and the
  two real `/var/mobile/...` profile paths.
- `roothide`: changes exactly `control`, the PreferenceLoader entry plist, and
  the libSandy profile in that source copy. Architecture becomes
  `iphoneos-arm64e`; the local control `Icon` is removed (the later release URL
  helper sets the extracted DEBIAN/control icon); entry icon becomes `icon.png`;
  the two profile paths become `/rootfs/var/mobile/...`.
- Profile keys, `AllowedProcesses=[*]`, exactly two ordered `type=file` /
  `com.apple.app-sandbox.read` extensions and their exact paths are validated
  before any write. Mixed/unknown paths, extra capabilities, duplicate fields,
  unexpected architecture/icons, symlinked inputs, and malformed inputs fail.
  All content validation precedes writes; each changed file is replaced
  atomically. An I/O failure still requires discarding the whole source copy.
- Repeating preparation for the same scheme is byte-idempotent. Reusing an
  already prepared RootHide copy for rootless is rejected; use a fresh copy.

The JSON output reports the selected link interface and its SHA-256,
`theos_interface_destination`, expected install name, modified files and
required `THEOS_PACKAGE_SCHEME=...` make argument. It is a preparation receipt,
not proof of a native build or a working dependency.

**Run `verify_source.py --scheme SCHEME` AFTER preparation in that copy.**
A RootHide copy is intentionally different from the checked-in rootless
baseline. Source checks before preparation do not validate the RootHide input.

## Native Theos and the two link-only interfaces

Use pinned `roothide/theos` for BOTH schemes:
`958fea4f779943505b15b93c88bb4db8d97b346d`, with recursive submodules
`roothide/headers e1132e2bbc3ca15c50e2311bcd349cb7353409e1` and
`roothide/lib 85e9b5b8aff11bbefc59525c64c8f55149926e56`.
Use a recorded macOS/Xcode Apple toolchain with the new arm64e ABI and the
real iPhoneOS16.5 SDK. Both Makefiles retain arm64 + arm64e, deployment 15.0,
default rootless, and reject all schemes except rootless / roothide.

| Scheme | Link-only source | Copy to Theos before linking | Install name |
|---|---|---|---|
| rootless | `build-support/libsandy.tbd` | `$THEOS/lib/iphone/rootless/libsandy.tbd` | `@rpath/libsandy.dylib` |
| roothide | `build-support/libsandy-roothide.tbd` | `$THEOS/lib/iphone/roothide/libsandy.tbd` | `@loader_path/.jbroot/usr/lib/libsandy.dylib` |

Use the selected interface at the exact scheme-specific destination; the helper
reports it but does NOT edit the shared Theos SDK. Explicitly pass the matching
scheme to `make clean` and `make package FINALPACKAGE=1 DEBUG=0`. Preparation
alone does not change the default scheme or make a rootless binary native
RootHide. Never just rename a package architecture or run a blind patcher.

Both TBD files describe only `_libSandy_applyProfile` and `_libSandy_works`,
for `arm64-ios` / `arm64e-ios`. They are SDK text interfaces, not executable
libSandy implementations, replacement daemons, or dummy runtime dylibs. No TBD,
libsandy runtime, sandyd, or SandyProxy may be bundled in PengSwitch's payload.
The real matching-architecture `com.opa334.libsandy (>= 1.1.6-4)` is required.

Rootless API/header provenance:
https://github.com/opa334/libSandy/tree/9c77311172485e92bf0c439391be5a9565c877e4

Official ordinary-rootless runtime index (NOT a RootHide inference):
https://github.com/opa334/opa334.github.io/blob/86d057401672b119d363c3e43c9eb5a0d8a40e2f/Packages#L1788-L1803

Immutable official ordinary-rootless package:
https://raw.githubusercontent.com/opa334/opa334.github.io/86d057401672b119d363c3e43c9eb5a0d8a40e2f/debs/com.opa334.libsandy_1.1.6-4_iphoneos-arm64.deb

- Public header SHA-256:
  `5b1bf6902e5df9d63fd62221f842206afab895b6362f29d5f1e929debc39bc04`.
- Ordinary-rootless runtime DEB SHA-256, matching the author's Packages index:
  `568c98650d8b452d68a1f893ec87f02a4f7082848b1abeec80531c4c9d484065`.
- Corrected rootless TBD SHA-256:
  `0f4c572d0fed4721062614cb36a7d01f7435055549f42a463a8a138150795ff4`.
- The actual `com.opa334.libsandy 1.1.6-4 / iphoneos-arm64` DEB was downloaded,
  hash-checked and extracted without running any package scripts. Its real
  `var/jb/usr/lib/libsandy.dylib` has arm64 and new-ABI arm64e slices; BOTH
  have install name `@rpath/libsandy.dylib`, LC_ID_DYLIB current_version=0,
  compatibility_version=0, iOS minOS 15.0 and SDK 16.4. Therefore the rootless
  TBD now uses 0.0 / 0.0 rather than its previously incorrect 1.0 / 1.0.
  These are observed binary link-version fields, not a fabricated API minimum.

RootHide provenance:
https://github.com/roothide/libSandy/blob/00089fd9bc3cc4c1ba9e85ec3cc8ab25791d1c2b/Makefile

Official published package, immutable repository snapshot:
https://raw.githubusercontent.com/roothide/roothide.github.io/6ff51f2012b268335bf30c1c29476a4315ce1aeb/debfiles/com.opa334.libsandy_1.1.6-4_iphoneos-arm64e.deb

- Published DEB SHA-256:
  `81a1eeb17480b6ee200f8f4bf815892e6f58cc55f5aea6d7abe899db11da4bb5`.
- RootHide TBD SHA-256:
  `2033519e10309ab85aa09e74205ee7e37443d325fb7b308adc8680c084dcf9a8`.
- The verified client has arm64 + arm64e, minOS 15.0, SDK 16.4, and the exact
  RootHide install name shown above. BOTH slices' LC_ID_DYLIB current and
  compatibility versions are **0**, so the native TBD uses 0.0 / 0.0. This was
  verified independently from the ordinary-rootless runtime above. An invented
  higher compatibility requirement could cause dyld to reject the real runtime.
- Current fork source and the published DEB are pinned separately; byte-for-byte
  reproducibility between that fork HEAD and that release has not been proven.

Official RootHide sandyd applies `jbroot()` to profile file paths. `/rootfs/...`
in the profile therefore encodes access to the original filesystem. Runtime
and prefs continue to use the original real `/var/mobile/...` paths: never
blindly prefix those code paths. `libSandy_applyProfile` success is not proof
that tokens were consumed or files can be opened. Writing prefs, sandyd/XPC,
SandyProxy/securityd, Bootstrap-only injection, and actual app coverage still
require separate runtime testing. No unnecessary libroot/libroothide API or
broad sandbox entitlement is added to this project.

## FINAL026 admission and offline regression

0.2.6 / build9 has exactly 23 registered themes in the unchanged baseline order.
Final merge requirements include new eyes345 (0353), first-set dual-state
scan/fold/pulse tracks (64x31, thumb27, OFF2/ON35), simple sleeping/awake blue
bear19 (51x31, OFF two-line breath / ON edge sweep), theme17 restored to the
0.2.5 complete halo/core with ENTRY-only stagger (.08+i*.05, +.065 overshoot,
+.105 settle, +.015 opacity, all times multiplied by bounded speed), and one
whole built-in thumb rebound per ON/OFF (.30s, physical overshoot1.2pt).
Successfully decoded custom thumbs retain .25s. The flow must COPY the actual
basic/keyframe move, share its resolved starting X even without presentation
in an uncommitted reversal, and retain a completion sentinel covering
MAX(move.duration,lastentrysettle). No uniform100ms, leave fadeout, infinite
loop, idle/re-entry playback or old .84/.90 split. Simple20–22 and ring23 C1
remain unchanged. This integration is subject to a new exact source review,
B1 closure and final-source binding; legacy metadata-only results are not
acceptance of the changed runtime.

The offline draft `peng-switch026.yml` is preserved. The reviewed deployment
candidate is `final-workflow026/peng-switch.yml`, upgrading the existing remote
`.github/workflows/peng-switch.yml` only as the last approved source commit.
This preserves the real workflow run-number sequence and avoids a new
workflow's numbering colliding with historical `peng-switch-build-N` tags.
The source job, native rootless, native roothide and publish job all remain
mandatory. Before activation, exact source/checker/tool binding and the full
offline gate must pass. Run:

```sh
python3 -B verify_final026.py --root . --scheme rootless
python3 -B verify_source.py --root . --scheme rootless
python3 -B build-support/tests/run026.py --source . --out /new/evidence-directory
```

The runner's default stages are gate, packaging, legacy, media143, schemes and
optimization. Original projected025 negatives remain 917+12+36+53+108=1126;
gate117/closedworld10, packaging1971 (1338 new +633 historical subset), and
independent media143 have their own scopes, not an invented total of new tests.
No `--baseline-preflight` or `--stages` shortcut is allowed in the release path.
`-O`/`-OO` rejection must remain. UNBOUND final admission must fail before build.
No current offline result claims native compilation, installed behavior, UIKit,
ImageIO, 17.3.1, or all-device validation.

The future workflow uses two independent native scheme jobs and repeats strict
DEB per-slice/payload/icon/profile checks after final assembly. Exactly two DEBs,
one shared PNG, and SHA256SUMS are released. Tag is ONLY
`peng-switch-build-${{ github.run_number }}`; never predict build15, overwrite
an old tag, reuse old assets, or modify published025 commits. Updating the
current workflow for026 does not alter the frozen workflow inside old tags.
SDK/Theos pins, minimum15.0 and the native RootHide protocol are not downgraded.

## Package ownership and final verification

The hosted runner's uid/gid must not leak into package ownership. After native
compilation, raw-extract and rebuild with `dpkg-deb --root-owner-group`, keeping
the regular read-only profile at mode 0644 and its payload parents uid/gid 0:0
(root:wheel on iOS). This changes ownership metadata, not the binary contents.

The final scheme-aware verifier must parse both architectures' real load
commands, deployment target, payload prefix, profile paths, dependency identity,
icon and ownership. It must reject bundled libSandy/TBD payloads and fabricated
.jbroot links. A successful link is not proof of installed dependency behavior,
SpringBoard/Preferences injection, or device coverage. Do not directly run
libSandy's upstream install/release scripts: they also build rootful variants.
