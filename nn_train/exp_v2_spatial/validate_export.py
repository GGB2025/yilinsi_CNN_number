"""Final evaluation and proof checks. Team builds export candidates only."""
import ast,csv,hashlib,json,sys
from pathlib import Path
import numpy as np
import torch
from torch.nn import functional as F
from PIL import Image
from preprocess import ROOT,preprocess_rgb
from datasets import DATA,canonical
from model import quant_arrays
from train import tensor
from integer_infer import infer,evaluate,prediction,conv3,pool2

V1=ROOT.parent; PROJECT=V1.parent

def dump(path,obj): path.write_text(json.dumps(obj,ensure_ascii=False,indent=2),encoding='utf-8')
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def mem(path,a,bits): path.write_text(''.join(f'{int(v)&((1<<bits)-1):0{bits//4}x}\n' for v in a.reshape(-1)),encoding='ascii')

def verify_integrity(allow_hardware=False):
    baseline=json.loads((ROOT/'baseline_integrity.json').read_text(encoding='utf-8')); changed=[]
    for p,h in baseline.items():
        file=PROJECT/p
        if allow_hardware and PROJECT/'rtl/nn' in file.parents: continue
        if not file.exists() or sha(file)!=h: changed.append(p)
    assert not changed,changed
    return len(baseline)

@torch.no_grad()
def torch_metrics(model,x,y):
    model.eval(); logits=np.concatenate([model(tensor(x[i:i+256])).numpy() for i in range(0,len(y),256)])
    pred=logits.argmax(1); cm=np.zeros((10,10),np.int32); np.add.at(cm,(y,pred),1)
    return dict(n=len(y),correct=int((pred==y).sum()),accuracy=float((pred==y).mean()),confusion=cm.tolist()),logits

def reference_torch(images,q):
    stages={}; x=torch.from_numpy(images[:,None].astype(np.int64))
    for i in range(1,4):
        n=f'conv{i}'; acc=F.conv2d(x.double(),torch.from_numpy(q[n+'_w']).double(),torch.from_numpy(q[n+'_b']).double(),padding=1).long()
        x=((acc*torch.from_numpy(q[n+'_M']).long()[None,:,None,None])>>torch.from_numpy(q[n+'_shift']).long()[None,:,None,None]).clamp(0,255)
        stages[n+'_acc']=acc.numpy(); stages[n]=x.numpy()
        x=F.max_pool2d(x.double(),2,ceil_mode=False).long(); stages[f'pool{i}']=x.numpy()
    x=x.reshape(x.shape[0],216); stages['flatten']=x.numpy()
    stages['fc']=(x@torch.from_numpy(q['fc_w']).long().T+torch.from_numpy(q['fc_b']).long()).numpy()
    return stages

def bit_checks(images,q,model,label):
    for i in range(0,len(images),64):
        actual=infer(images[i:i+64],q,trace=True); reference=reference_torch(images[i:i+64],q)
        with torch.no_grad(): fake=model.quant_forward(tensor(images[i:i+64]),trace=True)
        for name,a in actual.items():
            assert a.dtype==np.int32,(name,a.dtype)
            np.testing.assert_array_equal(a,reference[name],err_msg=label+'/'+name)
        for name,t in fake.items(): np.testing.assert_array_equal(t.numpy().astype(np.int32),actual[name],err_msg='QAT/'+label+'/'+name)
    print('bit exact all layers',label,len(images),flush=True)

def calibrate_margin(q):
    d=np.load(ROOT/'internal_validation.npz'); metrics,logits,margins=evaluate(d['images'],d['labels'],q)
    pred,_=prediction(logits); best=None
    for t in np.unique(np.concatenate([[0],margins])):
        ok=margins>=t; n=int(ok.sum())
        if n<2500: continue
        accuracy=float(np.mean(pred[ok]==d['labels'][ok]))
        if accuracy>=0.995:
            best=dict(threshold=int(t),accepted=n,coverage=n/5000,accuracy=accuracy,target_accuracy=0.995); break
    if best is None:
        best=dict(threshold=0,accepted=5000,coverage=1.0,accuracy=metrics['accuracy'],target_accuracy=0.995,target_not_reached=True)
    return dict(source='V1-identical 5000-example internal MNIST holdout; never real test',recommendation=best)

