# yilinsi_CNN_number

**Windows 手写识别演示**　[下载便携版 ZIP](https://github.com/GGB2025/yilinsi_CNN_number/raw/refs/heads/CNN_number_software/software/CNN_Number_%E4%BE%BF%E6%90%BA%E7%89%88.zip) · [软件源码与构建说明](software/) · [30 个样本的验证报告](software/验证报告.md)

解压后双击 `CNN_Number.exe`，用鼠标写一个数字，按 **Tab** 比较 CNN 与人工固定卷积核，按 **F11** 全屏。

用 Efinix Titanium Ti60F225 在 FPGA 上识别手写数字。摄像头图像经过 DDR3 帧缓存、分块背景估计和连通域定位，生成 28×28 二值输入。V2 INT8 CNN 逐框推理，HDMI 在每个框旁显示红色数字和置信度，顶部同时展示最多 10 个实际输入。

**第一次接手请先读 [项目开发过程与训练复现](doc/DEVELOPMENT.md)**。文档记录了 200 张实拍图的划分、5 张坏图的处理、V1 的 7 个错例、V2 的训练和量化、验证结果，以及从 Python 导出到 RTL 的步骤。

## 五分钟复核

在仓库根目录运行。只需要 Python 和 NumPy，无需安装 PyTorch、下载 MNIST 或连接开发板。

```bash
git clone https://github.com/GGB2025/yilinsi_CNN_number.git
cd yilinsi_CNN_number
python -m pip install numpy
python nn_train/exp_v2_spatial/verify_release.py --mnist
```

脚本检查原图哈希、数据划分、14 个权重与参数 ROM、20 组 Golden 的 690,920 个整数值，并重新计算实拍和 MNIST 测试集的 logits 和 margin。省略 `--mnist` 可只跑实拍与 Golden。

| 离线指标 | V1 INT8 | V2 INT8 |
|---|---:|---:|
| MNIST 统一预处理后 | 97.70% | 98.49% |
| 实拍独立测试 | 53/60 | 60/60 |
| 实拍启用各版拒识后 | 48/49 | 58/58 |

实拍样本量有限。分块前端在原始分辨率稳态下正确 60/60，在等比缩小并补白到 1920×1080 的模拟场景下仅正确 23/60。详见[输入尺寸和首帧限制](doc/DEVELOPMENT.md#部署差异与下一步)。尚无本版实物板准确率结论。

![V2 实拍输入，按类别排列，黄色为独立测试，红框为排除样本](nn_train/exp_v2_spatial/preview_real_28x28_v2.png)

## 代码与数据

| 方向 | 入口 |
|---|---|
| 数据 | [200 张手写原图](nn_train/real_photos/) · [分组与哈希](nn_train/exp_v2_spatial/real_manifest.json) · [排除原因](nn_train/quality_exclusions.json) |
| 训练 | [V1 基线](nn_train/REPORT_zh.md) · [V2 训练代码](nn_train/exp_v2_spatial/train.py) · [模型定义](nn_train/exp_v2_spatial/model.py) · [各轮训练记录](nn_train/exp_v2_spatial/training_history.json) |
| 评估 | [V2 报告与混淆矩阵](nn_train/exp_v2_spatial/REPORT_V2.md) · [整数推理](nn_train/exp_v2_spatial/integer_infer.py) · [分块前端复核](nn_train/exp_v2_block_frontend/results.json) |
| 硬件 | [工程入口](ti60f225_oob.xml) · [顶层](rtl/ti60f225_oob_top.v) · [推理核](rtl/nn/nn_digit_accel.v) · [权重](rtl/nn/weights/) · [Golden](rtl/nn/sim_golden/) |
| 验收 | [完整时序与资源报告](analysis/nn_hdmi_topstrip_20261217/REPORT.md) · [构建脚本](tools/build_nn.ps1) |

## FPGA 工程

Efinity 2025.1 上次完整布局布线结果为 35,940/60,800 XLR、185/256 Memory、13/160 DSP。140 MHz HDMI 域 Setup +0.808 ns，Hold +0.026 ns。工程固定连续识别，C=12。副屏和按键已退出活动设计。

```powershell
python tools/nn_verify_project.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_nn.ps1 -EfinityHome D:/yilinsi_software
```

第一条检查已归档的回归证据和源码哈希。第二条需要本机 Efinity、Icarus 和 pyslang，安装说明见开发记录。构建目录、位流、仿真器和 MNIST 下载缓存不进入 Git。Efinix 及第三方文件保留原有版权声明和使用条款。
