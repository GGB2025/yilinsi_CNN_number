"""Pre-training label-blind sensitivity audit, never based on predictions."""
import json
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw
from preprocess import ROOT,preprocess_rgb

def audit():
    m=json.loads((ROOT/'real_manifest.json').read_text()); data=np.load(ROOT/'real_data.npz')
    keep=np.ones(len(data['labels']),dtype=bool); exclusions=[]
    for r in m['records']:
        rgb=np.asarray(Image.open(r['source']).convert('RGB')); reasons=[]
        ref=r['bboxes'][0] if r['kept']==1 else None
        if ref is None: reasons.append('main threshold did not yield exactly one digit')
        for offset in (10,14):
            _,other=preprocess_rgb(rgb,offset)
            if other['kept']!=1: reasons.append(f'offset={offset}: {other["kept"]} candidates (paper texture or fragmentation)'); continue
            if ref:
                b=other['bboxes'][0]; inter=max(0,min(ref[2],b[2])-max(ref[0],b[0]))*max(0,min(ref[3],b[3])-max(ref[1],b[1]))
                union=(ref[2]-ref[0])*(ref[3]-ref[1])+(b[2]-b[0])*(b[3]-b[1])-inter
                if inter/max(1,union)<0.85: reasons.append(f'offset={offset}: bbox IoU below 0.85 (unstable cut)')
        r['quality_ok']=not reasons; r['quality_reasons']=reasons
        if reasons:
            keep[r['sample_indices']]=False; exclusions.append(dict(source=r['source'],label=r['label'],split=r['split'],reasons=reasons))
    np.savez_compressed(ROOT/'real_data.npz',**{k:data[k] for k in data.files if k!='quality_ok'},quality_ok=keep)
    result=dict(rule='before training; no model predictions; C=10/14 must each yield 1 bbox, IoU with C=12 >=0.85',excluded=exclusions,
                counts={s:int(np.sum((data['splits']==s)&keep)) for s in ['train','test']})
    (ROOT/'quality_exclusions.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    (ROOT/'real_manifest.json').write_text(json.dumps(m,indent=2),encoding='utf-8')
    # Full audit sheet keeps rejected tiles visible with a red border; train loader excludes them.
    canvas=Image.open(ROOT/'preview_real_28x28.png'); d=ImageDraw.Draw(canvas)
    for r in m['records']:
        if not r['quality_ok']:
            j=int(Path(r['source']).stem)-1; y=r['label']*68
            d.rectangle((80+j*58,y+12,80+j*58+55,y+67),outline='red',width=3)
            d.text((80+j*58,y+24),'DROP',fill='red')
    canvas.save(ROOT/'preview_real_28x28.png')
    print(json.dumps(result,ensure_ascii=False,indent=2),flush=True)

if __name__=='__main__': audit()
