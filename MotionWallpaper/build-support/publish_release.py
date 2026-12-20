#!/usr/bin/env python3
"""Future-only, create-only publisher; use returned release/asset IDs, never tag lookup.
Remote side effects require approval. Fail closed without retries, clobber, or cleanup.
A failed response after the publish PATCH can mean publication succeeded: inspect the
release ID manually; never rerun automatically. One authorized remote writer is assumed.
"""
import argparse, hashlib, json, pathlib, subprocess
from prepare_publication import ASSETS, REPOSITORY, prepare, require

NOTES='''作者：鹏gg。鹏的动态壁纸 0.1.5 / build6 · 桌面联合采样诊断实验版。不是背景修好版，不保证其余五个背景已显示。

用户明确选择诊断实验双包。本版以固定build5源码为基础，仅补充Home前台/生命周期同次reconcile联合上下文；不合入lower-sibling局部功能候选，不放宽前台、lifecycle、lock、CC、owner、window/scene、挂载或媒体门禁，已生效的清除背景路径保持原样。

build5桌面专项多次gate13/life否/mount0，确认第一阻断，但实际桌面时front分类未逐事件保留。本版记录来源、nil/explicitSpringBoard/other/unknown枚举、getter可用、typed/current/view身份布尔、scene/screen/lock/CC与gate/mount；nil=>Home仍是旧逻辑假设，本版不把它升级为活动授权。主线程串行采样不是系统原子状态。mount1、layerReady也不是像素或无遮挡证明。

协议v3有206固定token/197extra、原通用ring64与独立Home联合ring64；读写全部必需状态、response先无效、1024nonce不淘汰且失败消耗、前后nonce检查保持。请求只导出内存与单调时间，不触发getter/sampler/reconcile/adopt/发现/挂载/文件读取/媒体或播放，不写偏好，不新增常驻轮询。不包含bundleID、对象地址、路径、文件名、私媒体、通知内容或截图。非法meta、保留位、配对tag拒绝解析。

保留相同偏好域、所有开关/声音/素材/选择，升级不清数据、不要求重新导入、不自动启用。仅Home开启，回桌面5秒后立即复制完整诊断供分析；设置页末快照不能代表桌面时front结果。采样版不是功能修复验收。

普通Rootless与原生RootHide由独立干净源码分别编译，均需真实arm64+新ABIarm64e、min15/SDK16.5和严格双包验收；不能转换Rootless伪造RootHide。iOS15.0–17.0仅源码目标，不是全机实测。14Pro/iOS16.3/Dopamine选普通rootless；依赖匹配方案真实mobilesubstrate/preferenceloader/libSandy>=1.1.6-4，不随包附带运行库。完整RootHide不等同仅Bootstrap/Serotonin。

旧build1..5 tag/Release/资产永久不动，仅新tag peng-motionwallpaper-build-6。四资产仅两个0.1.5原生DEB、原创512px PNG与精确SHA256SUMS。create-only、releaseID/assetID核对、双包及远端字节验收保持，无自动覆盖/重试/清理。编译与静态通过不等于设备显示、音频、性能或六场景修复成功。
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
                '-f',f'name=鹏的动态壁纸 0.1.5 / build6 · 桌面联合采样诊断实验版',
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
