# STM32 Native Lab 验证记录

## 输入捕获排障和 F12 测周期

本机 Windows x64、Godot 4.3 .NET、Vulkan 1.4.341。改动涉及桌面脚本、启动器、验收和文档，未修改固件、工程格式或原生内核。

- [AnalyzerSmoke](../godot_project/tests/AnalyzerSmoke.gd) 验证真实 PWM 与手动游标、触发、平移。另用 4300000000 µs 附近的已知边沿验证环形缓冲区回绕后的下降沿测量。周期 1000 µs，高电平 250 µs，占空比 25%。时间窗过窄、Z 和 X 不得拼接成完整周期。
- [CaptureSmoke](../godot_project/tests/CaptureSmoke.gd) 验证 PA0、PA6 和串口的读数、分包、暂停、停止后重跑、拔线。通过实验源码副本分别关闭捕获中断和串口发送，确认两种故障均有 PA6 脉冲，前者 TIM3 计数为 0，后者提示 F4。参见[正常](Capture1000.png)、[拔线](CaptureOpen1000.png)、[游标](Period1000.png)和[大窗口](Capture1600.png)。
- [GeneratorSmoke](../godot_project/tests/GeneratorSmoke.gd) 验证重开工程后 PA6 可由 2000 µs、35% 的独立信号驱动。周期改为 70000 µs 后串口为 4464 µs，100% 占空比时没有完整周期。
- 原生回归在当前 PowerShell 进程将 `.build-local/py` 加入 `PYTHONPATH` 后，CTest 通过 26/26。未配置该路径时两项符号测试找不到已有的 pyelftools。部署的 simbridge.dll、core_smoke.exe、debug_smoke.exe 与本机构建摘要一致。
- `./tests/verify.ps1 -Vulkan` 输出 `CSHARP_PASS` 和 `Vulkan=True`。两个窗口尺寸均通过 `CAPTURE_GUIDE_PASS`。无图形模式和桌面模式均通过 `PERIOD_PASS`。未启用可选的 Renode、ngspice、GDB 和 Wasmtime 试验。
- `./installer/update-smoke.ps1` 通过 `UPDATE_SMOKE_PASS`，验证版本比较、草稿与预发布过滤、错误响应和损坏文件拦截。更新下载器只接受 HTTPS 官方 Release，并在启动安装程序前校验 `SHA256SUMS.txt`。启动器更新检查失败时继续打开工作台。
- 本机便携预览包使用 `tools/portable.py` 的基础运行文件，另附项目许可和测量截图。执行 `./tests/portable.ps1 -Archive .build-local/SimLab-Capture-Preview-win-x64.zip` 通过 `PORTABLE_ARCHIVE_PASS`，隔离 PATH 后使用随包 .NET 8.0.34 保存、跨进程重开 15 个实验。额外在解压目录运行语言和分析仪用例通过。把 APPDATA 指到仓库下较深的临时目录时复现 Godot 着色器缓存写入错误，改用便携测试的短临时路径后通过。该预览包未进行独立机器验收。

## 6C-1–6C-3 初学者入口

OnboardingSmoke 验证新建向导、空白工程和顶部元器件库入口。LoadProgramSmoke 验证「加载已编译程序」按钮、选择器标题和 ELF/BIN 文件类型说明。阶段完成后执行 tests/verify.ps1 -Vulkan，输出 CSHARP_PASS。

## 阶段 23 · 仿真扩展

23A–C 每阶段重建原生内核，运行 CTest，逐项核对部署的 DLL 和两份冒烟程序摘要，执行 ./tests/verify.ps1 -Vulkan 获得 CSHARP_PASS 后提交并快进合入 main。见[操作说明、双尺寸截图与后端评估](SIMULATION23.md)。

| 阶段 | 提交 | 验收 |
| --- | --- | --- |
| 23A | c045131 | 16/16，捕获标志、回绕、断线、暂停恢复、F12 与串口周期 1000 μs |
| 23B | 3f72b4b | 17/17，三路触发、优先级、长按、清除和 PC13 状态 |
| 23C | 9fd2879 | 18/18，分片一致性、常高低、冲突、工程重开，实测 500 Hz、35%、700 μs |
| 23D | 本次文档提交 | 官方规格与仓库依赖对照，检查本地链接、原生回归与部署摘要。未运行候选芯片固件 |

## 阶段 22 · 社区创作

五项分别通过 ./tests/verify.ps1 -Vulkan（CSHARP_PASS）后快进合入 main。未改动原生内核。[创作指南及双尺寸截图](CREATOR.md)记录了使用方式与支持范围。

| 阶段 | 提交 | 验收 |
| --- | --- | --- |
| 22A | 4b9ed18 | 静态 GLB 加载，拒绝截断、非有限坐标和外部资源 |
| 22B | b5e450e | 40 个端子交换、锁定电源端子、重置及 JSON 导出 |
| 22C | c985ed2 | 模板导入、非法行为、重名 ID、接线与实例重开 |
| 22D | 90e349b | 编辑说明、超长内容拦截、工程和运行包重开 |
| 22E | 2e9c56b | 9 组工具测试，CREATOR_PASS 验证 Slate 40、琥珀灯与 PC13 实验 |

22C 修复未挂载模板对话框的资源泄漏。InputSmoke 的 fast 等待曾超时一次，单独重跑与随后完整回归通过，未修改时序断言。首版 GLB 仅接收约定的静态三角网格，SDK 套件预检针对 PC13 示例。独立 Windows 分发与许可仍待验收。

## 阶段 21 · 扩展管理器

五个阶段分别执行 `./tests/verify.ps1 -Vulkan`，获得 CSHARP_PASS 后快进合入 main。未改动原生内核。

| 阶段 | 提交 | 验收 |
| --- | --- | --- |
| 21A | e2b93d0 | 本地安装、启停、卸载、内置包保护 |
| 21B | 9fa3e3f | 精确版本、兼容范围、数字排序及不可满足的 MCU 依赖 |
| 21C | 34f81d7 | 活动栏、启动隐藏、安装启停、卸载与注册表重读 |
| 21D | 028a719 | 本机临时 HTTPS 服务同步与下载，断网读取缓存，拒绝错误摘要与跨源包 |
| 21E | 7063808 | 7 组工具测试、离线导出摘要对比、旧包篡改、当前包损坏与回滚 |

本地页 1000×640 · 1600×1000 · 示例索引 1000×640 · 1600×1000。截图为窗口内容。测试使用隔离目录。管理操作需要 Python，未部署公共源或签名服务。详见[使用说明](SIMPACK.md)。

## 阶段 20 · 声明式开发板包

五个阶段分别通过 `./tests/verify.ps1 -Vulkan`，确认 CSHARP_PASS 后快进合入 main。C# 加载器另执行 `./tools/managed.ps1 -BuildOnly`。未改动原生内核。

| 阶段 | 提交 | 检查 |
| --- | --- | --- |
| 20A | 131da93 | Blue Pill 40 针顺序、GPIO 和电源、坐标、占孔、旧工程 |
| 20B | 7e884cc | Cross 40 的 PC13 位于 J2.5，PA0 位于 J2.2。自动接线、点灯、重开。1000×640 和 1600×1000 向导窗口 |
| 20C | 96d9e36 | python tests/simpack_test.py 覆盖格式、非法路径、ID、超限、升级失败与回滚 |
| 20D | a4d6e3d | 隔离目录安装外置板，运行多文件源码编译、断点、单步、继续及接线测试 |
| 20E | cad9492 | 两板各 13 个实验保存、重开、启动。检查撤销重做、跨目录导入、缺包、版本、摘要及端子变化 |

首版限定兼容 F103C8 双排 40 针及固定电源布局，见[板包规范](SIMPACK.md)。测试使用本机 Windows 和隔离安装目录。扩展管理界面、发布者签名、独立系统验收和许可审查待后续阶段完成。

## 统一 C# 桌面版 · 2026-12-17

分支 `refactor/csharp-only` 基于 `7b4f905`。Windows x64 下执行 `./tests/verify-both.ps1 -Vulkan`，旧命令转到唯一的 [verify.ps1](../tests/verify.ps1)。Godot 4.3 .NET 无窗口和 Vulkan 均通过，输出 `CSHARP_PASS`。C# 构建 0 警告、0 错误，CTest 12/12。部署的原生 DLL 与构建暂存目录一致。

- 在新的 NuGet 缓存中通过 Godot 本地包源完成还原。清理 SimLab 的编译输出后，用 Run-Godot.cmd 自动构建并完成 ELF 闪灯测试。Run-Managed.cmd 直接使用同一工程。
- 会话与接线测试检查 C# 脚本路径。串口验证 256 个字节的显示结果，PWM 覆盖 12 个通道各四种模式与极性组合。多文件重编、工程包、实验库、F12 联动及 3D 接线均通过。
- 以下双端结果保留为历史记录。当前桌面运行环境需要 Godot .NET 和 .NET 8 SDK，未在其他机器验证。


## 6A–6B 实验库与测量联动 · 2026-12-17

Windows x64 上分两轮运行 `./tests/verify-both.ps1 -Vulkan`，均为 DUAL_PASS。标准版与 .NET 版分别执行无窗口和 Vulkan 测试。6B 复验 CTest 12/12，C# 构建 0 警告、0 错误。

- 6A · feat/experiment-library，基于 `1672f3e`。[ExperimentSmoke](../godot_project/tests/ExperimentSmoke.gd) 检查七个模板逐个打开副本、保存后模板摘要不变、取消切换、恢复引导、串口 9 → 8 和温湿度更新。拔掉 e 段和 OLED 数据线后均未误判成功。[卡片](experiments.png) · [步骤](steps.png)
- 6B · feat/probe-routing，基于 `1455055`。[ProbeSmoke](../godot_project/tests/ProbeSmoke.gd) 验证 CH3 捕获 PA4 上升沿，断线后 PA4 高但 e 段灭，撤销后重新点亮，改接至 PA7 再撤销。Vulkan 还通过工作台鼠标事件和控件信号检查点击端子、按名搜索、无 GPIO 禁用、多 GPIO 选择和手动解绑。[端子](probe.png) · [波形](probe-scope.png)

未测试其他操作系统或实物测量精度。动态引导限串口数码管和温湿度两项。其余五项提供静态说明。


## 5A–5C 多文件 C 开发 · 2026-12-17

Windows x64，本机 Clang/LLD。按阶段独立分支验证。5C 另跑 CTest 12/12。原生内核未修改。

| 阶段 | 验证 | 结果 |
| --- | --- | --- |
| 5A · feat/c-runtime，基于 8732b6d | 双端 Vulkan DUAL_PASS | [CompilerSmoke](../godot_project/tests/CompilerSmoke.gd) 在初始化前污染 SRAM，ELF、BIN、重启均恢复变量和数组，命中 main 和 SysTick 断点。另测入口重复与 RAM 溢出均报错 |
| 5B · feat/multifile，基于 c619497 | 双端无窗口 DUAL_PASS | [MULTIFILE_PASS](../tests/multifile_test.py) 验证中文空格目录、同名文件的独立行映射、头文件快照、HAL 配置、清单校验和原路径诊断 |
| 5C · feat/rebuild，基于 0cf8045 | 双端 Vulkan DUAL_PASS | REBUILD_PASS 与 COMPILER_PASS 各四次。PC13 翻转间隔 250000 → 100000 µs。验证跨文件断点重绑、失效提示、编译失败继续运行旧固件、切换工程、源码包导入后独立重编、运行包无关联 |

驱动断点 · 导出预览。本次通过文件选择回调和工作台命令验证，未手动操作系统文件选择器。未在第二台机器或 ARM GCC 环境重测。示例支持范围见 [README](../README.md)。


## 固件编译、HAL 兼容性与整体验收 · 2026-12-17

