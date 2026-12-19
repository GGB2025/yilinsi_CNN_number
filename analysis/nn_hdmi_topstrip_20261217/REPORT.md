> 本文记录原构建机上的验收数据和路径。Git 仓库不包含本地位流和 Efinity 临时文件。请参阅[团队构建说明](../../doc/DEVELOPMENT.md)。

**HDMI 多槽位顶部预览条：最终验收（2026-12-17）**

Efinity 2025.1.110.5.9 完整 Synthesis → Interface → Place & Route → PGM 已完成。全部资源和无例外 Setup/Hold 门禁通过；未执行实物板烧录。

|格式|完整路径|字节数|SHA-256|
|---|---|---|---|
|bit|D:/yilinsi_work/ED (2)/ED/outflow_nn_hdmi_topstrip_20261217/ti60f225_oob.bit|2736018|8090979f48381480a2d39c6e1bf88e0693e62e746a150b405f977fbbf539ed94|
|hex|D:/yilinsi_work/ED (2)/ED/outflow_nn_hdmi_topstrip_20261217/ti60f225_oob.hex|2736078|a7e9acff7c31cfd8654aa0cf328fb8b26c28f09271325a29317cdd95b20cefda|

根目录及上一轮发布的 28 个 bit/hex 均逐文件校验未变；没有覆盖旧位流。

**实际资源**

|资源|综合|P&R物理占用|容量|
|---|---|---|---|
|XLR|--|35940|60800|
|LUT4 / 逻辑位置|24496|24498|--|
|FF|14039|14039|--|
|Memory|185|185|256|
|DSP|{'EFX_DSP48': 12, 'EFX_DSP12': 1}|13|160|

新增预览存储为 2 bank × 10 slot × 784 bit=15680bit，使用标准同步读SDP，分配为16384×1；紧凑地址是bank*7840+slot*784+py*28+px，均用移位加减实现。写入端直接采集LOAD阶段送给CNN的res_bit，与CNN输入0/255一一对应。独立映射实测为2 RAM10、0 DSP、6个控制/读寄存器，画布未展开为FF。完整工程三个NN层级EFX-0657=0；受保护外围原有两条logic RAM提示保留。

**全部实际STA关系（ns）**

|Launch|Capture|Setup Slack|Hold Slack|
|---|---|---|---|
|core_clk|core_clk|3.699|0.026|
|core_clk|tx_cal_clk_90edge|0.496|0.128|
|tx_cal_clk_90edge|core_clk|1.84|0.077|
|tx_cal_clk_90edge|tx_cal_clk_90edge|0.461|0.097|
|tx_cal_clk_90edge|tx_cal_clk|1.006|0.647|
|sdram_clk|tx_cal_clk_90edge|0.844|0.454|
|sdram_clk|sdram_clk|0.413|0.064|
|rx_cal_clk|rx_cal_clk|0.398|0.071|
|tx_cal_clk|tx_cal_clk|0.303|0.098|
|vid_clk_dvi2|vid_clk_dvi2|7.87|0.031|
|vid_clk_dvi2|hdmi_tx_slow_clk|6.136|0.123|
|CLK_5M|CLK_5M|195.682|0.079|
|i_mipi_rx_pclk|i_mipi_rx_pclk|12.993|0.026|
|i_cam_ck_CLKOUT|i_cam_ck_CLKOUT|9.439|0.03|
|hdmi_tx_slow_clk|hdmi_tx_slow_clk|0.808|0.026|

140MHz继续使用原7.1429ns约束。所有报告的关系均非负，无历史MIPI例外，无约束放宽；未分析到数据路径的保留时钟不冒充0ns签核。

**显示与所有权协议**

- 预览从(320,12)开始，步距128，每槽112×112、黑底白字、4倍最近邻采样；16像素间距透出原RGB。slot0为x320..431，slot9为1472..1583，所有窗口y12..123。count=0时无预览，旧角落窗口已移除。
- 当前像素使用上一拍同步BRAM Q；地址预取下一光栅像素，slot/px/py用dx位切片获得。RGB/HS/VS/DE仍保留原来单个输出寄存器的拍数。
- 每框LOAD写后台对应槽。整轮FINISH与count/boxes/digits/confidences同时发布bank标记，OSD在同一个VSYNC锁存全部信息。后台发布后被锁住，只有显示端VSYNC接收后才释放旧前台；发布和VSYNC同拍时推迟到下一VSYNC，不提前复用。
- 空框、溢出、取消/故障发布空包，不显示半轮数据。槽位跟随现有CCL排序；被拒识/未稳定框仍保留其CNN输入预览，红色标签保持原拒识格式。
- ROI与红色标签像素逻辑、place_x/place_y和字模/置信度函数均保持原样。ROI顶端135，预览底部123；顶边框标签按原规则移到框下，不与预览重叠。

**验证证据**

全部8项回归通过：CNN20/20、690920个INT32词一致；resizer30/30、23520位一致；preproc、vote、startup、geometry通过。pipeline真实RGB→前端→CCL→重采样→CNN结果不变，并逐位读回784个预览像素与实际CNN输入比较。附加协议测试使用同一个真实存储模块，穷举0/1/3/10/0槽位的每个像素，验证独立槽、读旧前台、非法早写被阻止和VSYNC同拍发布。

display测试使用真实同步BRAM和OSD，7帧0/1/3/10/1/1/0共4838400像素逐一精确比较：含扫描期间后台写入/发布、count减少和清空、发布与VSYNC碰撞、透明间距、旧角落RGB穿透、逐槽4倍采样、ROI/红色标签/百分号和顶边标签避让。测试无CNN/CCL强制或替身。Slang/Icarus均0错误。

**保护与复现**

修改前文件清单见FILE_PLAN.md，备份见before/。已发布权重、偏置、M/shift、20份Golden、nn_digit_accel.v、预处理、重采样器、投票/字模/置信度、相机/DDR/HDMI外围与启动链路、peri.xml、SDC均与上一轮已发布输入逐字节一致。仅修改preview传输、OSD、顶层内部预览连线及相关测试/文档。新模块通过有守卫include固定依赖，避免Efinity保存XML时遗漏手工源码条目。

SDK PGM只改变XML运行状态和序列化格式，后置完整性门禁逐元素核对配置等价，所有其它实现输入哈希不变后，刷新静态绑定并重新封存；两版XML和审计JSON随构建归档。RELEASE.json记录真实位流和报告SHA-256。

实际构建目录为 `outflow_nn_hdmi_topstrip_20261217`，工作目录为 `work_nn_hdmi_topstrip_20261217`：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_nn.ps1 -EfinityHome D:/yilinsi_software -BuildFolder outflow_nn_hdmi_topstrip_20261217 -WorkFolder work_nn_hdmi_topstrip_20261217
```

复跑须换新目录。上板使用Efinity Programmer的JTAG配置加载新.bit，确认器件/成功状态；检查彩条转摄像头画面、0/1/3/10框的顶部窗口数量与顺序、逐框红标签和持续更新无半帧变化。.hex按板卡现有Flash流程使用。本轮没有改动或重新标定识别模型/预处理，不把仿真和时序签核当作摄像头现场精度验证。
