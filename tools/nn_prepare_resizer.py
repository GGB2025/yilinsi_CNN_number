"""Read-only native masks from V2 preprocessing, plus adversarial size cases."""
from pathlib import Path
import importlib.util,json,sys
import cv2,numpy as np
from PIL import Image
sys.dont_write_bytecode=True
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl/resizer';OUT.mkdir(exist_ok=True)
spec=importlib.util.spec_from_file_location('v2_readonly_preproc',ROOT/'nn_train/exp_v2_spatial/preprocess.py');v2=importlib.util.module_from_spec(spec);spec.loader.exec_module(v2)
index=json.loads((ROOT/'rtl/nn/sim_golden/index.json').read_text(encoding='utf-8'));original_dilate=cv2.dilate
descriptors=[]
def save(name,mask,expected):
 h,w=mask.shape;path=OUT/(name+'.mem');gold=OUT/(name+'_expected.mem')
 path.write_text(''.join(f'{int(v!=0):x}\n' for v in mask.reshape(-1)),encoding='ascii');gold.write_text(''.join(f'{int(v):02x}\n' for v in expected.reshape(-1)),encoding='ascii')
 descriptors.append(f'{name} {w} {h} {path.relative_to(ROOT).as_posix()} {gold.relative_to(ROOT).as_posix()}\n')
for i,item in enumerate(index):
 captured=[]
 def record(src,kernel,*args,**kwargs):
  if 'iterations' in kwargs:
   radius=kwargs['iterations'];captured.append(src[radius:-radius,radius:-radius].copy())
  return original_dilate(src,kernel,*args,**kwargs)
 cv2.dilate=record
 try: cuts,meta=v2.preprocess_rgb(np.asarray(Image.open(ROOT/'nn_train/real_photos'/str(item['label'])/Path(item['source'].replace(chr(92),'/')).name).convert('RGB')))
 finally: cv2.dilate=original_dilate
 assert len(captured)==len(cuts)==1
 golden=np.array([int(s,16) for s in (ROOT/'rtl/nn/sim_golden'/item['directory']/'input.mem').read_text().split()],np.uint8).reshape(28,28)
 np.testing.assert_array_equal(cuts[0],golden)
 save(f'real_{i:02d}',captured[0],golden)
rng=np.random.default_rng(71)
for i,(w,h) in enumerate([(1,1),(2,9),(7,17),(43,89),(199,102),(200,88),(511,111),(1080,2),(1920,1),(23,2044)]):
 mask=(rng.random((h,w))>.86).astype(np.uint8);mask[0,0]=1;mask[-1,-1]=1
 radius=2 if max(w,h)>=200 else 1
 expanded=original_dilate(np.pad(mask,radius),np.ones((3,3),np.uint8),iterations=radius,borderType=cv2.BORDER_CONSTANT,borderValue=0)
 save(f'boundary_{i:02d}',mask,v2.fit_canvas(expanded))
(OUT/'cases.txt').write_text(''.join(descriptors),encoding='ascii')
print('Prepared 20 native real masks and 10 size/upsample/LUT boundary cases',flush=True)
