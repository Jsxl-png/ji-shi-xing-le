#!/usr/bin/env python3
"""Non-executing native DEB validator. NOT a device display/safety guarantee."""
from pathlib import Path,PurePosixPath
import argparse,hashlib,io,json,plistlib,re,struct,tarfile
from prepare_variant import require,fields,VERSION,ARCH
ROOT=Path(__file__).resolve().parents[1]
def u32(b,p):return struct.unpack_from('<I',b,p)[0]
def cstr(b,p,end):
 require(0<=p<end<=len(b),'string bounds');q=b.find(b'\0',p,end);require(q>=0,'string terminator');return b[p:q].decode()
def code_signature(b,off,size):
 require(off>=32 and size>=12 and off+size<=len(b),'signature bounds')
 blob=b[off:off+size];magic,length,count=struct.unpack_from('>III',blob)
 require(magic==0xfade0cc0 and 0<count<=32 and 12+count*8<=length<=size,'signature superblob')
 found=False;primary=False;slots=set();regions=[];index_end=12+count*8
 for i in range(count):
  slot,start=struct.unpack_from('>II',blob,12+i*8)
  require(slot not in slots and index_end<=start and start+8<=length,'signature slot bounds/duplicate');slots.add(slot)
  magic,amount=struct.unpack_from('>II',blob,start);require(8<=amount<=length-start,'signature subblob bounds')
  require(not any(start<q+z and q<start+amount for q,z in regions),'signature subblob overlap');regions.append((start,amount))
  is_cd=slot==0 or 0x1000<=slot<=0x1005
  if not is_cd:
   require(magic!=0xfade0c02,'CodeDirectory in invalid signature slot')
   require((slot,magic) in {(2,0xfade0c01),(5,0xfade7171),(7,0xfade7172),(0x10000,0xfade0b01)},'unknown signature subblob')
   continue
  require(magic==0xfade0c02 and amount>=44,'CodeDirectory header');cd=blob[start:start+amount]
  version,flags,hashoff,identoff,special,nslots,limit=struct.unpack_from('>7I',cd,8);hsize,htype,platform,page=struct.unpack_from('>4B',cd,36)
  header=44
  for v,n in ((0x20100,48),(0x20200,52),(0x20300,64),(0x20400,88),(0x20500,96),(0x20600,108)):
   if version>=v:header=n
  require(0x20001<=version<=0x20600 and amount>=header,'CodeDirectory version/header')
  require((htype,hsize) in ((1,20),(2,32)) and page in (12,14),'SHA256 CodeDirectory required')
  require(0<limit==off and nslots==(limit+(1<<page)-1)//(1<<page),'signature code limit/slots')
  special_start=hashoff-special*hsize
  require(hashoff>=special*hsize and special_start>=header and hashoff+nslots*hsize<=amount,'signature hash bounds')
  require(header<=identoff<special_start and b'\0' in cd[identoff:special_start],'signature identifier')
  digest=hashlib.sha256 if htype==2 else hashlib.sha1
  for n in range(nslots):require(digest(b[n*(1<<page):min(limit,(n+1)*(1<<page))]).digest()==cd[hashoff+n*hsize:hashoff+(n+1)*hsize],'code page digest')
  if slot==0:primary=True
  if htype==2:found=True
 require(primary and found,'no primary/SHA256 CodeDirectory')
 return True

def macho(data,scheme,marker):
 require(len(data)>48 and data[:4] in (b'\xca\xfe\xba\xbe',b'\xca\xfe\xba\xbf'),'universal Mach-O required')
 wide=data[3]==0xbf;stride=32 if wide else 20;count=struct.unpack_from('>I',data,4)[0];require(count==2,'exactly two slices')
 ranges=[];rows=[]
 for i in range(2):
  cpu,sub,off,size=struct.unpack_from('>IIQQ' if wide else '>IIII',data,8+i*stride)
  require(off>=8+count*stride and size>=32 and off+size<=len(data),'slice bounds')
  require(not any(off<q+z and q<off+size for q,z in ranges),'overlap');ranges.append((off,size))
  b=data[off:off+size];require(b[:4]==b'\xcf\xfa\xed\xfe','little endian Mach-O')
  require((cpu,sub)==struct.unpack_from('<II',b,4),'slice identity');require(cpu==0x100000c and sub in (0,0x80000002),'new arm64e ABI required')
  kind,ncmds,amount=struct.unpack_from('<III',b,12);require(kind==6 and 32+amount<=size,'MH_DYLIB and command bounds')
  p=32;deps=[];rpaths=[];minimum=[];signature=[];classes=b'';ids=[]
  for _ in range(ncmds):
   require(p+8<=32+amount,'command header');cmd,length=struct.unpack_from('<II',b,p);require(length>=8 and length%4==0 and p+length<=32+amount,'command size')
   if cmd in (0xc,0x80000018,0x8000001f,0x20,0x80000023,0xd):
    require(length>=24,'dylib command');n=u32(b,p+8);require(24<=n<length,'dylib name offset');name=cstr(b,p+n,p+length)
    (ids if cmd==0xd else deps).append(name)
   elif cmd==0x8000001c:
    require(length>=12,'rpath command');n=u32(b,p+8);require(12<=n<length,'rpath offset');rpaths.append(cstr(b,p+n,p+length))
   elif cmd==0x32:
    require(length>=24 and u32(b,p+8)==2,'iOS platform');minimum.append(u32(b,p+12))
   elif cmd==0x25:minimum.append(u32(b,p+8))
   elif cmd==0x1d:require(length==16,'signature command');signature.append((u32(b,p+8),u32(b,p+12)))
   elif cmd==0x19:
    require(length>=72,'segment header');n=u32(b,p+64);require(72+80*n<=length,'sections size')
    for j in range(n):
     sec=p+72+80*j;name=b[sec:sec+16].split(b'\0',1)[0];nbytes=struct.unpack_from('<Q',b,sec+40)[0];start=u32(b,sec+48)
     if name==b'__objc_classname':require(start+nbytes<=size,'class section bounds');classes+=b[start:start+nbytes]
   p+=length
  require(p==32+amount and minimum and all(v==0xf0000 for v in minimum),'iOS15.0 deployment')
  require(marker.encode() in classes.split(b'\0'),'class metadata missing')
  require(len(signature)==1 and code_signature(b,*signature[0]),'valid code signature')
  require(len(ids)==1,'one dylib install name')
  require(all(not x.startswith('/Library/') and '..' not in PurePosixPath(x).parts and '\\' not in x for x in deps+rpaths),'unsafe load path')
  rh='@loader_path/.jbroot/usr/lib/libroothide.dylib'
  if marker=='LSBGRootListController':
   expected_id=(('/var/jb' if scheme=='rootless' else '')+'/Library/PreferenceBundles/LockScreenBGPrefs.bundle/LockScreenBGPrefs')
   require(ids[0]==expected_id,'native Preferences dylib install name')
  else:
   expected_id='@rpath/LockScreenBG.dylib' if scheme=='rootless' else '@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/LockScreenBG.dylib'
   require(ids[0]==expected_id,'native tweak dylib install name')
  require(all('..' not in PurePosixPath(x).parts and '\\' not in x for x in ids),'unsafe install name')
  if scheme=='roothide':
   require(not any('/var/jb' in x for x in deps+rpaths+ids),'cross-scheme rootless path')
   require(rh in deps and all(x==rh for x in deps if x.endswith('/libroothide.dylib')),'native RootHide runtime linkage')
   require(not any(x.endswith('/libroot.dylib') for x in deps),'ordinary libroot in RootHide')
  else:
   allowed={'@loader_path/.jbroot/Library/Frameworks','@loader_path/.jbroot/usr/lib'}
   require(not any(x.endswith('/libroothide.dylib') or '.jbroot' in x for x in deps+ids),'RootHide dep in rootless')
   require(not any('.jbroot' in x and x not in allowed for x in rpaths),'unapproved compatibility rpath')
  system_libs={'/usr/lib/'+n for n in ('libSystem.B.dylib','libobjc.A.dylib','libc++.1.dylib','libc++abi.dylib','libdispatch.dylib')}
  frameworks={'/System/Library/Frameworks/'+n+'.framework/'+n for n in ('UIKit','Foundation','CoreFoundation','AVFoundation','CoreMedia','CoreVideo','CoreImage','ImageIO','QuartzCore','PhotosUI','Photos','CoreGraphics','UniformTypeIdentifiers','MobileCoreServices','AudioToolbox')}
  frameworks.add('/System/Library/PrivateFrameworks/Preferences.framework/Preferences')
  extra=({rh,'@loader_path/.jbroot/usr/lib/libsubstrate.dylib'} if scheme=='roothide' else {'@rpath/CydiaSubstrate.framework/CydiaSubstrate','@rpath/libroot.dylib'})
  require(all(x in system_libs|frameworks|extra for x in deps),'unsafe load path: unapproved dependency')
  allowed_rpaths=({'@loader_path/.jbroot/Library/Frameworks','@loader_path/.jbroot/usr/lib'} if scheme=='roothide' else {'/var/jb/Library/Frameworks','/var/jb/usr/lib','@loader_path/.jbroot/Library/Frameworks','@loader_path/.jbroot/usr/lib'})
  require(all(x in allowed_rpaths for x in rpaths),'unsafe load path: unapproved rpath')
  rows.append({'cpu_subtype_raw':sub,'dependencies':deps,'rpaths':rpaths,'code_signature_sha256_pages_valid':True})
 require({r['cpu_subtype_raw'] for r in rows}=={0,0x80000002},'dual architecture identity')
 return rows

def ar(data):
 require(len(data)<40_000_000 and data.startswith(b'!<arch>\n'),'DEB size/signature');p=8;out={}
 while p<len(data):
  require(p+60<=len(data),'ar header');h=data[p:p+60];require(h[58:]==b'`\n' and re.fullmatch(rb'[0-9 ]+',h[48:58]),'ar fields')
  name=h[:16].decode().strip().removesuffix('/');n=int(h[48:58]);p+=60
  require(name not in out and n>=0 and p+n<=len(data),'ar bounds/duplicate');out[name]=data[p:p+n];p+=n
  if n%2:require(data[p:p+1]==b'\n','ar padding');p+=1
 require(out.pop('debian-binary',None)==b'2.0\n','debian version')
 require(set(out) in ({'control.tar.xz','data.tar.xz'},{'control.tar.gz','data.tar.xz'},{'control.tar.gz','data.tar.gz'},{'control.tar.xz','data.tar.gz'}),'DEB archive names')
 return next(v for k,v in out.items() if k.startswith('control.')),next(v for k,v in out.items() if k.startswith('data.'))
def unpack(data,control=False,require_root_owner=True):
 files={};seen=set();total=0
 with tarfile.open(fileobj=io.BytesIO(data),mode='r:*') as t:
  for i,m in enumerate(t):
   require(i<100 and not m.pax_headers,'too many members/PAX');raw=m.name
   require(raw and not raw.startswith('/'),'absolute/empty archive name');name=raw.removeprefix('./').rstrip('/');name='' if name=='.' else name
   require((not name or str(PurePosixPath(name))==name) and '..' not in PurePosixPath(name).parts,'archive traversal')
   require(name not in seen,'duplicate member');seen.add(name)
   if require_root_owner:require(m.uid==0 and m.gid==0,'archive ownership must be root')
   require(m.isfile() or m.isdir(),'archive links/devices forbidden');require(m.mode&0o7777 in ((0o755,) if m.isdir() else (0o644,0o755)),'archive permissions')
   require('.jbroot' not in PurePosixPath(name).parts,'runtime .jbroot must not be packaged')
   if m.isfile():
    require(0<=m.size<30_000_000,'member size');total+=m.size;require(total<60_000_000,'archive total')
    files[name]=(t.extractfile(m).read(),m.mode&0o7777)
 return files,seen

def check(path,scheme):
 raw=Path(path).read_bytes();a,b=ar(raw);controls,control_names=unpack(a,True);files,names=unpack(b)
 require(control_names<= {'','control','md5sums','postinst'},'control directory allowlist')
 require('control' in controls and set(controls)<= {'control','md5sums','postinst'},'control scripts allowlist')
 f=fields(controls['control'][0].decode());require(f.get('Package')=='com.saoqiang.lockscreenbg' and f.get('Version')==VERSION and f.get('Architecture')==ARCH[scheme],'control identity')
 require(f.get('Depends')=='mobilesubstrate | ellekit, preferenceloader, firmware (>= 15.0)'+(', roothide (>= 0.0.9)' if scheme=='roothide' else ''),'dependencies')
 if 'postinst' in controls:require(controls['postinst']==((ROOT/'layout/DEBIAN/postinst').read_bytes(),0o755),'postinst exact inert source')
 base='var/jb/Library/' if scheme=='rootless' else 'Library/';bundle=base+'PreferenceBundles/LockScreenBGPrefs.bundle/'
 tweak=base+'MobileSubstrate/DynamicLibraries/LockScreenBG.dylib';pref=bundle+'LockScreenBGPrefs'
 expected={tweak,pref,base+'MobileSubstrate/DynamicLibraries/LockScreenBG.plist',base+'PreferenceLoader/Preferences/LockScreenBGPrefs.plist'}|{bundle+p.name for p in (ROOT/'prefs/Resources').iterdir() if p.is_file()}
 require(set(files)==expected,'payload allowlist: '+str(set(files)^expected))
 dirs={''}
 for name in expected:dirs.update(str(p) for p in PurePosixPath(name).parents if str(p)!='.')
 require(names<=dirs|expected,'unexpected empty directory')
 for name,(data,mode) in files.items():require(mode==(0o755 if name in (tweak,pref) else 0o644),'payload mode '+name)
 for source,target in [('LockScreenBG.plist',base+'MobileSubstrate/DynamicLibraries/LockScreenBG.plist'),('layout/Library/PreferenceLoader/Preferences/LockScreenBGPrefs.plist',base+'PreferenceLoader/Preferences/LockScreenBGPrefs.plist')]:
  require(plistlib.loads(files[target][0])==plistlib.loads((ROOT/source).read_bytes()),'plist source mismatch')
 info=plistlib.loads(files[bundle+'Info.plist'][0]);require(info.get('CFBundleExecutable')=='LockScreenBGPrefs' and info.get('CFBundleVersion')=='26201','Info identity')
 for p in (ROOT/'prefs/Resources').iterdir():
  if p.is_file() and p.name!='Info.plist':require(files[bundle+p.name][0]==p.read_bytes(),'resource digest '+p.name)
 if 'md5sums' in controls:
  sums={}
  for line in controls['md5sums'][0].decode().splitlines():
   require(re.fullmatch(r'[0-9a-f]{32}  [^\r\n]+',line),'md5 syntax');h,n=line.split('  ',1);require(n not in sums,'duplicate md5');sums[n]=h
  require(set(sums)==set(files) and all(hashlib.md5(files[n][0]).hexdigest()==h for n,h in sums.items()),'complete payload checksums')
 rows={label:macho(files[n][0],scheme,marker) for label,n,marker in [('tweak',tweak,'LSBGVideoView'),('prefs',pref,'LSBGRootListController')]}
 return {'passed':True,'version':VERSION,'scheme':scheme,'sha256':hashlib.sha256(raw).hexdigest(),'bytes':len(raw),'payload_files':len(files),'binaries':rows,'device_verified':False}
if __name__=='__main__':
 a=argparse.ArgumentParser();a.add_argument('deb');a.add_argument('--scheme',choices=ARCH,required=True);v=a.parse_args()
 try:print(json.dumps(check(v.deb,v.scheme),indent=2))
 except Exception as e:a.exit(1,'PACKAGE VERIFICATION FAILED: '+str(e)+'\n')
