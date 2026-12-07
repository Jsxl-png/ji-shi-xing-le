#!/usr/bin/env python3
"""Future-only, create-only publisher; use returned release/asset IDs, never tag lookup.
Remote side effects require approval. Fail closed without retries, clobber, or cleanup.
A failed response after the publish PATCH can mean publication succeeded: inspect the
release ID manually; never rerun automatically. One authorized remote writer is assumed.
"""
import argparse, hashlib, json, pathlib, subprocess
from prepare_publication import ASSETS, REPOSITORY, prepare, require

NOTES='作者：鹏gg。鹏的桌面跳舞 0.1.0 / build1，独立插件。默认关闭；开启后在设置点击开始，停止始终可用。使用可见桌面 app 图标的视觉快照排列为摆臂摆腿的人形，不移动原图标、不保存桌面布局，不是单纯抖动模式；未实现音乐响应。锁屏/后台/翻页/编辑/停用时应停止，必须真机确认。普通 rootless 与真实原生 RootHide 分别干净编译，各含 arm64 和新 ABI arm64e，最低 iOS15.0，兼容目标15–17、不设机型白名单；不代表所有设备已实测，也不保证所有系统均有可用越狱。无 libSandy 依赖。完整 RootHide 与仅 Bootstrap/Serotonin 不等同。原创几何图标；仅公开源码及两份 DEB、商店 PNG、SHA256SUMS，未含私人视频或画面。此为未经真机确认的预发布候选。'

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

def publish(directory,tag,commit,repository,manifest,authorized_source_sha):
    require(repository==REPOSITORY,'only the approved repository is permitted')
    root=pathlib.Path(directory).resolve(); expected=prepare(root,tag,commit,authorized_source_sha)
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
                '-f','name=鹏的桌面跳舞 0.1.0 / build1 · 双原生候选版',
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
    require(prepare(root,tag,commit,authorized_source_sha)==expected,'local assets changed during upload')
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
    for name in ('directory','tag','commit','repository','manifest','authorized-source-sha'): p.add_argument('--'+name,required=True)
    a=p.parse_args(); publish(a.directory,a.tag,a.commit,a.repository,a.manifest,a.authorized_source_sha)
if __name__=='__main__': main()
