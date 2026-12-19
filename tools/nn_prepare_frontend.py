from pathlib import Path
import cv2,numpy as np,sys
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'analysis/nn_v2_rtl'
sys.path.insert(0,str(ROOT/'nn_train/exp_v2_block_frontend'))
from block_frontend import frontend
def main():
 w,h=80,74;inputs=[];outputs=[];roi_outputs=[];previous=None;previous_roi=None
 for f,offset in enumerate([12,8,16]):
  yy,xx=np.indices((h,w));g=(110+xx*110//w+yy*15//h).astype(np.uint8)
  cv2.putText(g,str(2+f),(4+f*7,55),cv2.FONT_HERSHEY_SIMPLEX,1.7,25,1+f)
  g[0,:16]=10;g[-1,-16:]=5;g[5:22,0]=3;g[28:42,-1]=7
  rgb=np.stack([g,np.clip(g.astype(np.int16)+5,0,255),np.clip(g.astype(np.int16)-6,0,255)],2).astype(np.uint8)
  b,previous=frontend(rgb,previous,offset,roi=(0,0,w,h))
  rb,previous_roi=frontend(rgb,previous_roi,offset,roi=(8,6,72,68));roi_outputs.extend(map(int,rb[6:68,8:72].reshape(-1)))
  inputs.extend((int(r)<<16)|(int(g)<<8)|int(b) for r,g,b in rgb.reshape(-1,3));outputs.extend(map(int,b.reshape(-1)))
 (OUT/'preproc_rgb.mem').write_text(''.join(f'{v:06x}\n' for v in inputs),encoding='ascii')
 (OUT/'preproc_expected.mem').write_text(''.join(f'{v:x}\n' for v in outputs),encoding='ascii')
 (OUT/'preproc_roi_expected.mem').write_text(''.join(f'{v:x}\n' for v in roi_outputs),encoding='ascii')
 # A separate RGB -> tiled background -> morphology -> CCL -> CNN fixture.
 import importlib.util
 def module(name,path):
  s=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
 from block_frontend import extract
 v2=module('pipeline_v2_fit',ROOT/'nn_train/exp_v2_spatial/preprocess.py')
 integer=module('pipeline_v2_integer',ROOT/'nn_train/exp_v2_spatial/integer_infer.py')
 mask=np.array([int(s,16) for s in (OUT/'resizer/real_02.mem').read_text().split()],np.uint8).reshape(195,19)
 g=np.full((320,400),230,np.uint8);g[40:235,32:51][mask!=0]=30;rgb=np.repeat(g[:,:,None],3,axis=2)
 b,_=frontend(rgb,roi=(0,0,400,320));cuts,boxes=extract(b,v2.fit_canvas);assert len(cuts)==1
 logits=integer.infer(np.array(cuts),np.load(ROOT/'nn_train/exp_v2_spatial/quantized_model.npz'));pred,margin=integer.prediction(logits)
 (OUT/'pipeline_expected.mem').write_text(''.join(f'{v:02x}\n' for v in cuts[0].reshape(-1)),encoding='ascii')
 x0,y0,x1,y1=boxes[0];values=[int(pred[0]),int(margin[0]),x0,x1-1,y0,y1-1]
 (OUT/'pipeline_result.mem').write_text(''.join(f'{v:08x}\n' for v in values),encoding='ascii')
 print('New RGB pipeline fixture',values,flush=True)
 print('Prepared 3 RGB frames: previous-frame 32x32 means + exact bilinear, partial edge tiles, first-frame default, CLOSE+DILATE; full and offset ROI')
if __name__=='__main__':main()
