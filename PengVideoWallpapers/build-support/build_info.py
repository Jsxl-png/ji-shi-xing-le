#!/usr/bin/env python3
"""Record actual tools AFTER a successful native compile and strict package check."""
import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
from pathlib import Path
from verify_deb import validate, need

PINS = {"rootless": ("https://github.com/theos/theos.git", "8167f59de02fd32cf45b16bfcb1330dfa5c9974c"),
        "roothide": ("https://github.com/roothide/theos.git", "958fea4f779943505b15b93c88bb4db8d97b346d")}
SDK_PIN = "0222fd5413cf4b9af096f37b4621afa2688572f7"


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT).strip()


def record(deb, scheme, commit):
    need(re.fullmatch(r"[0-9a-f]{40}", commit) is not None, "invalid source commit")
    root = Path(__file__).resolve().parents[1]
    need(run("git", "-C", str(root), "rev-parse", "HEAD") == commit, "source commit mismatch")
    theos = os.environ["THEOS"]
    url, pin = PINS[scheme]
    need(run("git", "-C", theos, "rev-parse", "HEAD") == pin, "Theos pin mismatch")
    need(run("git", "-C", theos, "remote", "get-url", "origin") == url, "unofficial Theos remote")
    modules = run("git", "-C", theos, "submodule", "status", "--recursive")
    need(modules and all(not s.startswith(("-", "+", "U")) for s in modules.splitlines()), "uninitialized/changed Theos submodule")
    settings = Path(theos) / "sdks/iPhoneOS16.5.sdk/SDKSettings.plist"
    meta = plistlib.loads(settings.read_bytes())
    sdk_src = Path(os.environ["RUNNER_TEMP"]) / "theos-sdks"
    need(run("git", "-C", str(sdk_src), "rev-parse", "HEAD") == SDK_PIN, "SDK pin mismatch")
    return {"schema": 1, "source_commit": commit, "repository": "Jsxl-png/ji-shi-xing-le", "scheme": scheme,
            "run_id": os.environ["GITHUB_RUN_ID"], "run_attempt": os.environ["GITHUB_RUN_ATTEMPT"],
            "theos_repository": url, "theos_commit": pin, "sdk_commit": SDK_PIN,
            "sdk_settings_sha256": hashlib.sha256(settings.read_bytes()).hexdigest(),
            "sdk_version": str(meta.get("Version", "unknown")), "submodules": modules,
            "compiler": run("xcrun", "clang", "--version"), "xcode": run("xcodebuild", "-version"),
            "host": run("sw_vers"), "ldid": run("shasum", "-a", "256", run("which", "ldid")),
            "gmake": run("gmake", "--version"), "dpkg": run("dpkg-deb", "--version"),
            "package": validate(deb, scheme, root)}


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--deb", type=Path, required=True)
    p.add_argument("--scheme", choices=PINS, required=True)
    p.add_argument("--commit", required=True)
    p.add_argument("--output", type=Path, required=True)
    a = p.parse_args()
    a.output.write_text(json.dumps(record(a.deb, a.scheme, a.commit), indent=2, sort_keys=True) + "\n")
