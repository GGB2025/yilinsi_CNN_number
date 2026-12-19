import json
from pathlib import Path
from PIL import Image,ImageDraw
import numpy as np
m=json.load(open('nn_train/real_manifest.json')); data=np.load('nn_train/real_data.npz'); keys=[(3,3),(3,8),(5,1),(5,2),(7,3),(7,5),(7,9),(7,11),(8,17),(9,4),(0,19),(0,20)]
c=Image.new('RGB',(720,240*len(keys)),'#333333'); d=ImageDraw.Draw(c)
for j,(cl,n) in enumerate(keys):
 r=next(r for r in m['records'] if r['label']==cl and Path(r['source']).stem==str(n)); im=Image.open(r['source']); x0,y0,x1,y1=r['bboxes'][0]; p=im.crop((max(0,x0-80),max(0,y0-80),min(im.width,x1+80),min(im.height,y1+80))); p.thumbnail((400,220)); c.paste(p,(0,j*240+20)); cut=Image.fromarray(data['images'][r['sample_indices'][0]]).resize((196,196)); c.paste(cut,(440,j*240+20)); d.text((0,j*240),f'{cl}/{n}.jpg',fill='white')
c.save('nn_train/quality_inspection.jpg')
