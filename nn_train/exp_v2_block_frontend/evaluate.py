"""Frozen 60-original holdout audit; no retraining or parameter selection."""
from pathlib import Path
import hashlib,importlib.util,json,sys
import numpy as np
from PIL import Image,ImageDraw
from block_frontend import frontend,extract

HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[1];V2=HERE.parent/'exp_v2_spatial'
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
v2=load('v2_crop_readonly',V2/'preprocess.py');integer=load('v2_integer_readonly',V2/'integer_infer.py')
q=np.load(V2/'quantized_model.npz')
records=[r for r in json.loads((V2/'real_manifest.json').read_text())['records'] if r['split']=='test']
assert len(records)==60
all_result={}
for mode in ['native_parameterized','1920x1080_aspect_fit']:
    rows=[];preview=Image.new('RGB',(60*10,60*6),'#303030');draw=ImageDraw.Draw(preview)
    cm=np.zeros((10,10),np.int32);successful=correct=accepted=accepted_correct=first_correct=0
    for i,r in enumerate(records):
        path=Path(r['source']);assert hashlib.sha256(path.read_bytes()).hexdigest()==r['sha256']
        im=Image.open(path).convert('RGB')
        if mode!='native_parameterized':
            im.thumbnail((1920,1080),Image.Resampling.BOX)
            canvas=Image.new('RGB',(1920,1080),'white');canvas.paste(im,((1920-im.width)//2,(1080-im.height)//2));im=canvas
        rgb=np.asarray(im)
        b0,history=frontend(rgb);b1,_=frontend(rgb,history)
        cuts,boxes=extract(b1,v2.fit_canvas);first,_=extract(b0,v2.fit_canvas)
        if len(first)==1:
            fl=integer.infer(np.array(first),q);first_correct+=int(fl.argmax(1)[0]==r['label'])
        preds=[];margins=[]
        if cuts:
            logits=integer.infer(np.array(cuts),q);p,m=integer.prediction(logits);preds=p.tolist();margins=m.tolist()
        one=len(cuts)==1;successful+=one
        if one:
            prediction=preds[0];cm[r['label'],prediction]+=1
            ok=prediction==r['label'];correct+=ok
            if margins[0]>=8565:accepted+=1;accepted_correct+=ok
            thumb=Image.fromarray(cuts[0]).resize((56,56),Image.Resampling.NEAREST)
            preview.paste(thumb,((i%10)*60,(i//10)*60))
        rows.append(dict(source=str(path),sha256=r['sha256'],label=r['label'],cuts=len(cuts),boxes=boxes,predictions=preds,margins=margins))
        print(mode,i+1,'cuts',len(cuts),'label',r['label'],'pred',preds,flush=True)
    summary=dict(n=60,single_cut=successful,cut_rate=successful/60,correct=correct,accuracy=correct/60,
                 first_frame_correct=first_correct,first_frame_accuracy=first_correct/60,
                 accepted=accepted,accepted_correct=accepted_correct,accepted_accuracy=accepted_correct/accepted if accepted else None,
                 confusion=cm.tolist(),records=rows)
    all_result[mode]=summary;preview.save(HERE/('preview_'+mode+'.png'))
    (HERE/'results.json').write_text(json.dumps(all_result,indent=2),encoding='utf-8')
print(json.dumps({k:{n:v[n] for n in ['n','single_cut','correct','accuracy','first_frame_correct','accepted','accepted_correct']} for k,v in all_result.items()},indent=2))
