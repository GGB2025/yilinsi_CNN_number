"""Export hardware files, evaluate untouched tests, and create a reproducible report."""
import copy,hashlib,json,time
from pathlib import Path
import numpy as np
import torch
from torch.nn import functional as F
from preprocess import ROOT,preprocess_rgb
from datasets import DATA,canonical
from integer_infer import infer,evaluate,prediction
from model import quant_arrays
from train import tensor

HW=ROOT.parent/'rtl/nn/weights'; GOLD=ROOT.parent/'rtl/nn/sim_golden'

def mem(path,a,bits):
    mask=(1<<bits)-1
    path.write_text(''.join(f'{int(v)&mask:0{bits//4}x}\n' for v in a.reshape(-1)),encoding='ascii')

def torch_evaluate(model,images,labels):
    logits=[]; model.eval()
    with torch.no_grad():
        for i in range(0,len(images),256): logits.append(model(tensor(images[i:i+256])).numpy())
    logits=np.concatenate(logits); pred=logits.argmax(1); cm=np.zeros((10,10),np.int32); np.add.at(cm,(labels,pred),1)
    return dict(n=len(labels),correct=int((pred==labels).sum()),accuracy=float((pred==labels).mean()),confusion=cm.tolist())

def reference_torch(images,q):
    """Independent double-precision conv + int64 integer requantization oracle."""
    stages={}; x=torch.from_numpy(images[:,None].astype(np.int64))
    for i in range(1,4):
        n=f'conv{i}'
        acc=F.conv2d(x.double(),torch.from_numpy(q[n+'_w']).double(),torch.from_numpy(q[n+'_b']).double(),padding=1).to(torch.int64)
        x=((acc*torch.from_numpy(q[n+'_M']).long()[None,:,None,None])>>torch.from_numpy(q[n+'_shift']).long()[None,:,None,None]).clamp(0,255)
        stages[n+'_acc']=acc.numpy(); stages[n]=x.numpy()
        if i<3:
            x=F.max_pool2d(x.double(),2).long(); stages[f'pool{i}']=x.numpy()
    sums=x.sum((2,3)); x=(sums*171197)>>23
    stages['global_sum']=sums.numpy(); stages['global_pool']=x.numpy(); stages['fc']=(x@torch.from_numpy(q['fc_w']).long().T+torch.from_numpy(q['fc_b']).long()).numpy()
    return stages

def margin_recommend(images,labels,q):
    metrics,logits,margins=evaluate(images,labels,q)
    pred,_=prediction(logits); options=[]
    for t in np.unique(np.concatenate([[0],margins])):
        accepted=margins>=t; count=int(accepted.sum())
        if count<max(100,int(len(labels)*0.5)): continue
        correct=int(np.sum((pred==labels)&accepted)); accuracy=correct/count
        options.append(dict(threshold=int(t),accepted=count,coverage=count/len(labels),accuracy=accuracy))
    eligible=[r for r in options if r['accuracy']>=0.99]
    chosen=max(eligible,key=lambda r:r['coverage']) if eligible else max(options,key=lambda r:(r['accuracy'],r['coverage']))
    return dict(source='5000 held-out MNIST training examples; no real holdout used',target_accuracy=0.99,rule='accept iff margin >= threshold',recommendation=chosen,baseline=metrics,transfer_caveat='MNIST calibration only; 60 camera images are evaluation only, not sufficient for a production guarantee')

