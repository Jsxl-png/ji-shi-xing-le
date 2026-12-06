#!/usr/bin/env python3
"""Future-only, create-only publisher; use returned release/asset IDs, never tag lookup.
Remote side effects require approval. Fail closed without retries, clobber, or cleanup.
A failed response after the publish PATCH can mean publication succeeded: inspect the
release ID manually; never rerun automatically. One authorized remote writer is assumed.
"""
import argparse, hashlib, json, pathlib, subprocess
from prepare_publication import ASSETS, REPOSITORY, prepare, require

NOTES='''作者：鹏gg。鹏的动态壁纸 0.1.2 / build3，独立插件；SpringBoard 背景运行时与素材库真实缩略图的新修复候选版，尚未经真机确认。

用户在 0.1.1 / build2 真机上确认：总开关与场景开关离开设置后仍保持开启，素材库预览可播放，但 SpringBoard 六类背景全部不生效。该证据不支持继续将本次故障描述为“开关未持久化”或“导入失败”，也不能据此确认唯一根因。本候选针对 SpringBoard 宿主挂载/可见性与播放路径排查修复，并为素材库列表提供视频真实缩略图；这些新修复仍未真机验证，不声称六场景已修好。

保留同一偏好域、全部原有键与已有选择，不迁移其他插件、不清空配置、不自动打开全局/场景开关或声音。继承 0.1.1 的偏好持久化与导入刷新修复，以及干净构建图标回归修复：DEB 中只生成 29/58/87px，512px 商店图标使用源目录外路径。静态检查和合成归档不能代替相册/文件导入、导航返回、设置重启、SpringBoard 重载、真实缩略图和六场景显隐/交互的真机验收。

0.1.0 / build1 的公开 tag peng-motionwallpaper-build-1、commit 9986a3449d09c0ac2a777a786c2886a2ca6ab806，与 0.1.1 / build2 的公开 tag peng-motionwallpaper-build-2、commit 19b4193d2191346fc389a87b447323c178e629fa 及两代既有资产永久不变，不移动、不覆盖、不补写。本候选只使用新 tag peng-motionwallpaper-build-3；此处说明是未来发布模板，不表示该 tag/release/资产已创建。

普通 rootless 与官方原生 RootHide 必须由独立干净源码分别编译，全部自有 Mach-O 必须实际包含 arm64 + 新 ABI arm64e，最低部署 iOS15.0，SDK16.5。RootHide 不是更改架构字段或转换 rootless 的产物。

iOS15.0–17.0 仅为源码兼容目标；不设机型白名单，不等于所有设备/系统组合已实测或都有可用越狱。六场景私有宿主随系统变化，编译/静态验证不证明真机可用。完整 RootHide 与仅 Bootstrap/Serotonin 不能等同。全局和各场景默认关闭、默认静音；音量默认0.5。

需要匹配方案的真实 mobilesubstrate、preferenceloader、com.opa334.libsandy >=1.1.6-4；不附带替代运行库、守护进程或链接TBD。SpringBoard只读profile仅覆盖本插件偏好及素材目录；真实素材路径 /var/mobile/Library/PengMotionWallpaper。

商店和设置使用同一原创图案；512px PNG作为独立资产，DEB内仅设置1x/2x/3x图标。SHA256SUMS精确覆盖两个DEB和PNG。两种原生包必须经过完整归档、所有权、ABI、minOS、依赖和资源验收，但这些不是视觉、音频、导入删除、功耗或六场景真机交互测试报告。此为未经设备确认的修复候选预发布版本。
'''

def gh(*args,text=True):
    return subprocess.check_output(['gh',*args],text=text)

def api(path,*args):
    return json.loads(gh('api',path,*args))

