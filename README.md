# 手写数字识别演示软件

[**下载 Windows 便携版 ZIP**](https://github.com/GGB2025/yilinsi_CNN_number/raw/refs/heads/CNN_number_software/software/CNN_Number_%E4%BE%BF%E6%90%BA%E7%89%88.zip) · [现场演示说明](software/现场演示说明.txt) · [验证报告](software/验证报告.md) · [源码与构建说明](software/README.md)

在同一张手写数字上对比 **CNN** 和 **人工固定卷积核**。程序内置模型、十个标准数字原型和 30 个示例，支持离线运行。

在装有 .NET Framework 4.8 的 Windows 10 或 11 上解压，双击 `CNN_Number.exe`。在左侧写一个数字，松笔后自动识别。按 **Tab** 切换方法，画布会保留当前笔迹。

![同一张手写输入下，CNN 与人工固定卷积核的预测结果](software/src/contrast.png)

## 现场演示

1. 选择「实拍 A」并按数字键 **2**。CNN 预测为 2，人工核匹配到原型 9。
2. 按 **Enter** 播放数据流。CNN 有 9 个阶段，人工核有 4 个阶段。用空格暂停，左右键逐步查看。
3. 点击特征图中的像素，查看 3×3 输入、卷积核和计算结果。点击分类得分，查看对应的特征贡献或原型匹配。
4. 按 **F11** 进入全屏，按 **Esc** 返回。写下一位前按 **C** 清空。

| CNN 的学习特征 | 人工核的方向边缘 |
| --- | --- |
| ![CNN 卷积特征图](software/src/home.png) | ![八个固定方向核](software/src/manual.png) |

在内置的 30 个演示样本中，CNN 最高分命中 30 个，其中 1 个低于拒识阈值。人工固定卷积核命中 14 个。详见[逐样本记录](software/src/comparison.csv)。

## 获取软件源码

```bash
git clone --branch CNN_number_software --single-branch --depth 1 https://github.com/GGB2025/yilinsi_CNN_number.git
```

进入 [software/](software/) 查看可执行文件和便携包。C# 源码、模型资源与验证脚本位于 [software/src/](software/src/)。
