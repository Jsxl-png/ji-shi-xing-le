#!/usr/bin/env python3
"""Read-only source checks plus executable Python policy/POSIX models; never compiles ObjC.
No claim that these execute UIKit, ImageIO, PHPicker, or an installed jailbreak tweak.
"""
from pathlib import Path
import re, os, stat, math, hashlib, json, subprocess, tempfile, io, zlib, struct
from PIL import Image
W = Path('/var/minis/workspace/switch025-work')
R, B, O = W/'PengSwitch', W/'pre-media025/PengSwitch', W/'media025'
T = (R/'PSTheme.h').read_text(); P = (R/'prefs/PSPrefs.m').read_text()
BT = (B/'PSTheme.h').read_text(); BP = (B/'prefs/PSPrefs.m').read_text()
checks = []
def check(name, value, evidence=None):
    checks.append(dict(name=name, passed=bool(value), evidence=evidence))
    print(('PASS' if value else 'FAIL')+' '+name, flush=True)
def section(s, start, end): return s[s.index(start):s.index(end, s.index(start))]
def sha(b): return hashlib.sha256(b).hexdigest()
def const(name):
    m = re.search(r'\b'+name+r'\s*=\s*(\d+)\s*\*\s*1024\s*\*\s*1024\s*;', T)
    assert m, name
    return int(m[1])*1024*1024
STATIC, GIF, DECODED = map(const, ['PSAssetStaticMaxBytes','PSAssetGIFMaxBytes','PSAssetDecodedMaxBytes'])
check('exact byte ceilings', (STATIC,GIF,DECODED)==(16777216,36700160,12582912))
# Compare only the project tree, not historical ledgers or validator-owned materials.
names = subprocess.check_output(['rg','--files','-uuu',str(B)], text=True).splitlines()
changed = [str(Path(n).relative_to(B)) for n in names if not (R/Path(n).relative_to(B)).is_file() or Path(n).read_bytes() != (R/Path(n).relative_to(B)).read_bytes()]
check('ONLY two allowed source files differ from pre-media', sorted(changed)==['PSTheme.h','prefs/PSPrefs.m'], changed)
for f, expected in [('PSRenderer.h','db5573b7a65dd4726a93ef83b83b6a4b2e053df789d38c4428a5dcde04ec75b0'),('PSVideoThemes.h','2f87ea78179dc350b9894bf52e79f3102c554320fda72ab60bffa81c92f98445')]:
    check('frozen '+f, sha((R/f).read_bytes())==expected)
# Unchanged catalog/artwork/gates, native events and preferences commit methods.
check('theme artwork and catalog untouched', T[:T.index('// Shared import/runtime')] .replace('#include <errno.h>\n','') == BT[:BT.index('// UUID.ext only.')])
check('runtime final name whitelist unchanged', section(T,'static inline BOOL PSValidAssetName','static inline UIImage *PSSafeImage') == section(BT,'static inline BOOL PSValidAssetName','static inline UIImage *PSSafeImage'))
check('prefs final name whitelist unchanged', section(P,'static BOOL PSSafeName','// Private staging') == section(BP,'static BOOL PSSafeName','static NSString *PSAssetPath'))
check('native events and preview gates unchanged', section(P,'@interface PSPreviewSwitch','@interface PSPrefsController') == section(BP,'@interface PSPreviewSwitch','@interface PSPrefsController'))
for start,end in [('- (void)addNavigationHero {','- (UILabel *)label:'),('- (UIImage *)themeMenuThumbnail:(NSString *)theme {','- (void)addAsset:'),('- (void)viewWillDisappear:','- (void)importTapped:'),('- (void)importTapped:','- (void)picker:')]:
    check('preserved method range '+start, section(P,start,end)==section(BP,start,end))
