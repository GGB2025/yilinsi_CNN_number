"""Training-independent edge cases; no real test images are used here."""
import json
import numpy as np
import torch
from model import TinyCNN,quant_arrays
from integer_infer import infer,pool2
from validate_export import reference_torch,verify_integrity
from train import tensor
from preprocess import ROOT

def main():
    torch.set_num_threads(2); torch.manual_seed(123)
    model=TinyCNN().eval(); inputs=np.zeros((4,28,28),np.uint8); inputs[1]=255; inputs[2,0,0]=255; inputs[3,27,27]=255
    assert model(tensor(inputs)).shape==(4,10)
    folded=model.fuse()
    with torch.no_grad(): np.testing.assert_allclose(model(tensor(inputs)).numpy(),folded(tensor(inputs)).numpy(),atol=1e-6)
    folded.setup_qat([tensor(inputs)]); q,meta=quant_arrays(folded); folded.eval()
    actual=infer(inputs,q,trace=True); reference=reference_torch(inputs,q)
    with torch.no_grad(): fake=folded.quant_forward(tensor(inputs),trace=True)
    for n,a in actual.items(): np.testing.assert_array_equal(a,reference[n],err_msg=n)
    for n,a in fake.items(): np.testing.assert_array_equal(a.numpy().astype(np.int32),actual[n],err_msg='QAT/'+n)
    assert actual['pool3'].shape==(4,24,3,3) and actual['flatten'].shape==(4,216)
    a=np.zeros((1,1,7,7),np.int32); a[:,:,6,:]=255; a[:,:,:,6]=255
    assert not pool2(a).any(),'floor pool must ignore last row/column'
    count=verify_integrity()
    result=dict(parameter_count=sum(p.numel() for p in model.parameters()),bit_exact_zero_fullscale_corner_impulses=True,floor_7_to_3_ignores_last_row_col=True,baseline_unchanged_files=count)
    (ROOT/'contract_checks.json').write_text(json.dumps(result,indent=2),encoding='utf-8'); print(result)

if __name__=='__main__': main()
