"""Two fixed stages. The real holdout is NEVER loaded by this program."""
import argparse,copy,json,random,time
from pathlib import Path
import cv2,numpy as np,torch
from torch.nn import functional as F
from preprocess import ROOT,fit_canvas
from datasets import DATA,canonical
from model import TinyCNN,quant_arrays

SEED=20261215

def augment(a,rng,real=False):
    a=a.copy()
    if not real and rng.random()<0.25:
        a=np.rot90(a,int(rng.choice([-1,1]))).copy()
    angle=rng.uniform(-15,15); shear=rng.uniform(-0.10,0.10)
    mat=cv2.getRotationMatrix2D((13.5,13.5),angle,1.0); mat[0,1]+=shear
    a=cv2.warpAffine(a,mat,(28,28),flags=cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT)
    p=rng.random()
    if p<0.45:
        kernel_size=int(rng.choice([2,3]))
        er=cv2.erode(a,np.ones((kernel_size,kernel_size),np.uint8),borderType=cv2.BORDER_CONSTANT,borderValue=0)
        if np.count_nonzero(er>=48)>=max(6,np.count_nonzero(a>=48)//6): a=er
    elif p<0.75: a=cv2.dilate(a,np.ones((2,2),np.uint8),borderType=cv2.BORDER_CONSTANT,borderValue=0)
    # Perturb foreground contrast/brightness, then mix binary and antialiased rasters.
    a=np.clip(a.astype(np.float32)*rng.uniform(0.7,1.25)+rng.uniform(-20,20),0,255).astype(np.uint8)
    threshold=int(rng.integers(40,141)); mask=a>=threshold
    if not mask.any(): mask=a>=max(1,int(a.max())//2)
    extent=int(rng.integers(18,23)); dx=int(rng.integers(-2,3)); dy=int(rng.integers(-2,3))
    binary=fit_canvas(mask,extent,dx,dy)
    if rng.random()<0.5 and mask.any():
        yy,xx=np.nonzero(mask); crop=a[yy.min():yy.max()+1,xx.min():xx.max()+1]
        h,w=crop.shape; longest=max(h,w); nh=max(1,(h*extent+longest-1)//longest); nw=max(1,(w*extent+longest-1)//longest)
        small=cv2.resize(crop,(nw,nh),interpolation=cv2.INTER_AREA)
        antialias=np.zeros((28,28),np.uint8); oy=max(0,min(28-nh,(28-nh)//2+dy)); ox=max(0,min(28-nw,(28-nw)//2+dx)); antialias[oy:oy+nh,ox:ox+nw]=small
        blend=rng.uniform(0.3,0.8); a=np.rint(binary*(1-blend)+antialias*blend).astype(np.uint8)
    else: a=binary
    if rng.random()<0.18:
        y,x=rng.integers(5,22,size=2); a[y:y+int(rng.integers(1,4)),x:x+int(rng.integers(1,4))]=0
    if rng.random()<0.25:
        for _ in range(int(rng.integers(1,4))):
            y,x=rng.integers(0,28,size=2); a[y,x]=255
    return a

def tensor(a): return torch.from_numpy(np.ascontiguousarray(a[:,None])).float()/255

@torch.no_grad()
def evaluate(model,x,y,batch=256):
    model.eval(); correct=0; loss=0
    for i in range(0,len(y),batch):
        logits=model(tensor(x[i:i+batch])); target=torch.tensor(y[i:i+batch],dtype=torch.long)
        correct+=int((logits.argmax(1)==target).sum()); loss+=float(F.cross_entropy(logits,target,reduction='sum'))
    return dict(accuracy=correct/len(y),loss=loss/len(y),n=len(y))

def main():
    parser=argparse.ArgumentParser(); parser.add_argument('--epochs-a',type=int,default=28); parser.add_argument('--epochs-b',type=int,default=16); parser.add_argument('--batch',type=int,default=256); parser.add_argument('--threads',type=int,default=4); args=parser.parse_args()
    torch.set_num_threads(args.threads); torch.manual_seed(SEED); np.random.seed(SEED); random.seed(SEED); cv2.setNumThreads(1)
    torch.use_deterministic_algorithms(True); rng=np.random.default_rng(SEED)
    raw=np.load(DATA/'mnist.npz'); valid=np.load(ROOT.parent/'internal_validation.npz')['mnist_indices']; train_ids=np.setdiff1d(np.arange(60000),valid)
    x=raw['train_x'][train_ids]; y=raw['train_y'][train_ids].astype(np.int64)
    vx=canonical(raw['train_x'][valid]); vy=raw['train_y'][valid].astype(np.int64)
    np.savez_compressed(ROOT/'internal_validation.npz',images=vx,labels=vy,mnist_indices=valid)
    # Filter BEFORE any real image is exposed to optimizer/calibration.
    real=np.load(ROOT/'real_data.npz'); mask=(real['splits']=='train')&real['quality_ok']
    rx=real['images'][mask]; ry=real['labels'][mask].astype(np.int64)
    assert len(rx)>0 and set(ry)==set(range(10))
    real_by_class=[np.flatnonzero(ry==c) for c in range(10)]
    model=TinyCNN(); history=[]; start=time.time(); best=1e9
    config=dict(seed=SEED,**vars(args),open_training=len(y),internal_validation=5000,real_training=len(ry),real_fraction=0.25,
                architecture='12/24/24; maxpool floor x3; flatten216; dropout0.15; FC10; no global pooling',
                augmentation='extent18..22; shift±2; +/-15deg; mild shear; erosion45% dilation30%; contrast0.7..1.25 brightness±20; random threshold40..140; binary/antialias50:50; open-only25% label-blind +/-90deg turns for mixed physical orientation; erase/noise',
                checkpoint_selection='internal MNIST validation loss only; no real test input or labels')
    (ROOT/'training_config.json').write_text(json.dumps(config,indent=2),encoding='utf-8')
    print('config',config,flush=True)
    for stage,epochs,lr in [('A',args.epochs_a,0.003),('B',args.epochs_b,0.00015)]:
        if stage=='B':
            model=torch.load(ROOT/'fp32_pretrained.pt',weights_only=False).eval(); fused=model.fuse()
            probe=tensor(vx[:64]); diff=float((model(probe)-fused(probe)).detach().abs().max())
            assert diff<1e-4, diff
            model=fused
            calibration=[tensor(canonical(x[:1024])[i:i+128]) for i in range(0,1024,128)]+[tensor(rx)]
            model.setup_qat(calibration); print('BN fusion max diff',diff,'scales',model.activation_scales.tolist(),flush=True)
            best=1e9
        opt=torch.optim.AdamW(model.parameters(),lr=lr,weight_decay=0.0001)
        scheduler=torch.optim.lr_scheduler.CosineAnnealingLR(opt,T_max=epochs,eta_min=lr/20)
        for epoch in range(epochs):
            model.train(); epoch_start=time.time(); order=rng.permutation(len(y)); loss_sum=0.; seen=0; real_seen=0
            open_batch=args.batch if stage=='A' else args.batch*3//4
            for i in range(0,len(order),open_batch):
                ids=order[i:i+open_batch]
                bx=[augment(x[k],rng) for k in ids]; by=y[ids]
                if stage=='B':
                    nr=max(1,len(ids)//3); classes=rng.integers(0,10,nr)
                    rid=np.array([rng.choice(real_by_class[c]) for c in classes])
                    bx.extend(augment(rx[k],rng,True) for k in rid); by=np.concatenate([by,ry[rid]]); real_seen+=nr
                inputs=tensor(np.stack(bx)); target=torch.from_numpy(by)
                opt.zero_grad(set_to_none=True); logits=model(inputs); loss=F.cross_entropy(logits,target)
                loss.backward(); torch.nn.utils.clip_grad_norm_(model.parameters(),5); opt.step()
                loss_sum+=float(loss.detach())*len(by); seen+=len(by)
            scheduler.step(); val=evaluate(model,vx,vy)
            rec=dict(stage=stage,epoch=epoch+1,train_loss=loss_sum/seen,validation=val,seconds=round(time.time()-epoch_start,2),real_fraction=real_seen/seen)
            history.append(rec); print(json.dumps(rec),flush=True)
            (ROOT/'training_history.json').write_text(json.dumps(history,indent=2),encoding='utf-8')
            if val['loss']<best:
                best=val['loss']; torch.save(model,ROOT/('fp32_pretrained.pt' if stage=='A' else 'qat_model.pt'))
        print('stage',stage,'elapsed',round(time.time()-start,1),flush=True)
    model=torch.load(ROOT/'qat_model.pt',weights_only=False).eval(); arrays,meta=quant_arrays(model)
    np.savez_compressed(ROOT/'quantized_model.npz',**arrays)
    (ROOT/'quantization.json').write_text(json.dumps(meta,indent=2),encoding='utf-8')
    fp=copy.deepcopy(model); fp.qat=False; torch.save(fp,ROOT/'fp32_finetuned.pt')
    print('training/export arrays complete',flush=True)

if __name__=='__main__': main()
