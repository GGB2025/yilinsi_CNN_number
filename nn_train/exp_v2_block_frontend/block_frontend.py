"""Integer reference for digit_binarize_preproc: previous-frame 32x32 tiles.

No class/split-dependent thresholds. Reset history for each unrelated photograph.
The mean is floor(sum/actual tile area), including partial right/bottom tiles.
"""
import cv2
import numpy as np

TILE=32
DEFAULT_BG=160

def gray_rgb(rgb):
    a=rgb.astype(np.uint16)
    return ((a[:,:,0]+2*a[:,:,1]+a[:,:,2])>>2).astype(np.uint8)

def tile_background(gray, roi):
    x0,y0,x1,y1=roi
    g=gray[y0:y1,x0:x1]; h,w=g.shape
    means=np.empty(((h+TILE-1)//TILE,(w+TILE-1)//TILE),np.int32)
    for y in range(0,h,TILE):
        for x in range(0,w,TILE):
            a=g[y:y+TILE,x:x+TILE]
            means[y//TILE,x//TILE]=int(a.sum(dtype=np.int32))//a.size
    yy,xx=np.indices((h,w));ix=(xx+16)>>5;iy=(yy+16)>>5
    xl=np.clip(ix-1,0,means.shape[1]-1);xr=np.clip(ix,0,means.shape[1]-1)
    yt=np.clip(iy-1,0,means.shape[0]-1);yb=np.clip(iy,0,means.shape[0]-1)
    fx=(xx+16)&31;fy=(yy+16)&31
    top=means[yt,xl]*(32-fx)+means[yt,xr]*fx
    bottom=means[yb,xl]*(32-fx)+means[yb,xr]*fx
    return ((top*(32-fy)+bottom*fy)>>10).astype(np.uint8)

def frontend(rgb, previous=None, offset=12, roi=None):
    g=gray_rgb(rgb);h,w=g.shape
    if roi is None:roi=(w//8,h//8,w*7//8,h*7//8)
    x0,y0,x1,y1=roi
    bg=DEFAULT_BG if previous is None else previous
    a=(g[y0:y1,x0:x1].astype(np.int32)+offset<bg).astype(np.uint8)
    k=np.ones((3,3),np.uint8)
    a=cv2.morphologyEx(a,cv2.MORPH_CLOSE,k,borderType=cv2.BORDER_CONSTANT,borderValue=0)
    a=cv2.dilate(a,k,borderType=cv2.BORDER_CONSTANT,borderValue=0)
    binary=np.zeros((h,w),np.uint8);binary[y0:y1,x0:x1]=a
    return binary,tile_background(g,roi)

def extract(binary,fit_canvas):
    """V2 geometry-only component filtering, then unchanged dilation / OR fit."""
    h,w=binary.shape
    n,labels,stats,_=cv2.connectedComponentsWithStats(binary,connectivity=8)
    candidates=[]
    for k in range(1,n):
        x,y,bw,bh,area=map(int,stats[k])
        if area<max(100,h*w//20000) or max(bw,bh)<min(h,w)//16:continue
        if bw*5>w*4 or bh*5>h*4 or x==0 or y==0 or x+bw==w or y+bh==h:continue
        candidates.append(dict(ids=[k],bbox=[x,y,x+bw,y+bh],area=area))
    if not candidates:return [],[]
    limit=max(100,max(c['area'] for c in candidates)//3)
    candidates=[c for c in candidates if c['area']>=limit]
    changed=True
    while changed:
        changed=False
        for i in range(len(candidates)):
            if changed:break
            for j in range(i+1,len(candidates)):
                u,v=candidates[i],candidates[j];a,b=u['bbox'],v['bbox']
                gx=max(0,a[0]-b[2],b[0]-a[2]);gy=max(0,a[1]-b[3],b[1]-a[3])
                gap=max(a[2]-a[0],a[3]-a[1],b[2]-b[0],b[3]-b[1])//8
                if gx<=gap and gy<=gap:
                    u['bbox']=[min(a[0],b[0]),min(a[1],b[1]),max(a[2],b[2]),max(a[3],b[3])]
                    u['ids']+=v['ids'];u['area']+=v['area'];candidates.pop(j);changed=True;break
    candidates.sort(key=lambda c:(c['bbox'][1]//max(1,h//10),c['bbox'][0]))
    cuts=[]
    for c in candidates:
        x0,y0,x1,y1=c['bbox'];a=np.isin(labels[y0:y1,x0:x1],c['ids']).astype(np.uint8)
        r=2 if max(x1-x0,y1-y0)>=200 else 1
        a=cv2.dilate(np.pad(a,r),np.ones((3,3),np.uint8),iterations=r,borderType=cv2.BORDER_CONSTANT,borderValue=0)
        cuts.append(fit_canvas(a))
    return cuts,[c['bbox'] for c in candidates]
