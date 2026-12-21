# STM32 Native Lab 开发计划与交接

> 阶段 20–21 已按[插件路线](PLUGIN_ROADMAP.md)完成。参见[离线安装指南](SIMPACK.md)和[工程依赖](PROJECT_FORMAT.md)。[阶段 22 社区创作](CREATOR.md) 已实现，[阶段 23 仿真扩展与后端评估](SIMULATION23.md) 已完成。阶段 24–33C 的[安装版](INSTALLER.md)仍在本地验收。阶段 34 暂缓。

**阶段 5A–6B 已完成，6C-1–6C-6 和 7A–7B 已完成。阶段 8A–8C 已交付[连续采样实验](../HANDBOOK.md#连续采样)。** 文中记录了单文件编译的复现结果、首个开发任务和后续验收场景。下方为上一轮历史记录。

2026-12-17 更新。**阶段 0–4 和下方[扩展任务](#扩展任务验收清单)均已通过[验收](VERIFICATION.md)。** 从 [README](../README.md) 选择实验或编译 HAL 示例。以下保留接手时的快照、原始问题和计划，便于追溯。

## 接手时的项目状态

| 范围 | 进度 |
| --- | --- |
| 已合入 `main` | `45d4909`。STM32F103 固件运行、源码调试、PWM 与中断、串口发送诊断、GPIO 输入实验、F7 元件编辑、数字网络和 3D 布线 |
| 当前分支 | `feat/project-history` 与 `main` 指向同一提交。盘点时有 13 个已修改文件、11 个未跟踪文件，均未暂存。切回主线无法从提交历史找回这批工作 |
| 待收尾 | [工程管理](../godot_project/ProjectManager.gd)、[工程读写](../godot_project/ProjectStore.gd)、[编辑历史](../godot_project/EditHistory.gd)、v1–v3 样例、工程包、恢复测试和原生扩展等 |
| 上次验收 | [12 月 14 日记录](VERIFICATION.md)为 CTest 7/7、双端 Vulkan `DUAL_PASS`。本次核对了工作区输入指纹、部署 DLL、暂存构建 DLL 和 .NET 版 DLL，均与上次记录相符 |
| 本次检查 | 在标准版和 .NET 版分别用临时隔离目录做了下述无窗口复现。没有重跑完整回归，也没有修改运行代码 |

重新接手时，先按 [仓库规则](../AGENTS.md) 核对根目录、分支、提交和工作区。以上是交接时的快照，以当次 Git 状态为准。启动、快捷键及实验说明见 [README](../README.md)，兼容性见[工程格式](PROJECT_FORMAT.md)。

## 0 · 修复工程切换并完成当前分支

**修复前的复现步骤**（两版均已修复）

1. 打开 [PC13.simlab](../godot_project/examples/PC13.simlab)，让它排在“最近打开”第一位。
2. 新建工程，放一个 LED，保持未保存。在“最近打开”中选 PC13。
3. 点“保存并继续”，将新工程保存为 `new.simlab`。本次测试通过对话框信号模拟选择路径。
4. 文件保存成功，但实际打开的是 `new.simlab`。预期打开 PC13，恢复三根导线并保持停机。对照测试中，直接选择移动到第二位的 PC13 可以正常打开。

**原因与修复顺序**

- [ProjectManager.gd](../godot_project/ProjectManager.gd) 的 `_selected` 暂存列表序号。保存时 `_remember` 将新文件移到首位，随后 `_after_save` 调用 `_perform` 按旧序号重新查找，目标随之改变。
- 先在 [ProjectSmoke.gd](../godot_project/tests/ProjectSmoke.gd) 加入上述失败用例。再让菜单选择时就保存目标路径，确认、另存、恢复操作都沿用同一目标。取消或保存失败时清除待执行操作。
- 检查首次另存、直接保存、放弃修改、取消和目标文件失效。另测最近列表已满 8 项时选择末项，确保即使保存挤掉末项，也能打开最初选择的文件。用一个临时中文目录手动走一遍 Windows 文件选择器。
- 验收时检查当前路径、标题、接线及固件停止状态。保存成功的源工程可重开，取消或失败不会切换工程。再回归旧版迁移、撤销重做和跨进程恢复。

完成双端验收后，核对未跟踪的脚本、样例、截图和测试是否都在交付清单内。经授权提交并合入主线后，再从已验证的 `main` 开下一项分支。

## 1 · USART1 双向终端与串口控灯

**可演示的结果**　运行新实验，终端输入 `1`，固件将 PC13 拉低，板载灯和外接 LED 同时亮起并回传 `LED ON`。输入 `0` 关闭，输入 `?` 查询状态。在 F8 中能断在固件读取数据的位置。

1. 复用 [C++ 接收队列和 RXNE 处理](../core/src/UnicornBackend.cpp) 与 [桥接层 push_uart_rx](../gdextension/src/McuSimulatorNode.cpp)。当前桥接成功只表示请求已入队，接收未使能时内核会忽略字节。界面要区分入队、丢弃和固件回传。
2. 通过 [C# 会话](../godot_project/SimulationSession.cs) 提供发送接口。在 [工作台](../godot_project/Workbench.gd) 增加文本、十六进制输入和换行选项。首版建议只允许运行中发送，保留暂停时的输入草稿。
3. 首版采用字节注入和固件轮询。验证接收关闭、队列满、非法十六进制、停机重启、断点单步及 ELF/BIN 一致性。保留 F4 原有发送排障实验。串口按位时序和接收中断另排。

## 2–4 · 让 3D 元件、波形和中断可以一起调试

| 顺序 | 开发内容 | 验收实验 |
| --- | --- | --- |
| 2 · 一位数码管 | 在 [元件库](../godot_project/Parts.gd) 增加一位共阴数码管。段亮灭由数字网络驱动，接线与属性沿用工程保存机制 | 串口输入 0–9，固件驱动各段。拔掉一根段线会缺段，接回后恢复。保存重开后接线一致 |
| 3 · 多通道逻辑分析仪 | 先扩展 [波形视图](../godot_project/Scope.gd)，让 PA0 和 PC13 共用虚拟时间轴，支持双游标和边沿触发。再在内核记录外部输入和网络解析后的变化，避免渲染帧漏掉短脉冲 | 用 PWM 验证 1 kHz 和 25%、50%、75% 占空比。用消抖实验同时看到按键抖动和 PC13 的一次有效翻转，暂停时游标读数稳定 |
| 4 · GPIO 外部中断 | 从 PA0 的 EXTI0 开始，扩展 [中断调度](../core/src/Timing.hpp)，处理边沿、屏蔽、挂起、清除和 WFI 唤醒。复用上一步的输入变化时刻 | 关闭抖动后，按下一次进入一次中断，长按不重复触发。F8 可在处理函数暂停，继续后 LED 更新。再加抖动和软件消抖对照 |

## 扩展任务验收清单

九种新增元件在 F7 的添加、改名、接线和保存重开由 [CatalogSmoke](../godot_project/tests/CatalogSmoke.gd) 验证。各实验另有断线、读数或固件行为测试。

| 方向 | 已交付功能 | 可复验的实验 |
| --- | --- | --- |
| 显示与输入（已验收） | 四位数码管动态扫描、矩阵键盘 | [Matrix 实验](../godot_project/examples/Matrix.simlab) 键盘逐行扫描，四位数码管显示按键序列 |
| 模拟输入与测量（已验收） | 电位器、ADC1、数字万用表 | [ADC 实验](../godot_project/examples/ADC.simlab) 核对端点和中点电压、采样值与 PWM 调光 |
| 定时器输出（已验收） | RGB LED、舵机、PWM 频率及占空比测量 | [PWM 实验](../godot_project/examples/PWM.simlab) 验证三路混色、实际脉宽、转角及拔线 |
| 中断与传输（已验收） | USART1 RXNE 中断和 DMA1 通道 1 | [DMA 实验](../godot_project/examples/DMA.simlab) 中断采集 4 个样本并比较 SRAM 副本 |
| 设备与协议（已验收） | I²C1、SPI1、OLED、温湿度传感器、串口与总线协议分析 | [Weather 实验](../godot_project/examples/Weather.simlab) 接收中断、读数、页写入和事务解码 |
| 固件工作流（已验收） | Ctrl+B 单文件编译与加载、HAL GPIO 兼容测试 | 从工程菜单编译 [HAL 闪灯](../examples/hal_gpio/hal_blink.c)，在 SysTick 中对比两次断点的计数和 PC13 电平 |

## 每轮交接

- 会话和电路拓扑统一维护 C# 实现。新增实验时同步更新 [CMake 构建清单](../CMakeLists.txt)、[固件一致性检查](../tools/repo_check.py)、源码、ELF、BIN、源码快照和调试索引。
- 原生代码变动后重建并运行 CTest，核对部署 DLL 与受影响的测试程序。界面验收在根目录用 PowerShell 7 运行 `./tests/verify.ps1 -Vulkan`，确认 `CSHARP_PASS`。将新用例接入验证脚本。
- 在 [验证记录](VERIFICATION.md) 中留下分支、基准提交、实测结果和未覆盖范围。下一次交接写明第一个可复现的任务，便于从仓库继续开发。

## 6C-4 · 内置代码编辑器

已交付 C 源码编辑器常驻入口、单文件与 .simfw 多文件源码选择、语法高亮、源码保存、编辑状态跟踪、Ctrl+S、编译并运行，以及工程切换前的未保存源码保护。CodeEditorSmoke.gd 覆盖编辑、保存、编译和启动。
