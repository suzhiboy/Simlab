# 阶段 23 · 仿真实验

## 23A · 输入捕获

实验库 → 定时与采样 → 输入捕获。PA0 输出 TIM2_CH1 的 1 kHz PWM，跳线连接 PA6。TIM3_CH1 按 1 MHz 计数，固件用相邻上升沿的 16 位差值计算周期。按 F5 后从串口读取 1000 us，F12 查看 PA0、PA6 同步边沿，F8 查看 SRAM 0x20000000 的周期。停止后拆线重跑应无读数。

**在源码版定位故障**　右上角显示两个引脚上最近的有效周期、TIM3 累计中断次数和串口最后一条完整周期报告。破折号表示此项暂无读数。停止后保留上次测量，重新运行会清空。从实验库打开时 F12 默认显示 5 ms 窗口，CH1 是 PA0，CH2 是 PA6。选择通道后点击「测周期」即可[对齐游标](Period1000.png)。

| 观察结果 | 接下来查哪里 |
| --- | --- |
| PA0、PA6、UART 都为 1000 µs，TIM3 计数增长 | 对照 F12 的两个上升沿，默认高电平持续 250 µs |
| PA0 为 1000 µs，PA6、UART 无读数，TIM3 为 0 | 停机检查 [PA0 到 PA6 的跳线](CaptureOpen1000.png) |
| 两端都有周期，TIM3 为 0 | 按 F3 查看 TIM3 CH1 和中断使能 |
| TIM3 已触发，串口访问受阻 | 按 F4 查看首次受阻的寄存器访问 |
| PA0 为 1000 µs，PA6 与 UART 都为 2000 µs | 检查是否用 F3 信号发生器单独驱动了 PA6 |

面板使用实时网络读数，F12 冻结采集不会冻结面板。串口按[示例固件](../firmware/capture.c)的格式读取以换行结束的 `数字 us`。固件每隔 64 个捕获事件报告一次，调频时两处读数可能短暂不同。以默认 1 MHz 计数时，若信号源周期是 70000 µs，16 位差值只有 4464 µs。

