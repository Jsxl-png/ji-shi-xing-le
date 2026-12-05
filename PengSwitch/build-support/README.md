# libSandy build-time interface

`libsandy.tbd` is a **link-time-only SDK text interface**, not a libSandy
implementation, replacement daemon, dummy runtime dylib, or runtime payload.
It describes the two public C symbols from upstream `libSandy.h` and the upstream
rootless library install name. Apple SDKs use the same text-based-stub mechanism
for dynamic dependencies. Only PengSwitch and its preferences are compiled here.

Verified upstream: https://github.com/opa334/libSandy/tree/9c77311172485e92bf0c439391be5a9565c877e4

- Public API: `int libSandy_applyProfile(const char *)`, `bool libSandy_works(void)`.
- Rootless install name from upstream Makefile: `@rpath/libsandy.dylib`.
- `libSandy.h` SHA-256: `5b1bf6902e5df9d63fd62221f842206afab895b6362f29d5f1e929debc39bc04`.
- Targets: arm64-ios and arm64e-ios; no simulator or macOS targets.
- The ABI/version metadata matches the upstream dylib's default 1.0 link versions.

The public header is taken unchanged from the pinned upstream commit; no XPC
private headers or macOS SDK include tree are substituted into the iOS compiler.
This avoids unnecessarily rebuilding the external implementation, which requires
additional private development headers not present in the CI SDK.

The real **rootless** `com.opa334.libsandy (>= 1.1.6-4)` package, including its
working dylib, sandyd, and SandyProxy, is still required on the device. It is not
bundled or replaced by this project. The final package verifier checks an actual
LC_LOAD_DYLIB dependency on `@rpath/libsandy.dylib` in **both architectures** of
both PengSwitch binaries and rejects any bundled libsandy or `.tbd` payload.
A link/build pass is not proof that the real device dependency works, nor proof
of jailbreak availability or device interaction.

## Package ownership

The hosted macOS runner may record its own uid/gid when Theos creates a package.
After the real binaries are compiled, CI raw-extracts that package and rebuilds it
using `dpkg-deb --root-owner-group`, with the read-only profile mode explicitly
set to 0644. This changes package ownership metadata, not the binary contents.
The profile and enclosing payload directories are recorded as uid/gid 0:0
(root:wheel on iOS). The final verifier still rejects a non-regular profile,
incorrect owner/group, writable profile, or missing genuine dependency; these
checks are never bypassed to publish a package.
