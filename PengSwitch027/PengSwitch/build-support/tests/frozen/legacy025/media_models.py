#!/usr/bin/env python3
"""Independent specification models, NEVER ImageIO/UIKit/real HEIC execution."""
import copy, math
M=1024*1024
SLOTS=('thumbOn','thumbOff','trackOn','trackOff')

def admission(kind='gif',length=35*M,count=120,width=800,height=1000,complete=True):
    limits={'png':16*M,'jpeg':16*M,'heic':16*M,'heif':16*M,'gif':35*M}
    if not complete or kind not in limits or not 0<length<=limits[kind] or not 1<=count<=120:return False
    if kind in ('heic','heif') and count!=1:return False
    if not all(isinstance(v,(int,float)) and math.isfinite(v) and 1<=v<=4096 and math.floor(v)==v for v in (width,height)):return False
    return width*height<=16_000_000 and width*height*count<=96_000_000

def decoded(width=160,height=160,row=640,cost=0,edge=160):
    return 0<width<=edge and 0<height<=edge and 0<row and 0<=cost<=12*M and row<=(12*M-cost)//height

def stable_io(before=10,read=10,extra=False,identity=True,regular=True):
    return regular and 0<before<=35*M and before==read and not extra and identity

# Predeclared 32 failures, not populated by observed results.
BAD=[
 ('gif_35MiB_plus1',admission,{'length':35*M+1}),
 ('png_16MiB_plus1',admission,{'kind':'png','length':16*M+1,'count':1}),
 ('jpeg_16MiB_plus1',admission,{'kind':'jpeg','length':16*M+1,'count':1}),
 ('heic_16MiB_plus1',admission,{'kind':'heic','length':16*M+1,'count':1}),
 ('heif_16MiB_plus1',admission,{'kind':'heif','length':16*M+1,'count':1}),
 ('gif_frame121',admission,{'count':121}),
 ('zero_frames',admission,{'count':0}),
 ('heic_two_frames',admission,{'kind':'heic','length':16*M,'count':2}),
 ('heif_two_frames',admission,{'kind':'heif','length':16*M,'count':2}),
 ('width4097',admission,{'width':4097,'height':1,'count':1}),
 ('height4097',admission,{'height':4097,'width':1,'count':1}),
 ('pixel16M_plus',admission,{'width':4001,'height':4000,'count':1}),
 ('total96M_plus',admission,{'width':4000,'height':4000,'count':7}),
 ('zero_width',admission,{'width':0}),
 ('negative_height',admission,{'height':-1}),
 ('nan_width',admission,{'width':math.nan}),
 ('infinite_height',admission,{'height':math.inf}),
 ('fractional_width',admission,{'width':100.5}),
 ('unsupported_type',admission,{'kind':'webp'}),
 ('missing_type',admission,{'kind':None}),
 ('empty_file',admission,{'length':0}),
 ('incomplete_source',admission,{'complete':False}),
 ('decode12MiB_plus1',decoded,{'height':1,'row':12*M+1}),
 ('runtime_thumb161',decoded,{'width':161}),
 ('prefs_thumb193',decoded,{'width':193,'edge':192}),
 ('zero_stride',decoded,{'row':0}),
 ('cumulative_decode_budget',decoded,{'cost':12*M}),
 ('growth',stable_io,{'extra':True}),
 ('truncation',stable_io,{'read':9}),
 ('replacement',stable_io,{'identity':False}),
 ('non_regular',stable_io,{'regular':False}),
 ('transport35MiB_plus1',stable_io,{'before':35*M+1,'read':35*M+1}),
]
assert len(BAD)==32

def transaction(slot,fail=None):
    prefs={k:k+'-old.png' for k in SLOTS}; files=set(prefs.values()); original=copy.deepcopy(prefs)
    temps={'stage.import'}; files|=temps
    if fail!='decode':files.add('normalized.png'); temps.add('normalized.png')
    if fail in ('decode','output_revalidation','preference_write'):
        files-=temps
        return prefs,files,original
    new=slot+'-new.png'; files.add(new); old=prefs[slot]; prefs[slot]=new
    files-=temps;files.remove(old)
    return prefs,files,original

def run():
    rows=[]
    for name,fn,args in BAD:
        assert fn(**args) is False,name
        rows.append({'name':name,'rejected':True,'kind':'pure-specification-model'})
    positives=[]
    for kind in ('png','jpeg','heic','heif','gif'):
        length=35*M if kind=='gif' else 16*M
        assert admission(kind,length,120 if kind=='gif' else 1,800,1000)
        positives.append(kind+'_inclusive_byte_boundary')
    assert admission('gif',35*M,120,800,1000) # exactly96M
    assert admission('png',16*M,1,4000,4000) # exactly16M
    assert decoded(height=1,row=12*M) and decoded(width=192,height=192,row=768,edge=192)
    # Filename is deliberately absent from admission: GIF.png and PNG.gif use actual type.
    assert admission('gif',35*M,1) and not admission('png',16*M+1,1)
    for slot in SLOTS:
        p,files,old=transaction(slot)
        assert p[slot]==slot+'-new.png' and all(p[k]==old[k] for k in SLOTS if k!=slot)
        assert old[slot] not in files and not {'stage.import','normalized.png'}&files
        positives.append('heic_to_png_'+slot)
        for stage in ('decode','output_revalidation','preference_write'):
            p,files,old=transaction(slot,stage)
            assert p==old and files==set(old.values()),(slot,stage)
            rows.append({'name':slot+'_'+stage,'rejected':True,'kind':'pure-transaction-model'})
    assert len(rows)==32+4*3
    return {'negative_count':44,'rows':rows,'positive_controls':positives,'ImageIO_executed':False,'HEIC_decoded':False}
