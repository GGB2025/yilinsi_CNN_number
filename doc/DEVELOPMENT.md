# 项目开发过程与训练复现

这个项目有两条可以分别验证的链路。模型侧从纸面照片产生 28×28 输入，经过 PyTorch 训练和量化后输出整数权重。硬件侧从摄像头定位数字，把实际送进 CNN 的画布显示在 HDMI 顶部，再用逐层 Golden 对照 Verilog 结果。接手时先复核已有模型，之后再改一个变量做对照实验。

## 1. 数据是怎样选出来的

| 来源 | 训练与校准 | 测试 | 仓库入口 |
|---|---|---|---|
| MNIST | 从 60,000 张原训练图固定留出 5,000 张，其余 55,000 张训练 | 官方 10,000 张，统一二值归一化 | [下载与 MD5](../nn_train/datasets.py) · [固定留出索引](../nn_train/internal_validation.npz) |
| 实拍数字 | 每类 20 张中取 14 张，剔除训练侧 5 张后实际使用 135 张 | 每类固定 6 张，共 60 张 | [原图](../nn_train/real_photos/) · [逐图清单](../nn_train/exp_v2_spatial/real_manifest.json) |
| EMNIST Digits | 原实验下载返回 HTTP 403，未参与训练 | 无 | [原下载记录](../nn_train/download_status.json) |

实拍图按 `nn_train/real_photos/<类别>/<序号>.jpg` 存放。200 个文件有 196 个不同 SHA-256，4 对重复图各自留在同一侧。随机种子为 20261215，V2 直接继承 V1 划分。训练使用 `real_data.npz` 中 `(splits == "train") & quality_ok` 选出的图。测试集只用于最终评估和回归，不能拿去调阈值、挑 epoch 或估算激活尺度。

默认 C=12 时 200 张均能切出一个框。训练前再用 C=10、14 检查框数和位置，要求两次均只有一个框，且与默认框的 IoU 均不低于 0.85。以下五张保留原文件，训练掩码为假。

| 文件 | 排除依据 |
|---|---|
| 0/19.jpg、0/20.jpg、5/12.jpg | C=10 出现多个候选框 |
| 1/11.jpg、5/4.jpg | C=14 时外接框 IoU 低于 0.85 |

[过滤代码](../nn_train/quality_audit.py) · [逐图原因](../nn_train/quality_exclusions.json) · [V2 输入拼图](../nn_train/exp_v2_spatial/preview_real_28x28_v2.png)

## 2. 从 V1 到 V2

V1 的 8/16/16 通道网络用全局池化压缩位置。整数模型在实拍上错了 7 张，集中于 4、5、6、7。复查原图和裁剪后，没有因预测错误删除任何测试样本。几何检查发现拍摄方向混杂，未统一旋转。V2 保留末层 3×3 空间位置，同时改善细笔画采样和训练增强。三个因素同时变化，因此结果不足以拆分各项贡献。

![七张错例逐行对比。每行从左到右为原图局部、V1 输入、V2 输入](../nn_train/exp_v2_spatial/v1_error_visuals.png)

[错例及分辨率分析](../nn_train/exp_v2_spatial/error_analysis.md) · [60 张逐图对照](../nn_train/exp_v2_spatial/real_error_comparison.csv) · [V1 中文报告](../nn_train/REPORT_zh.md)

实拍训练前端使用 `(R + 2G + B) >> 2` 灰度化、63×63 局部均值阈值、3×3 闭运算与膨胀、8 邻域连通域过滤。V2 对候选框补零，长边达到 200 像素时再膨胀 2 次，否则 1 次。等比缩到 20×20 以内，同一目标格的前景做 OR，再居中放入 28×28 画布。背景为 0，笔画为 255。见 [V2 预处理](../nn_train/exp_v2_spatial/preprocess.py)。

## 3. 训练与选模

三个 3×3 卷积均使用 padding 1，依次输出 12、24、24 通道。每层接 BN、ReLU 和 2×2 最大池化，空间尺寸依次为 14、7、3。最后一次池化舍弃第 7 行和第 7 列。按 CHW 展平为 216 维，训练期使用 0.15 Dropout，再经线性层输出 10 个分数。

| 阶段 | 数据 | 优化与训练长度 | 内部验证损失最低的轮次 |
|---|---|---|---|
| A，FP32 | 仅 MNIST | AdamW，初始学习率 0.003，28 轮 | 28 |
| B，QAT | 每个完整 batch 中 192 张 MNIST 和 64 张实拍，按类别有放回抽样 | 先融合 Conv 和 BN，初始学习率 0.00015，16 轮 | 8 |

两个阶段都采用余弦退火，batch 为 256，权重衰减 0.0001。增强包含 18–22 像素重裁剪、±2 像素平移、±15° 旋转、轻剪切、45% 腐蚀尝试、30% 膨胀、亮度与对比度扰动、随机阈值、擦除和噪点。仅开源训练图以 25% 概率额外随机侧转 ±90°。实拍测试没有随机增强。

[训练代码](../nn_train/exp_v2_spatial/train.py) · [参数配置](../nn_train/exp_v2_spatial/training_config.json) · [44 轮历史](../nn_train/exp_v2_spatial/training_history.json) · [训练日志](../nn_train/exp_v2_spatial/train.log) · [环境版本](../nn_train/exp_v2_spatial/environment.json)

## 4. 离线结果和拒识

| 模型 | MNIST 10,000 张 | 实拍 60 张 |
|---|---:|---:|
| V1 阶段 A | 98.08% | 47/60 |
| V1 微调 FP32 | 97.65% | 53/60 |
| V1 INT8 | 97.70% | 53/60 |
| V2 阶段 A | 98.51% | 54/60 |
| V2 微调 FP32 | 98.46% | 60/60 |
| V2 INT8 | 98.49% | 60/60 |

