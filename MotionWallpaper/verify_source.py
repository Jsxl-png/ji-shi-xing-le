#!/usr/bin/env python3
"""Independent MotionWallpaper source/resource contract; no compile/device claim."""
import argparse, functools, hashlib, importlib.util, json, pathlib, plistlib, re, struct, zlib
ROOT=pathlib.Path(__file__).resolve().parent
SCENES=('notification','notificationOptions','notificationClear','lock','home','control')
VERSION='0.1.4'; BUILD='5'; PACKAGE='com.penggg.motionwallpaper'
BUNDLE='PengMotionWallpaperPrefs'; TWEAK='PengMotionWallpaper'
ARCHS={'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}
LOADS={'rootless':'@rpath/libsandy.dylib','roothide':'@loader_path/.jbroot/usr/lib/libsandy.dylib'}
ICONS=(('icon.png',29),('icon@2x.png',58),('icon@3x.png',87))
def require(ok,message):
    if not ok: raise ValueError(message)
def control_fields(text):
    result={}; previous=None; ended=False
    for line in text.splitlines():
        if not line: ended=True; continue
        require(not ended,'multiple control paragraphs')
        if line[:1].isspace():
            require(previous is not None and previous in ('description',),'unexpected multiline control field')
            result[previous]+='\n'+line; continue
        k,sep,v=line.partition(':'); key=k.lower()
        require(sep and re.fullmatch('[A-Za-z0-9][A-Za-z0-9-]*',k) and key not in result,'malformed/duplicate control field')
        result[key]=v.strip(); previous=key
    return result
def check_control(text,scheme='rootless',expected_tag=None,packaged=False):
    require(scheme in ARCHS,'unsupported native scheme'); f=control_fields(text)
    for k,v in {'package':PACKAGE,'version':VERSION,'architecture':ARCHS[scheme],'name':'鹏的动态壁纸','author':'鹏gg','maintainer':'鹏gg','section':'Tweaks'}.items():
        require(f.get(k)==v,'control '+k)
    require(set(x.strip() for x in f.get('depends','').split(','))=={'firmware (>= 15.0)','mobilesubstrate','preferenceloader','com.opa334.libsandy (>= 1.1.6-4)'},'exact runtime dependencies')
    require(set(x.strip() for x in f.get('conflicts','').split(','))=={'com.penggg.lockvideo','com.penggg.videowallpaper'},'overlapping tweak conflicts')
    require(bool(f.get('description')),'package description')
    icon=f.get('icon')
    if packaged:
        require(bool(re.fullmatch(r'https://github\.com/Jsxl-png/ji-shi-xing-le/releases/download/peng-motionwallpaper-build-[1-9][0-9]*/PengMotionWallpaper-icon\.png',icon or '')),'versioned original store icon URL')
        if expected_tag is not None: require(icon.split('/')[-2]==expected_tag,'store icon expected tag')
    else:
        require(icon==('file:///var/jb/Library/PreferenceBundles/'+BUNDLE+'.bundle/icon.png') if scheme=='rootless' else icon is None,'source icon scheme')
    return f
def check_info(info):
    for k,v in {'CFBundleIdentifier':PACKAGE+'.prefs','CFBundleExecutable':BUNDLE,'NSPrincipalClass':'PMPrefsController','CFBundleShortVersionString':VERSION,'CFBundleVersion':BUILD,'MinimumOSVersion':'15.0','CFBundleIconFile':'icon.png'}.items():
        require(info.get(k)==v,'Info '+k)
    require(info.get('CFBundlePackageType')=='BNDL','Info bundle type')
def check_shared_version(text):
    for name,value in (('PM_VERSION',VERSION),('PM_BUILD',BUILD)):
        values=re.findall(r'^\s*#define\s+'+name+r'\s+@"([^"\n]+)"\s*$',text,re.M)
        require(values==[value],'shared '+name+' must match release metadata')
def check_entry(obj):
    require(set(obj)=={'entry'},'PreferenceLoader root'); e=obj['entry']
    require(e=={'bundle':BUNDLE,'cell':'PSLinkCell','detail':'PMPrefsController','isController':True,'label':'鹏的动态壁纸','icon':'icon.png'},'exact PreferenceLoader relative icon/entry')
def check_filter(obj):
    require(obj=={'Filter':{'Bundles':['com.apple.springboard']}},'inject SpringBoard only')
def check_profile(obj,scheme):
    prefix='/rootfs' if scheme=='roothide' else ''
    require(obj=={'AllowedProcesses':['SpringBoard'],'Extensions':[{'type':'file','extension_class':'com.apple.app-sandbox.read','path':prefix+x} for x in ('/var/mobile/Library/Preferences/'+PACKAGE+'.plist','/var/mobile/Library/PengMotionWallpaper')]},'least-privilege read-only libSandy profile')
def png(data,size):
    require(data.startswith(b'\x89PNG\r\n\x1a\n'),'PNG signature'); pos=8; chunks=[]; ended=False; compressed=b''
    while pos<len(data):
        require(pos+12<=len(data),'truncated PNG'); n=struct.unpack_from('>I',data,pos)[0]; kind=data[pos+4:pos+8]; raw=data[pos+8:pos+8+n]
        require(pos+12+n<=len(data),'PNG chunk bounds'); crc=struct.unpack_from('>I',data,pos+8+n)[0]
        require(zlib.crc32(kind+raw)&0xffffffff==crc,'PNG CRC'); chunks.append(kind)
        if kind==b'IHDR': require(n==13 and struct.unpack('>IIBBBBB',raw)==(size,size,8,6,0,0,0),'PNG dimensions/RGBA format')
        elif kind==b'IDAT': compressed+=raw
        elif kind==b'IEND': require(n==0 and pos+12==len(data),'PNG end'); ended=True
        require(kind in (b'IHDR',b'IDAT',b'IEND'),'unexpected PNG metadata'); pos+=12+n
    require(ended and chunks[0]==b'IHDR' and chunks.count(b'IHDR')==1 and chunks.count(b'IEND')==1,'PNG structure')
    pixels=zlib.decompress(compressed); require(len(pixels)==size*(1+size*4),'PNG decoded row length')
    require(all(pixels[y*(1+size*4)]<=4 for y in range(size)),'PNG filter')
@functools.lru_cache(maxsize=8)
def icon_generator(root=ROOT):
    p=pathlib.Path(root)/'prefs/generate_icon.py'; require(not p.is_symlink(),'source icon generator symlink')
    spec=importlib.util.spec_from_file_location('motion_trusted_icon',p); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    m.icon_png=functools.lru_cache(maxsize=4)(m.icon_png)
    return m
def check_icons(files,root=ROOT):
    generator=icon_generator(root); out={}
    for name,size in ICONS:
        data=files[name]; png(data,size); require(data==generator.icon_png(size),'original settings icon bytes '+name); out[name]=hashlib.sha256(data).hexdigest()
    return out
def check(root=ROOT,scheme='rootless'):
    p=pathlib.Path(root).resolve(); require(scheme in ARCHS,'unsupported native scheme')
    for f in p.rglob('*'):
        require(not f.is_symlink(),'no source symlinks: '+str(f))
    check_control((p/'control').read_text(),scheme)
    check_info(plistlib.loads((p/'prefs/Info.plist').read_bytes()))
    check_filter(plistlib.loads((p/(TWEAK+'.plist')).read_bytes()))
    check_entry(plistlib.loads((p/('build-support/resources/Library/PreferenceLoader/Preferences/'+BUNDLE+'.plist')).read_bytes()))
    check_profile(plistlib.loads((p/'build-support/resources/Library/libSandy/PengMotionWallpaper_ReadOnly.plist').read_bytes()),scheme)
    make=(p/'Makefile').read_text(); prefs_make=(p/'prefs/Makefile').read_text()
    for text in (make,prefs_make):
        require('arm64 arm64e' in text and 'iphone:clang:16.5:15.0' in text,'both architectures, SDK16.5 min15')
    require('PengMotionWallpaper_LIBRARIES = sandy' in make,'native sandy linkage')
    require('filter rootless roothide' in make and 'export THEOS_PACKAGE_SCHEME' in make,'native scheme guard')
    runtime=(p/'Tweak.xm').read_text(); shared=(p/'PMShared.h').read_text(); prefs=(p/'prefs/PMPrefsController.m').read_text()
    check_shared_version(shared)
    require('libSandy_applyProfile' in runtime and 'PengMotionWallpaper_ReadOnly' in runtime,'runtime must consume libSandy profile')
    require('PMPrefsController' in prefs,'new root controller')
    for literal in ('com.penggg.motionwallpaper','/var/mobile/Library/PengMotionWallpaper','com.penggg.motionwallpaper/preferences.changed'):
        require(literal in shared+runtime+prefs,'shared contract '+literal)
    for scene in SCENES: require('@"'+scene+'"' in shared+runtime and '@"'+scene+'"' in shared+prefs,'six-scene contract '+scene)
    require('com.apple.Preferences' not in (p/(TWEAK+'.plist')).read_text(),'no settings runtime hook')
    icons=check_icons({n:(p/'prefs/Resources'/n).read_bytes() for n,_ in ICONS},p)
    return {'passed':True,'scheme':scheme,'version':VERSION,'build':BUILD,'scenes':SCENES,'icons':icons,'compiled':False,'device_tested':False}
def main():
    a=argparse.ArgumentParser(description=__doc__); a.add_argument('--source',default=str(ROOT)); a.add_argument('--scheme',choices=tuple(ARCHS),default='rootless'); v=a.parse_args()
    try: print(json.dumps(check(v.source,v.scheme),ensure_ascii=False,indent=2))
    except Exception as e: a.exit(1,'SOURCE CHECK FAILED: '+str(e)+'\n')
if __name__=='__main__': main()