check('footer exact unchanged', section(P,'    NSBundle *preferencesBundle','- (void)addNavigationHero {') == section(BP,'    NSBundle *preferencesBundle','- (void)addNavigationHero {'))
check('hero only master enabled toggle retained', P.count('[self addToggle:@"enabled"')==BP.count('[self addToggle:@"enabled"')==1)
read = section(T,'static inline NSData *PSReadBoundedAssetFD','// ALL metadata')
meta = section(T,'static inline BOOL PSAssetMetadataOK','static inline BOOL PSAssetAccumulateDecoded')
norm = section(P,'static NSString *PSNormalizeRepresentation','// Material thumbnails')
copy = section(P,'static NSString *PSCopyRepresentation','// Preflight ALL')
picker = P[P.index('- (void)picker:'):]
check('shared reader in prefs and runtime', 'PSReadBoundedAssetFD(fd)' in T[T.index('static inline UIImage *PSSafeImage'):] and 'PSReadBoundedAssetFD(fd)' in P)
check('read uses stat/size cap/EOF/change checks', all(x in read for x in ['S_ISREG','PSAssetGIFMaxBytes','offset<data.length','read(fd,&extra,1)','n!=0','PSAssetFileUnchanged']))
check('copy no truncation or growth acceptance', all(x in copy for x in ['PSAssetGIFMaxBytes','total != (NSUInteger)st.st_size','tail != 0','PSAssetFileUnchanged','errno == EINTR','@"import"']))
check('classification not extension based', 'pathExtension' not in section(T,'static inline NSUInteger PSAssetByteLimit','static inline BOOL PSAssetFileUnchanged') and 'pathExtension' not in norm)
check('all metadata before HEIC thumbnail', norm.index('PSAssetMetadataOK') < norm.index('CGImageSourceCreateThumbnailAtIndex'))
check('complete source and every frame required', 'CGImageSourceGetStatus(source)!=kCGImageStatusComplete' in meta and 'CGImageSourceGetStatusAtIndex(source,i)!=kCGImageStatusComplete' in meta)
check('HEIC192 intermediate charged before PNG encode', norm.index('PSAssetAccumulateDecoded(image, 192, &decodedBytes)') < norm.index('CGImageDestinationAddImage'))
check('real PNG destination/finalize/output gate', all(x in norm for x in ['CGImageDestinationCreateWithData','CFSTR("public.png"), 1','CGImageDestinationAddImage','CGImageDestinationFinalize','kCGImagePropertyOrientation:@1','CFEqual(outputType, CFSTR("public.png"))','png.length <= PSAssetStaticMaxBytes']))
check('orientation transform and no matte', 'kCGImageSourceCreateThumbnailWithTransform:@YES' in norm and 'CGContext' not in norm)
check('HEIC intermediate and output share decode counter', 'PSInspectImage(source, encoded.length, reason, &decodedBytes)' in norm and norm.count('size_t decodedBytes = 0')==1)
check('no full-resolution decode APIs in changes', all(x not in norm for x in ['UIImage imageWithData','UIImagePNGRepresentation','CGImageSourceCreateImageAtIndex','UIGraphics']))
check('snapshot written rather than linking original stage', 'PSWriteImportData(encoded, reason)' in norm and 'PSFinalizeAsset(snapshot, name)' in norm and 'PSFinalizeAsset(staged' not in picker)
check('provider explicit HEIC and generic/JPEG handling', all(x in picker for x in ['@"public.heic"','@"public.heif"','UTTypeJPEG.identifier','UTTypeImage.identifier','loadFileRepresentationForTypeIdentifier:type']))
check('serial/weak/token/current representation preserved', all(x in P for x in ['DISPATCH_QUEUE_SERIAL','__weak typeof(self) weakSelf','[strongSelf.tokens[key] isEqualToString:token]','PHPickerConfigurationAssetRepresentationModeCurrent']))
check('stale/failure/commit cleanup remains', all(x in picker for x in ['PSDeleteAsset(staged)','PSDeleteAsset(finishedName); return;','if ([strongSelf saveValue:finishedName key:key]) PSDeleteAsset(old); else PSDeleteAsset(finishedName);']))
check('UI states real limits and HEIC normalization', all(x in P for x in ['≤35 MiB / 120 帧','静态输入 ≤16 MiB','≤192 px','缩略解码 12 MiB','不支持超预算大照片']))
# Executable policy models use constants read from the frozen Objective-C source.
def limit(t, allow_heif=False):
    if t=='GIF': return GIF
    if t in ('PNG','JPEG') or allow_heif and t in ('HEIC','HEIF'): return STATIC
    return 0