仅默认映射、直接 TI1、无滤波和输入分频，支持单边沿极性、CC1IF、CC1OF 和中断。悬空及电平冲突中断边沿历史。调试快照不清标志，固件读取 CCR1 清 CC1IF。参考 [STM32F103x8 数据手册](https://www.st.com/resource/en/datasheet/stm32f103c8.pdf) 与 [RM0008](https://www.st.com/resource/en/reference_manual/rm0008-stm32f103xx-advanced-armbased-32bit-mcus-stmicroelectronics.pdf)。

[1000 × 640](Capture1000.png) · [1600 × 1000](Capture1600.png)

## 23B · 三路外部中断

实验库 → GPIO → 三路外部中断。进入交互并按 F5。按 A（PA2）点亮 PC13，B（PA3）熄灭，C（PA4）翻转。按住不重复，松开可再次触发。右上角与 F3 显示独立计数。支持 EXTI0–4 的 AFIO 端口选择、独立边沿、屏蔽、写 1 清除和 NVIC 优先级。沿用当前不嵌套的中断调度。

[1000 × 640](MultiExti1000.png) · [1600 × 1000](MultiExti1600.png)

## 23C · PWM 信号发生器

停止仿真，按 F3，在「信号发生器」选择引脚，勾选启用并填写周期和占空比。设置随工程保存，下次 F5 启动时生效。可选 12 个默认定时器通道引脚，单路数字输出，周期 100–1000000 μs，整百分比 0–100%，高电平宽度四舍五入到微秒。0% 和 100% 对应常低和常高。冲突时请先断开其他驱动。

在输入捕获实验拆除 PA0 → PA6 跳线，向 PA6 注入 2000 μs、35%，启动后选择 F3 → TIM3 → CH1。网络实测应为 500 Hz、高电平 700 μs，串口周期 2000 us。信号使用虚拟时间，暂停时冻结，重新启动从零相位开始。

[1000 × 640](Generator1000.png) · [1600 × 1000](Generator1600.png)

## 23D · 后端评估

建议先以 STM32F103CBT6 验证同系列容量差异，再决定是否引入第二种 CPU。下表记录阶段 23 的评估。阶段 27 已完成 CB 独立仿真验证，见文末。当前向导与插件仍只允许 STM32F103C8。

| 候选与依据 | 复用范围和缺口 | 最小验收 |
| --- | --- | --- |
| [STM32F103CBT6](https://www.st.com/resource/en/datasheet/stm32f103cb.pdf) · Cortex-M3，128 KiB Flash、20 KiB SRAM | 可复用现有执行器与已建模的同系列外设。板级引脚仍需逐项核对。先把容量从固件装载、链接脚本、符号和调试地址校验中提取出来 | 构造跨越 64 KiB 的 ELF 和 BIN，CB 能执行高地址函数并命中断点，C8 拒绝越界。两者分别验证复位、PC13、串口、定时器和工程锁 |
| [ATmega328P](https://www.microchip.com/en-us/product/atmega328p) · 8 位 AVR，32 KiB Flash、2 KiB SRAM、1 KiB EEPROM | 可复用工作台、网络、波形和串口事件。需要 AVR 执行器、编译器、分离的存储空间、向量和寄存器视图。需先审核依赖许可 | 独立加载 AVR ELF，验证复位、GPIO 翻转时间、定时器中断、EEPROM 隔离和源码单步。拒绝 ARM 镜像 |
| [RP2040](https://www.raspberrypi.com/products/rp2040/specifications/) · 双 Cortex-M0+，264 kB SRAM、8 个 PIO 状态机 | 可复用部分 ARM 调试界面。需要新启动流程、地址映射、SIO、时钟、双核事件调度及 PIO 模型。优先评估单核 SRAM 入口 | 固定第二核未启动，验证单核 GPIO 与 UART，明确拒绝未实现的 PIO 和多核程序。后续验证双核同一时刻写入及暂停重放 |

### 迁移顺序与风险

1. [固件装载](../core/src/UnicornBackend.cpp) 固定 Cortex-M3、EM_ARM、64 KiB Flash 与复位向量。将其与 [链接布局](../firmware/stm32f103.ld)、[编译参数](../tools/compile_lab.py)、[符号范围](../tools/make_debug_symbols.py) 使用的目标信息一起核对。不要放宽现有 C8 的地址检查。
2. [IMcuBackend](../core/include/simcore/IMcuBackend.hpp) 已覆盖加载、步进、引脚与串口。[工作线程](../gdextension/src/McuSimulatorNode.cpp) 仍直接调用 UnicornBackend 的调试、网络、信号源与设备配置。先拆出能力查询和可选接口，缺少能力时在向导中禁用对应实验，并保留 C# 会话和接线拓扑。
3. [板包校验](../tools/simpack.py)、[桌面加载](../godot_project/BoardPackage.cs) 和 [工程依赖](../godot_project/ProjectStore.gd) 须同步识别目标 ID、版本与编译目标。工程缺少后端时停止加载，禁止按相似引脚静默替换。新后端随可信程序分发，板包仍只包含数据。
4. 每个候选先在独立测试中比较整段和分片步进的事件时间、暂停恢复、重启、异常镜像与资源上限，再接入 F3、F8 和 F12。通过前保留评估状态。

## 阶段 27 · 后端验证结果

通过 `sim::make_backend(sim::Target::F103CB)` 选择 128 KiB Flash，默认构造仍为 64 KiB C8。目标固定到实例，加载器、DMA 读取、向量、执行和调试地址使用同一容量。两者复用 20 KiB SRAM、Cortex-M3 和现有外设模型。调试索引工具可显式指定 `--target STM32F103CBT6`，默认仍校验 C8。测试链接脚本仅在原生回归中使用。

[阶段 27 验收](VERIFICATION.md)覆盖高地址执行、事件顺序、重载和工程锁。CB 复用现有依赖，额外映射 64 KiB Flash，装载时临时使用额外 64 KiB 字节标记。尚未校验新板型的实际接线、板包与 IDE 编译全流程，桌面向导只开放 C8，CB 工程不会自动降级到 C8。
