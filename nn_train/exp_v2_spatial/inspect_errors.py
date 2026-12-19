from pathlib import Path
from PIL import Image,ImageDraw
import json,numpy as np
r=Path('nn_train/exp_v2_spatial'); v1=r.parent
err=json.loads((r/'v1_errors.json').read_text()); m=json.loads((v1/'real_manifest.json').read_text()); a=np.load(v1/'real_data.npz'); b=np.load(r/'real_data.npz')
c=Image.new('RGB',(850,7*210),'#333333'); d=ImageDraw.Draw(c)
for j,e in enumerate(err):
 rec=next(x for x in m['records'] if x['source']==e['source']); idx=rec['sample_indices'][0]; im=Image.open(e['source']); x0,y0,x1,y1=rec['bboxes'][0]; crop=im.crop((max(0,x0-20),max(0,y0-20),min(im.width,x1+20),min(im.height,y1+20))); crop.thumbnail((350,180)); c.paste(crop,(0,j*210+25)); c.paste(Image.fromarray(a['images'][idx]).resize((168,168),Image.Resampling.NEAREST),(390,j*210+25)); c.paste(Image.fromarray(b['images'][idx]).resize((168,168),Image.Resampling.NEAREST),(610,j*210+25)); d.text((0,j*210),f'{Path(e["source"]).parent.name}/{Path(e["source"]).name}: true={e["label"]}, V1={e["pred"]}, margin={e["margin"]} | photo / V1 / V2',fill='white')
c.save(r/'v1_error_visuals.png')
mask=(b['splits']=='train')&b['quality_ok']; ma=np.load(v1/'datasets/mnist.npz'); ids=np.setdiff1d(np.arange(60000),np.load(v1/'internal_validation.npz')['mnist_indices'])
print('real training foreground V1,V2 mean',np.count_nonzero(a['images'][mask],axis=(1,2)).mean(),np.count_nonzero(b['images'][mask],axis=(1,2)).mean())
