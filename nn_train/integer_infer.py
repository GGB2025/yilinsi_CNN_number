"""Standalone bit-exact inference: NumPy int32 ONLY in numerical model path.

No torch import, floats, division, int64, BLAS floating point, or nonlinear library
operators. conv is cross-correlation; zero pad; OIHW weights; NCHW activations.
Argmax ties select lowest index. Negative right shifts are arithmetic/floor.
"""
import argparse,json
from pathlib import Path
import numpy as np

def conv3(x,w,b):
    x=x.astype(np.int32,copy=False); w=w.astype(np.int32,copy=False)
    n,ci,h,width=x.shape; co=w.shape[0]
    padded=np.pad(x,((0,0),(0,0),(1,1),(1,1)),constant_values=0)
    # No reduction defaults (which might promote int32 to int64).
    acc=np.zeros((n,h,width,co),dtype=np.int32)
    for ky in range(3):
        for kx in range(3):
            pixels=np.ascontiguousarray(padded[:,:,ky:ky+h,kx:kx+width].transpose(0,2,3,1))
            acc+=pixels @ np.ascontiguousarray(w[:,:,ky,kx].T)
    acc+=b.astype(np.int32)
    return acc.transpose(0,3,1,2)

def pool2(x):
    return np.maximum(np.maximum(x[:,:,0::2,0::2],x[:,:,0::2,1::2]),np.maximum(x[:,:,1::2,0::2],x[:,:,1::2,1::2]))

def infer(images,q,trace=False):
    x=np.asarray(images,dtype=np.int32)
    if x.ndim==3: x=x[:,None]
    stages={}
    for i in range(1,4):
        name=f'conv{i}'; acc=conv3(x,q[name+'_w'],q[name+'_b'])
        product=acc*q[name+'_M'][None,:,None,None]
        x=np.clip(np.right_shift(product,q[name+'_shift'][None,:,None,None]),np.int32(0),np.int32(255)).astype(np.int32)
        if trace: stages[name+'_acc']=acc; stages[name]=x.copy()
        if i<3:
            x=pool2(x)
            if trace: stages[f'pool{i}']=x.copy()
    sums=x.sum((2,3),dtype=np.int32)
    x=np.right_shift(sums*np.int32(171197),np.int32(23)).astype(np.int32)
    logits=x@q['fc_w'].astype(np.int32).T+q['fc_b']
    if trace: stages['global_sum']=sums; stages['global_pool']=x; stages['fc']=logits
    return stages if trace else logits

def prediction(logits):
    ordered=np.sort(logits,axis=1)
    return np.argmax(logits,axis=1).astype(np.int32),ordered[:,-1]-ordered[:,-2]

def evaluate(images,labels,q,batch=64):
    logits=np.concatenate([infer(images[i:i+batch],q) for i in range(0,len(labels),batch)])
    pred,margin=prediction(logits); cm=np.zeros((10,10),np.int32)
    np.add.at(cm,(labels,pred),np.int32(1))
    # Metrics/report formatting may use Python float; inference above never does.
    return dict(n=len(labels),correct=int(np.sum(pred==labels)),accuracy=float(np.mean(pred==labels)),confusion=cm.tolist()),logits,margin

if __name__=='__main__':
    p=argparse.ArgumentParser(); p.add_argument('--model',type=Path,default=Path(__file__).parent/'quantized_model.npz'); p.add_argument('--data',type=Path,required=True); p.add_argument('--output',type=Path,required=True); a=p.parse_args()
    q=np.load(a.model); data=np.load(a.data); result,logits,margin=evaluate(data['images'],data['labels'],q)
    a.output.write_text(json.dumps(result,indent=2),encoding='utf-8'); print(result)
