import copy, math
import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

def ste_round(x): return x+(torch.round(x)-x).detach()
def ste_floor(x): return x+(torch.floor(x)-x).detach()

def multiplier(ratio,bound):
    """Largest safe nonnegative shift, int32 product safe for ANY legal input."""
    for shift in range(30,-1,-1):
        m=int(round(float(ratio)*(1<<shift)))
        if m>0 and m*int(bound)<=2147483647: return m,shift
    raise ValueError('no representable int32 requantization multiplier')

class TinyCNN(nn.Module):
    def __init__(self):
        super().__init__()
        self.convs=nn.ModuleList([nn.Conv2d(1,8,3,padding=1,bias=False),nn.Conv2d(8,16,3,padding=1,bias=False),nn.Conv2d(16,16,3,padding=1,bias=False)])
        self.bns=nn.ModuleList([nn.BatchNorm2d(n) for n in (8,16,16)])
        self.fc=nn.Linear(16,10)
        self.qat=False; self.fused=False
    def forward(self,x):
        if self.qat: return self.quant_forward(x)
        for i,(conv,bn) in enumerate(zip(self.convs,self.bns)):
            x=F.relu(bn(conv(x)))
            if i<2: x=F.max_pool2d(x,2)
        return self.fc(x.mean((2,3)))
    def fuse(self):
        out=copy.deepcopy(self).eval()
        for i in range(3):
            out.convs[i]=torch.nn.utils.fuse_conv_bn_eval(out.convs[i],out.bns[i]); out.bns[i]=nn.Identity()
        out.fused=True
        return out
    def setup_qat(self,calibration):
        assert self.fused
        self.eval(); maxima=[0.,0.,0.]
        with torch.no_grad():
            for x in calibration:
                for i,conv in enumerate(self.convs):
                    x=F.relu(conv(x)); maxima[i]=max(maxima[i],float(torch.quantile(x.flatten(),0.9999)))
                    if i<2: x=F.max_pool2d(x,2)
        scales=[1/255]+[max(v,0.1)*1.15/255 for v in maxima]
        self.register_buffer('activation_scales',torch.tensor(scales))
        for i,conv in enumerate(self.convs):
            sw=conv.weight.detach().abs().flatten(1).amax(1).clamp_min(1e-8)/127
            self.register_buffer(f'ws{i}',sw)
            # Reserve generous bias range, and prove the actual exported bound again.
            bound=conv.weight[0].numel()*127*255+(1<<22)
            ms=[multiplier(scales[i]*float(s)/scales[i+1],bound) for s in sw]
            self.register_buffer(f'm{i}',torch.tensor([a for a,b in ms],dtype=torch.int32))
            self.register_buffer(f'sh{i}',torch.tensor([b for a,b in ms],dtype=torch.int32))
        self.register_buffer('wsfc',self.fc.weight.detach().abs().max().clamp_min(1e-8)/127)
        self.qat=True
    def quant_forward(self,x,trace=False):
        stages={}; x=ste_round(x/self.activation_scales[0]).clamp(0,255)
        for i,c in enumerate(self.convs):
            sw=getattr(self,f'ws{i}'); bs=self.activation_scales[i]*sw
            qw=ste_round(c.weight/sw[:,None,None,None]).clamp(-127,127)
            qb=ste_round(c.bias/bs)
            acc=F.conv2d(x,qw,qb,padding=1)
            ratio=getattr(self,f'm{i}').float()*torch.pow(2.,-getattr(self,f'sh{i}').float())
            continuous=acc*ratio[None,:,None,None]
            exact=(acc.detach().to(torch.int64)*getattr(self,f'm{i}').long()[None,:,None,None])>>getattr(self,f'sh{i}').long()[None,:,None,None]
            x=(continuous+(exact.float()-continuous).detach()).clamp(0,255)
            stages[f'conv{i+1}']=x
            if i<2:
                x=F.max_pool2d(x,2); stages[f'pool{i+1}']=x
        # Exact floor(sum/49) for sums in [0,12495], using only an int32-safe M.
        sums=x.sum((2,3)); stages['global_sum']=sums
        x=ste_floor(sums*(171197/(1<<23))).clamp(0,255); stages['global_pool']=x
        qw=ste_round(self.fc.weight/self.wsfc).clamp(-127,127)
        qb=ste_round(self.fc.bias/(self.activation_scales[3]*self.wsfc))
        logits=F.linear(x,qw,qb); stages['fc']=logits
        return stages if trace else logits*(self.activation_scales[3]*self.wsfc)

def quant_arrays(model):
    out={}; meta=dict(layers=[],pool_M=171197,pool_shift=23,input_scale=float(model.activation_scales[0]),logit_scale=float(model.activation_scales[3]*model.wsfc))
    for i,c in enumerate(model.convs):
        name=f'conv{i+1}'; sw=getattr(model,f'ws{i}').numpy()
        w=np.clip(np.rint(c.weight.detach().numpy()/sw[:,None,None,None]),-127,127).astype(np.int8)
        bias_rounded=np.rint(c.bias.detach().numpy()/(float(model.activation_scales[i])*sw))
        assert np.all(np.isfinite(bias_rounded)) and np.all(np.abs(bias_rounded)<(1<<22))
        b=bias_rounded.astype(np.int32)
        m=getattr(model,f'm{i}').numpy(); sh=getattr(model,f'sh{i}').numpy()
        bound=255*np.abs(w.astype(np.int64)).sum((1,2,3))+np.abs(b.astype(np.int64))
        assert np.all(np.abs(b.astype(np.int64))<(1<<22))
        assert np.all(bound*m.astype(np.int64)<=2147483647)
        for suffix,v in [('w',w),('b',b),('M',m),('shift',sh)]: out[name+'_'+suffix]=v
        meta['layers'].append(dict(name=name,weight_shape=list(w.shape),input_scale=float(model.activation_scales[i]),output_scale=float(model.activation_scales[i+1]),weight_scales=sw.tolist(),acc_bound=bound.tolist(),product_bound=(bound*m).tolist()))
    w=np.clip(np.rint(model.fc.weight.detach().numpy()/float(model.wsfc)),-127,127).astype(np.int8)
    bias_rounded=np.rint(model.fc.bias.detach().numpy()/(float(model.activation_scales[3])*float(model.wsfc)))
    assert np.all(np.isfinite(bias_rounded)) and np.all(np.abs(bias_rounded)<2147483647)
    b=bias_rounded.astype(np.int32)
    out['fc_w']=w; out['fc_b']=b
    bound=255*np.abs(w.astype(np.int64)).sum(1)+np.abs(b.astype(np.int64)); assert np.all(bound<=2147483647)
    assert int(bound.max())*2<=2147483647  # top1-top2 margin cannot overflow either
    meta['layers'].append(dict(name='fc',weight_shape=list(w.shape),acc_bound=bound.tolist(),weight_scale=float(model.wsfc)))
    return out,meta