def hardware_candidate(q,meta,rx,ry,records,threshold):
    base=ROOT/'hardware_candidate'; weights=base/'weights'; gold=base/'sim_golden'
    weights.mkdir(parents=True,exist_ok=True); gold.mkdir(exist_ok=True)
    for name,a in q.items():
        bits=8 if name.endswith('_w') else 32; mem(weights/(name+'.mem'),a,bits)
        tokens=np.array([int(v,16) for v in (weights/(name+'.mem')).read_text().split()],np.uint64)
        np.testing.assert_array_equal(tokens,a.reshape(-1).astype(np.int64)&((1<<bits)-1))
    vh=['// V2 spatial model. OIHW weights; CHW activations; floor MaxPool x3.','`ifndef NN_QUANT_PARAMS_VH','`define NN_QUANT_PARAMS_VH',
        '`define NN_MODEL_VERSION 2','`define NN_INPUT_H 28','`define NN_INPUT_W 28','`define NN_INPUT_C 1','`define NN_CLASSES 10',
        '`define NN_INPUT_ZERO_POINT 0','`define NN_WEIGHT_ZERO_POINT 0','`define NN_FLATTEN_DIM 216','`define NN_FC_IN 216','`define NN_FC_OUT 10','`define NN_FC_WEIGHTS 2160',f'`define NN_MARGIN_THRESHOLD 32\'d{threshold}']
    for i,(ci,co,h,ph) in enumerate([(1,12,28,14),(12,24,14,7),(24,24,7,3)],1):
        for key,val in [('IN_C',ci),('OUT_C',co),('H',h),('W',h),('K',3),('PAD',1),('WEIGHTS',ci*co*9)]: vh.append(f'`define NN_CONV{i}_{key} {val}')
        vh.extend([f'`define NN_POOL{i}_H {ph}',f'`define NN_POOL{i}_W {ph}',f'`define NN_POOL{i}_FLOOR 1'])
        for c,(m,s) in enumerate(zip(q[f'conv{i}_M'],q[f'conv{i}_shift'])): vh.extend([f'`define NN_CONV{i}_M_{c} 32\'d{int(m)}',f'`define NN_CONV{i}_SHIFT_{c} {int(s)}'])
    vh+=['`endif']; (weights/'nn_quant_params.vh').write_text('\n'.join(vh)+'\n',encoding='ascii')
    contract=dict(version=2,architecture=meta['architecture'],weights='OIHW, FC OI; signed int8 2-hex-digit two complement',bias='int32 8-hex-digit two complement',activation='uint8 CHW, x fastest; zero point0',requant='signed int32 acc*M, arithmetic shift (floor), clip0..255; per-channel M/shift; no rounding offset',pool='2x2 stride2 FLOOR, including 7x7 ->3x3; row6/col6 discarded',flatten='24x3x3 CHW ->216; no global average/sum, no reciprocal constants',fc='raw signed int32 comparable common-scale logits; argmax lowest-index tie; margin top1-top2',dropout='training-only 0.15; absent at inference',preprocessing='nn_train/exp_v2_spatial/preprocessing_spec.json',quantization='nn_train/exp_v2_spatial/quantization.json')
    dump(weights/'format.json',contract)
    # Use exactly the V1 20 original sources for direct simulation comparisons.
    v1index=json.loads((PROJECT/'rtl/nn/sim_golden/index.json').read_text(encoding='utf-8'))
    selected=[next(i for i,r in enumerate(records) if r['sha256']==item['sha256'] and Path(r['source']).parts[-2:]==Path(item['source'].replace(chr(92),'/')).parts[-2:]) for item in v1index]
    assert len(selected)==20 and all(sum(ry[selected]==c)==2 for c in range(10))
    traces=infer(rx[selected],q,trace=True); index=[]
    for j,k in enumerate(selected):
        rec=records[k]; tag=f'{j:02d}_label{int(ry[k])}_{Path(rec["source"]).stem}'; folder=gold/tag; folder.mkdir(exist_ok=True)
        mem(folder/'input.mem',rx[k],8)
        readback=np.array([int(v,16) for v in (folder/'input.mem').read_text().split()],np.int32).reshape(1,28,28)
        recomputed=infer(readback,q,trace=True)
        for name,a in traces.items():
            np.savetxt(folder/(name+'.txt'),a[j].reshape(-1),fmt='%d',header=f'shape={a[j].shape}; CHW/C order; signed int32 decimal')
            np.testing.assert_array_equal(np.loadtxt(folder/(name+'.txt'),dtype=np.int32).reshape(a[j].shape),recomputed[name][0])
        pred,margin=prediction(traces['fc'][j:j+1])
        info=dict(source=rec['source'],sha256=rec['sha256'],label=int(ry[k]),prediction=int(pred[0]),margin=int(margin[0]),logits=traces['fc'][j].tolist(),files={name:dict(shape=list(a[j].shape),sha256=sha(folder/(name+'.txt'))) for name,a in traces.items()})
        dump(folder/'prediction.json',info); index.append(dict(directory=tag,**info))
    dump(gold/'index.json',index)
    dump(base/'artifact_hashes.json',{str(p.relative_to(base)):sha(p) for p in base.rglob('*') if p.is_file()})
    return base