微调 FP32 使用同一 QAT 检查点的融合浮点权重。V2 INT8 相比 V1 在 MNIST 多答对 79 张，实拍多答对 7 张。实拍总量只有 60 张，且 V2 设计前已分析过 V1 错例，后续比较泛化能力应另采新一批现场图。

拒识取第一与第二大整数 logit 之差。阈值 8565 来自 5,000 张内部留出图。启用拒识后，MNIST 接收 9,681 张、正确 9,629 张，实拍接收 58 张且全部正确。两张虽分类正确但 margin 不足的实拍图分别为 4/18.jpg 和 6/5.jpg。HDMI 百分数是 margin 映射，不能解释为校准后的概率。

[混淆矩阵和详细报告](../nn_train/exp_v2_spatial/REPORT_V2.md) · [阈值校准](../nn_train/exp_v2_spatial/margin_calibration.json) · [机器可读结果](../nn_train/exp_v2_spatial/results.json)

## 5. 在自己的分支复现

以下命令从仓库根目录执行。参考环境为 Windows、Python 3.13.9、CPU 版 PyTorch。只复核整数结果时安装 NumPy 即可。

```powershell
python -m pip install numpy
python nn_train/exp_v2_spatial/verify_release.py --mnist
```

要从原图复核、重新训练或导出，先安装训练依赖。MNIST 下载脚本把文件放入 Git 忽略的 `nn_train/datasets/`，校验 4 个 IDX 压缩包。运行复现脚本时选择一个未使用过的实验名。

```powershell
python -m pip install -r nn_train/requirements.txt
python nn_train/exp_v2_spatial/verify_release.py --photos --mnist
python nn_train/datasets.py --mnist-only
python nn_train/exp_v2_spatial/reproduce.py review --from-release
```

最后一条加载已发布检查点，重新比较 NumPy、Torch 参考和 QAT 前向的逐层结果，输出报告与候选权重。若要从头训练，另行运行下列命令。

```powershell
python nn_train/exp_v2_spatial/reproduce.py experiment01
```

新实验使用已核对的实拍画布和原始分组。输出位于 `nn_train/run_experiment01/`，其中 `training_history.json` 用于看损失曲线，`REPORT_V2.md` 和 `promotion_decision.json` 用于比较结果，`hardware_candidate/` 存放候选权重与 Golden。复现脚本只导出候选文件。原 V1、V2 发布脚本和报告描述的是当时的一次性发布过程，团队复现统一使用 `reproduce.py`。改变预处理时请在独立分支重新生成画布，保留划分记录，并明确记录差异。

## 6. 从模型到 FPGA

每个卷积通道使用独立 M 和 shift。权重范围为 −127 到 127，输入与激活为 0 到 255，偏置与累加为有符号 INT32。卷积输出按 `clip((acc * M) >> shift, 0, 255)` 算术右移，FC 直接比较共尺度整数 logits。权重占 10,044 字节，偏置 280 字节，M 和 shift 占 480 字节。每通道上界见 [quantization.json](../nn_train/exp_v2_spatial/quantization.json)。

[权重排列](../rtl/nn/weights/format.json) · [预览与推理流水线](../rtl/nn/nn_digit_pipeline.v) · [Golden 索引](../rtl/nn/sim_golden/index.json) · [上次完整构建报告](../analysis/nn_hdmi_topstrip_20261217/REPORT.md)

Windows 回归脚本按 `C:/iverilog/bin/` 查找 iverilog 与 vvp。静态检查使用 pyslang 12.2.0。Efinity 路径按实际安装位置填写。已有构建报告中的绝对路径属于原构建机，仓库保留源码、测试夹具与验收记录，位流需在本地生成。

```powershell
python tools/nn_verify_project.py
python -m pip install pyslang==12.2.0
python tools/nn_run_tests.py
python tools/nn_static_check.py
python tools/nn_slang_check.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_nn.ps1 -EfinityHome D:/yilinsi_software
```

第一条复核已有证据，后续命令重新仿真和检查。保留 `.gitattributes` 的字节级换行设置。旧的副屏源码只用于校验历史保护清单，不在当前活动设计中。发布文件已通过 8 项回归，CNN 对拍 20/20，重采样 30/30，预览覆盖 0、1、3、10 框和 VSYNC 原子换帧。

## 部署差异与下一步

硬件为节约 BRAM，改用上一帧 32×32 分块均值和双线性平滑。Python 复核结果如下，单框成功指恰好切出一个候选。首帧没有可用的上一帧背景。

| 分块前端输入 | 首帧正确 | 稳态单框成功 | 稳态正确 |
|---|---:|---:|---:|
| 原始分辨率 | 11/60 | 60/60 | 60/60 |
| 等比缩小，补白到 1920×1080 | 13/60 | 25/60 | 23/60 |

[原尺寸预览](../nn_train/exp_v2_block_frontend/preview_native_parameterized.png) · [1080p 预览](../nn_train/exp_v2_block_frontend/preview_1920x1080_aspect_fit.png) · [评估代码](../nn_train/exp_v2_block_frontend/evaluate.py)

下一轮上板先记录数字在 ROI 内的像素高度、切框数和顶部 28×28 画布。没有框或笔画丢失时先检查背景估计与连通域过滤。画布完整但识别错误时再比较 logits 和 margin。提交实验时附上数据分组、改动项、两套测试准确率、拒识覆盖率和硬件回归结果，便于队友复查。
