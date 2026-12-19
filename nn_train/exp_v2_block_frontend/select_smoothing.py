"""Choose spatial smoothing ONLY on the original 140 training originals."""
from pathlib import Path
import hashlib,importlib.util,json,argparse
import cv2,numpy as np
from PIL import Image
from block_frontend import gray_rgb,tile_background,extract
HERE=Path(__file__).resolve().parent;V2=HERE.parent/'exp_v2_spatial'
parser=argparse.ArgumentParser();parser.add_argument('--tile',type=int,default=64,choices=[32,64]);args=parser.parse_args();T=args.tile
def load(name,path):
 s=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
v2=load('smooth_v2',V2/'preprocess.py');integer=load('smooth_int',V2/'integer_infer.py');q=np.load(V2/'quantized_model.npz')
methods=['mean4','bilinear4','max4'];scores={m:dict(single=0,correct=0) for m in methods}
records=[r for r in json.loads((V2/'real_manifest.json').read_text())['records'] if r['split']=='train'];assert len(records)==140
for i,r in enumerate(records):
 p=Path(r['source']);assert hashlib.sha256(p.read_bytes()).hexdigest()==r['sha256'];rgb=np.asarray(Image.open(p).convert('RGB'));g=gray_rgb(rgb);h,w=g.shape
 roi=(w//8,h//8,w*7//8,h*7//8);x0,y0,x1,y1=roi;a=g[y0:y1,x0:x1];rh,rw=a.shape
 t=np.empty(((rh+T-1)//T,(rw+T-1)//T),np.int32)
 for ty in range(t.shape[0]):
  for tx in range(t.shape[1]):
   region=a[ty*T:(ty+1)*T,tx*T:(tx+1)*T];t[ty,tx]=int(region.sum(dtype=np.int32))//region.size
 yy,xx=np.indices(a.shape);ix=(xx+T//2)//T;iy=(yy+T//2)//T
 xlo=np.clip(ix-1,0,t.shape[1]-1);xhi=np.clip(ix,0,t.shape[1]-1);ylo=np.clip(iy-1,0,t.shape[0]-1);yhi=np.clip(iy,0,t.shape[0]-1)
 p00=t[ylo,xlo];p01=t[ylo,xhi];p10=t[yhi,xlo];p11=t[yhi,xhi];fx=(xx+T//2)%T;fy=(yy+T//2)%T
 bgs=dict(mean4=(p00+p01+p10+p11)>>2,max4=np.maximum(np.maximum(p00,p01),np.maximum(p10,p11)),
          bilinear4=((p00*(T-fx)+p01*fx)*(T-fy)+(p10*(T-fx)+p11*fx)*fy)//(T*T))
 for method,bg in bgs.items():
  b=(a.astype(np.int32)+12<bg).astype(np.uint8);k=np.ones((3,3),np.uint8)
  b=cv2.morphologyEx(b,cv2.MORPH_CLOSE,k,borderType=cv2.BORDER_CONSTANT,borderValue=0);b=cv2.dilate(b,k,borderType=cv2.BORDER_CONSTANT,borderValue=0)
  whole=np.zeros_like(g);whole[y0:y1,x0:x1]=b;cuts,_=extract(whole,v2.fit_canvas)
  if len(cuts)==1:
   scores[method]['single']+=1;scores[method]['correct']+=int(integer.infer(np.array(cuts),q).argmax(1)[0]==r['label'])
 print(i+1,scores,flush=True)
best=max(methods,key=lambda m:(scores[m]['correct'],scores[m]['single'],-methods.index(m)))
result=dict(selection_split='original V1/V2 140 training originals only',n=140,tile=T,offset=12,method=best,scores=scores)
(HERE/f'smoothing_selection_{T}.json').write_text(json.dumps(result,indent=2),encoding='utf-8');print(result,flush=True)