分支 `feat/firmware-build` 基于 `521b74d`。Windows x64 运行 `./tests/verify-both.ps1 -Vulkan` 得到 `DUAL_PASS`，C# 构建 0 警告、0 错误。12 月 17 日复查运行输入指纹与 12 月 15 日通过的回归一致，重新运行 CTest 12/12 通过。原生构建、标准版、.NET 版的 DLL SHA-256 均为 `D7B680859A064AEC78DC9216BD23DE90E163D360E509436CB5726D3473F57EAC`。两份部署的原生冒烟测试程序也与构建目录一致。

| 用例 | 验收结果 |
| --- | --- |
| [CompilerSmoke](../godot_project/tests/CompilerSmoke.gd) | 标准版和 .NET 版均通过无窗口及 Vulkan 测试。语法错误保留原固件，中文文件名编译成功并运行。真实 HAL GPIO 示例在 SysTick 断点观察到 PC13 翻转、计数从 0 到 1。导出再导入后保留应用源码、驱动源码和断点。见调试截图 |
| [CatalogSmoke](../godot_project/tests/CatalogSmoke.gd) | 两版 Vulkan 分别测试九种新元件，逐个从卡片添加、改名、接线、保存并重开。通过串口命令检查板载与外接 LED 同步变化 |
| [DigitSmoke](../godot_project/tests/DigitSmoke.gd) | 串口从 9 改为 8，GPIO 写入前命中源码断点，继续后 PA4 上升沿触发，点亮 e 段。另测拔线、撤销和重启 |
| 全量回归 | 工程管理、跨进程恢复、布线、输入、调试、串口、四通道分析仪、外部中断、PWM、矩阵键盘、ADC、DMA 和总线用例均通过。早前并发打开额外测试窗口时，串口诊断窗口检查曾失败一次。独立复测及串行全量验证通过，未确认最初失败的原因 |

HAL 依赖放在本机 `.build-local/hal-sdk`，已在独立目录验证 [setup-hal.ps1](../tools/setup-hal.ps1) 下载固定版本，也验证了已有依赖的版本核对。未安装 SDK 时回归脚本明确提示跳过编译用例，本次验收包含四次 `COMPILER_PASS`。兼容范围限单文件裸机 C 及所附的 HAL GPIO 工程，没有验证完整 CubeMX 项目、RTOS 或其他操作系统。

## 温湿度实验和协议记录

分支 `feat/serial-buses` 基于 `da61952`，Windows x64 CTest 12/12，双端 Vulkan 回归 `DUAL_PASS`。部署 DLL SHA-256 为 `D7B680859A064AEC78DC9216BD23DE90E163D360E509436CB5726D3473F57EAC`。

[原生测试](../tests/bus_test.cpp) 检查 ELF/BIN 的无应答、传感器更新、串口中断、显存变化和断开显示设备。[工作台测试](../godot_project/tests/BusSmoke.gd) 检查 v3 重开、25°C 和 60% RH、变更为 −7°C 和 83% RH、串口回传、地址、CRC、SPI 页指令和过滤，分别断开 SDA 与 MOSI。[设备截图](weather.png) · [协议截图](protocol.png)

