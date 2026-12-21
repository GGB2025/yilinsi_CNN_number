# 用摄像头识别手写数字

在白纸上分开写下 `3 5 8`，把纸放到摄像头前。开发板会逐个框出数字，在每个框旁用红字显示识别结果和置信度。屏幕顶部的黑白小图，就是神经网络实际看到的内容，最多同时显示 10 个数字。

## 没有开发板，也能用鼠标试一试

[**下载 Windows 便携版**](https://github.com/GGB2025/yilinsi_CNN_number/raw/refs/heads/CNN_number_software/software/CNN_Number_%E4%BE%BF%E6%90%BA%E7%89%88.zip) · [演示软件源码和操作说明](https://github.com/GGB2025/yilinsi_CNN_number/tree/CNN_number_software)

在装有 .NET Framework 4.8 的 Windows 10 或 11 上解压，双击 `CNN_Number.exe`。用鼠标写一个数字，松开后就能看到结果。

- 按 **Enter**，逐层看神经网络怎样从笔画认出数字。
- 按 **Tab**，保留同一份笔迹，切换到人工设计的边缘检测方法，比较两种方法的判断。
- 按 **F11** 进入全屏，按 **C** 清空画布。

## 开发板怎样认出一个数字？

1. **找到笔迹。** 纸面有亮有暗，开发板把画面分成小块，分别估计纸张的亮度，再找出比周围更深的笔画，把相连的笔画框起来。
2. **把每个字单独裁出来。** 保持原来的宽高比例，把数字缩放到 20 × 20 像素以内，居中放进一张 28 × 28 像素的黑底小图。
3. **给 0 到 9 分别打分。** 卷积神经网络（CNN）先找边缘和笔画，再组合这些线索，结合它们在字中出现的位置，选出得分最高的数字。

**屏幕上的百分比怎么看？** 第一名领先第二名越多，显示的置信度就越高。比如显示 `7 96%`，表示模型明显倾向于 7。这个数值不能直接当作答对的概率。前两名得分太接近，或连续几帧的判断还不稳定时，框旁会显示 `-`。

## 用哪些图片训练模型？

先用公开手写数字库 MNIST 中的 55,000 张图片训练。训练程序会随机改变笔画粗细，或把图片稍微转个角度，模拟不同人的写法。接着加入纸上手写数字的照片，让模型适应摄像头拍到的笔迹。

我们拍了 **200 张照片**，每个数字各 20 张。每类先留出 6 张，只在最后测试时使用。剩下的 140 张里，有 5 张没能稳定地切出完整数字，最终用 135 张继续训练。

下图按数字排列。黄色标记的是独立测试图，红框标记的是剔除的图片。

![手写数字裁剪成黑底白字后的样子](nn_train/exp_v2_spatial/preview_real_28x28_v2.png)

## 识别得准吗？

先把每个数字裁成小图，再在电脑上用和开发板相同的计算方法测试。

| 测试图片 | 直接选最高分 | 只看模型有把握回答的图片 |
| --- | ---: | ---: |
| MNIST 公开测试集 | 9,849 / 10,000（98.49%） | 9,629 / 9,681（99.46%） |
| 训练时没见过的实拍图 | 60 / 60（100%） | 58 / 58（100%） |

实拍图中有一张 4 和一张 6，模型都猜对了，但前两名分差太小，所以开启置信度判断后会显示 `-`。

**从整张照片开始识别，效果还取决于能否把字完整地框出来。** 用同一批照片在电脑上模拟摄像头画面，等背景亮度估计稳定后，保留原始分辨率时认对了 60 张。把照片等比缩小并补白到 1920 × 1080 后，只有 25 张切出了单个数字，最终认对 23 张。实际开发板接摄像头时的准确率还需要现场测量。[查看画面尺寸和第一帧的测试记录](doc/DEVELOPMENT.md#部署差异与下一步)

## 在电脑上复查结果

准备好 Git 和 Python，依次运行下面的命令。测试图片已经放在仓库里，无需连接开发板或重新训练。

```bash
git clone https://github.com/GGB2025/yilinsi_CNN_number.git
cd yilinsi_CNN_number
python -m pip install numpy
python nn_train/exp_v2_spatial/verify_release.py --mnist
```

脚本会检查训练图和测试图有没有重复，核对 20 个样本每一层的计算结果，再输出上表中的两组成绩。只想快速检查实拍图和逐层结果，可以去掉最后的 `--mnist`。

## 继续开发

| 想了解什么 | 从这里开始 |
| --- | --- |
| 怎么准备数据 | [200 张原图](nn_train/real_photos/) · [每张图的用途](nn_train/exp_v2_spatial/real_manifest.json) · [剔除原因](nn_train/quality_exclusions.json) |
| 怎么训练模型 | [开发过程和复现步骤](doc/DEVELOPMENT.md) · [网络结构](nn_train/exp_v2_spatial/model.py) · [训练代码](nn_train/exp_v2_spatial/train.py) · [每轮训练记录](nn_train/exp_v2_spatial/training_history.json) |
| 哪些数字容易认错 | [详细测试报告](nn_train/exp_v2_spatial/REPORT_V2.md) · [识别计算代码](nn_train/exp_v2_spatial/integer_infer.py) · [整幅画面测试数据](nn_train/exp_v2_block_frontend/results.json) |
| 怎么在开发板上运行 | [工程文件](ti60f225_oob.xml) · [各模块的连接](rtl/ti60f225_oob_top.v) · [神经网络电路](rtl/nn/nn_digit_accel.v) · [训练好的参数](rtl/nn/weights/) · [仿真对照数据](rtl/nn/sim_golden/) |

### 构建开发板工程

目标芯片是 Efinix Titanium Ti60F225。请先按[开发记录](doc/DEVELOPMENT.md)准备 Efinity 2025.1、Icarus Verilog 和 pyslang，将下面的 `D:/yilinsi_software` 换成本机的 Efinity 安装目录。

```powershell
python tools/nn_verify_project.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_nn.ps1 -EfinityHome D:/yilinsi_software
```

第一条命令检查工程文件和已有的测试记录，第二条命令[构建工程](tools/build_nn.ps1)。上次构建通过了 140 MHz 显示时钟的时序检查，具体数据见[硬件资源和时序报告](analysis/nn_hdmi_topstrip_20261217/REPORT.md)。

仓库不包含烧录文件、仿真器和训练用的 MNIST 下载缓存。Efinix 及第三方文件保留原有版权声明和使用条款。
