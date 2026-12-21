# 手写数字识别演示

[下载便携版 ZIP](https://github.com/GGB2025/yilinsi_CNN_number/raw/refs/heads/CNN_number_software/software/CNN_Number_%E4%BE%BF%E6%90%BA%E7%89%88.zip) · [现场演示说明](现场演示说明.txt) · [逐项验证报告](验证报告.md)

在带 .NET Framework 4.8 的 Windows 10 或 11 上解压，双击 `CNN_Number.exe`。模型、30 个样本和人工原型都在 EXE 内，运行时无需 Python、网络或开发板。

在左侧写一位数字，松笔自动识别。按 **Tab** 在 CNN 的 9 个阶段和人工固定卷积核的 4 个阶段间切换，输入保持一致。按 **Enter** 从头演示，空格暂停或继续，左右键切换步骤，**F11** 全屏。

![CNN 演示](src/home.png)

![八个方向的人工固定核](src/manual.png)

选择「实拍 A」的数字 2 可观察到不同预测。CNN 预测为 2，人工核匹配到原型 9。CNN 的百分比来自分差映射，人工核显示满分 10,000 的余弦相似度分。两者不可直接比较。

![同一输入的预测对比](src/contrast.png)

## 重新构建与验证

在仓库根目录使用 Windows PowerShell。构建脚本调用系统 .NET Framework 编译器，`-Stage` 将新 EXE 输出到 `software/src/staged/`，保留发布文件。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File software/src/build.ps1 -Stage -Test
```

下列两条命令分别校验发布版的 CNN 输出和键盘交互。旧版 30 个样本的输出基线在 `src/before_compare/trace30.bin`。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File software/src/check_cnn.ps1
powershell -STA -NoProfile -ExecutionPolicy Bypass -File software/src/check_keys.ps1
```

运行过 `-Test` 后，可用安装了 NumPy 的 Python 执行 `python software/src/verify_fixed.py`，独立复核方向响应、区域均值和相似度。详见 [CNN 推理](src/Model.cs)、[固定卷积核与数字原型](src/FixedEdges.cs) 和 [实测明细](src/comparison.csv)。