def promote(candidate,gate):
    # Team runs are isolated. Inspect the gate and review generated files in a PR.
    verify_integrity()
    return "Candidate only. No files in rtl/nn were replaced."


def main():
    if not ROOT.name.startswith('run_'):
        raise SystemExit('Use nn_train/exp_v2_spatial/reproduce.py to create an isolated run.')
    torch.set_num_threads(4); verify_integrity()
    cfg=json.loads((ROOT/'training_config.json').read_text(encoding='utf-8')); history=json.loads((ROOT/'training_history.json').read_text(encoding='utf-8'))
    for s in ['A','B']: assert sum(h['stage']==s for h in history)==cfg['epochs_'+s.lower()]
    assert all(.20<=h['real_fraction']<=.30 for h in history if h['stage']=='B')
    model=torch.load(ROOT/'qat_model.pt',weights_only=False).eval(); q,meta=quant_arrays(model)
    saved=dict(np.load(ROOT/'quantized_model.npz'))
    for n in q: np.testing.assert_array_equal(q[n],saved[n])
    dump(ROOT/'quantization.json',meta)
    manifest=json.loads((ROOT/'real_manifest.json').read_text(encoding='utf-8')); v1manifest=json.loads((V1/'real_manifest.json').read_text(encoding='utf-8'))
    for a,b in zip(manifest['records'],v1manifest['records']):
        assert (a['sha256'],a['source'],a['split'],a['quality_ok'])==(b['sha256'],b['source'],b['split'],b['quality_ok'])
    train_hash={r['sha256'] for r in manifest['records'] if r['split']=='train'}; test_hash={r['sha256'] for r in manifest['records'] if r['split']=='test'}; assert not train_hash&test_hash
    real=np.load(ROOT/'real_data.npz'); mask=(real['splits']=='test')&real['quality_ok']; rx=real['images'][mask]; ry=real['labels'][mask]; assert len(ry)==60
    records=[r for r in manifest['records'] if r['split']=='test' and r['quality_ok']]
    raw=np.load(DATA/'mnist.npz'); mx=canonical(raw['test_x']); my=raw['test_y']
    np.testing.assert_array_equal(mx,np.load(V1/'mnist_test_preprocessed.npz')['images'])
    np.testing.assert_array_equal(np.load(ROOT/'internal_validation.npz')['mnist_indices'],np.load(V1/'internal_validation.npz')['mnist_indices'])
    for name,x,y in [('mnist',mx,my),('real',rx,ry)]: np.savez_compressed(ROOT/(name+'_test_preprocessed.npz'),images=x,labels=y)
    # Independent oracle/QAT equivalence on ALL 10060 test inputs, every layer.
    bit_checks(rx,q,model,'real'); bit_checks(mx,q,model,'mnist')
    # Explicit odd-size floor pooling and independent scalar conv border tests.
    a=np.arange(49,dtype=np.int32).reshape(1,1,7,7); expected=np.array([[[[8,10,12],[22,24,26],[36,38,40]]]],np.int32); np.testing.assert_array_equal(pool2(a),expected)
    xx=np.arange(20,dtype=np.int32).reshape(1,1,4,5); ww=np.array([[[[-1,2,3],[4,-5,6],[7,8,-9]]]],np.int32); bb=np.array([-13],np.int32)
    ref=F.conv2d(torch.from_numpy(xx).double(),torch.from_numpy(ww).double(),torch.from_numpy(bb).double(),padding=1).numpy().astype(np.int32); np.testing.assert_array_equal(conv3(xx,ww,bb),ref)
    tree=ast.parse((ROOT/'integer_infer.py').read_text()); functions=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in ['conv3','pool2','infer','prediction']]
    assert not any(isinstance(n,ast.Constant) and isinstance(n.value,float) for f in functions for n in ast.walk(f))
    assert not any(isinstance(n,ast.Attribute) and n.attr in ['int64','float64','float32'] for f in functions for n in ast.walk(f))
    checks=dict(all_10060_inputs_every_layer_numpy_torch_int64_qat='bit-exact',floor_pool_7_to_3='passed',MAC_product_margin_int32='proven worst-case bounds per output in quantization.json',split_duplicates_exclusions='identical V1;135 train/60 test;no test optimizer/calibration/threshold use',integrity='V1 originals and protected files unchanged',pure_numpy='inference activations and arithmetic int32, weights int8; no torch/float/int64',candidate_mem_golden_roundtrip='passed')
    metrics={}
    for name,file in [('fp32_pretrained','fp32_pretrained.pt'),('fp32_finetuned','fp32_finetuned.pt')]:
        fp=torch.load(ROOT/file,weights_only=False)
        metrics[name]={}
        for label,x,y in [('mnist',mx,my),('real',rx,ry)]:
            result,logits=torch_metrics(fp,x,y); metrics[name][label]=result; np.savez_compressed(ROOT/(name+'_'+label+'_predictions.npz'),logits=logits,labels=y)
        print(name,metrics[name],flush=True)
    metrics['integer']={}; margin=calibrate_margin(q); threshold=margin['recommendation']['threshold']; dump(ROOT/'margin_calibration.json',margin)
    for label,x,y in [('mnist',mx,my),('real',rx,ry)]:
        result,logits,margins=evaluate(x,y,q); pred,_=prediction(logits); accepted=margins>=threshold
        result['rejection']=dict(threshold=threshold,accepted=int(accepted.sum()),rejected=int((~accepted).sum()),accepted_correct=int(((pred==y)&accepted).sum()),accepted_accuracy=float((pred[accepted]==y[accepted]).mean()) if accepted.any() else None)
        metrics['integer'][label]=result; np.savez_compressed(ROOT/(label+'_integer_predictions.npz'),logits=logits,margins=margins,labels=y); print('integer',label,result,flush=True)
        if label=='real':
            v1predictions=np.load(V1/'real_integer_predictions.npz'); v1pred=v1predictions['logits'].argmax(1)
            with (ROOT/'real_error_comparison.csv').open('w',encoding='utf-8-sig',newline='') as f:
                writer=csv.writer(f); writer.writerow(['source','true','v1_pred','v1_margin','v2_pred','v2_margin','v1_correct','v2_correct'])
                for i,r in enumerate(records): writer.writerow([r['source'],int(y[i]),int(v1pred[i]),int(v1predictions['margins'][i]),int(pred[i]),int(margins[i]),bool(v1pred[i]==y[i]),bool(pred[i]==y[i])])
    candidate=hardware_candidate(q,meta,rx,ry,records,threshold)
    weight_bytes=sum(a.nbytes for n,a in q.items() if n.endswith('_w')); bias_bytes=sum(a.nbytes for n,a in q.items() if n.endswith('_b')); constants=sum(a.nbytes for n,a in q.items() if n.endswith(('_M','_shift')))
    features=dict(input=784,conv1=12*28*28,pool1=12*14*14,conv2=24*14*14,pool2=24*7*7,conv3=24*7*7,pool3=24*3*3,flatten=216,logits=40)
    peak=12*28*28+12*14*14; scratch=12*28*28*4
    memory=dict(train_parameters=sum(p.numel() for p in torch.load(ROOT/'fp32_pretrained.pt',weights_only=False).parameters()),folded_parameters=sum(a.size for n,a in q.items() if n.endswith(('_w','_b'))),weights_int8_bytes=weight_bytes,bias_int32_bytes=bias_bytes,constants_bytes=constants,activation_bytes=features,peak_live_activation_bytes=peak,streamed_total=weight_bytes+bias_bytes+constants+peak+4,conservative_total=weight_bytes+bias_bytes+constants+peak+scratch,capacity_bytes=325*1024,excludes='camera frame/CCL labels/preprocessing line buffers and physical BRAM banking/alignment; not place-and-route usage')
    assert memory['conservative_total']<memory['capacity_bytes']
    baseline=json.loads((V1/'results.json').read_text(encoding='utf-8')); policy=json.loads((ROOT/'gate_policy.json').read_text(encoding='utf-8'))
    gates={label:metrics['integer'][label]['correct']>=baseline['metrics']['integer'][label]['correct']+policy[label+'_min_additional_correct'] for label in ['mnist','real']}
    gate=dict(policy=policy,accuracy_gates=gates,checks_passed=True,passed=all(gates.values()),delta_correct={label:metrics['integer'][label]['correct']-baseline['metrics']['integer'][label]['correct'] for label in ['mnist','real']})
    status=promote(candidate,gate); gate['hardware_status']=status; dump(ROOT/'promotion_decision.json',gate)
    dump(ROOT/'verification.json',checks)
    import cv2,platform
    dump(ROOT/'environment.json',dict(python=sys.version,torch=torch.__version__,numpy=np.__version__,opencv=cv2.__version__,platform=platform.platform(),cuda=torch.cuda.is_available()))
    result=dict(metrics=metrics,memory=memory,verification=checks,gate=gate,selected_epochs={s:min((h for h in history if h['stage']==s),key=lambda h:h['validation']['loss'])['epoch'] for s in ['A','B']},v1_metrics=baseline['metrics'],training_config=cfg,checkpoint_hashes={p.name:sha(p) for p in ROOT.glob('*.pt')})
    dump(ROOT/'results.json',result)
    report(result,margin)
    print(status,flush=True)

