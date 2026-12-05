#!/usr/bin/env python3
"""Original three-tomoe Settings icon. Pure Python PNG, no external artwork/tools."""
import math, pathlib, struct, sys, zlib

def _chunk(kind,data):
    return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)

def icon_png(size):
    # Work in a 29pt canvas with fixed 4x supersampling and analytic geometry.
    aa=4; large=size*aa; raw=bytearray(); samples=[]
    tail=[(.5,-8.8),(2.3,-9.0),(4.1,-8.0),(5.2,-6.8),(3.4,-6.8),(1.9,-5.7),(.9,-5.6)]
    def inside_poly(x,y):
        inside=False; last=tail[-1]
        for point in tail:
            x1,y1=last; x2,y2=point
            if (y1>y)!=(y2>y) and x<(x2-x1)*(y-y1)/(y2-y1)+x1: inside=not inside
            last=point
        return inside
    rotations=[(math.cos(i*2*math.pi/3),math.sin(i*2*math.pi/3)) for i in range(3)]
    for py in range(large):
        row=[]
        for px in range(large):
            x=(px+.5)*29/large-14.5; y=(py+.5)*29/large-14.5
            qx=max(abs(x)-8.5,0); qy=max(abs(y)-8.5,0)
            if qx*qx+qy*qy>36: row.append((0,0,0,0)); continue
            shade=(y+14.5)/29; color=(int(30-17*shade),int(17-9*shade),int(26-12*shade),255)
            r=math.hypot(x,y)
            if r<12.1:
                if r>11.3: color=(70,12,23,255)
                else:
                    glow=max(0,1-math.hypot(x-3,y+4)/20)
                    color=(int(155+95*glow),int(13+28*glow),int(30+28*glow),255)
                    if 6.7<r<7.35 or 10.65<r<11.3: color=(35,3,10,255)
                    if r<2.5: color=(14,2,7,255)
                    for c,s in rotations:
                        rx=x*c+y*s; ry=-x*s+y*c
                        if rx*rx+(ry+7.1)**2<1.8**2 or (-9.3<ry<-5.2 and -2<rx<5.4 and inside_poly(rx,ry)):
                            color=(14,2,7,255); break
            # Subtle outer rim, but no imported images or platform renderer.
            if 11.7<r<11.9 and y<0: color=(213,76,90,255)
            row.append(color)
        samples.append(row)
        if len(samples)==aa:
            raw.append(0)
            for sx in range(size):
                block=[samples[dy][sx*aa+dx] for dy in range(aa) for dx in range(aa)]
                for channel in range(4): raw.append(round(sum(p[channel] for p in block)/(aa*aa)))
            samples=[]
    return b'\x89PNG\r\n\x1a\n'+_chunk(b'IHDR',struct.pack('>IIBBBBB',size,size,8,6,0,0,0))+_chunk(b'IDAT',zlib.compress(bytes(raw),9))+_chunk(b'IEND',b'')

def generate(output):
    output=pathlib.Path(output);output.mkdir(parents=True,exist_ok=True)
    for name,size in [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)]:
        (output/name).write_bytes(icon_png(size)); print(f'{name}: {size} x {size}')

if __name__=='__main__':
    generate(sys.argv[1] if len(sys.argv)>1 else pathlib.Path(__file__).resolve().parent/'generated')