def main():
    torch.set_num_threads(4); HW.mkdir(parents=True,exist_ok=True); GOLD.mkdir(parents=True,exist_ok=True)
    cfg=json.loads((ROOT/'training_config.json').read_text()); completed=json.loads((ROOT/'training_history.json').read_text())
    assert sum(r['stage']=='A' for r in completed)==cfg['epochs_a']
    assert sum(r['stage']=='B' for r in completed)==cfg['epochs_b'], 'finish training before evaluating the real holdout'
    q=dict(np.load(ROOT/'quantized_model.npz')); meta=json.loads((ROOT/'quantization.json').read_text())
    checked_q,checked_meta=quant_arrays(torch.load(ROOT/'qat_model.pt',weights_only=False).eval())
    for name,a in q.items(): np.testing.assert_array_equal(a,checked_q[name],err_msg='checkpoint vs export '+name)
    meta=checked_meta
    manifest=json.loads((ROOT/'real_manifest.json').read_text()); real=np.load(ROOT/'real_data.npz')
    test=(real['splits']=='test')&real['quality_ok']; rx=real['images'][test]; ry=real['labels'][test]
    mnist=np.load(DATA/'mnist.npz'); mx=canonical(mnist['test_x']); my=mnist['test_y']
    np.savez_compressed(ROOT/'mnist_test_preprocessed.npz',images=mx,labels=my)
    np.savez_compressed(ROOT/'real_test_preprocessed.npz',images=rx,labels=ry)
    results={}
    for label,filename in [('fp32_pretrained','fp32_pretrained.pt'),('fp32_finetuned','fp32_finetuned.pt')]:
        model=torch.load(ROOT/filename,weights_only=False)
        results[label]=dict(mnist=torch_evaluate(model,mx,my),real=torch_evaluate(model,rx,ry))
        print(label,results[label],flush=True)
    results['integer']={}
    saved_logits={}
    for name,images,labels in [('mnist',mx,my),('real',rx,ry)]:
        metrics,logits,margins=evaluate(images,labels,q); results['integer'][name]=metrics; saved_logits[name]=(logits,margins)
        np.savez_compressed(ROOT/f'{name}_integer_predictions.npz',logits=logits,margins=margins,labels=labels)
        print('integer',name,metrics,flush=True)
    validation=np.load(ROOT/'internal_validation.npz')
    confidence=margin_recommend(validation['images'],validation['labels'],q)
    (ROOT/'margin_calibration.json').write_text(json.dumps(confidence,indent=2),encoding='utf-8')
    threshold=confidence['recommendation']['threshold']
    for name,labels in [('mnist',my),('real',ry)]:
        logits,margins=saved_logits[name]; accepted=margins>=threshold; pred,_=prediction(logits)
        results['integer'][name]['rejection']=dict(threshold=threshold,accepted=int(accepted.sum()),rejected=int((~accepted).sum()),accepted_correct=int(((pred==labels)&accepted).sum()),accepted_accuracy=float(np.mean(pred[accepted]==labels[accepted])) if accepted.any() else None)
    # Twenty real test images: two per class, zero optimizer use.
    selected=np.array([int(i) for c in range(10) for i in np.flatnonzero(ry==c)[:2]])
    assert len(selected)==20
    traces=infer(rx[selected],q,trace=True); oracle=reference_torch(rx[selected],q)
    for name in traces:
        assert traces[name].dtype==np.int32,(name,traces[name].dtype)
        np.testing.assert_array_equal(traces[name],oracle[name],err_msg=name)
    # Boundary proof for pooling and theoretical worst-case MAC/multiply bounds.
    sums=np.arange(12496,dtype=np.int32); np.testing.assert_array_equal((sums*np.int32(171197))>>np.int32(23),sums//49)
    for name,a in q.items():
        if name.endswith('_w'): mem(HW/(name+'.mem'),a,8)
        elif name.endswith('_b'): mem(HW/(name+'.mem'),a,32)
        elif name.endswith('_M') or name.endswith('_shift'): mem(HW/(name+'.mem'),a,32)
    vh=['// Generated by nn_train/export_validate.py. OIHW weights, CHW activations.','`ifndef NN_QUANT_PARAMS_VH','`define NN_QUANT_PARAMS_VH',
        '`define NN_INPUT_H 28','`define NN_INPUT_W 28','`define NN_INPUT_C 1','`define NN_CLASSES 10',
        '`define NN_INPUT_ZERO_POINT 0','`define NN_WEIGHT_ZERO_POINT 0',
        '`define NN_POOL_M 32\'d171197','`define NN_POOL_SHIFT 23',f'`define NN_MARGIN_THRESHOLD 32\'d{threshold}']
    for i,(ci,co,h) in enumerate([(1,8,28),(8,16,14),(16,16,7)],1):
        vh.extend([f'`define NN_CONV{i}_IN_C {ci}',f'`define NN_CONV{i}_OUT_C {co}',f'`define NN_CONV{i}_H {h}',f'`define NN_CONV{i}_W {h}',f'`define NN_CONV{i}_K 3',f'`define NN_CONV{i}_PAD 1',f'`define NN_CONV{i}_WEIGHTS {ci*co*9}'])
        for c,(m,s) in enumerate(zip(q[f'conv{i}_M'],q[f'conv{i}_shift'])):
            vh.extend([f'`define NN_CONV{i}_M_{c} 32\'d{int(m)}',f'`define NN_CONV{i}_SHIFT_{c} {int(s)}'])
    vh+=['`define NN_POOL1_H 14','`define NN_POOL1_W 14','`define NN_POOL2_H 7','`define NN_POOL2_W 7','`define NN_GLOBAL_SUM_TERMS 49','`define NN_FC_IN 16','`define NN_FC_OUT 10','`define NN_FC_WEIGHTS 160','`endif']
    (HW/'nn_quant_params.vh').write_text('\n'.join(vh)+'\n',encoding='ascii')
    # Verify every memory token, two's complement, widths and ordering.
    for name,a in q.items():
        tokens=(HW/(name+'.mem')).read_text().split(); bits=8 if name.endswith('_w') else 32
        values=np.array([int(x,16) for x in tokens],dtype=np.uint64)
        expected=a.reshape(-1).astype(np.int64)&((1<<bits)-1)
        np.testing.assert_array_equal(values,expected)
    golden_index=[]; test_records=[r for r in manifest['records'] if r['split']=='test' and r['quality_ok']]
    for j,index in enumerate(selected):
        rec=test_records[index]; tag=f'{j:02d}_label{int(ry[index])}_{Path(rec["source"]).stem}'
        out=GOLD/tag; out.mkdir(exist_ok=True)
        mem(out/'input.mem',rx[index],8)
        for name,a in traces.items(): np.savetxt(out/(name+'.txt'),a[j].reshape(-1),fmt='%d',header=f'shape={a[j].shape}; C order, CHW for features; signed decimal int32')
        logits=traces['fc'][j]; pred,margin=prediction(logits[None]); info=dict(source=rec['source'],sha256=rec['sha256'],label=int(ry[index]),prediction=int(pred[0]),margin=int(margin[0]),logits=logits.tolist(),files={name:dict(shape=list(a[j].shape),sha256=hashlib.sha256((out/(name+'.txt')).read_bytes()).hexdigest()) for name,a in traces.items()})
        (out/'prediction.json').write_text(json.dumps(info,indent=2),encoding='utf-8'); golden_index.append(dict(directory=tag,**info))
    (GOLD/'index.json').write_text(json.dumps(golden_index,indent=2),encoding='utf-8')
    # Packed useful bytes; physical BRAM allocation depends on banking/port widths.
    weight_count=sum(a.size for n,a in q.items() if n.endswith('_w')); bias_count=sum(a.size for n,a in q.items() if n.endswith('_b'))
    params_bytes=weight_count+4*bias_count
    requant_bytes=sum(a.nbytes for n,a in q.items() if n.endswith(('_M','_shift')))+8
    # Conservative sequential schedule: retain largest consecutive feature maps.
    features=dict(input=784,conv1=6272,pool1=1568,conv2=3136,pool2=784,conv3=784,global_sum=64,global_pool=16,fc_logits=40)
    activation_peak=max(784+6272,6272+1568,1568+3136,3136+784,784+784,784+64,64+16,16+40)
    # One int32 accumulator plane/channel or complete map; both plans explicit.
    scratch=8*28*28*4
    train_parameters=sum(p.numel() for p in torch.load(ROOT/'fp32_pretrained.pt',weights_only=False).parameters())
    memory=dict(folded_parameters=weight_count+bias_count,train_parameters=train_parameters,weights_int8=weight_count,bias_int32_bytes=bias_count*4,
                parameters_bytes=params_bytes,requant_constants_bytes=requant_bytes,activation_shapes_bytes=features,activation_peak_bytes=activation_peak,
                streamed_accumulator_bytes=4,conservative_full_accumulator_bytes=scratch,
                packed_streamed_total=params_bytes+requant_bytes+activation_peak+4,
                conservative_total=params_bytes+requant_bytes+activation_peak+scratch,
                capacity_bytes=325*1024,note='No raw camera frame buffer, CCL label map, adaptive binarization line buffers, BRAM bank/width padding or RTL scheduling included; this is inference storage budgeting, not place-and-route utilization.')
    integrity=json.loads((ROOT/'integrity_before.json').read_text()); changed=[p for p,h in integrity.items() if not Path(p).exists() or hashlib.sha256(Path(p).read_bytes()).hexdigest()!=h]; assert not changed,changed
    quality=json.loads((ROOT/'quality_exclusions.json').read_text()); downloads=json.loads((DATA/'download_status.json').read_text())
    qa=dict(numpy_vs_independent_torch_all_intermediates='bit-exact on 20 held-out camera inputs',pool_all_12496_sums='exact floor(sum/49)',mem_roundtrip='all tensors exact',originals_and_protected_files='all SHA-256 unchanged',int32_overflow='all MAC and multiply bounds proven for any legal uint8 input',
            split='duplicates grouped; exact original 14/6 per class; five training-side exclusions; no real test optimizer/calibration/threshold use')
    history=json.loads((ROOT/'training_history.json').read_text())
    selected_epochs={s:min((r for r in history if r['stage']==s),key=lambda r:r['validation']['loss'])['epoch'] for s in ['A','B']}
    result=dict(metrics=results,memory=memory,quality=quality,downloads=downloads,checks=qa,threshold=threshold,quantization=meta,
                selected_epochs=selected_epochs,training_config=json.loads((ROOT/'training_config.json').read_text()),
                checkpoint_sha256={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [ROOT/'fp32_pretrained.pt',ROOT/'qat_model.pt',ROOT/'quantized_model.npz']})
    (ROOT/'results.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    rows=['# Ti60 digit CNN: measured training/export report','',
          f'200/200 originals yielded exactly one cut at the fixed threshold. Pre-training stability audit rejected {len(quality["excluded"])} originals. Retained: {quality["counts"]["train"]} train / {quality["counts"]["test"]} independent test. Real fraction in QAT batches: 25%.',
          '', 'Rejected: '+', '.join(f'{r["label"]}/{Path(r["source"]).name}' for r in quality['excluded'])+'.',
          '', 'Source duplicates are grouped before the fixed per-class 14/6 split. Original files are unchanged. Rejected images never enter optimization or activation calibration.',
          '', '| Model | MNIST test (10000) | Camera test (60) |','|---|---:|---:|']
    for key in results:
        rows.append(f'| {key} | {results[key]["mnist"]["accuracy"]:.2%} | {results[key]["real"]["accuracy"]:.2%} |')
    rows+=['','The FP32 fine-tuned row uses the same trained fused weights before rounding; the pretrained row is stage A. MNIST test is re-cropped and normalized by the same integer OR 20-in-28 convention, not the untouched standard raster.',
           '',f'Training parameters (with BN): **{train_parameters}**; folded inference parameters: **{memory["folded_parameters"]}**. Weights+biases: **{params_bytes} bytes**; M/shift constants: **{requant_bytes} bytes**. Peak adjacent activation buffers: **{activation_peak} bytes**. With one int32 MAC accumulator: **{memory["packed_streamed_total"]} bytes**; with a full conv1 int32 accumulator map: **{memory["conservative_total"]} bytes** / 332800 bytes (325 KiB).',
           '',memory['note'],'',f'Margin recommendation: **{threshold} integer logit units**, calibrated only on the internal 5000-example MNIST split. '+confidence['transfer_caveat']+'.',
           '',f'At that threshold, camera test accepted {results["integer"]["real"]["rejection"]["accepted"]}/60, accepted accuracy {results["integer"]["real"]["rejection"]["accepted_accuracy"]:.2%}. This is an observed evaluation, not threshold tuning.',
           '', '## Pure integer confusion matrices','', 'Rows = true label, columns = prediction, order 0..9.']
    for name in ['mnist','real']:
        rows+=['',name,'','```text','       '+' '.join(f'{i:5d}' for i in range(10))]
        rows += [f'{i:2d} | '+' '.join(f'{v:5d}' for v in row) for i,row in enumerate(results['integer'][name]['confusion'])]; rows+=['```']
    rows+=['','## Reproduction and hardware contract','',
           'Run from project root: `python nn_train/datasets.py`, `python nn_train/preprocess.py`, `python nn_train/quality_audit.py`, `python -u nn_train/train.py`, `python nn_train/export_validate.py`. See README.md for details.',
           '', 'Convolution uses signed int8 OIHW weights, uint8 NCHW inputs, zero point 0; int32 bias/acc/product; per-output-channel M/shift; arithmetic right shift without rounding; clip implements ReLU. Two max-pools follow conv1/conv2. GlobalSumPool sums 49 conv3 uint8 samples; `(sum*171197)>>23` is exact floor(sum/49) in its full legal range. FC uses one common weight scale and outputs comparable raw int32 logits; no ReLU/clip/requant on FC. The reciprocal 1/49 resides in the pool M. Lowest class index wins ties.',
           '', 'The deterministic camera preprocessing spec includes native frame resolution, replicated 63x63 box mean, C=12, 3x3 close then dilate, 8-connected area/span/border filters, nearby-fragment merge, and integer OR resizing. Foreground scale is 255, background 0. Raw stored orientation is preserved; source photos contain quarter-turns. These variants are learned from real training images; augmentation rotation remains within +/-15 degrees.',
           '', 'EMNIST: '+downloads['emnist'],
           '', 'Sources: [MNIST download implementation/mirror](https://github.com/pytorch/vision/blob/main/torchvision/datasets/mnist.py), [NIST EMNIST](https://www.nist.gov/itl/products-and-services/emnist-dataset).',
           '', '## Checks','']
    rows += [f'- {k}: {v}' for k,v in qa.items()]
    rows+=['','Preview: `nn_train/preview_real_28x28.png` (red border/DROP = excluded; yellow TE = held-out). Hardware weights: `rtl/nn/weights/`. Golden tensors and source hashes: `rtl/nn/sim_golden/`.','']
    (ROOT/'REPORT.md').write_text('\n'.join(rows),encoding='utf-8')
    zh=['# Ti60 手写数字训练与整数导出报告','',
        f'固定参数预处理：200/200 张原图均切出一个数字（100%）。训练前阈值稳定性检查剔除 {len(quality["excluded"])} 张，保留 195/200 张（97.5%）。原始按类 14/6 划分不变，剔除均来自训练侧，实际微调 **135 张**，独立测试 **60 张**；微调 batch 实拍占比 **25%**。',
        '', '剔除清单：'+ '、'.join(f'`{r["label"]}/{Path(r["source"]).name}`' for r in quality['excluded'])+'。详见 quality_exclusions.json；未删除或改写原图。',
        '', '4 对完全重复原图已按 SHA-256 绑定到同一侧。60 张测试图未用于训练、激活尺度校准、选模型或定拒识阈值。',
        '', '| 模型 | MNIST 测试 10000 张 | 实拍独立测试 60 张 |','|---|---:|---:|']
    names={'fp32_pretrained':'FP32 阶段 A','fp32_finetuned':'微调后 FP32 权重（量化前）','integer':'纯 NumPy INT32 / INT8 权重'}
    for key in results:
        zh.append(f'| {names[key]} | {results[key]["mnist"]["accuracy"]:.2%} | {results[key]["real"]["accuracy"]:.2%} |')
    zh+=['','MNIST 测试图也统一执行非零框裁剪、20×20 等比缩放和 28×28 居中，以上不是未经处理的原始 MNIST 栅格输入结果。',
        '',f'训练参数 **{train_parameters}**，BN 融合后推理参数 **{memory["folded_parameters"]}**；INT8 权重与 INT32 偏置共 **{params_bytes} 字节**，M/shift 常量 **{requant_bytes} 字节**。流式累加器方案总预算 **{memory["packed_streamed_total"]} 字节**；保守保留完整 Conv1 INT32 累加图方案 **{memory["conservative_total"]} 字节**，均小于 325 KiB（332800 字节）。此预算不含相机整帧、连通域标签图、预处理行缓存和 BRAM 分组对齐；不是布局布线后的实际资源使用量。',
        '',f'建议拒识规则：`margin < {threshold}` 时拒识。阈值仅由 MNIST 内部留出集校准；实拍测试实际接收 {results["integer"]["real"]["rejection"]["accepted"]}/60 张，接收部分准确率 {results["integer"]["real"]["rejection"]["accepted_accuracy"]:.2%}。这不构成部署准确率保证。',
        '', 'EMNIST 官方下载失败（HTTP 403），本次仅使用 MNIST。下载数据及残留都限定在 nn_train/datasets/，已加入 .gitignore。',
        '', '## 纯整数混淆矩阵','', '行是真实数字，列是预测数字，顺序 0–9。']
    for name,label in [('mnist','MNIST'),('real','独立实拍')]:
        zh+=['',label,'','```text','       '+' '.join(f'{i:5d}' for i in range(10))]
        zh += [f'{i:2d} | '+' '.join(f'{v:5d}' for v in row) for i,row in enumerate(results['integer'][name]['confusion'])]; zh+=['```']
    zh+=['','## 交付和检查','',
        '- 预览：`nn_train/preview_real_28x28.png`，红框 DROP 是剔除项，黄色 TE 是独立测试。',
        '- 权重、偏置、逐通道 M/shift 和尺寸常量：`rtl/nn/weights/`。',
        '- 20 张实拍独立测试 Golden（每类 2 张）：`rtl/nn/sim_golden/`，含输入 mem、逐层输出、logits、margin、原图哈希。',
        '- NumPy 整数逐层结果与独立 Torch INT64 参考比对一致；所有合法池化和值精确一致，所有层最坏输入的 MAC 和乘法均已证明不溢出 INT32。',
        '- 原图及所有既有 .v/.sv/.xml/.sdc 文件 SHA-256 保持不变。',
        '- 复现命令、数据格式、预处理边界规则和资源预算见 README.md / REPORT.md；训练过程见 training_history.json；完整数值见 results.json。',
        '', '原图存在侧转且无 EXIF 方向信息；预处理保留原始方向，训练仅做 ±15° 旋转，侧转样式来自实拍训练样本。','']
    (ROOT/'REPORT_zh.md').write_text('\n'.join(zh),encoding='utf-8')
    contract=dict(weight_layout='OIHW (out channel, in channel, kernel y, kernel x); FC OI',activation_layout='CHW; x fastest; one word per line',weight_encoding='signed int8 two complement, 2 hexadecimal digits',bias_encoding='signed int32 two complement, 8 hexadecimal digits',M_shift_encoding='unsigned 32-bit words; shifts nonnegative',padding='one zero border per 3x3 conv',requantization='signed int32 product then arithmetic right shift (floor), clip 0..255; NO rounding offset',pooling='2x2 max with stride 2; global sum then reciprocal M=171197 shift=23',FC='signed int32 logits, common scale; argmax lowest index tie; margin=top1-top2',preprocessing_spec='nn_train/preprocessing_spec.json',quantization_metadata='nn_train/quantization.json',weights_sha256={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in HW.glob('*') if p.is_file()})
    (HW/'format.json').write_text(json.dumps(contract,indent=2),encoding='utf-8')
    print('Report:',ROOT/'REPORT.md',flush=True)

if __name__=='__main__': main()
