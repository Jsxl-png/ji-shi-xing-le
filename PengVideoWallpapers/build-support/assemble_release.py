#!/usr/bin/env python3
"""Assemble exactly two validated native DEBs, build-info and three-entry checksums."""
import argparse
import hashlib
import json
import re
import shutil
from pathlib import Path
from verify_deb import validate, need, PACKAGE, VERSION, ARCH
from build_info import PINS, SDK_PIN


def assemble(rootless, roothide, output, commit, run_id, attempt):
    need(re.fullmatch(r"[0-9a-f]{40}", commit) is not None, "invalid source commit")
    output = Path(output)
    need(not output.exists(), "output already exists; refusing reuse")
    evidence, packages = {}, []
    for scheme, incoming in (("rootless", Path(rootless)), ("roothide", Path(roothide))):
        filename = f"{PACKAGE}_{VERSION}_{ARCH[scheme]}.deb"
        need(incoming.is_dir() and {p.name for p in incoming.iterdir()} == {filename, "native-info.json"}, "exact native input set required")
        need(all(p.is_file() and not p.is_symlink() for p in incoming.iterdir()), "unsafe incoming artifact")
        data = json.loads((incoming / "native-info.json").read_text())
        need(data.get("schema") == 1 and data.get("scheme") == scheme and data.get("repository") == "Jsxl-png/ji-shi-xing-le", "incorrect native evidence identity")
        need((data.get("source_commit"), data.get("run_id"), data.get("run_attempt")) == (commit, run_id, attempt), "mixed commit/run evidence")
        need((data.get("theos_repository"), data.get("theos_commit")) == PINS[scheme] and data.get("sdk_commit") == SDK_PIN, "incorrect toolchain provenance")
        for key in ("compiler", "xcode", "host", "ldid", "gmake", "dpkg", "submodules", "sdk_version", "sdk_settings_sha256"):
            need(isinstance(data.get(key), str) and 0 < len(data[key]) < 32768, "missing real tool evidence " + key)
        need(re.fullmatch(r"[0-9a-f]{64}", data["sdk_settings_sha256"]) is not None, "invalid SDK hash")
        checked = validate(incoming / filename, scheme)
        need(data.get("package") == checked, "native artifact does not match verified evidence")
        evidence[scheme] = data
        packages.append(incoming / filename)
    output.mkdir()
    for package in packages:
        shutil.copyfile(package, output / package.name)
    info = {"schema": 1, "project": "PengVideoWallpapers", "version": VERSION,
            "repository": "Jsxl-png/ji-shi-xing-le", "source_commit": commit,
            "source_url": f"https://github.com/Jsxl-png/ji-shi-xing-le/tree/{commit}/PengVideoWallpapers",
            "run_id": run_id, "run_attempt": attempt, "minimum_ios": "15.0", "experimental": True,
            "device_tests": "not performed by CI; private hook, AOD, sandbox and injection validation required",
            "native": evidence}
    (output / "build-info.json").write_text(json.dumps(info, indent=2, sort_keys=True) + "\n")
    sums = [hashlib.sha256(p.read_bytes()).hexdigest() + "  " + p.name for p in sorted(output.iterdir())]
    (output / "SHA256SUMS").write_text("\n".join(sums) + "\n")
    return info


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("rootless", "roothide", "output"):
        p.add_argument("--" + name, type=Path, required=True)
    for name in ("commit", "run-id", "attempt"):
        p.add_argument("--" + name, required=True)
    a = p.parse_args()
    assemble(a.rootless, a.roothide, a.output, a.commit, a.run_id, a.attempt)
    print("PASS: exactly four dual-native release assets, source/run bound")
