"""Deterministic, label-blind camera preprocessing. See preprocessing_spec.json."""
from pathlib import Path
import json, hashlib
import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
SPEC = dict(gray='(R+2*G+B)>>2', adaptive_window=63, adaptive_offset=12,
            border='replicate', connectivity=8, close_kernel=3, dilate_kernel=3,
            min_area=100, min_span_divisor=16, relative_area_divisor=3, fragment_gap_divisor=8,
            resize='integer bin OR; ceil integer aspect ratio; no interpolation',
            extent=20, canvas=28, foreground=255, bbox='xyxy, exclusive x1/y1',
            orientation='raw stored pixels; no label-dependent orientation correction')

def fit_canvas(mask, extent=20, dx=0, dy=0):
    """Same crop and integer OR resizer for open data and camera data."""
    yy, xx = np.nonzero(mask)
    out = np.zeros((28,28), np.uint8)
    if not len(xx): return out
    a = mask[yy.min():yy.max()+1, xx.min():xx.max()+1] != 0
    h,w = a.shape; longest=max(h,w)
    nh=max(1,(h*extent+longest-1)//longest)
    nw=max(1,(w*extent+longest-1)//longest)
    # Each destination bin ORs a half-open source rectangle. Bounds are integer.
    integral=np.pad(a.astype(np.int32),((1,0),(1,0))).cumsum(0,dtype=np.int32).cumsum(1,dtype=np.int32)
    ys=np.arange(nh)*h//nh; ye=np.maximum(ys+1,(np.arange(nh)+1)*h//nh)
    xs=np.arange(nw)*w//nw; xe=np.maximum(xs+1,(np.arange(nw)+1)*w//nw)
    small=(integral[ye[:,None],xe]-integral[ys[:,None],xe]-integral[ye[:,None],xs]+integral[ys[:,None],xs])>0
    oy=max(0,min(28-nh,(28-nh)//2+dy)); ox=max(0,min(28-nw,(28-nw)//2+dx))
    out[oy:oy+nh,ox:ox+nw]=small.astype(np.uint8)*255
    return out

def preprocess_rgb(rgb, offset=12):
    a=rgb.astype(np.uint16)
    gray=((a[:,:,0]+2*a[:,:,1]+a[:,:,2])>>2).astype(np.uint8)
    # CV_32S unnormalised box sums are exact here: 63*63*255 < 2**31.
    local=cv2.boxFilter(gray,cv2.CV_32S,(63,63),normalize=False,borderType=cv2.BORDER_REPLICATE)
    binary=(gray.astype(np.int32)*3969 < local-offset*3969).astype(np.uint8)
    kernel=np.ones((3,3),np.uint8)
    binary=cv2.morphologyEx(binary,cv2.MORPH_CLOSE,kernel,borderType=cv2.BORDER_CONSTANT,borderValue=0)
    binary=cv2.dilate(binary,kernel,borderType=cv2.BORDER_CONSTANT,borderValue=0)
    n,labels,stats,_=cv2.connectedComponentsWithStats(binary,connectivity=8)
    h,w=gray.shape; candidates=[]
    for k in range(1,n):
        x,y,bw,bh,area=map(int,stats[k])
        if area < max(100,h*w//20000): continue
        if max(bw,bh) < min(h,w)//16: continue
        # Reject frame shadows and paper edges, without any class/position lookup.
        if bw*5>w*4 or bh*5>h*4: continue
        if x==0 or y==0 or x+bw==w or y+bh==h: continue
        candidates.append(dict(ids=[k],bbox=[x,y,x+bw,y+bh],area=area))
    if not candidates: return [],dict(components=n-1,kept=0,bboxes=[])
    limit=max(100,max(c['area'] for c in candidates)//3)
    candidates=[c for c in candidates if c['area']>=limit]
    # Join disconnected parts only when bounding boxes are close in BOTH axes.
    changed=True
    while changed:
        changed=False
        for i in range(len(candidates)):
            if changed: break
            for j in range(i+1,len(candidates)):
                u,v=candidates[i],candidates[j]; a,b=u['bbox'],v['bbox']
                gx=max(0,a[0]-b[2],b[0]-a[2]); gy=max(0,a[1]-b[3],b[1]-a[3])
                gap=max(a[2]-a[0],a[3]-a[1],b[2]-b[0],b[3]-b[1])//8
                if gx<=gap and gy<=gap:
                    u['bbox']=[min(a[0],b[0]),min(a[1],b[1]),max(a[2],b[2]),max(a[3],b[3])]
                    u['ids']+=v['ids']; u['area']+=v['area']; candidates.pop(j); changed=True; break
    candidates.sort(key=lambda c:(c['bbox'][1]//max(1,h//10),c['bbox'][0]))
    outputs=[]
    for c in candidates:
        x0,y0,x1,y1=c['bbox']
        region=np.isin(labels[y0:y1,x0:x1],c['ids']).astype(np.uint8)
        # V2: identical size-only rule for EVERY source, no class/split dependence.
        iterations=2 if max(x1-x0,y1-y0)>=200 else 1
        region=np.pad(region,iterations)
        region=cv2.dilate(region,kernel,iterations=iterations,borderType=cv2.BORDER_CONSTANT,borderValue=0)
        outputs.append(fit_canvas(region))
    return outputs,dict(components=n-1,kept=len(outputs),bboxes=[c['bbox'] for c in candidates],areas=[c['area'] for c in candidates])

def prepare_real(source,seed=20261215):
    source=Path(source); rng=np.random.default_rng(seed)
    records=[]; images=[]; targets=[]; splits=[]
    for digit in range(10):
        paths=sorted((source/str(digit)).glob('*.jpg'),key=lambda p:int(p.stem))
        if len(paths)!=20: raise ValueError(f'class {digit}: expected 20 originals, got {len(paths)}')
        groups={}
        for j,p in enumerate(paths):
            groups.setdefault(hashlib.sha256(p.read_bytes()).hexdigest(),[]).append(j)
        # Group duplicate originals before the exact 14/6 split (subset sum).
        group_list=list(groups.values()); rng.shuffle(group_list); choices={0:[]}
        for group in group_list:
            for count,chosen in list(choices.items())[::-1]:
                if count+len(group)<=6 and count+len(group) not in choices:
                    choices[count+len(group)]=chosen+group
        if 6 not in choices: raise ValueError(f'class {digit}: duplicate groups prevent exact 14/6 split')
        train_ids=set(range(20))-set(choices[6])
        for j,p in enumerate(paths):
            rgb=np.asarray(Image.open(p).convert('RGB'))
            cuts,meta=preprocess_rgb(rgb)
            split='train' if j in train_ids else 'test'
            rec=dict(source=str(p),sha256=hashlib.sha256(p.read_bytes()).hexdigest(),label=digit,split=split,**meta,sample_indices=[])
            for cut in cuts:
                rec['sample_indices'].append(len(images)); images.append(cut); targets.append(digit); splits.append(split)
            records.append(rec)
    # Exact original duplicates must not cross the holdout boundary.
    hashes={}
    for r in records:
        if r['sha256'] in hashes and hashes[r['sha256']]!=r['split']: raise ValueError('duplicate original crosses split')
        hashes[r['sha256']]=r['split']
    np.savez_compressed(ROOT/'real_data.npz',images=np.array(images),labels=np.array(targets),splits=np.array(splits))
    (ROOT/'real_manifest.json').write_text(json.dumps(dict(seed=seed,records=records),indent=2),encoding='utf-8')
    (ROOT/'preprocessing_spec.json').write_text(json.dumps(SPEC,indent=2),encoding='utf-8')
    canvas=Image.new('RGB',(20*58+80,10*68),(36,36,36)); d=ImageDraw.Draw(canvas)
    for digit in range(10):
        d.text((5,digit*68+20),str(digit),fill='white')
        inds=[i for i,t in enumerate(targets) if t==digit]
        for j,i in enumerate(inds[:20]):
            im=Image.fromarray(images[i]).resize((56,56),Image.Resampling.NEAREST)
            canvas.paste(im,(80+j*58,digit*68+12)); d.text((80+j*58,digit*68),('TE' if splits[i]=='test' else 'TR')+str(j+1),fill='yellow' if splits[i]=='test' else 'white')
    canvas.save(ROOT/'preview_real_28x28.png')
    print('real:',len(records),'originals,',len(images),'cuts; counts:',{s:int(sum(x==s for x in splits)) for s in ['train','test']},flush=True)
    print('non-single files:',[(r['source'],r['kept']) for r in records if r['kept']!=1],flush=True)
    return records

if __name__=='__main__':
    raise SystemExit('Use diagnose_prepare.py: V2 must reuse the fixed V1 split, never re-split.')
