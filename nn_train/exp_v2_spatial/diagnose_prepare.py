"""Freeze V2 input contract before training; labels NEVER choose orientation."""
import collections,csv,hashlib,json
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw
from preprocess import ROOT,SPEC,preprocess_rgb,fit_canvas

V1=ROOT.parent

def main():
    original=json.loads((V1/'real_manifest.json').read_text(encoding='utf-8'))
    v1data=np.load(V1/'real_data.npz'); records=original['records']; sizes=collections.Counter(); geo=[]
    for r in records:
        p=Path(r['source']); im=Image.open(p); sizes[im.size]+=1
        assert hashlib.sha256(p.read_bytes()).hexdigest()==r['sha256']
        a=v1data['images'][r['sample_indices'][0]]; yy,xx=np.nonzero(a)
        cov=np.cov(np.stack([xx,yy])); val,vec=np.linalg.eigh(cov); axis=vec[:,-1]
        angle=float(np.degrees(np.arccos(np.clip(abs(axis[1]),0,1))))
        ratio=float(val[-1]/max(val[0],1e-8)); suspect=ratio>=2.5 and angle>=60
        geo.append(dict(source=r['source'],width=im.width,height=im.height,exif_orientation=im.getexif().get(274),principal_angle_from_vertical=angle,anisotropy=ratio,suspect_sideways=suspect))
    # Mixed axes among elongated strokes; aspect alone cannot identify phone pose.
    vertical=[g for g in geo if g['anisotropy']>=2.5 and g['principal_angle_from_vertical']<=25]
    horizontal=[g for g in geo if g['suspect_sideways']]
    assert vertical and horizontal
    decision=dict(fixed_rotation_degrees=0,reason='Mixed vertical and horizontal elongated foreground geometry; multiple raster aspect ratios; no EXIF orientation. No uniform physical correction established.',
                  method='PCA of foreground XY coordinates only; no labels, predictions, margins, or recognition models involved',
                  suspect_rule='PCA eigenvalue ratio >=2.5 AND unsigned principal-axis angle from vertical >=60 degrees; heuristic only, NOT a rotation instruction',
                  vertical_evidence_count=len(vertical),horizontal_suspect_count=len(horizontal),suspected_files=[g['source'] for g in horizontal],
                  augmentation='fixed a priori: 25% open-data samples get label-independent +/-90-degree turn, then +/-15-degree jitter; real samples preserve stored direction with +/-15 jitter; NO label-conditioned rotation')
    (ROOT/'orientation_analysis.json').write_text(json.dumps(decision,indent=2),encoding='utf-8')
    with (ROOT/'original_geometry.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(geo[0])); writer.writeheader(); writer.writerows(geo)
    sheet=Image.new('RGB',(8*150,2*180),'#333333'); draw=ImageDraw.Draw(sheet)
    for row,group in enumerate([vertical,horizontal]):
        for j,g in enumerate(group[:8]):
            r=next(r for r in records if r['source']==g['source']); idx=r['sample_indices'][0]
            tile=Image.fromarray(v1data['images'][idx]).resize((140,140),Image.Resampling.NEAREST)
            sheet.paste(tile,(j*150,row*180+35)); draw.text((j*150,row*180+3),f'{Path(g["source"]).parent.name}/{Path(g["source"]).name}',fill='white')
            draw.text((j*150,row*180+18),f'{g["principal_angle_from_vertical"]:.1f}deg; r={g["anisotropy"]:.1f}',fill='yellow')
    sheet.save(ROOT/'orientation_geometry_evidence.png')
    errors=json.loads((ROOT/'v1_errors.json').read_text(encoding='utf-8'))
    lines=['# V1 错例与原图方向诊断','', '此诊断在 V2 训练前固定。错例标签仅用于列错例；方向分析只使用像素几何、分辨率和 EXIF，不使用测试标签、预测或 margin 选择旋转。','',
           '| 原图文件 | 真实标签 | V1 整数预测 | margin |','|---|---:|---:|---:|']
    for e in errors: lines.append(f'| {Path(e["source"]).parent.name}/{Path(e["source"]).name} | {e["label"]} | {e["pred"]} | {e["margin"]} |')
    assert len(errors)==7
    lines+=['','## 全部 200 张原图分辨率','', '| 原始 (W,H) | 数量 |','|---|---:|']
    for shape,count in sorted(sizes.items()): lines.append(f'| {shape} | {count} |')
    lines+=['',f'合计 {sum(sizes.values())} 张。EXIF 方向均缺失：{all(g["exif_orientation"] is None for g in geo)}。','',
            '## 方向结论','',f'纯前景 PCA 几何检测同时发现 {len(vertical)} 张近竖直强主轴图与 {len(horizontal)} 张近水平强主轴图。横/竖分辨率也混杂，无法证明存在全批统一的物理旋转方向，因此 V2 固定旋转为 **0°，保留原方向**。分辨率的横竖不能单独决定数字朝向；几何主轴也无法确定顺时针/逆时针或区分圆/横线数字。',
            '', '疑似侧转规则：前景坐标 PCA 特征值比 ≥2.5，且主轴与竖直方向夹角 ≥60°。这是供人工检查的候选清单，包含可能只是字形宽扁的样本，不能直接据此旋转。所有 200 张的测量值见 original_geometry.csv；视觉证据见 orientation_geometry_evidence.png。',
            '', '增强预先约定：开源训练图 25% 概率做与标签无关的 ±90° 随机侧转，再做 ±15° 微旋转；实拍训练图保留拍摄方向，仅做 ±15° 微旋转。测试图不做随机增强。该规则不从 7 张错例或测试集标签推导。',
            '', '## 疑似侧转文件（人工核对）','']
    lines += ['- '+str(Path(g['source']).relative_to(Path(g['source']).parents[1]))+f'（主轴偏离竖直 {g["principal_angle_from_vertical"]:.1f}°，特征值比 {g["anisotropy"]:.1f}）' for g in horizontal]
    lines+=['','## 错例视觉核对（不作为旋转指令）','',
            'v1_error_visuals.png 按“原图局部 / V1 输入 / V2 输入”逐例对照。4/2 的交叉和三角结构仍在；5/6 的上部分支与下部弯钩仍在；6/1、6/5 的长斜尾和单环仍在；7/5、7/9、7/11 的两条长笔画与端点关系也基本保留。这 7 张不属于明显误切或纸面噪点占主导的坏图，因此不因预测错误而剔除。细线、长宽比和空间方位分布是更直接的域差异。',
            '', '仅看保留的 135 张实拍训练样本，V1/V2 的 28×28 前景像素均值约为 76.06 / 87.25，固定膨胀使前景覆盖增加约 14.7%；这只是笔画覆盖率指标，不代表准确率。',
            '', 'V1 的错例集中于 4/5/6/7；这是诊断描述，不用于逐图旋转、剔除或训练采样。V2 通过空间特征与预设域增强改进，最终测试仅评估一次，不用于挑选 epoch 或增强参数。','']
    (ROOT/'error_analysis.md').write_text('\n'.join(lines),encoding='utf-8')
    images=[]; labels=[]; splits=[]; quality=[]; v2records=[]
    for r in records:
        cuts,meta=preprocess_rgb(np.asarray(Image.open(r['source']).convert('RGB')))
        assert len(cuts)==1,(r['source'],meta)
        images.append(cuts[0]); labels.append(r['label']); splits.append(r['split']); quality.append(r['quality_ok'])
        v2records.append(dict(**r,v2_bboxes=meta['bboxes'],v2_extra_dilate_iterations=[2 if max(b[2]-b[0],b[3]-b[1])>=200 else 1 for b in meta['bboxes']]))
    np.savez_compressed(ROOT/'real_data.npz',images=np.stack(images),labels=np.array(labels),splits=np.array(splits),quality_ok=np.array(quality))
    (ROOT/'real_manifest.json').write_text(json.dumps(dict(seed=original['seed'],records=v2records,split_source='read-only V1 real_manifest.json; no re-splitting; same five training exclusions'),indent=2),encoding='utf-8')
    spec=dict(SPEC,version=2,fixed_rotation=0,extra_bbox_dilation='pad ROI by iterations; 3x3 dilation iterations=2 if longest bbox side >=200 native pixels else 1; applied after CCL before 20x20 resize; class/split independent')
    (ROOT/'preprocessing_spec.json').write_text(json.dumps(spec,indent=2),encoding='utf-8')
    canvas=Image.new('RGB',(1240,680),'#242424'); d=ImageDraw.Draw(canvas)
    for i,r in enumerate(records):
        row=r['label']; col=int(Path(r['source']).stem)-1; x=80+58*col; y=68*row
        tile=Image.fromarray(images[i]).resize((56,56),Image.Resampling.NEAREST); canvas.paste(tile,(x,y+12))
        d.text((x,y),('TE' if r['split']=='test' else 'TR')+str(col+1),fill='yellow' if r['split']=='test' else 'white'); d.text((4,y+24),str(row),fill='white')
        if not r['quality_ok']: d.rectangle((x,y+12,x+55,y+67),outline='red',width=3); d.text((x,y+22),'DROP',fill='red')
    canvas.save(ROOT/'preview_real_28x28_v2.png')
    print('orientation:',decision,flush=True); print('V2 200 cuts; split+exclusions unchanged:135 train /60 test',flush=True)

if __name__=='__main__': main()