def report(result,margin):
    m=result['metrics']; old=result['v1_metrics']; mem=result['memory']; gate=result['gate']; orient=json.loads((ROOT/'orientation_analysis.json').read_text(encoding='utf-8'))
    rows=['# V2 空间保留型 CNN 实验报告','',gate['hardware_status'],'',
          'V1 文件与原图均保持不变。原始每类 14/6、重复 SHA-256 绑定及 5 张坏图排除完全沿用 V1：实际微调 135 张，独立测试 60 张。QAT batch 实拍占比约 25%。MNIST 55000 张训练、相同 5000 张内部留出；EMNIST 沿用 V1 官方下载 403 记录，本实验仅用 MNIST。',
          '', '## V1 与 V2 准确率','', '| 版本 / 模型 | MNIST 10000 | 实拍独立 60 |','|---|---:|---:|']
    names={'fp32_pretrained':'阶段 A FP32（训练未见实拍）','fp32_finetuned':'微调后 FP32 权重（量化前）','integer':'纯整数 INT8 权重 / INT32 推理'}
    for version,metrics in [('V1',old),('V2',m)]:
        for key in names: rows.append(f'| {version} {names[key]} | {metrics[key]["mnist"]["accuracy"]:.2%} ({metrics[key]["mnist"]["correct"]}/10000) | {metrics[key]["real"]["accuracy"]:.2%} ({metrics[key]["real"]["correct"]}/60) |')
    phase_delta=(m['fp32_pretrained']['real']['accuracy']-old['fp32_pretrained']['real']['accuracy'])*100
    rows+=['',f'阶段 A 实拍变化：{phase_delta:+.2f} 个百分点。'+('实现了阶段 A 域迁移提升。' if phase_delta>0 else '未实现阶段 A 域迁移提升，按实测如实记录。'),
           '', '微调 FP32 行是同一 QAT 训练得到的融合权重在舍入前的浮点推理，不是另外训练的 FP32 微调分支。MNIST 测试均执行相同 20-in-28 二值 OR 归一化。实拍 V2 使用预先固定的尺寸自适应膨胀，因此本实验同时改变网络与预处理，不能将增益单独归因于空间结构。',
           '', '## 方向与输入处理','',f'固定统一旋转 **0°**。纯像素几何出现 {orient["vertical_evidence_count"]} 张近竖直强主轴与 {orient["horizontal_suspect_count"]} 张疑似近水平样本，且分辨率混杂、EXIF 均缺失。没有可靠的全批统一旋转证据。疑似文件及全部分辨率/几何测量见 error_analysis.md 和 original_geometry.csv；没有使用测试标签反推方向。',
           '', '实拍固定处理：继承 V1 灰度、自适应阈值、3×3 闭运算/膨胀和 CCL 过滤；提取框后将前景 ROI 四边补零，最长边 ≥200 原始像素时额外 3×3 膨胀 2 次，否则 1 次，再统一 OR 缩放到 20×20 内、居中 28×28。训练/测试应用相同规则，不改变原图。',
           '', '在线增强：腐蚀尝试 45%（2×2/3×3，若前景近乎消失则回退）、膨胀 30%、其余 25%；±15° 微旋转、轻仿射剪切、18–22 目标尺寸、±2 平移；前景对比度 0.7–1.25、亮度 ±20、阈值 40–140；50% 二值/50% 二值与抗锯齿灰度混合，并加擦除与孤立噪点。开源训练图预设 25% 概率做与标签无关的 ±90° 侧转以覆盖混杂拍摄方向；测试没有随机变换。',
           '', '## 网络与训练','', 'Conv(1→12)-BN-ReLU-MaxPool；Conv(12→24)-BN-ReLU-MaxPool；Conv(24→24)-BN-ReLU-MaxPool(floor)；CHW Flatten216；Dropout0.15（训练期）；FC216→10。全部 3×3/pad1，池化 2×2/stride2。第三池化明确 7→3，丢弃末行末列；无全局平均/求和池化。',
           '',f'阶段 A {result["training_config"]["epochs_a"]} epochs、AdamW 初始 LR0.003；BN 融合后阶段 B {result["training_config"]["epochs_b"]} epochs、LR0.00015、余弦退火。仅用内部 MNIST 留出损失选 epoch：{result["selected_epochs"]}。实拍测试未用于优化、尺度校准、选 epoch 或 margin 阈值。',
           '', '## 整数混淆矩阵','', '行 = 真值，列 = 预测，顺序 0–9。']
    for label in ['mnist','real']:
        rows+=['',label,'','```text','       '+' '.join(f'{i:5d}' for i in range(10))]
        rows += [f'{i:2d} | '+' '.join(f'{v:5d}' for v in r) for i,r in enumerate(m['integer'][label]['confusion'])]; rows+=['```']
    t=margin['recommendation']['threshold']; rows+=['','## 拒识','',f'建议拒识条件：`margin < {t}`。阈值只来自相同的 5000 张内部 MNIST 留出集，目标接收准确率 99.5%、覆盖率至少 50%；不从实拍测试调参。校准结果：{margin["recommendation"]}。','', '| 测试集 | 接收 / 总数 | 接收准确率 |','|---|---:|---:|']
    for label in ['mnist','real']:
        rej=m['integer'][label]['rejection']; rows.append(f'| {label} | {rej["accepted"]}/{m["integer"][label]["n"]} | {rej["accepted_accuracy"]:.2%} |')
    rows+=['','60 张实拍样本很少，接收准确率只是观测结果，不是生产保证。原始 margin 单位随模型缩放改变，不能直接复用 V1 的 602。',
           '', '## 参数与 BRAM 预算','',f'训练参数 **{mem["train_parameters"]}**；融合后参数 **{mem["folded_parameters"]}**。INT8 权重 **{mem["weights_int8_bytes"]} 字节**，INT32 偏置 **{mem["bias_int32_bytes"]} 字节**，M/shift **{mem["constants_bytes"]} 字节**。最大相邻激活图共 **{mem["peak_live_activation_bytes"]} 字节**；流式 INT32 累加器总预算 **{mem["streamed_total"]} 字节**；保留完整 Conv1 INT32 累加图的保守预算 **{mem["conservative_total"]} 字节**，相对 325 KiB（332800 字节）为 {mem["conservative_total"]/332800:.2%}。',
           '', '预算不含相机整帧、CCL 标签、预处理行缓存及 BRAM 端口/位宽分组对齐，并非布局布线后的实测资源。',
           '', '## 比特验证与溢出证明','', '全部 10000 张 MNIST 和 60 张实拍，每层 acc/量化激活/池化/Flatten/FC 均由纯 NumPy INT32 对照独立 Torch FP64 精确 MAC + INT64 乘移参考逐项比特相等；QAT eval 前向也逐层相等。7×7 floor 池化、边界零填充和候选 mem/Golden 回读检查通过。',
           '', '每个卷积输出通道的最坏界：`B=255*sum(abs(w_int8))+abs(b_int32)`。所有部分和与最终 acc 都受该绝对界约束；同时证明 `B*M <= 2147483647`，因此负/正累加及乘法均不会溢出有符号 INT32。FC 用同一公式证明，额外保证 `2*max(B_fc)<=2147483647`，使 margin 差也安全。逐通道精确数值见 quantization.json。推理路径没有 INT64/浮点回退。',
           '', '## 条件导出决定','', '在读取 V2 测试结果前已将“明显提升”固定为工程门槛：MNIST 至少多对 30/10000（+0.30pp），实拍至少多对 3/60（+5.00pp）；全部比特/防溢出/完整性检查也必须通过。这不是统计显著性声明。',
           '',f'实际增量：{gate["delta_correct"]}；门槛：{gate["accuracy_gates"]}；通过：{gate["passed"]}。',
           '',gate['hardware_status'],
           '', '候选文件始终保留于 `hardware_candidate/weights/`、`hardware_candidate/sim_golden/`。20 张 Golden 使用与 V1 完全相同的原图来源，每类 2 张，含 28×28 input.mem、每层 int32 TXT、预测/logits/margin/哈希。新 .vh 明确 V2、12/24/24 通道、Flatten216 和 floor 池化，不再含全局池化常量。',
           '', 'Team run. See doc/DEVELOPMENT.md for reproduction and hardware review.','']
    (ROOT/'REPORT_V2.md').write_text('\n'.join(rows),encoding='utf-8')

if __name__=='__main__': main()
