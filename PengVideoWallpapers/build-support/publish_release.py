#!/usr/bin/env python3
"""Explicit CI-only publisher: never overwrite tags/assets; verify draft bytes first."""
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import urllib.error
import urllib.request
from pathlib import Path
from verify_deb import need, validate, ARCH, PACKAGE, VERSION

REPO = "Jsxl-png/ji-shi-xing-le"


def gh(*args):
    return subprocess.check_output(["gh", *args], text=True)


def release_files(directory, commit):
    directory = Path(directory)
    expected = {f"{PACKAGE}_{VERSION}_{arch}.deb" for arch in ARCH.values()} | {"build-info.json", "SHA256SUMS"}
    need({p.name for p in directory.iterdir()} == expected and all(p.is_file() and not p.is_symlink() for p in directory.iterdir()), "release must contain exactly four regular assets")
    info = json.loads((directory / "build-info.json").read_text())
    need(info.get("source_commit") == commit and info.get("repository") == REPO and set(info.get("native", {})) == set(ARCH), "incorrect source or dual-native build info")
    for scheme, arch in ARCH.items():
        result = validate(directory / f"{PACKAGE}_{VERSION}_{arch}.deb", scheme)
        need(info["native"][scheme]["package"] == result, "release DEB changed after assembly")
    sums = "".join(hashlib.sha256((directory / name).read_bytes()).hexdigest() + "  " + name + "\n" for name in sorted(expected - {"SHA256SUMS"}))
    need((directory / "SHA256SUMS").read_text() == sums, "incorrect checksums or asset set")
    return expected


def publish(directory, commit, tag):
    need(os.environ.get("GITHUB_REPOSITORY") == REPO and os.environ.get("GITHUB_REF") == "refs/heads/main", "publication restricted to approved repository main")
    event = os.environ.get("GITHUB_EVENT_NAME")
    need(event in ("push", "workflow_dispatch") and os.environ.get("GH_TOKEN"), "approved authenticated CI event required")
    need(os.environ.get("PVW_PUBLISH_APPROVED") == "true", "successful final-source workflow authorization required")
    need(re.fullmatch(r"[0-9a-f]{40}", commit) is not None and commit == os.environ.get("GITHUB_SHA"), "publication commit mismatch")
    need(re.fullmatch(r"peng-videowallpapers-build-[1-9][0-9]*-[1-9][0-9]*", tag) is not None, "incorrect project tag prefix")
    assets = release_files(directory, commit)
    meta = json.loads(gh("api", "repos/" + REPO))
    need(meta.get("private") is False, "destination must be public")
    # Distinguish genuinely absent tag from authentication/network/rate-limit errors.
    try:
        with urllib.request.urlopen("https://api.github.com/repos/" + REPO + "/git/ref/tags/" + tag, timeout=30) as r:
            r.read()
        raise ValueError("existing tag is immutable; refusing release")
    except urllib.error.HTTPError as error:
        need(error.code == 404, "cannot establish tag absence")
    created = json.loads(gh("api", "--method", "POST", "repos/" + REPO + "/git/refs", "-f", "ref=refs/tags/" + tag, "-f", "sha=" + commit))
    need(created.get("object", {}).get("sha") == commit and created.get("ref") == "refs/tags/" + tag, "tag creation did not bind exact source")
    with tempfile.TemporaryDirectory(prefix="pvw-release-") as tmp:
        notes = Path(tmp) / "notes.md"
        notes.write_text("鹏的视频壁纸 0.1.0 · 双原生实验构建。默认关闭，无附带视频。\n\n"
                         "普通 rootless 与原生 RootHide 分别真实编译，逐切片验证 arm64/ABI-v2 arm64e、iOS min15、路径与签名；不是转换包。\n\n"
                         "初始真机目标：iPhone14 Pro / iOS16.3 / Dopamine 或 RootHide。CI 不执行真机测试；私有 hook、注入、偏好/素材访问、音频、熄屏/AOD仍需分别验证，不保证所有系统机型。\n\n"
                         "GPL-3.0-only，致谢 kissalexandra/NSSpiral Eneko。完整对应源代码与构建脚本：\nhttps://github.com/" + REPO + "/tree/" + commit + "/PengVideoWallpapers\n\n"
                         "严格四资产：两个DEB、build-info.json、SHA256SUMS；匹配真实越狱方案，勿混装。\n")
        gh("release", "create", tag, *[str(Path(directory) / x) for x in sorted(assets)], "--repo", REPO,
           "--verify-tag", "--target", commit, "--draft", "--prerelease", "--title", "鹏的视频壁纸 0.1.0 · " + tag, "--notes-file", str(notes))
        release = json.loads(gh("api", "repos/" + REPO + "/releases/tags/" + tag))
        need(release.get("draft") is True and release.get("prerelease") is True and release.get("tag_name") == tag and release.get("target_commitish") == commit, "draft state/source mismatch")
        remote = release.get("assets", [])
        need(len(remote) == 4 and {x["name"] for x in remote} == assets and all(x.get("state") == "uploaded" for x in remote), "incomplete draft asset set")
        download = Path(tmp) / "download"
        gh("release", "download", tag, "--repo", REPO, "--dir", str(download))
        release_files(download, commit)
        for name in assets:
            need((download / name).read_bytes() == (Path(directory) / name).read_bytes(), "uploaded bytes differ: " + name)
        current = json.loads(gh("api", "repos/" + REPO + "/git/ref/tags/" + tag))
        need(current.get("object", {}).get("sha") == commit, "tag moved during draft validation")
        gh("release", "edit", tag, "--repo", REPO, "--draft=false")
        final = json.loads(gh("api", "repos/" + REPO + "/releases/tags/" + tag))
        need(final.get("draft") is False and final.get("prerelease") is True, "publication state could not be confirmed")
        print(final["html_url"])


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--directory", type=Path, required=True)
    p.add_argument("--commit", required=True)
    p.add_argument("--tag", required=True)
    a = p.parse_args()
    publish(a.directory, a.commit, a.tag)
