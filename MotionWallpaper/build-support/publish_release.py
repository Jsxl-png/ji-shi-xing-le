#!/usr/bin/env python3
"""Explicitly gated CI publisher: exact commit tag, four verified draft assets, then publish.
Invoking this script has remote side effects. Never run it before final approval.
An existing tag/release is never overwritten; failure leaves at most an unpublished
 draft/tag for manual inspection, not an automatically repaired public release.
"""
import argparse, hashlib, json, pathlib, subprocess, tempfile
from prepare_publication import ASSETS, REPOSITORY, prepare, require

NOTES='''作者：鹏gg。鹏的动态壁纸 0.1.0 / build1，独立插件。

普通 rootless 与官方原生 RootHide 两包由独立干净源码分别编译，全部自有 Mach-O 实际包含 arm64 + 新 ABI arm64e，最低部署 iOS15.0，SDK16.5。RootHide 不是更改架构字段或转换 rootless 的产物。

iOS15.0–17.0 仅为源码兼容目标；不设机型白名单，不等于所有设备/系统组合已实测或都有可用越狱。六场景私有宿主随系统变化，编译/静态验证不证明真机可用。完整 RootHide 与仅 Bootstrap/Serotonin 不能等同。全局和各场景默认关闭、默认静音；音量默认0.5。

需要匹配方案的真实 mobilesubstrate、preferenceloader、com.opa334.libsandy >=1.1.6-4；不附带替代运行库、守护进程或链接TBD。SpringBoard只读profile仅覆盖本插件偏好及素材目录；真实素材路径 /var/mobile/Library/PengMotionWallpaper。

商店和设置使用同一原创图案；512px PNG作为独立资产，DEB内仅设置1x/2x/3x图标。SHA256SUMS精确覆盖两个DEB和PNG。两种原生包均经过完整归档、所有权、ABI、minOS、依赖和资源验收，但这些不是视觉、音频、导入删除、功耗或六场景真机交互测试报告。此为实验预发布版本。
'''

def gh(*args):
    return subprocess.check_output(['gh',*args],text=True)

def api(path):
    return json.loads(gh('api',path))

def publish(directory,tag,commit,repository,manifest):
    require(repository==REPOSITORY,'only the approved repository is permitted')
    root=pathlib.Path(directory).resolve(); expected=prepare(root,tag,commit)
    require(json.loads(pathlib.Path(manifest).read_text())==expected,'publication files changed after strict validation')
    # POST is create-only: an existing tag fails; no force/move/retry or clobber.
    gh('api','--method','POST',f'repos/{repository}/git/refs','-f',f'ref=refs/tags/{tag}','-f',f'sha={commit}')
    def verify_tag():
        obj=api(f'repos/{repository}/git/ref/tags/{tag}')['object']
        require(obj.get('type')=='commit' and obj.get('sha')==commit,'release tag must point exactly at github.sha')
    verify_tag()
    with tempfile.TemporaryDirectory(prefix='motion-release-') as t:
        temporary=pathlib.Path(t); notes=temporary/'notes.md'; notes.write_text(NOTES)
        gh('release','create',tag,*[str(root/n) for n in ASSETS],
           '--repo',repository,'--target',commit,'--verify-tag','--draft','--prerelease',
           '--title',f'鹏的动态壁纸 0.1.0 · 双原生测试构建 {tag.rsplit("-",1)[-1]}',
           '--notes-file',str(notes))
        info=api(f'repos/{repository}/releases/tags/{tag}')
        require(info.get('draft') is True,'assets must remain draft until all checks pass')
        assets=info.get('assets',[])
        require(len(assets)==4 and {x['name'] for x in assets}==set(ASSETS),'draft must contain exactly the four approved assets')
        require(all(x.get('state')=='uploaded' and x['size']==expected['assets'][x['name']]['bytes'] for x in assets),'incomplete draft asset upload')
        downloaded=temporary/'downloaded'; downloaded.mkdir()
        gh('release','download',tag,'--repo',repository,'--dir',str(downloaded))
        require({p.name for p in downloaded.iterdir()}==set(ASSETS),'unexpected downloaded draft assets')
        for name in ASSETS:
            require(hashlib.sha256((downloaded/name).read_bytes()).hexdigest()==expected['assets'][name]['sha256'],'uploaded asset hash mismatch: '+name)
        require(prepare(root,tag,commit)==expected,'local assets changed during upload')
        verify_tag()
        gh('release','edit',tag,'--repo',repository,'--draft=false','--prerelease')
        final=api(f'repos/{repository}/releases/tags/{tag}')
        require(final.get('draft') is False and final.get('prerelease') is True,'release publication status mismatch')
        verify_tag()
        print(json.dumps({'published':True,'tag':tag,'commit':commit,'asset_count':4,'url':final['html_url']}))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    for name in ('directory','tag','commit','repository','manifest'): p.add_argument('--'+name,required=True)
    a=p.parse_args(); publish(a.directory,a.tag,a.commit,a.repository,a.manifest)
if __name__=='__main__': main()