参考 [ST RM0008](https://www.st.com/resource/en/reference_manual/cd00171190.pdf#page=757)、[Sensirion SHT3x-DIS](https://sensirion.com/media/documents/213E6A3B/63A5A569/Datasheet_SHT3x_DIS.pdf) 和 [SSD1306 控制器资料](https://manuals.plus/m/8fe35c27b7af1d3602f6b675ad4f5c1a661c5ac93a44da199d7c150ad821cdef)。覆盖本示例使用的事务和默认接线，未进行逐位电气时序验证。

## USART1 接收中断和 DMA1 通道 1

分支 `feat/irq-dma` 基于 `c4d7992`，Windows x64 CTest 11/11，双端 Vulkan 回归 `DUAL_PASS`。部署 DLL SHA-256 为 `9C2D073845FD0EF8C5586324E7E2FFAD381E12181D9E7D93E15AA350A14B3AC1`。

[原生测试](../tests/irq_dma_test.cpp) 核对 ELF/BIN 的 WFI 唤醒、接收中断计数、DMA 剩余长度、连续两个字节触发、复制后重新采样。[工作台测试](../godot_project/tests/DmaSmoke.gd) 发送 s、s、s、s、c 后暂停，在 0x20000000 和 0x20000010 分别读出相同的 0、1024、2048、4095 四个小端半字。[终端截图](dma.png)

参考 [ST CMSIS 设备头文件](https://github.com/STMicroelectronics/cmsis-device-f1/blob/master/Include/stm32f103xb.h) 的 USART1 IRQ 和 DMA1 寄存器定义。当前按事务完成传输，未测试总线仲裁或中断抢占。

## 电位器、ADC1 与万用表

分支 `feat/analog` 基于 `dd000cf`，Windows x64 CTest 10/10，双端 Vulkan 回归 `DUAL_PASS`，部署 DLL SHA-256 为 `546399C5C7A710CEFBE0F15ECDAF8AA249482D991C30B0E04357DFA60ABB0E7C`。

[内核用例](../tests/adc_test.cpp) 检查软件触发的 ADC1_IN3、读 DR 清 EOC、空输入和调光的实际边沿。[工作台用例](../godot_project/tests/AnalogSmoke.gd) 检查电位器撤销重做、保存、拖动、0/25/50/100% 位置，万用表电压、频率和占空比，断线及 ELF/BIN。窗口另检查 LED 发光强度。[中点截图](adc.png)

ADC 寄存器定义对照 [ST F103xB CMSIS 头文件](https://github.com/STMicroelectronics/cmsis-device-f1/blob/master/Include/stm32f103xb.h)。本轮使用理想直流分压，未验证通用模拟电路或实物精度。

## 4×4 矩阵键盘与动态扫描

分支 `feat/key-matrix` 基于 `c0ae38a`。Windows x64 原生重建后 CTest 9/9，两端 `./tests/verify-both.ps1 -Vulkan` 输出 `DUAL_PASS`。部署 DLL SHA-256 为 `C66CB5781E65D81677CBF330817C96D759200F2FE439094576DB48B41019372A`。

[MatrixSmoke](../godot_project/tests/MatrixSmoke.gd) 覆盖 19 条接线保存重开、ELF/BIN、初值 1234、输入 5901、长按、退格、清空、行线与位选断开、停止后释放。窗口测试按键坐标取自 3D 键帽。截图期间的排队事件会影响模拟按压时长，现先处理积压帧并在松开前检查退格结果。[运行截图](matrix.png)

## 三色灯、舵机与网络 PWM 实测

分支 `feat/pwm-components`，基准 `72e50ea`。Windows x64 CTest 9/9，标准版和 .NET 版的无窗口和 Vulkan 回归 `DUAL_PASS`。本轮沿用上次 EXTI0 原生扩展。

[PwmDeviceSmoke](../godot_project/tests/PwmDeviceSmoke.gd) 在保存重开后验证三路 1 kHz 的 250、500、750 µs 高电平，F3 的 50 Hz 与 1500 µs 读数，冻结分析仪后串口四种指令、CPU 暂停、断信号、断电和重启。初次截图发现只更新了舵机目标而画面停在中途，现按虚拟时间移动时重绘。Vulkan 另检查实际渲染的舵臂末端像素及灯罩颜色。[运行截图](pwm-devices.png)

## EXTI0 外部中断 · 2026-12-15

分支 `feat/exti0` 基于 `aeb80a0`。Windows x64 原生重建后 CTest 9/9，双端 Vulkan 回归 `DUAL_PASS`。部署 DLL SHA-256 为 `0A220438CABD26B05B368E418F8AEE1336B7EB265EDF711B50C182ED2FCB4061`。

- [内核测试](../tests/exti_test.cpp) 覆盖上升沿选择、屏蔽和 NVIC 挂起、写 1 清除。使用 ELF 和 BIN 验证下降沿唤醒 WFI、长按一次、释放不触发。10 ms 抖动的按下阶段产生 3 次中断，按住 B 启用 20 ms 屏蔽后为 1 次，重新使能后再次按下可触发。
- [工作台测试](../godot_project/tests/ExtiSmoke.gd) 在两个版本分别以无窗口及 Vulkan 1000×640 验证工程重开、向量 22、F9 源码断点、PR 清除和继续翻转 PC13。[接线与中断计数](exti.png)
- 寄存器与向量参考 [ST RM0008](https://www.st.com/resource/en/reference_manual/cd00171190.pdf#page=214) 和 [STM32F103xB CMSIS 头文件](https://github.com/STMicroelectronics/cmsis-device-f1/blob/master/Include/stm32f103xb.h)。本轮实验实测 PA0，未分别在 PB0、PC0 上复测，也未与实物板对比。

## F12 四通道逻辑分析仪 · 2026-12-15

分支 `feat/logic-analyzer` 基于 `3ae706f`。Windows x64 重建并核对部署 DLL 及测试程序，CTest 8/8，双端 Vulkan 回归 `DUAL_PASS`。DLL SHA-256 为 `D8D1334C4CBA40E29A36E3146564C6736006CA3DF48BDB1AC4A07784E5C6E8E0`。

[原生用例](../tests/input_test.cpp) 检查网络冲突传播、虚拟时间戳及触点边沿。[工作台用例](../godot_project/tests/AnalyzerSmoke.gd) 覆盖 PWM 周期 1000 µs 与三档高电平宽度、冻结和重新采集、双游标、平移、调试暂停和上下沿触发。10 ms 抖动测得五个边沿，软件消抖后 PC13 翻转一次。[触发截图](analyzer.png)

首次整体验证曾在等待 1.55 秒虚拟时间后遇到窗口检查失败。现先等待 PWM 数据，再按 F12 并分别检查打开状态和视口边界。

## 一位共阴数码管 · 2026-12-15

分支 `feat/digit` 基于 `a82b3ed`。Windows x64 CTest 8/8，双端 Vulkan 回归 `DUAL_PASS`。本机重建后同步测试程序和 DLL，部署 DLL SHA-256 为 `050DCB6D38A25EE7CDC64387F1375D437A2D67817F97AF60CD828593E031D1B0`。

[DigitSmoke](../godot_project/tests/DigitSmoke.gd) 在标准版与 .NET 版分别通过无窗口和 Vulkan 1000×640 验证。检查工程重开、串口 0–9 回传、七段电平与发光材质、断开 g 后显示缺段、撤销恢复、K 悬空熄灭和 BIN 切换。[运行截图](digit.png)

## 串口收发与控灯 · 2026-12-15

分支 `feat/uart-rx`，基准 `6aa7eed`。Windows x64 重建原生扩展和固件后 CTest 8/8 通过，`./tests/verify-both.ps1 -Vulkan` 输出 `DUAL_PASS`，部署 DLL SHA-256 为 `B7C7EA94066EC60AD70A23EB19BF58C9F2F90DF666F92A0C5CD30F024FB321E8`。

- [内核](../tests/uart_rx_test.cpp) 检查 ELF/BIN、禁用接收、CRLF、查询、无效字节、PC13 电平、队列满和重启。
- [终端](../godot_project/tests/TerminalSmoke.gd) 在两端无窗口和 Vulkan 1000×640 验证文本与 HEX、输入拒绝、暂停保留草稿、源码行断点、单步与继续读取、BIN 重启。[终端截图](terminal.png)

## 保存后切换到最近工程 · 2026-12-15

基于 `45d4909`，在 `feat/project-history` 修复保存后最近列表重排导致的目标错位。新增 [ProjectSmoke](../godot_project/tests/ProjectSmoke.gd) 用例在修复前复现首项和末项错误，修复后覆盖首次保存、列表满 8 项、已有文件保存、取消另存、保存失败、放弃修改和目标失效。Windows x64 CTest 7/7，双端 `./tests/verify-both.ps1 -Vulkan` 输出 `DUAL_PASS`。

另在标准版用隔离配置触发 Windows 原生保存窗口，自动填写临时中文目录下的“工程切换.simlab”并点击保存。确认文件落盘、打开 PC13、三根接线和固件停止状态，得到 `NATIVE_DIALOG_PASS`。

## 界面专业化改版

分支 `feat/project-history`，保留交接时已有的未提交改动。界面改为中性石墨色、细分隔线、小字号和单色图标的桌面工具风格，强调色仅用于运行状态与主操作。新增 [UiTheme.gd](../godot_project/UiTheme.gd) 集中设计令牌与控件主题；[Workbench.gd](../godot_project/Workbench.gd) 改为标题栏加命令栏，3D 视口移除大标题浮层，右栏改为细线分隔的三段结构；同步调整 [调试器](../godot_project/DebuggerPanel.gd)、[元件库](../godot_project/PartLibrary.gd)、[波长视图](../godot_project/Scope.gd)、[接线视图](../godot_project/WiringView.gd) 和弹出面板配色。控件名称、快捷键、文案与测试依赖的接口未变。

- 执行 `./tests/verify-both.ps1 -Vulkan`，标准版与 C# 版均通过，输出 `DUAL_PASS`，共 79 条 `_PASS` 标记；部署 DLL 的 SHA-256 为 `7787606A5E4135D9EA8A5C3FCFCCEDF8D36030E2442D44AC061AE826CD1A1D3B`。覆盖工程、拓扑、输入、元件、布线、串口、调试器和工作台用例。
- 在 1000×640、1440×900 下截图核对空闲、运行、接线、寄存器、帮助和调试器界面，未出现溢出或截断。截图保存为 `.build-local/ui-*.png`。
- 本次未修改原生代码，未重跑 CTest；[README](../README.md) 引用的历史截图仍为旧界面，待设计确认后再统一更新。

## 工程管理与编辑历史 · 2026-12-14

分支 `feat/project-history` 基于 `main` 的 `45d4909`。Windows x64 原生 CTest 7/7 通过。执行 `./tests/verify-both.ps1 -Vulkan` 得到 `DUAL_PASS`，标准版与 C# 版均通过无窗口和 Vulkan 验证。已部署 DLL 的 SHA-256 为 `7787606A5E4135D9EA8A5C3FCFCCEDF8D36030E2442D44AC061AE826CD1A1D3B`。

| 测试 | 验证内容 |
| --- | --- |
| 格式迁移 | 加载 v1 直连、v2 拓扑和 v3 工程，验证 PC13 连线和停止状态 |
| 复杂工程 | 32 个元件、103 条导线、移动工程目录后重开，比较元件、线路、相机、布局、断点及观察项 |
| 便携包 | 自包含包导出和导入，验证源码断点，拒绝越界路径 |
| 编辑历史 | 连续 100 次撤销、100 次重做，改动后清除旧重做分支，Vulkan 下多次拖动事件合并成一条命令 |
| 故障恢复 | 文件损坏与未知版本保持原工作台，缺固件时恢复布局并允许重新关联。保留 3 个恢复点，最新点损坏时恢复上一份 |
| 跨进程 | 第一个 Godot 进程写入自动保存后跳过正常关闭流程，第二个进程使用同一隔离目录发现并恢复，确认固件未执行、文档待保存 |

[测试实现](../godot_project/tests/ProjectSmoke.gd) · [跨进程测试](../godot_project/tests/RecoverySmoke.gd) · [工程格式](PROJECT_FORMAT.md)

首次 Vulkan 回归曾出现一次接线预览目标断言失败。现在在鼠标事件分发后立即核对端子，下一帧继续检查预览网格及起点。跨进程测试模拟未正常关闭，未模拟整机断电；文件测试通过工程读写接口执行，未自动点击 Windows 原生文件对话框。

## 数字电路拓扑与 3D 导线

`feat/net-topology` 基于 `main` 的 `a994690`。Windows x64 原生 CTest 7/7，`./tests/verify-both.ps1 -Vulkan` 输出 DUAL_PASS。部署的原生 DLL 与两端使用的文件 SHA-256 均为 `DAC8241F14743976710DEE08B8CE43882477569EBBD5717927139C66B230A7D3`。

- [拓扑回归](../godot_project/tests/TopologySmoke.gd) 覆盖反向重复连接、公共电源、分支合并、断开后再分割、悬空提示、电源短接定位、潜在多驱动风险、稳定 ID、保存读取、旧版工程恢复及重复 ID 拒绝。接线时 PC13 经中间端子连接 PA3，检查两引脚高低状态一致。
- 原生测试将 PC13 的推挽输出与 PA3 合网，施加相反驱动并验证两端均为冲突。解除连接后 PA3 恢复 Z。运行或暂停时禁止改变电气连接，停止后可恢复编辑。
- Vulkan 1000×640 实测选线、折线路径拖动、改接、编辑线径与颜色、隐藏、隔离、删除和撤销。压力场景使用 30 个连接点和 100 条边组成 3 个网络，运行 1 kHz PWM。标准版在 61 个渲染帧中处理 2007 次 PA0 变化，C# 版在 61 帧中处理 2005 次。期间导线网格重建次数为 0。此项为短时响应测试，未测量长时间帧延迟分布。
- [网络面板](network.png) · 压力场景。自动避让采用升高跨越方式，未实现导线间防碰撞。当前为数字网络，模拟元件与协议保留接口。

## GPIO 输入、交互和工程管理

基于 `feat/component-wiring`（基准提交 `7402830`）。Windows x64 运行 `ctest --test-dir .build-local/out --no-tests=error --output-on-failure`，7/7 通过。执行 `./tests/verify-both.ps1 -Vulkan` 得到 DUAL_PASS。两端加载同一份扩展，SHA-256 为 `9E3F2CFBB450D203C86F0C0AEE36724D6EBB9AB6FBC96767E9DC5C528D73BAEE`。

- [内核测试](../tests/input_test.cpp) 在 ELF 与 BIN 中检查浮空、内部与外部上下拉、相反驱动、释放、抖动及暂停。INPUT_OD 测试固件通过 IDR 确认外拉、开漏拉低和释放，回传 Y。
- [交互测试](../godot_project/tests/InputSmoke.gd) 在两端用 Godot 窗口鼠标和键盘事件操作 3D 模型，验证 PA0 输入、PC13 输出、回弹、A/B 同按、失焦信号、长按、连续点击、拨码第二位、锁存重启、两电平模块冲突及暂停。测试使用模拟输入事件，未接入物理开发板。
- 实测变频实验两档翻转间隔为 500 ms 和 100 ms。消抖实验在 10 ms 模拟抖动下按下翻转、松开保持、再次按下翻转。三个实验的源码、ELF、BIN 摘要与索引匹配，均有 GPIOA_IDR 对应源码行。
- 使用临时工程验证保存、删除、撤销、重做、重新加载与拒绝损坏的数据。测试直接调用工程读写方法，未自动操作 Windows 文件选择器。
- [按键按下时的工作台](gpio.png)。GPIO 输入结果按数字状态解析，Z 与冲突的 IDR 读数约定为 0。下文为各阶段历史验证记录。

## F7 动态元件库与编辑

基于 feat/component-wiring 分支的已有接线实现，运行 `./tests/verify-both.ps1 -Vulkan` 得到 DUAL_PASS，另运行 CTest 6/6 通过。

- [PartsSmoke.gd](../godot_project/tests/PartsSmoke.gd) 在两种会话中各创建 20 个实例，验证模拟信号和真实 timer_pwm 固件下 PC13、PA0 两只 LED 独立响应。统计到四种状态组合。两次运行、停止后比较完整布局和接线。
- 在 1000×640 窗口通过鼠标与键盘事件验证拖放、移动、旋转、多选、复制、删除和取消。测试还覆盖分类、搜索、折叠、属性恢复、接线跟随、阻止重叠、端子注销及重建示范。
- [工作台](components.png) · 20 个实例。按键、开关仅测试摆放和禁用接线。未实现跨进程保存。

## F7 数字元件和 3D 接线

以 `7402830` 为基准，Windows x64 上执行 `./tests/verify-both.ps1 -Vulkan` 得到 `DUAL_PASS`。Godot 4.3 标准版与 .NET 版本使用相同的 C++ 扩展，SHA-256 为 `42266002A406B221A0EF4D902BF9DBA7E59BABADE17094DCF21950CB9CD443A7`。C# 构建零警告、零错误。单独运行 CTest 6/6 通过。

- [WiringSmoke.gd](../godot_project/tests/WiringSmoke.gd) 检查 PA0 高有效、PC13 低有效、引脚释放、非法连接与导线几何。使用内置闪灯固件验证亮灭、探针读数、暂停保持、继续、停止释放和重启保留接线。
- 在 1000×640 Vulkan 视图中验证 43 个拾取位置，并用鼠标事件验证双向拖线、吸附预览、改接、拒绝 5 V、取消、拆线及旋转缩放后的连接。原有工作台另在 1600×1000 验证。
- [接线截图](wiring.png) 展示低电平点亮 LED。验证范围为数字输出观察，未涵盖模拟负载、双向总线或跨进程保存。

## 会话状态与调试命令迁移 · 2026-12-13

Windows x64 上执行 `./tests/verify-both.ps1 -Vulkan` 得到 `DUAL_PASS`。C# 编译 0 警告、0 错误，另行运行的 CTest 6/6 通过。标准版与 .NET 版加载的 C++ 扩展 SHA-256 同为 `42266002A406B221A0EF4D902BF9DBA7E59BABADE17094DCF21950CB9CD443A7`，与本轮修改前一致。

- [会话回归](../godot_project/tests/LifecycleSmoke.gd) 验证加载中停止、重复启动、调试附加、单步未完成时拒绝重叠命令、暂停继续和停止后保留快照。独立的仿真节点分别用空路径和损坏的 BIN 触发同步与异步错误，再成功运行闪灯固件。
- TIM2 至 TIM4 的 12 个通道分别验证 PWM1、PWM2 与两种极性的 48 组组合，并检查关闭通道、停止计数及关闭时钟。两版 TIM3 断点均停在 250003 和 500003 µs，PA0 边沿计数均从 501 增至 1001。
- 两版均通过无窗口、Vulkan 1000×640 和 1600×1000 工作台测试。双版本脚本比较状态、定时器、串口和工作台的确定性结果，日志位于 `.build-local/session-native.log` 与 `.build-local/session-managed.log`。未做性能对比或其他平台验证。

## C# 会话兼容性 · 2026-12-13

Windows x64，Godot 4.3 stable 标准版与 .NET 版，SDK 8.0.428。C# 构建零警告、零错误。两个入口的 simbridge.dll SHA-256 均为 `42266002A406B221A0EF4D902BF9DBA7E59BABADE17094DCF21950CB9CD443A7`。

- CTest 6/6 通过。原版和 .NET 版均通过无窗口及 Vulkan 工作台测试，覆盖闪灯、PWM、中断、串口诊断与调试器。TIM3 两次停在 250003 和 500003 µs。
- `SessionSmoke.gd` 确认各自实际加载的脚本，比较全部 256 个字节的转义结果并检查启动、外设快照与停止。通过 `Run-Managed.cmd` 复测会话和 Vulkan 中断断点。
- 仅验证当前 Windows 本机开发环境。尚未制作独立的 .NET 发布包或测试其他操作系统。

## USART1 首次受阻诊断与断点复现 · 2026-12-13

Windows x64，Godot 4.3，Vulkan Forward+。桌面版与暂存版 `simbridge.dll` 的 SHA-256 均为 `42266002A406B221A0EF4D902BF9DBA7E59BABADE17094DCF21950CB9CD443A7`。

| 检查 | 结果 |
| --- | --- |
| CTest | 完整构建 6/6 通过。关闭固件构建与桥接扩展后，使用随附固件 4/4 通过 |
| ELF 与 BIN | 两种格式均在 PC `0x0800003C` 写入 `0x3F`。当时 CR1 为 `0x2000`，最终为 `0x2008`。本轮丢失 1 字节，发送 4 字节 |
| 重启与单步 | 地址断点在写入前命中。F11 后丢失数变为 1，成功数仍为 0。继续执行后收到 OK 及回车换行 |
| 15 组外设固件 | 验证关闭时钟后轮询状态寄存器、复位时写入 8 位数据、UE 或 TE 未使能、PB6 重映射恢复等情况。受阻读取未计作丢字节 |
| 工作台 | 无窗口与 Vulkan 均通过。清空串口文本保留诊断，换固件清除诊断，裸 BIN 可按地址定位，磁盘固件改变时拒绝按旧地址重启 |
| 既有回归 | 闪灯、定时器、TIM3 中断断点和调试窗口通过，1000×640 与 1600×1000 工作台通过 |

[实验工作台](uart_lab.png) · [首次受阻现场](uart.png) · 断点复现 · [原生测试](../tests/uart_test.cpp) · [工作台测试](../godot_project/tests/UartSmoke.gd)

在项目根目录使用 `./tests/verify.ps1 -Vulkan` 覆盖部署版本。诊断仅保留首个受阻访问。地址断点会在重启后首次执行该指令前暂停，同一条指令重复执行时可能提前命中。

## 工作台与调试器合并验证 · 2026-12-13

Windows x64 / Godot 4.3 / Vulkan Forward+。主项目 `godot_project/bin/simbridge.dll` 已与暂存构建核对，SHA-256 为 `066455E5F5217E2335CCB1F842178B7C322F900263A495B300BDBFBAA192E42F`。原独立调试目录作为旧版对照，本次验证针对 `STM32-Native-Lab`。

| 检查 | 结果 |
| --- | --- |
| CTest，启用 ARM Clang 和 pyelftools | 5/5 通过，覆盖外设规则、定时器、闪灯、调试内核及符号工具 |
| CTest，关闭固件重编译和 Godot 扩展 | 3/3 通过，使用随附的 ELF 与 BIN，包含调试内核 |
| 主窗口及调试器 | 无窗口和 Vulkan 均通过。重跑两次无索引 BIN 均命中同一地址。窗口隐藏后仍显示暂停及断点状态，主窗口可继续。选中与移除观察项、F6 暂停、运行中附加和退出调试通过 |
| 源码一致性 | 已拒绝同名错版源码、错误 ELF 清单与错误 BIN。使用两个编译单元验证同名静态变量均以独立地址列出。选择 ELF 后再修改源码，启动时失效行断点消失，手动地址保留 |
| 闪灯 | 在 `blink_count++` 处暂停，F11、F10 后计数从 0 变为 1，SRAM 读取一致，MMIO 读取被拒绝 |
| TIM3 中断 | 两次命中 `timer_pwm.c` 第 37 行，向量为 45。时间 250003 和 500003 µs，PA0 边沿数 501 和 1001。暂停观察 150 ms，外设、串口和波形无变化。F11 后虚拟时间增量不超过 1 µs，F10 仍处于中断内。继续及退出调试后 PC13 与串口恢复 |
| 工作台回归 | 13 组外设配置、两组 ELF/BIN、F2/F3 工作台、Vulkan 1000×640 与 1600×1000 通过 |

暂停中的工作台 · 中断源码与 CPU 寄存器 · [主窗口测试](../godot_project/tests/UnifiedSmoke.gd) · [符号回归](../tests/symbols_test.py)

使用构建时的 Python 环境执行 `ctest --test-dir .build-local/out --no-tests=error --output-on-failure`。在项目目录运行 `./tests/verify.ps1 -Vulkan` 检查桌面版。无 ARM 编译器的配置可指定 `-DSIM_BUILD_FIRMWARE=OFF -DSIM_BUILD_BRIDGE=OFF`，构建后对对应目录运行 CTest。

## 定时器、PWM、SysTick 与中断 · 2026-12-13

本机 Windows x64 已重编译并替换原生扩展。桌面运行库与构建产物 SHA-256 一致。使用内置 Godot 4.3，在项目目录执行 `./tests/verify.ps1 -Vulkan` 通过。

| 实验 | 检查 | 实测结果 |
| --- | --- | --- |
| TIM2_CH1 / PA0 | 1,600 个完整周期、预装载切换 | 周期均为 1,000 µs，高电平宽度为 250、500、750 µs |
| SysTick | 每 1 ms 中断一次，ISR 调整 CCR1 | 1,600 次中断，占空比循环后回到 25% |
| TIM3 | 250 ms 更新、WFI 唤醒、异常返回 | 6 次更新中断，PC13 翻转且串口亮灭顺序正确 |
| TIM4_CH1 / PB6 | 72 MHz HCLK，APB1 /4，定时器 36 MHz | PWM2 低 30 µs、高 70 µs，比较中断仅进入 1 次 |
| SysTick /8 和中断屏蔽 | COUNTFLAG 读清、PRIMASK、NVIC 使能和挂起、复位时钟门控 | 固件所有自检通过 |
| 重放 | ELF 单次运行 1,600,100 µs，BIN 每段 137 µs | 逐事件引脚、电平与时间戳相同 |
| 桌面工作台 | 无界面、Vulkan 1000×640、1600×1000 | 两个实验切换、F3 通道选择和停止后保留波形均通过 |
| 历史回归 | 13 组 GPIO、USART、时钟与重映射固件，闪灯示例 ELF/BIN | 全部通过 |

[实验截图](pwm.png) · [F3 截图](timers.png) · [计时断言](../tests/timer_test.cpp) · [中断固件自检](../tests/irq_fixture.c)

寄存器与异常模型参考 ST [RM0008 定时器章节](https://www.st.com/resource/en/reference_manual/rm0008-stm32f101xx-stm32f102xx-stm32f103xx-stm32f105xx-and-stm32f107xx-advanced-armbased-32bit-mcus-stmicroelectronics.pdf#page=388) 和 [PM0056 内核外设章节](https://www.st.com/resource/en/programming_manual/cd00228163-stm32f10xxx-20xxx-21xxx-l1xxxx-cortex-m3-programming-manual-stmicroelectronics.pdf#page=151)。测试验证的是指定配置下的模拟行为，未与物理板卡逐周期比对。仅支持基本 MSP 异常帧与非嵌套处理。上阶段记录中的限制描述对应当时的版本。

## 外设配置检查 · 2026-12-13

Windows x64 重新编译并部署了 `godot_project/bin/simbridge.dll` 和 `tests/bin/core_smoke.exe`。使用项目原有的 Unicorn 2.1.4、Godot 4.3、LLVM-MinGW 21.1.5、MSYS2 UCRT64 libelf 0.8.13-7 和原版本 Godot C++ 绑定。内置示例固件未改动。

### 三个原始问题复测

对同一 blink_uart.bin 的临时副本分别省略一处配置写入。以下数据是新 DLL 在 Godot 中每组运行约 1.5 秒的实测结果。具体次数受主机性能影响。

| 省略的配置 | PC13 状态变化 | USART1 输出 | 判定 |
| --- | ---: | ---: | --- |
| RCC_APB2ENR 外设时钟 | 0 | 0 B | 通过 |
| GPIOC_CRH 输出模式 | 0 | 59 B | 通过 |
| USART1_CR1 使能 | 8 | 0 B | 通过 |

### 可重复执行的测试

- 运行 `./tests/verify.ps1 -Vulkan` 通过。内置 ELF/BIN 的 PC13 时序均为 H@0、L@0、H@250001 µs，USART1 按顺序输出 LED ON 和 LED OFF。窗口尺寸 1000×640、1600×1000 与无界面测试均通过。
- `tests/peripheral_fixture.c` 由 ARM 目标 Clang 编译成 13 组 ELF。每组在核心执行 100 µs，逐项比较完整的 GPIO 事件序列和串口内容。包括正常配置、启动轮询、全部或单独关闭时钟、缺少通用输出、缺少 UE/TE、未配置 TX、PB6 重映射、开漏释放、BSRR 优先级、软复位与重新启用。13 组全部通过。
- `tests/workbench_smoke.gd` 对其中 6 组执行原生扩展和工作台联测，检查 Z 状态、串口受阻计数、重映射标注及配置提示。停止保留快照，换文件清空。
- 参考 [ST RM0008](https://www.st.com/resource/en/reference_manual/rm0008-stm32f101xx-stm32f102xx-stm32f103xx-stm32f105xx-and-stm32f107xx-advanced-armbased-32bit-microcontrollers-stmicroelectronics.pdf) 中 RCC、GPIO/AFIO、USART 章节。当前只模拟部分寄存器行为。关闭 GPIO 时钟会阻止寄存器访问，保留已经配置的输出。复位会释放输出。F2 每约 120 ms 刷新一次，无法捕捉所有瞬态。
- 时钟启动测试覆盖 HSE、PLL 就绪、系统时钟切换与 FLASH_ACR 读回。未模拟晶振稳定时间、实际时钟频率、闪存等待周期和波特率时序。尚未实现的寄存器仍可能返回 0，完整 HAL 工程仍可能等待中断或未实现的外设。

## 桌面工作台更新 · 2026-12-13

对比修改前和运行示例。使用项目自带的 Godot 4.3、Windows x64 原生库、固件和核心测试程序。当时未重编译内核或改动固件。

- 核心测试覆盖 ELF/BIN 装载、时间戳、串口顺序和重放，两种格式均得到 PC13 的 H@0、L@0、H@250001（单位 µs）。工作台等到有时间间隔的回升沿才判定闪灯。
- 工作台测试覆盖 40 个排针、板载灯定位、键盘启动、停止留档、选择文件不执行、切回示例、重跑清空、跨包串口文本识别及波形历史回绕。无界面运行时跳过 3D 定位测试。
- 另用临时中文路径测试，空 BIN 正确返回退出码 2。测试中观察了 1000×640、1280×760 和 1600×1000 的窗口。

### 旧版仿真偏差（已在上方复测）

使用内置 blink_uart.bin 的三个独立临时副本，各跳过一处配置写入。三个副本仍全部输出 `NATIVE_SMOKE_PASS`。原件未改，临时副本已移除。这个测试只验证事件流，不能确认外设正确初始化。

| 跳过的配置 | 仍然观察到 | 后端待改位置 |
| --- | --- | --- |
| RCC_APB2ENR 外设时钟 | 板载灯和串口都有输出 | `write_register` 应根据时钟使能处理访问 |
| GPIOC_CRH 的 PC13 输出配置 | 板载灯仍闪烁 | `latch` 应区分 ODR 锁存变化和引脚驱动状态 |
| USART1_CR1 的 UE 和 TE | 仍显示 LED ON / OFF | 应校验 USART1 使能状态再发出 TX |

复测可分别省略 `firmware/blink_uart.c` 中相应的寄存器配置写入，编译到临时路径，使用带超时的测试验证。修正时需要保留初始化阶段先写 ODR 再启用输出的正常用法，并增加默认低电平直接切到输出模式的测试。

此外，已映射但尚未实现的寄存器可能读回 0 或忽略写入。使用时钟就绪轮询的程序可能一直等待。当前额外提供 5 秒无 PC13 和串口活动提示，这条提示不代表内核确认了卡死。

## 原始核心与构建记录

- 在 Linux 使用 GCC 14、CMake/Ninja、Unicorn 2.1.1、libelf 0.192 与 Godot C++ 4.3 stable 绑定编译通过。
- CTest：`core_blink_uart` 通过。覆盖 ELF 符号、BIN/ELF 装载和重播一致性、GPIO 时间戳与翻转、USART1 文本、队列 FIFO 和溢出。
- Godot 4.7.2 无界面运行两种格式均输出 `NATIVE_SMOKE_PASS pc13_low=1 pc13_high=1 uart=LED_ON+LED_OFF edges=3`。
- Windows x64：LLVM-MinGW 21.1.6/CMake 交叉编译与链接通过，PE 导出 `simbridge_library_init`。使用 Unicorn 2.1.4 Windows DLL 与 MSYS2 UCRT64 libelf 0.8.13-7。自身工程不包含浏览器组件。
- 在用户 Windows 实机执行 core_smoke.exe：ELF/BIN 都通过 PC13、UART、队列、符号、重载及回放。
- 第三方来源：Godot C++ 绑定 fbbf9ec4efd8f1055d00edb8d926eef8ba4c2cce；Windows libelf 来自 MSYS2 官方包；Unicorn 作为单独运行库取自上游发布。先查阅各项目许可，再向第三方打包或分发。

- 实机 Godot 4.3 stable：BIN 和 ELF 无界面均通过，且无渲染告警。额外在 Vulkan Forward+ 真机启动 ELF 测试，通过同样的 LED 与串口条件。


## 内置代码编辑器 · 2026-12-17

6C-4 分三阶段合入 main。CODE_EDITOR_PASS 覆盖编辑器入口、C 源码加载、保存、编辑状态、Ctrl+S、编译并运行。无窗口回归与 Vulkan 桌面回归均输出 CSHARP_PASS。

## 6C-5 · 工作台编译并运行

从 2cd97f0 建立 feat/6c-build-run。CodeEditorSmoke 在无窗口和 Vulkan 1000×640 下验证源码副本、切换文件保护、编译报错保留固件、编译期间切换工程和只编译不启动。多文件 PC13 修改 include/led.h 后通过工作台按钮启动，测得相邻翻转间隔 100000 µs，允许偏差 1 µs。测试通过信号调用按钮和快捷键，未自动操作 Windows 原生文件选择器。

## 6C-6 · 单一桌面入口

从 3240c78 建立 feat/6c-single-launcher。根目录只保留 Run-Managed.cmd。无参数启动实测打开 SimLab 工作台，向测试窗口发送关闭请求后进程正常退出。仓库内临时 APPDATA 下曾出现一次 Godot 着色器缓存写入错误，在系统临时目录下复测未复现。窗口仍使用 Godot 4.3 .NET 工程模式，未导出独立 Release 安装包。

验证脚本检查根目录的启动文件数量，再用带参数的同一入口运行 C# 会话测试，输出 LAUNCHER_PASS。提交钩子检查启动文件清单和构建输入指纹。

## 7A · 首次异常外设访问

从 1fdab53 建立 feat/7a-mmio-diagnostics。CTest 12/12。IncidentSmoke 用临时 C 固件验证三个外设和三类原因、字节通道、半字和整字、循环计数、重复读取快照、正常 ADC 读零、WFI 和重启清空。正常 Weather 的 ELF 和 BIN 在原生测试中均无异常记录。范围仅限 ADC1、I2C1、SPI1 的固件 MMIO，未推断真实芯片上的故障。

## 7B · 事务定位和导出

从 0aa0d23 建立 feat/7b-trace-navigation。CTest 12/12，原生 Weather 测试核对 ELF 和 BIN 的 NACK 地址与时间。BusSmoke 的 TRACE_PASS 覆盖运行中跳转源码、暂停和恢复、无映射地址、SDA 与 MOSI 断线定位。IncidentSmoke 从 F2 的第二条记录定位源码。CSV 测试用构造的跨界事务和反向游标验证中文路径、筛选、单位和历史截断字段，直接调用保存逻辑，未自动操作系统文件选择器。连接多个同类设备时停用无法确定目标的定位操作。

## 阶段 8 · TIM3、ADC1 与循环 DMA

- 8A 从 e56654b 建立 feat/8a-adc-trigger。CTest 13/13，adc_trigger 用 137 µs 和 1000 µs 两种步长检查每个毫秒边界前后的转换计数。第 4 次转换停表，之后 5 ms 无新转换。原有软件触发回归通过。
- 8B 从 2d7bac5 建立 feat/8b-dma-interrupts。CTest 14/14，dma_cycle 逐点核对 CNDTR 和中断次数。WFI 唤醒后依次记录半满、完成、半满、完成。第 96 点验证 SRAM 前后两半和暂停时间。第 128 点关闭 NVIC，第 160 点确认半满标志和挂起位仍保留。8A、8B 均通过 C# 无窗口回归。
- 8C 从 ad171a5 建立 feat/8c-sampling-lab。CTest 14/14。SamplingSmoke 验证 ELF、BIN 的 PA3 输入、半满和完成计数、F8 暂停读取 128 B、环形缓冲区与曲线逐点相符、恢复后采样继续。ExperimentSmoke 检查八个实验副本。原 DMA 指令采样和复制测试保留。见[实机截图](sampling.png)。

## 面包板、自动布线与代码补全

- 9A 从 db0c2de 建立 feat/9a-breadboard。BREADBOARD_PASS 检查 144 孔、槽两侧隔离、跨区跳线、经电源轨点亮 LED、工程保存和删除撤销。Vulkan 加测 3D 孔位拾取。
- 9B 从 9458a8e 建立 feat/9b-auto-wire。AUTO_WIRE_PASS 在 1000×640 下验证取消、按选择范围补线、手工改接保护、整理前后端点一致、撤销重做、保存和运行锁定。
- 9C 从 18afd84 建立 feat/9c-ide-completion。COMPLETION_PASS 验证输入前缀后自动弹出、确认插入、手动快捷键、当前文件变量、多文件函数和宏、注释及字符串抑制、切换工程后清空索引。测试通过编辑器信号模拟快捷键，未覆盖输入法对 Ctrl+空格的拦截。

## 10A–10C 面包板回归

- `MountingSmoke.gd` 由两个进程写入和重开同一份工程，另测损坏孔位、开发板坐标历史、工程包导入和删板撤销。
- `BreadboardSmoke.gd` 逐孔检查三种板型的网络，Vulkan 模式检查旋转选孔。`AutoWireSmoke.gd` 检查全尺寸板的四段供电。
- `InsertionSmoke.gd` 检查占孔回滚、换孔、旋转、固件驱动 LED、运行锁定和带板移动。Vulkan 模式模拟鼠标拔插按键并检查预览。用 `-- --screens` 可在本地构建目录生成插接截图。

## 10D–10E 开发板和跳线

- `BluePillSmoke.gd` 验证迷你板提示、占孔回滚、40 针导通与未实现引脚隔离、实际闪灯程序、运行锁定、撤销重做、旋转和文件重开。Vulkan 模式还验证拖动取消和排针对孔。
- `JumperSmoke.gd` 在 Vulkan 下验证同板自动布线、手工线保护、贴板路径、跨板飞线、撤销、重开、PC13 驱动 LED，以及正负轨短接后的定位。

## 11A · 工程资源与导航

`ExplorerSmoke.gd` 在无窗口和 1000×640 Vulkan 下检查空工程、单文件、多文件清单、点击头文件、另存与重新打开。修改头文件后刷新并切换文件，验证编辑内容保留。关闭时分别取消和放弃修改。替换清单后点击旧条目，确认不会误开其他文件，缺失项禁用。运行固件后从左栏调试，验证暂停、主窗口继续、F2 寄存器和 F8 调试器。通过标记为 `EXPLORER_PASS`。

1000×640 工程资源截图

## 11B · 编辑区与输出区

`WorkspaceSmoke.gd` 在 1000×640、1600×1000 两种 Vulkan 窗口下检查标签切换、未保存缓冲区、侧栏折叠和输入焦点。在多文件工程副本的 `drivers/led.c` 第 3 行插入语法错误，按 Ctrl+B 后切换到 main.c，用鼠标点击问题列表并核对文件、行号及焦点。修复后按 Ctrl+Shift+B 启动，检查 ELF 路径、串口显示、面板边界和工程切换，再用 `#warning` 检查编译成功时的警告。通过标记为 `WORKSPACE_PASS`。

1000×640 截图 · 1600×1000 截图

## 11C · 首次闪灯引导

`FirstLabSmoke.gd` 在隔离的测试目录中触发欢迎窗口，检查跳过后工程指纹不变、偏好写入、再次调用不弹窗、实验库重新进入和直接开始。通过鼠标事件从 J2 拖到 B28，检查误运行旧固件、拔掉供电线、定位和补接。在 led.h 写入语法错误后检查行号跳转，改为 100 ms 并重新编译运行，核对 PC13 翻转和波形通道。验证取消重置、重置副本、自动布线和退出引导。通过标记为 `FIRST_LAB_PASS`。

[欢迎与跳过](welcome.png) · [孔位提示](first-lab.png) · [PC13 翻转间隔](first-success.png)

## 12A · C 源码导航

`NavigationSmoke.gd` 检查 PC13 多文件工程的实现优先、头文件宏、位置返回、嵌套参数、注释、未保存保护和清空索引。通过标记为 `NAVIGATION_PASS`。

界面截图

## 12B · 编译诊断

`DiagnosticsSmoke.gd` 在被两个源文件引用的头文件中同时引入错误和警告，检查去重、排序、行背景、双向快捷键、插入新行、旧位置保护和修复后重编。通过标记为 `DIAGNOSTICS_PASS`。

界面截图

## 12C · 可选 clangd 补全

`SemanticSmoke.gd` 模拟服务缺失并编译多文件工程。检测到 clangd 后检查未保存缓冲区、清单宏、包含目录和指针成员，安装 HAL SDK 时还核对 GPIO 结构体成员和实际插入。检查 `SEMANTIC_PASS`，具备依赖时同时检查 `CLANGD_PASS` 与 `HAL_COMPLETION_PASS`。本机验证使用 clangd 21.1.5。

界面截图

### 源码与固件版本

VERSION_PASS　多文件工程首编、头文件和宏变动、未保存修改、只读快照往返、错误保留原固件、切换工程。

### 在编辑器设置断点

POINTS_PASS　同名 led.c 隔离、F9 预设、鼠标点击、F8 双向同步、实际命中驱动行、插入新行重编后旧断点停用。

### 在主窗口跟随调试

PAUSE_PASS　主窗口 F5、F8、F9、F11、F12 和 Shift+F5，跨文件命中 SysTick 与驱动，观察 interval_ms，验证 PC13 相邻翻转间隔 100000 µs（允许 1 µs 偏差），未保存缓冲区和无映射 BIN。

### 指定元件信号脚

ASSIGN_PASS　检查冲突阻止、三类元件、旧线保护、撤销重做、保存重开及无效引脚拒绝。

### 从元件检查信号

PINTRACE_PASS　从 LED 的 D28 孔追踪 J2、B28 和 PC13，验证断开、PA1 错接、浮空输入解码、运行时推挽输出、翻转、CH1 和停机。

### LED 排障实验

REPAIR_PASS　从实验库重置副本，定位 PA1 错接、Delete 拔线、自动补线，验证浮空输入与修正后的真实翻转，跳过保留运行状态并核对模板摘要。

### 开发环境检查

ENVIRONMENT_PASS　正常环境检查后，在测试进程移除开发工具路径，确认提示 Python 缺失且预编译程序实际闪灯。

### Windows x64 便携包

- 先执行 `./tools/managed.ps1 -BuildOnly` 和 `./tests/verify.ps1 -Vulkan`，检查 PORTABLE_PASS 与 CSHARP_PASS。再运行 `python -X utf8 tools/portable.py` 和 `./tests/portable.ps1 -BuildSource`。
- 本机实测 Windows 11 家庭版、RTX 5070 Laptop、Vulkan。中文及空格目录、临时 APPDATA、仅系统 PATH、包内 .NET 8.0.34。核对 NATIVE_SMOKE_PASS、PRIVATE_RUNTIME_PASS、PORTABLE_PASS、PORTABLE_BUILD_PASS、PORTABLE_ARCHIVE_PASS。两次打开 13 个实验之间重启进程。重编使用开发机已配置的工具链和 pyelftools。
- 独立无开发环境的 Windows x64 系统仍待验收。本机隔离进程仍共享系统组件和驱动。另一次将 APPDATA 置于多层嵌套目录的试验出现着色器缓存写入错误。保留正常长度的用户配置路径。
- 打包清单见 [PORTABLE.md](PORTABLE.md)。本地试用包不含外部 SDK、用户工程和编译缓存。未核准公开分发。

### 16A · 首次闪灯反馈

运行 `./tests/verify.ps1 -Vulkan`，检查 FEEDBACK_PASS、FIRST_LAB_PASS、REPAIR_PASS 和 CSHARP_PASS。见反馈窗口。

- 真实闪灯后多次刷新仍只完成一次。取消重置不新增尝试，确认重置后退出，显示 1 / 2 和 50%。再次开始后从磁盘重读首次成功与最近接线步骤。清除后重读为空。LED 排障不增加计数。
- 核对手选卡点出现在摘要中，工程路径不出现。源码一致时可进入现有文件清单预览，未保存和未构建时禁用导出。自动化测试不写入系统剪贴板，不发送反馈。

### 16B · clangd 实时检查

在安装本地 clangd 的机器运行 `./tests/verify.ps1 -Vulkan`。SemanticSmoke 在未保存的缓冲区检查变量类型、语法错误及跳转，修正后清除提示，改写后丢弃旧请求。检查 INSPECT_PASS、CLANGD_PASS 和 SEMANTIC_PASS。缺少工具时仅检查离线回退。见编辑器截图。

### 16C · 双按键中断

- 重建 SimCore、SimBridge 和固件，执行 CTest。exti_button 覆盖上升沿、下降沿、IMR、NVIC 优先级和逐位写 1 清除。dual_button 使用 ELF 与 BIN 检查 WFI 唤醒、按住、松开、同时按下及 PC13 变化的虚拟时间。
- 同步 DLL、两个烟雾测试程序和 key_dual 固件四件套，核对 SHA-256。运行 `./tests/verify.ps1 -Vulkan`，检查 DUAL_UI_PASS、EXTI_UI_PASS 和 CSHARP_PASS。通过工作台载入、保存重开、F9 断点、F5 继续，检查 EXTI1 向量 23、挂起清除和独立计数。[双按键实验](Dual.png)

### 17A · LESSON_SWITCH_PASS 覆盖取消、保存失败、保存后切换 GPIO 副本和重开原工程

运行 `./tests/verify.ps1 -Vulkan`，核对新增标记和 CSHARP_PASS。[界面截图](Switch.png)

### 17B · BUTTON_PINS_PASS 验证五个实验、PA1 补接、撤销、改名、手工线保护和工程包往返

运行 `./tests/verify.ps1 -Vulkan`，核对新增标记和 CSHARP_PASS。[界面截图](ButtonPins.png)

### 17C · CENTER_PASS 覆盖实验标识、分类搜索、独立源码副本、13 个实验保存重开与启动，以及两种窗口尺寸

运行 `./tests/verify.ps1 -Vulkan`，核对新增标记和 CSHARP_PASS。[界面截图](experiments.png)

### 18A · 13 个实验的源码副本

EXPERIMENT_PASS 检查每个实验的预编译和源码启动、重编后的实验身份及布局。CLONE_PASS 在中文空格目录修改双按键，导出并导入源码包，重建后制造编译错误，再用保留的固件在 EXTI1 命中断点，确认 B 点亮 LED，模板摘要不变。 [截图](experiments.png)

### 18B · 多文件编辑

DRAFTS_PASS 在同一工程切换两个同名 C 文件和头文件，检查草稿、光标、滚动、撤销重做、取消关闭、放弃和保存关闭。模拟外部改动，确认编译前拦截且不覆盖文件。恢复后重编，逐项核对调试快照。另检查 NAVIGATION_PASS、POINTS_PASS、PAUSE_PASS、WORKSPACE_PASS。 截图

### 18C · 问题面板

安装 clangd 后检查 LIVE_ISSUES_PASS 和 CLANGD_PASS。用中文注释和两个语法错误验证逐条定位、版本与来源，切换文件和关闭服务保留最近构建结果。DIAGNOSTICS_PASS 与 WORKSPACE_PASS 覆盖离线编译、旧记录拒绝定位和快捷键。 截图

### 19A · 双按键面包板

DUAL_BOARD_PASS 检查区域占用、过期预览、手工线保护、46 个插接孔、6 根贴板跳线、撤销重做和保存重开。对照直连版，两路中断各计一次，LED 先亮后灭。协议测试等待采样记录中的第二帧串口文本。 [截图](DualBoard.png)

### 19B · 多端子信号检查

TERMINALS_PASS 检查 RGB 和数码管各端子，e 段断线、错接、缺地、多个 GPIO 和缺失采样。编译 PA4 浮空输入固件，检查输出模式、CH3 绑定与失效、面包板孔组定位。另检查 PINTRACE_PASS 与 PROBE_PASS。 截图

### 19C · 双按键动态排障

DUAL_GUIDE_PASS 覆盖未启动、按键断路、LED 断路、屏蔽 EXTI0、错误 PC13 写入、先按 B、正确点亮熄灭、暂停继续与重启清空。使用真实输入边沿、中断计数与 LED 状态。 [截图](DualGuide.png)

## 24A · 双语入门

Windows x64 / Vulkan，1000×640、1600×1000 [英文首屏](English1600.png)。LanguageSmoke 检查语言写入、缺词回退、两种语言实际运行到 PC13 翻转和窗口边界。参见[双语入门](QUICKSTART.md)。高级工具及部分动态消息仍用中文。F1 可切回中文。

## 24B · 本地离线安装

Windows x64、RTX 5070 Laptop、Vulkan 1.4.341、随包 .NET 8.0.34。python -X utf8 tools/portable.py 生成约 98.6 MiB ZIP，展开约 234.2 MiB。./tests/portable.ps1 -TestInstaller 在隔离 PATH、临时用户目录、中文空格路径运行，PRIVATE_RUNTIME_PASS、PORTABLE_ARCHIVE_PASS、INSTALL_PASS。15 个实验保存、跨进程重开、调试和卸载保留新增工程与修改文件通过。详见[安装说明](PORTABLE.md)。未在独立干净系统断网复验，暂限本地。

## 24C · 候选包

从 ae855fa 的独立本地克隆运行[候选流程](CANDIDATE.md)，CSHARP_PASS、INSTALL_PASS、GATE_PASS、CANDIDATE_PASS。篡改摘要清单、修改 SBOM、要求可信签名但无证书均被拦截。干净检出使用随附原生二进制，未配置可选外设夹具和 HAL SDK。未在 GitHub 运行，未签名、未发布。

## 24D · 社区演示

[贡献指南](../CONTRIBUTING.md)的 Cross 40 校验、simpack 单元测试和[双按键排障](DUAL_DEMO.md)的 DualGuideSmoke 在本机复验。尚无外部新用户试用记录。

## 24E · 试用准备

[本地记录与回退](TRIAL.md)包含两份 ZIP 摘要、自动启动耗时、已知限制和独立试用表。旧版 PORTABLE_ARCHIVE_PASS，候选包 CANDIDATE_PASS、NATIVE_SMOKE_PASS。独立断网验收、许可、正式签名与公开授权未完成。

## 25A · 隔离检测

在独立 Ninja 目录使用 LLVM-MinGW 21.1.5。按 README 配置 Unicorn 和 libelf 路径，增加以下选项。运行时将 LLVM bin 和 godot_project/bin 加入 PATH。保持正式构建两个检测选项为 OFF。

```powershell
cmake -S . -B .build-local/check25 -G Ninja -DSIM_BUILD_BRIDGE=OFF -DSIM_BUILD_FIRMWARE=OFF -DSIM_ASAN=ON -DSIM_TIDY=ON
cmake --build .build-local/check25 --parallel
ctest --test-dir .build-local/check25 --no-tests=error --output-on-failure
```

本机额外指定 SIM_TEST_ARM_CC 生成外设夹具。检测构建 17/17，常规构建 18/18。clang-tidy 检查移动后使用、sizeof 表达式、memset 参数和无限循环。ASan 覆盖自编译的 SimCore 和测试代码，预编译第三方库未插桩。llvm-objdump -p 确认检测程序导入 ASan DLL，正式桥未导入。桥与两个 smoke 程序已同步并比对 SHA-256。.NET 8 分析器启用，CA2014、CA2012、CA2200 作为错误，构建零警告。回退时使用默认构建或还原本阶段提交及配套二进制。

## 25B · 固件加载边界

在常规和 25A 检测构建中运行 ctest -R firmware_boundaries -V。固定种子 2502，ELF 和 BIN 各限 2 秒、512 次随机边界变体，外层 CTest 超时 15 秒。每种格式另测 9 个固定样本。仅加载，不执行异常样本。失败后比较寄存器、虚拟时间和向量表，再继续原固件。两套构建本机均拒绝 1042 个样本，常规 19/19、ASan 18/18。此项仅覆盖短文件、ELF 标识及截断、BIN 容量和复位地址边界，不代表对任意输入的保证。测试程序不随桌面分发。

## 25C · 异常输入与当前工程保护

Windows x64，Godot 4.3 Mono，.NET 8，Vulkan。运行 python tests/simpack_test.py 和 ./tests/verify.ps1 -Vulkan。INPUT_LIMITS_PASS 同时在无窗口与 Vulkan 桌面执行。新增样本只写入隔离测试目录。

- 工程与 .simpart 覆盖 JSON 截断、超过 8 MiB / 4096 字节、坐标和数量越界、无效引脚、名称、颜色与行为。失败后核对工程路径、代次、指纹和元件目录，原 PC13 工程可启动并闪灯。
- 板包安装检查 ZIP 截断、超过 256 KiB、失败保留原 active.json。安装工具与桌面共用 8 个异常 GLB 样本，覆盖块长度、截断、超限、偏移、步长、数量、顶点类型与节点编号。另有有效模型对照。
- 桌面收紧为现有打包工具支持的单网格紧密排列三角形布局。旧的不规范模型可能被跳过。保留旧工程与板包，按 examples/model.py 重建并验证模型，勿直接改写工程依赖。

## 26A · 工程覆盖保存

Windows x64，`./tests/verify.ps1` 中的 PROJECT_PASS。将 v1、v2 示例复制到隔离目录，留下一份截断的临时文件，阻塞备份替换，再以只读目标触发最终替换失败。两种失败下均核对原件字节，解除限制后重新打开、保存为 v3、核对备份和三根接线，再覆盖一次验证轮换。模拟文件系统错误，未做物理断电测试。

## 26B · IDE 编译进程

Windows x64，`./tests/verify.ps1` 中的 COMPILER_PASS。IDE 后台启动隔离模式 Python，收到放行信号才加载构建脚本。Windows Job Object 设置整组 1 GiB 提交内存、16 个活动进程、关闭句柄时终止进程树。分配失败不放行。整次编译默认 90 秒，单工具仍为 45 秒，标准输出与错误分别保留前 256 Ki 字符。命令行直接调用 compile_lab.py 不经过 IDE 监管。限制不隔离文件和网络访问。

测试脚本启动一个休眠子进程并写出 PID，1.5 秒后确认超时、子进程退出、界面继续刷新、运行按钮恢复且旧固件未改变。随后走错误源码、修正重编、实际运行与断点。没有压满内存做压力测试。

## 26C · 独立仿真进程试验

`./tests/verify.ps1 -Vulkan` 的 PIPE_PASS 覆盖无窗口和 1000×640 桌面父进程。测试通过当前用户专用的随机命名管道，让无窗口子进程使用正式扩展、SessionFactory 和 C# 会话启动 blink_uart。收到 LED ON 且 USART1_CR1 为 0x2008 才确认启动。父进程分别强制结束已启动的工作进程、故意不发停止命令使应答超过 600 ms。每次都等待进程退出，检查主窗口仍在刷新和工程指纹未变。两次故障后分别重启 ELF、BIN，最后从主窗口运行并停止本地会话。模拟异常退出，不触发真实内核崩溃。

本机 Windows x64 无窗口回归中，从创建子进程到启动确认分别为 225 和 275 ms，确认时进程峰值工作集约 107 MiB。两次样本仅用于估计量级。复用现有 Godot、.NET 和原生库，没有新增第三方依赖，原有分发许可审查仍适用。试验仅传输单字节命令与结果。正式版保留进程内会话，避免目前为每个实例再加载完整引擎。迁移前需验证连续波形吞吐、调试命令顺序、父进程意外退出时的清理和协议版本兼容。命名管道与 Job Object 都不提供完整安全沙箱。

## 27A · 后端能力

工作线程通过 make_backend 和 IMcuBackend 获取可选的 IDebugBackend、IDeviceBackend 接口。当前工作台需要两者，缺失时在启动前报错。未增加不具备这些能力的板型。Windows x64 重建并核对部署文件，CTest 20/20，backend_interfaces 仅包含接口头，对 ELF 和 BIN 检查重新加载、暂停、输入和串口。桌面回归使用 ./tests/verify.ps1。

## 27B · 虚拟时钟和输出顺序

Windows x64，CTest 21/21。ordered_replay 比较 capture 的 ELF、BIN 在 12100 µs 整段及 137、700、2000 µs 分片下的完整输出。每次分片间暂停并尝试推进，核对寄存器、时间、输出不变，再继续。重载复位序号，检查 TIM3 捕获和串口周期。桌面使用 ./tests/verify.ps1。

统一使用每微秒 72 个指令槽的模型。定时器更新后处理 ADC、输出驱动和网络采样，再判断中断。GPIO、逻辑采样和 UART TX 按同一序号交付，相同微秒也保留产生顺序。主线程仅合并相邻串口字节，输出队列满时等待消费。主机时钟只用于节流。

## 27C · STM32F103CB 容量试验

Windows x64，原生 CTest 23/23，独立 ASan 与 clang-tidy 构建 CTest 21/21。重建后核对部署 DLL、两个冒烟程序和全部随附固件及调试索引。桌面执行 ./tests/verify.ps1 -Vulkan。INPUT_LIMITS_PASS 检查 C8 工程被改为 CB 编译目标、CB MCU 锁或两者同时更改时均拒绝加载，原工程指纹不变。

使用 ARM 编译器和 objcopy 启用 target_profiles，启用固件构建且有 pyelftools 时另运行 target_symbols。仅在构建目录生成测试 ELF/BIN，两个布局分别把 probe 链接到 0x08008000 和 0x08010000。CB 的 BIN 在本机为 65616 字节。C8 拒绝两个越界镜像和 CB 调试索引，加载失败保留原会话。两种目标均命中对应断点，暂停冻结，继续运行后核对 4 次 SysTick、5 条 PC13 驱动事件、4 个串口字节，重载复位、137 µs 分片与整段运行一致。另检验 Flash 末端读和断点边界、未知目标。

## 28A · 编译数据库

Windows x64 下 `python -X utf8 tests/multifile_test.py` 与 `./tests/verify.ps1` 通过（MULTIFILE_PASS、CSHARP_PASS）。`python tools/compile_lab.py --compile-commands examples/pc13/blink.simfw` 输出 JSON 参数数组，复用清单校验与编译选项，指向源文件，省去链接及临时启动文件。覆盖单文件、多文件、中文空格路径、宏、HAL 和无效输入。实际编译仍使用独立快照。

## 28B · clangd 工程导航

Windows x64、Godot 4.3 .NET、RTX 5070 Laptop，`./tests/verify.ps1 -Vulkan` 通过（CSHARP_PASS、LSP_NAVIGATION_PASS、LIVE_ISSUES_PASS、CLANGD_PASS、HAL_COMPLETION_PASS）。1000×640 和 1600×1000 验证中文空格路径下 PC13 调用、定义、头文件声明与宏，返回原位置。结束本次 clangd 子进程后自动关闭开关，内置补全与编译通过。

clangd 沿用本机可选安装。Python 生成会话专用编译数据库，分析依赖本地 ARM 工具链。首次导航按需打开清单内其他磁盘文件，不建后台索引。仅当前文件使用草稿，跨文件请先保存全部。大型工程可能触发 5 秒请求超时并退回本地补全，开关可重新启用。未测最大工程规模的性能。

## 29A · 调试能力表

Windows x64 `./tests/verify.ps1 -Vulkan` 通过，含 DEBUG_CAPABILITIES_PASS、DEBUG_PANEL_SMOKE_PASS、DEBUG_UI_SMOKE_PASS、CSHARP_PASS。绑定时按桥接方法和信号检测控制、断点、指令单步、源码单步、内存读取（含变量观察）。测试覆盖无调试和仅暂停继续两种节点。内置桥接保留全部功能，主窗口暂停恢复、F9、F11、F10、变量 0 → 1 正常。能力反映桥接接口，具体固件的可用行、变量仍取决于调试索引。

## 29B · GDB / DAP 独立试验

Windows x64，设置 `SIMLAB_GDB` 指向 xPack Arm GCC 15.2.1-1.1 的 `bin/arm-none-eabi-gdb-py3.exe`，保留其相邻工具链的 `arm-none-eabi/share/gdb`。运行 `./tests/verify.ps1`，或构建后 `python -X utf8 tests/adapter29.py` 单独复验。测试通过 GDB 自带 DAP、单次本机回环 RSP 连接控制独立 Godot 进程中的真实 SimBridge。使用临时 ASCII 工作路径兼容本机 GDB Python 的中文路径限制。

GDB_DAP_PASS 与 DEBUG_SMOKE_PASS 一致，blink_uart.elf 断点 0x08000084、指令单步 0x08000088、源码单步 0x08000090，blink_count 从 0 到 1。独立测试约 0.77 秒，完整无窗口回归 CSHARP_PASS。范围仅为样例的断点、继续、单步和读取。没有验证任意工程、真机或写内存。GDB 体积、GPL 分发与路径兼容性仍需评估。适配器只在测试目录，未随桌面程序分发，省略环境变量即只测内置路径。

## 29C · F2 寄存器说明

Windows x64，启用 `SIMLAB_GDB` 后运行 `./tests/verify.ps1 -Vulkan`，SVD_PASS、GDB_DAP_PASS、DEBUG_UI_SMOKE_PASS、CSHARP_PASS 均通过。[1000×640](Svd1000.png) 和 [1600×1000](Svd1600.png) 已核对悬停提示。内置精简 CMSIS-SVD 覆盖 12 个寄存器、38 个关键位域。根据仿真内核与本机 Keil STM32F1xx_DFP 2.4.0 的 STM32F103xx.svd 核对地址和位宽，中文说明由项目维护，不打包厂商文件。

仅读取现有快照。验证 USART1_CR1 = 0x2008 时 UE、TE 为 1，RE 为 0，停止保留读数，清空恢复空值。解析器限定项目内置格式，拒绝 DTD、错误目标、重叠和越界位域。文件缺失或解析失败时原始数值仍可查看。未开放任意芯片描述文件导入。

## 30A · 独立运行 F103

Windows x64，解压 [Renode 1.17.1 Windows portable](https://github.com/renode/renode/releases/tag/v1.17.1)（ZIP SHA256 226e7f984e9532847733ef3befe11063a225991e6ad7e7c1423d1f59edf2e744）。将 SIMLAB_RENODE 指向其 renode.exe 绝对路径，运行 python -X utf8 tests/renode30.py 或 ./tests/verify.ps1。两者通过 RENODE_BOOT_PASS，后者 CSHARP_PASS。清除环境变量即可跳过。临时目录仅使用固定样例，模型摘要不符时报错，移除在线 SVD 初始化，保留模型原有宽地址映射，不能代替 C8 镜像校验。

blink_uart.elf 在 72 MIPS 下 260/510 ms 计数 1/2，36,720,000 条指令。模型未实现 RCC APB2ENR。后续按 1 µs 精度对照边沿，允许单边沿误差 ≤1 µs，要求整段、分片事件完全相同，串口逐字节相同。定时器要求连续 5 个上升沿累计偏差 ≤1 µs，捕获周期读数与 1000 µs 一致。独立工具以 30 秒单次超时、1 GiB 峰值工作集为试验上限，桌面安装体积增量要求为零。

## 30B · 虚拟时间与事件

Windows x64 设置 SIMLAB_RENODE 后 ./tests/verify.ps1 通过 RENODE_TRACE_PASS、CSHARP_PASS。1 µs 量子，整段 250500 µs 与分片 137、249863、1、499 µs 在两个新进程中逐事件对照。PC13 高、低、高时刻为 0、0、250001 µs，与 core_smoke 相差 0 µs。串口 LED ON 和 LED OFF 含 CRLF 共 17 字节，同一量子按回调顺序保留。测试覆盖 USART1 发送，未建模串行位流。

本次整段和分片各用 1455、1790 ms，吞吐为实时的 0.172、0.140 倍。进程总耗时 4.346、4.716 秒，运行结束时查询的峰值工作集 597.4、560.8 MiB。计时含首次运行和监视器命令，未测系统重启后冷缓存。桌面未加载该进程。

## 30C · Renode 定时器与调试评估

Windows x64，在 30A 的环境中同时设置阶段 29 的 SIMLAB_GDB。./tests/verify.ps1 通过 RENODE_PILOT_PASS timing=incompatible、GDB_DAP_PASS、DEBUG_SMOKE_PASS 和 CSHARP_PASS。Renode 监视器在 0x08000084 暂停，单步到 0x08000088，再走三条指令到 0x08000090。blink_count 从 0 到 1，恢复运行后为 2。前两个停点及写入后的地址与内置调试和 GDB 对照。未向 Renode 开放调试网络端口。

**结论为暂缓集成。** 运行 python -X utf8 tests/renode30.py --require-timing 严格检查返回非零。普通评估识别这一个已复现的偏差，打印 RENODE_INCOMPATIBLE 和 timing=incompatible，其他未知差异令测试失败。保留原始固件和 8 MHz 时钟，不调整 ARR 来抵消偏差。

- [capture.elf](../firmware/capture.c) 在临时模型中将 PA0 接到 PA6，并明确指定 PA0 的 TIM2 复用输出。默认选择 0 时没有边沿。TIM2 高电平连续四次为 250 µs，五个上升沿在 999、1998、2997、3996、4995 µs。首尾相距 3996 µs，相对 4000 µs 提前 4 µs。TIM3 捕获计数为 5，SRAM 周期 999 µs，与串口 0999 us 一致。对照 .build-local/out/capture_test.exe 运行仓库 ELF、BIN，CAPTURE_PASS，Unicorn 得到 1000 us。
- 模型报告缺少 RCC APB1ENR、APB2ENR，未处理 TIM2 OC1PE。不能据此确认时钟门控、预装载更新或所有复用映射。重新评估需先检查定时器计数边界与预装载、复用选择及地址空间，再复核事件顺序和下表各实验。
- 严格检查中独立 Renode 进程各用 2.99–4.51 秒，峰值工作集 487–555 MiB。对照 tests/bin/core_smoke.exe 同机单进程跑 blink_uart ELF 和 BIN 共 501 ms 虚拟时间，含启动约 340 ms，采样峰值约 12 MiB。两者包含不同测试和监视开销，仅用于估算独立进程成本。无桌面渲染路径变化，未测试帧时间或系统冷启动。
- 外部 ZIP 116,693,370 字节，解压文件合计 330,199,739 字节。主程序许可见解压目录 licenses/renode-license（MIT），其余组件另列。未做第三方再分发审核。SDK、模型和运行时均不进入安装包，桌面增量为零。测试脚本依赖固定模型摘要和监视器输出格式，升级时需重新验证。桌面工程、启动入口和 Unicorn 保持原样。

### 15 个实验的对照输入与预期

按 ExperimentCatalog.gd 记录现有 Unicorn 路径的基线。此次 Renode 只实测 PC13 和 Capture，其余为后续准入用例。

| 实验 | 输入 | 预期 |
| --- | --- | --- |
| PC13 | 启动后运行 250500 µs | PC13 高低高，串口先 ON 后 OFF |
| key_led | 按下再松开 PA0 或 PA1 | PC13 先低后高 |
| key_rate | 按住再松开 | 半周期 100 ms 恢复为 500 ms |
| key_debounce | 短抖动后稳定按住 20 ms | 短抖动忽略，稳定按下翻转一次 |
| key_exti | 按 B 再触发 A | 首次边沿响应，随后屏蔽 20 ms |
| key_dual | 依次按 A、B | 点亮、熄灭，长按不重复 |
| Digit | 串口发 9、8 | 数码管 e 段由灭到亮 |
| Matrix | 按 5、9、0、1 | 显示 5901 |
| PWM | 串口发 r、g、b | 红绿蓝，舵机 0、90、180 度 |
| ADC | PA3 从低调至高 | ADC 读数与 PA0 占空比上升 |
| DMA | 四次 s 后发 c | SRAM 复制区与四次采样相同 |
| MultiExti | PA2、PA3、PA4 依次触发 | PC13 亮、灭、翻转 |
| Capture | PA0 接 PA6 | 高 250 µs，串口 1000 us |
| Sampling | 调节 PA3 | 1 kHz 采样，64 项缓冲区更新 |
| Weather | 改温湿度后发 r | 传感器读数刷新到 OLED |

## 31A · 分压与 RC 独立验证

先约定绝对误差上限，分压 1 µV，RC 100 µV。3.3 V 经 1 kΩ、2 kΩ 分压应得 2.2 V。10 kΩ 与 100 nF 的时间常数 τ = 1 ms，放电为 3.3 exp(−t/τ)，充电为 3.3 V 减放电值。暂态 6 ms，最大步长 5 µs。31B 沿用同一误差上限，数字交越时刻向上取整到微秒，ADC 与解析值按毫伏取整后要求码值完全一致。

Windows x64，使用 [conda-forge ngspice-exe 41](https://anaconda.org/conda-forge/ngspice-exe/files) 的 win-64/ngspice-exe-41-h295a5eb_0.conda，SHA256 ca2c615fe7a397d37fa7f54e02f80074e77a547e98d0b5421b6cb0aafbed135a。将 SIMLAB_NGSPICE 设为解压后 Library/bin/ngspice_con.exe 绝对路径。python -X utf8 tests/spice31.py 和 ./tests/verify.ps1 通过 SPICE_CURVE_PASS、SPICE_STOP_PASS，后者 CSHARP_PASS。首次独立脚本实测约 30 ms，1224 个点最大分压误差低于 1 nV，充放电各约 2.50 µV。

仅临时生成固定电路，禁用个人初始化文件，限时 10 秒。两个矛盾的理想电压源令求解中止，即便退出码为零也检测到奇异矩阵并停止，不沿用上次轨迹。缺少工具时单独实验报错。移除环境变量即可跳过，纯数字工程无需安装或加载求解器。外部包约 7.25 MiB，Library 约 39.8 MiB。info/licenses/COPYING 列明 Modified BSD 与其他许可例外，未做再分发审核，不随桌面分发。

## 31B · 数字阈值与定时采样

沿用 31A 的 3.3 V 固定电路。ngspice 自适应步长上限 5 µs，初值取电容 IC，区间内线性插值，禁止外推。数字输入按内核现有规则，小于 1.65 V 为低，等于或高于为高。两个相反方向的 RC 波形在 τ ln 2 ≈ 693.147 µs 交越，按 1 µs 虚拟时钟取下一整微秒。693 µs 无边沿，694 µs 依次记录 PA0 上升、PA1 下降。该规则未模拟真实芯片的输入迟滞。

[采样固件](../firmware/sampling.c) 初始化后由 TIM3 触发 PA3。实测前五次为 1004、2004、3004、4004、5004 µs，该相位属于当前固件。进入触发前最后 1 µs 时写入终点电压，检查触发前后计数、ADC 和 DMA 环形缓冲。电压四舍五入到毫伏，12 位转换为 (mV × 4095 + 1650) 整除 3300。五次分别为 2091、2855、3136、3240、3278 mV，码值 2595、3543、3891、4021、4068。暂停不推进时钟，恢复后无漏采。ELF、BIN 分别用 137 和 1000 µs 最大分片重放，均按事件边界缩短分片。

- Windows x64，cmake --build .build-local/out --parallel 和 CTest 24/24 通过。未设置 SIMLAB_NGSPICE 时 mixed_sampling 使用独立解析曲线。同步并核对 simbridge.dll、core_smoke.exe、debug_smoke.exe，三个文件与前版分别仅 4 个字节变化，大小不变，内核源代码未改。
- 设置 31A 环境后，python -X utf8 tests/spice31.py --replay .build-local/out/mixed_test.exe 和 ./tests/verify.ps1 通过 MIXED_PASS ngspice、SPICE_CURVE_PASS、SPICE_STOP_PASS，后者 CSHARP_PASS。另向回放程序输入截断、超步长、无交越与重复时刻的波形，均停止。缺少求解器时不自动代用解析结果。
- 同机单次测量含进程启动，6 ms 波形求解约 17 ms、峰值工作集 9.9 MiB，四组回放合计约 22 ms、峰值 9.0 MiB。仅试验进程，未测系统冷启动和渲染帧时间。现有 15 个实验基线见阶段 30，桌面安装体积无增加。
- 试验只验证单向波形回放。没有将用户面包板转换为网表，未接入实时双向反馈或更改工程格式、界面、启动入口。接入桌面之前仍需验证电路拓扑、求解负载和双向时序。

## 32A · 受限传感器接口

[独立验证接口](../tests/behavior32.py)只描述单路数字使能输入和单路模拟输出。ABI 1.0 要求两个函数导出，abi_version() → i32 返回 0x00010000（高 16 位主版本，低 16 位次版本），on_event(i32 kind, i64 time_us, i32 value) → i32 返回 0–3300 mV。仅接受完全匹配的已验证版本，拒绝未知版本与签名。无导入，不提供 WASI、文件、网络、系统时间或随机数。

- 事件编号 0 初始化、1 复位、2 引脚电平（0/1）、3 定时采样。除引脚外 value 为 0。初始化与复位分别从全新实例、0 µs 开始。主机负责定时，时间范围为 0 至 2⁶³−1 µs，允许同一时刻按调用顺序处理。暂停不派发事件，单步只处理到指定虚拟时刻。
- 主机拒绝倒退时间及非法输入。模块异常、超限或输出非法时清除输出，报告 Disabled 并锁定当前实例，需显式新建才能重试。模块文件和线性内存各限 64 KiB，实例启动和每次事件各限 10000 fuel。32A 用可信测试函数验证调用顺序与故障处理，资源限制由 32B 运行时实施。
- Windows x64，python tests/behavior32_test.py 通过 2 项，python tests/simpack_test.py 通过 11 项。安装校验和 Godot 运行时均拒绝附带 sensor.wasm 的普通板包，保留当前工程并可启动（INPUT_LIMITS_PASS）。桌面不导入试验模块，无新增运行依赖。

- ./tests/verify.ps1 无图形回归通过 CSHARP_PASS。

## 32B · Wasmtime 传感器试验

[示例](../tests/sensor32.wat)在使能时按虚拟时间每毫秒增加 1 mV，500–1499 mV 循环，关闭时为 0。主机不把路径、工程或板包交给模块。[验证器](../tests/wasm32_test.py)只将仓库内固定样例与测试变体转为 Wasm。以下命令在独立 PowerShell 会话中运行，关闭会话即可恢复默认验证路径。

```powershell
python -m pip install --only-binary=:all: --target .build-local/wasm32 wasmtime==51.0.0
$env:PYTHONPATH = (Resolve-Path .build-local/wasm32).Path
$env:SIMLAB_WASMTIME = '1'
python -X utf8 tests/wasm32_test.py
./tests/verify.ps1
```

- Windows x64、Python 3.13.12、wasmtime 51.0.0，6 项通过。验证同一时刻的调用、跨 32 位时间戳、复位重放、独立实例、连续 10000 次采样。拒绝 ABI 0、1.1、2.0、缺失导出、签名错误、损坏及超长模块。文件、网络、时钟等所有导入均在实例化前拒绝。
- 启动函数与版本查询共用 10000 fuel，每个事件重新分配 10000 fuel。禁止线程、多内存和 64 位内存，单实例、零表。启动和运行死循环、两页初始内存、越界读取、扩容失败均验证停用和错误原因。另一个实例继续输出 501 mV。memory.grow 失败由 Wasm 返回 −1，接口保留该值供模块上报。若模块自行处理失败，内存仍受限，主机无法据此识别被忽略的扩容请求。
- 单次独立进程测量，含 Python 启动和六项测试约 584 ms，峰值工作集约 38.3 MiB，进程内样例编译至使能 1.09 ms，含逐次断言约 31928 事件/秒。可选 Python 包本地约 21.6 MiB，包元数据许可 Apache-2.0 WITH LLVM-exception。未增加桌面安装体积，未测渲染帧时间。
- 仅保留独立试验。fuel 和线性内存限制不覆盖模块编译、主机总内存或墙钟时间。接收第三方代码前仍需独立进程限制、来源验证、运行时更新与分发许可复核。未开放用户模块加载，普通工程和 15 个实验沿用原路径。

- 启用 SIMLAB_WASMTIME 的 ./tests/verify.ps1 无图形回归通过 WASM_SENSOR_PASS 和 CSHARP_PASS。

## 33A · 双板 USART1

[双板验证](../tests/board_uart_test.cpp)用两个独立的 C8 后端运行 uart_digit 和 uart_led。各自完成 100 µs 启动后接线，忽略启动横幅。链路每 1 µs 先按板号运行两板，再按方向交付到期字节。两端 BRR=69，按 8 MHz、8N1 每字节 86.25 µs 向上取整至 87 µs，两个方向独立排队。只验证指定配置的字节传递，未模拟位级波形、时钟漂移或物理引脚复用。

- 向数码管板输入 1，LED 板收到后 5 µs 内 PC13 拉低，反向收到完整 LED ON 和换行。数码管固件把非数字回显为问号，触发 LED 查询，最初只预期单次应答的检查失败。按两个固件的真实逻辑校验前 810 µs，包含两次回发查询。持续连接会造成反馈，长时运行需要匹配的应用协议和队列上限。
- ELF、BIN 各以 1、137、810 µs 外部分片重放，逐项对比两板全部输出、序号、时间及交付记录。断线和复位清除在途帧，暂停只冻结目标 CPU，期间到达该板的字节丢弃。另一板继续运行，重连后新指令有效。
- Windows x64，cmake --build .build-local/out --parallel，ctest --test-dir .build-local/out --output-on-failure --no-tests=error 通过 25/25。部署 DLL 和两个冒烟程序哈希与构建一致。另用随附固件运行 BOARD_UART_PASS，单次进程含启动约 345 ms，峰值工作集约 15.1 MiB。仅新增 CTest，无额外依赖、桌面包体或界面变化，沿用阶段 30 的单板基线。

- ./tests/verify.ps1 无图形回归通过 CSHARP_PASS。

## 33B · 三板虚拟网络与故障注入

[网络试验](../tests/board_network_test.cpp)在本进程内将 A 的数码管串口输出逐字节作为数据报投递给 B、C 两块 LED 板。单独记录两路回复，避免 33A 中的应用层反馈。按到达虚拟时刻和入队序号排序，默认延迟 20 µs。无需真实网卡、系统套接字或新依赖。

- 每隔 120 µs 向 A 输入 1、0、1、0。仅对 B 依次把首字节延至 80 µs 产生乱序、丢弃、复制、翻转最低位。B 实际回复四次 LED ON，C 仍按 ON、OFF、ON、OFF 切换。另在传输中分别断开、暂停或复位 B，验证恢复后只接收新命令。比较 A、C 全部输出与无故障基线，包含时间和序号。五种场景均重复运行并跨 ELF、BIN 比较三板输出与每次投递。
- 各接收端独立限制 64 个在途数据报，溢出丢新并计数。B 排满后第 65 个包被拒绝，C 仍能点亮 LED。断开 B 仅撤销 B 的在途数据，复位源端则撤销其全部未交付数据。暂停接收端丢弃期间到达的数据。
- Windows x64，按 33A 构建并运行 CTest 通过 26/26，部署文件与构建哈希一致。直接使用随附固件执行 board_network_test.exe，依次传入 uart_led.elf、uart_led.bin、uart_digit.elf、uart_digit.bin，BOARD_NETWORK_PASS。单次完整试验进程含启动约 579 ms，峰值工作集约 18.3 MiB。
- 结论为保留固定拓扑的独立验证。尚未模拟以太网或 TCP/IP，未连外网，未接入桌面多板编辑。正式接入前需评估多板调度开销、长期记录容量、工程保存和调试交互。桌面继续使用原单板路径，无包体或美术改动，未测渲染帧时间。

- ./tests/verify.ps1 无图形回归通过 CSHARP_PASS。