def asset_ids(assets,names,expected):
    require(isinstance(assets,list) and len(assets)==len(names) and
            {x['name'] for x in assets}==set(names),'unexpected release assets')
    require(all(type(x.get('id')) is int and x['id']>0 and x.get('state')=='uploaded' and
                x.get('size')==expected['assets'][x['name']]['bytes'] for x in assets),
            'invalid/incomplete release asset')
    require(len({x['id'] for x in assets})==len(assets),'duplicate asset ID')
    return {x['name']:x['id'] for x in assets}

def publish(directory,tag,commit,repository,manifest):
    require(repository==REPOSITORY,'only the approved repository is permitted')
    root=pathlib.Path(directory).resolve(); expected=prepare(root,tag,commit)
    require(json.loads(pathlib.Path(manifest).read_text())==expected,'publication files changed after strict validation')
    # Existing tags fail before release creation. No resume, force, move, or repair.
    gh('api','--method','POST',f'repos/{repository}/git/refs','-f',f'ref=refs/tags/{tag}','-f',f'sha={commit}')
    def verify_tag():
        obj=api(f'repos/{repository}/git/ref/tags/{tag}')['object']
        require(obj.get('type')=='commit' and obj.get('sha')==commit,'release tag must point exactly at github.sha')
    verify_tag()
    created=api(f'repos/{repository}/releases','--method','POST',
                '-f',f'tag_name={tag}','-f',f'target_commitish={commit}',
                '-F','draft=true','-F','prerelease=true','-f','make_latest=false',
                '-f',f'name=鹏的动态壁纸 0.1.2 / build3 · 双原生修复候选版',
                '-f',f'body={NOTES}')
    rid=created.get('id')
    require(type(rid) is int and rid>0,'create response must return a release ID')
    release_path=f'repos/{repository}/releases/{rid}'
    def check(info,draft,names):
        require(info.get('id')==rid and info.get('tag_name')==tag and
                info.get('target_commitish')==commit,'release identity changed')
        require(info.get('draft') is draft and info.get('prerelease') is True,
                'unexpected release publication status')
        return asset_ids(info.get('assets',[]),names,expected)
    check(created,True,())
    # Never forward authentication to an arbitrary upload URL from a response.
    upload=f'https://uploads.github.com/repos/{repository}/releases/{rid}/assets'
    require(created.get('upload_url')==upload+'{?name,label}','unexpected upload URL')
    known={}
    for name in ASSETS:
        require(check(api(release_path),True,known)==known,'draft asset IDs changed')
        verify_tag()
        # Create-only upload: a conflicting name fails; never delete/overwrite it.
        uploaded=api(upload+'?name='+name,'--method','POST',
                     '--input',str(root/name),'-H','Content-Type: application/octet-stream')
        known.update(asset_ids([uploaded],(name,),expected))
    require(check(api(release_path),True,ASSETS)==known,'draft asset IDs changed')
    for name in ASSETS:
        data=gh('api',f'repos/{repository}/releases/assets/{known[name]}',
                '-H','Accept: application/octet-stream',text=False)
        require(len(data)==expected['assets'][name]['bytes'] and
                hashlib.sha256(data).hexdigest()==expected['assets'][name]['sha256'],
                'uploaded asset hash/size mismatch: '+name)
    require(prepare(root,tag,commit)==expected,'local assets changed during upload')
    # Re-read the SAME draft ID after downloads, immediately before publishing.
    require(check(api(release_path),True,ASSETS)==known,'draft asset IDs changed')
    verify_tag()
    published=api(release_path,'--method','PATCH','-F','draft=false','-F','prerelease=true')
    require(check(published,False,ASSETS)==known,'published asset IDs changed')
    final=api(release_path)
    require(check(final,False,ASSETS)==known,'published asset IDs changed')
    verify_tag()
    print(json.dumps({'published':True,'release_id':rid,'tag':tag,'commit':commit,
                      'asset_count':4,'url':final['html_url']}))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    for name in ('directory','tag','commit','repository','manifest'): p.add_argument('--'+name,required=True)
    a=p.parse_args(); publish(a.directory,a.tag,a.commit,a.repository,a.manifest)
if __name__=='__main__': main()