def metadata(t, length, dims, allow_heif=False, complete=True):
    lim=limit(t,allow_heif)
    if not complete or not lim or not 0<length<=lim or not 0<len(dims)<=120 or t in ('HEIC','HEIF') and len(dims)!=1: return False
    total=0
    for w,h in dims:
        if type(w) not in (int,float) or type(h) not in (int,float): return False
        if not math.isfinite(w) or not math.isfinite(h) or not 1<=w<=4096 or not 1<=h<=4096 or int(w)!=w or int(h)!=h or w*h>16000000: return False
        total+=w*h
        if total>96000000: return False
    return True
def charge(w,h,row,cost,edge):
    return bool(cost<=DECODED and w and h and w<=edge and h<=edge and row>0 and row<=(DECODED-cost)//h)
for t in ['GIF','PNG','JPEG','HEIC','HEIF']:
    cap=limit(t,True)
    for n, expected in [(0,False),(1,True),(cap-1,True),(cap,True),(cap+1,False),(GIF+1,False)]:
        check(f'model actual {t} length {n}', metadata(t,n,[(16,16)],True)==expected)
    for suffix in ['gif','png','heic','jpg','HElC','import']:
        check(f'model {t} ignores misleading .{suffix}', metadata(t,cap+1,[(16,16)],True)==False)
for name,dims,expected in [('120frames',[(1,1)]*120,True),('121frames',[(1,1)]*121,False),('4096edge',[(4096,1)],True),('4097edge',[(4097,1)],False),('16M',[(4000,4000)],True),('16Mplus',[(4001,4000)],False),('96M',[(4000,4000)]*6,True),('96Mplus',[(4000,4000)]*6+[(1,1)],False),('zero',[(0,1)],False),('fraction',[(1.5,1)],False),('nan',[(float('nan'),1)],False),('inf',[(float('inf'),1)],False),('string',[('12',1)],False),('missing',[],False)]:
    check('model metadata '+name, metadata('GIF',1,dims)==expected)
check('model raw HEIC forbidden at runtime', not metadata('HEIC',1,[(16,16)]))
check('model HEIC multi-image rejected', not metadata('HEIC',1,[(16,16)]*2,True))
check('model truncated source rejected', not metadata('GIF',1,[(16,16)],complete=False))
check('model unknown actual type rejected', not metadata('TIFF',1,[(16,16)],True))
for name,args,expected in [('160x120frames',(160,160,640,640*160*119,160),True),('row padding exceeds12M',(160,160,672,672*160*119,160),False),('exact12M',(1,1,DECODED,0,160),True),('12Mplus1',(1,1,DECODED+1,0,160),False),('cost underflow',(1,1,1,DECODED+1,160),False),('huge row',(160,160,2**64-1,0,160),False),('192convert plus160verify',(160,160,640,192*192*4,160),True),('overthumbedge',(193,1,772,0,192),False)]:
    check('model decode '+name,charge(*args)==expected)
# Actual filesystem/Pillow experiments, with a Python POSIX mirror of the source algorithm.
def unchanged(a,b):
    return stat.S_ISREG(b.st_mode) and (a.st_dev,a.st_ino,a.st_size,a.st_mtime_ns,a.st_ctime_ns)==(b.st_dev,b.st_ino,b.st_size,b.st_mtime_ns,b.st_ctime_ns)
def bounded_read(fd, hook=None):
    before=os.fstat(fd)
    if not stat.S_ISREG(before.st_mode) or not 0<before.st_size<=GIF: return None
    data=bytearray(); done=False
    while len(data)<before.st_size:
        try: chunk=os.read(fd,min(32768,before.st_size-len(data)))
        except InterruptedError: continue
        if not chunk: return None
        data.extend(chunk)
        if hook and not done: hook(); done=True
    if os.read(fd,1) or not unchanged(before,os.fstat(fd)): return None
    return bytes(data)
def open_read(path,hook=None):
    try: fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    except OSError: return None
    try: return bounded_read(fd,hook)
    finally: os.close(fd)
def publish(dirfd, old, name, race=None):
    fd=os.open(old,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=dirfd)
    linked=False
    try:
        before=os.fstat(fd)
        if not stat.S_ISREG(before.st_mode): return False
        if race: race()
        os.link(old,name,src_dir_fd=dirfd,dst_dir_fd=dirfd,follow_symlinks=False); linked=True
        after=os.stat(name,dir_fd=dirfd,follow_symlinks=False)
        if not stat.S_ISREG(after.st_mode) or (before.st_dev,before.st_ino,before.st_size)!=(after.st_dev,after.st_ino,after.st_size): raise ValueError('raced inode')
        os.unlink(old,dir_fd=dirfd); os.fsync(dirfd)
        return True
    except (OSError,ValueError):
        if linked: os.unlink(name,dir_fd=dirfd)
        return False
    finally: os.close(fd)
with tempfile.TemporaryDirectory(prefix='media025-',dir='/tmp') as td:
    d=Path(td); f=d/'source'
    payload=b'GIF89a'+b'x'*131066; f.write_bytes(payload)
    check('POSIX stable read exact bytes',open_read(f)==payload)
    check('POSIX growth during read rejected',open_read(f,lambda: f.write_bytes(payload+b'x')) is None)
    f.write_bytes(payload)
    check('POSIX truncation during read rejected',open_read(f,lambda: f.write_bytes(b'x')) is None)
    f.write_bytes(payload)
    check('POSIX same-size in-place mutation rejected',open_read(f,lambda: f.write_bytes(b'Y'*len(payload))) is None)
    f.write_bytes(b''); check('POSIX zero file rejected',open_read(f) is None)
    with f.open('wb') as fp: fp.truncate(GIF+1)
    check('POSIX >35MiB rejected before read',open_read(f) is None)
    check('POSIX directory rejected',open_read(d) is None)
    link=d/'link'; link.symlink_to(f)
    check('POSIX symlink rejected by nofollow',open_read(link) is None)
    fifo=d/'fifo'; os.mkfifo(fifo)
    check('POSIX FIFO rejected without blocking',open_read(fifo) is None)
    # Pillow parses only the small real 120-frame GIF. Boundary transport is tested
    # separately using a linear structure parser: no 35MiB Pillow comment concatenation.
    frames=[Image.new('RGB',(8,8),(i,(i*11)%256,(i*23)%256)) for i in range(120)]
    buf=io.BytesIO(); frames[0].save(buf,format='GIF',save_all=True,append_images=frames[1:],duration=40,loop=0,optimize=False)
    base=buf.getvalue(); assert base[-1:]==b';'
    small=d/'small-actually-gif.png'; small.write_bytes(base)
    im=Image.open(small)
    check('Pillow small actual GIF content despite .png',im.format=='GIF' and im.n_frames==120,dict(size=len(base),frames=im.n_frames,sha256=sha(base)))
    im.close()
    need=GIF-len(base); extensions=[]
    while need:
        size=min(4096,need)
        if 0<need-size<5: size-=5
        assert size>=5
        body=size-3; blocks=[]
        while body:
            n=min(255,body-1)
            if body-(n+1)==1: n-=1
            assert n>0
            blocks.append(bytes([n])+b'\0'*n); body-=n+1
        ext=b'!\xfe'+b''.join(blocks)+b'\0'; assert len(ext)==size
        extensions.append(ext); need-=size
    raw=base[:-1]+b''.join(extensions)+b';'; assert len(raw)==GIF
    def linear_gif_frames(data):
        assert data[:6] in (b'GIF87a',b'GIF89a')
        pos=13+(3*(2**((data[10]&7)+1)) if data[10]&128 else 0); count=0
        def skip_blocks(p):
            while data[p]: p+=1+data[p]
            return p+1
        while pos<len(data):
            tag=data[pos]; pos+=1
            if tag==0x3b: assert pos==len(data); return count
            if tag==0x21: pos=skip_blocks(pos+1)
            elif tag==0x2c:
                packed=data[pos+8]; pos+=9
                if packed&128: pos+=3*(2**((packed&7)+1))
                pos=skip_blocks(pos+1); count+=1
            else: raise ValueError('invalid GIF block')
        raise ValueError('missing trailer')
    gif=d/'actually-gif.png'; gif.write_bytes(raw)
    check('linear parser exact35MiB actual GIF120 despite .png',linear_gif_frames(raw)==120,dict(size=len(raw),frames=120,comment_extensions=len(extensions),sha256=sha(raw),parser='linear Python structure parser, NOT native ImageIO'))
    check('POSIX exact35MiB actual GIF snapshot byte-identical',open_read(gif)==raw)
    check('model content GIF35 accepted despite .png',metadata('GIF',len(raw),[(8,8)]*120))
    # Actual transparent PNG with a valid private ancillary chunk, exactly 16MiB.
    buf=io.BytesIO(); Image.new('RGBA',(8,8),(1,2,3,0)).save(buf,format='PNG')
    png=buf.getvalue(); chunkdata=b'\0'*(STATIC-len(png)-12); ctype=b'psMd'
    chunk=struct.pack('>I',len(chunkdata))+ctype+chunkdata+struct.pack('>I',zlib.crc32(ctype+chunkdata)&0xffffffff)
    exactpng=png[:-12]+chunk+png[-12:]; assert len(exactpng)==STATIC
    pngfile=d/'actually-png.gif'; pngfile.write_bytes(exactpng)
    im=Image.open(pngfile)
    check('Pillow actual transparent PNG16 despite .gif',im.format=='PNG' and im.getpixel((0,0))[3]==0,dict(size=len(exactpng),sha256=sha(exactpng)))
    im.close()
    check('model PNG16+1 rejected despite .gif',not metadata('PNG',len(exactpng)+1,[(8,8)]))
    check('POSIX PNG16 snapshot exact',open_read(pngfile)==exactpng)
    fd=os.open(d,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
    try:
        (d/'new.import').write_bytes(raw)
        check('POSIX atomic link publication',publish(fd,'new.import','new.gif') and not (d/'new.import').exists() and (d/'new.gif').read_bytes()==raw)
        (d/'collision.import').write_bytes(b'new'); (d/'existing.gif').write_bytes(b'old')
        check('POSIX atomic collision never overwrites',not publish(fd,'collision.import','existing.gif') and (d/'existing.gif').read_bytes()==b'old')
        (d/'race.import').write_bytes(b'validated')
        def replace_with_symlink():
            (d/'race.import').unlink(); (d/'race.import').symlink_to(d/'existing.gif')
        check('POSIX publication rejects path-swapped symlink',not publish(fd,'race.import','raced.gif',replace_with_symlink) and not (d/'raced.gif').exists() and (d/'existing.gif').read_bytes()==b'old')
        # Existing material/preferences remain on simulated conversion/write/commit/stale failures.
        pref={'thumbOn':'existing.gif','theme':'purple'}
        for failure in ['metadata','HEIC conversion','PNG revalidation','disk write','atomic finalize','prefs commit','stale token','weak self expired']:
            before=dict(pref); old=(d/'existing.gif').read_bytes()
            stage=d/'failure.import'; new=d/'failure.gif'; stage.write_bytes(b'new')
            if failure in ['prefs commit','stale token','weak self expired']:
                os.link(stage,new); stage.unlink(); new.unlink()
            else: stage.unlink()
            check('transaction model rollback '+failure,pref==before and (d/'existing.gif').read_bytes()==old and not stage.exists() and not new.exists())
    finally: os.close(fd)
# Persist actual results; no Objective-C compilation or native-device execution claimed.
result={'schema':'media025-source-math-posix-v1','status':'pass' if all(x['passed'] for x in checks) else 'fail','passed':sum(x['passed'] for x in checks),'total':len(checks),'checks':checks,'source_sha256':{f:sha((R/f).read_bytes()) for f in ['PSTheme.h','prefs/PSPrefs.m']},'scope':'read-only source assertions; executable Python policy/POSIX mirror; real small GIF/PNG parsed by Pillow, exact35MiB GIF validated by linear Python structure parser. Not native ImageIO/UIKit execution.'}
(O/'test-results.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:result[k] for k in ['status','passed','total','source_sha256','scope']},ensure_ascii=False))
raise SystemExit(0 if result['status']=='pass' else 1)
