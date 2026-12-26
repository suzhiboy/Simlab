<p align="center"><img src="docs/SimLab.png" width="360" alt="SimLab"></p>

<p align="center"><strong>在 Windows 上给 3D 面包板接线，跑 STM32F103 固件，查清信号断在哪个引脚。</strong><br>
在同一个工作台里对照 C 断点和两端波形，拔掉一根跳线就能复现故障。</p>

<p align="center">
  <a href="https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0"><img alt="Installer v0.34.0" src="https://img.shields.io/badge/installer-v0.34.0-287e73?style=flat-square"></a>
  <img alt="Windows x64" src="https://img.shields.io/badge/Windows-x64-316899?style=flat-square">
  <img alt="STM32F103" src="https://img.shields.io/badge/MCU-STM32F103-394653?style=flat-square">
  <img alt="Godot 4.3 .NET" src="https://img.shields.io/badge/Godot-4.3%20.NET-416d91?style=flat-square">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-57616c?style=flat-square"></a>
</p>

<p align="center"><a href="README.md">English</a> · <strong><a href="https://github.com/suzhiboy/Simlab/releases/download/v0.34.0/SimLab-Setup-x64.exe">下载 Windows 完整版</a></strong> · <a href="#demo">30 秒体验</a> · <a href="HANDBOOK.md">手册</a> · <a href="#build">源码构建</a></p>

![输入捕获实录：拆掉跳线后 PA0 仍有脉冲，PA6 不再接收上升沿](docs/SimLab-Capture.gif)

**Windows 10/11 x64 · 约 139 MiB · 需 Vulkan 驱动。** 完整版自带运行时、C 编译器和代码补全。安装包未签名，请在下载目录打开 PowerShell，运行 `Get-FileHash .\SimLab-Setup-x64.exe -Algorithm SHA256`，与[发布页](https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0)核对。一致后双击安装，选择可写的空目录，从开始菜单打开 SimLab。

v0.33.2 及更早版本需手动安装一次。自 v0.34.0 起，Windows 安装版启动时每天检查一次正式版，也可从开始菜单选择「SimLab 检查更新」。发现新版本时，SimLab 会询问是否下载并运行安装程序。下载完成后会先核对发布页的 `SHA256SUMS.txt`，网络不可用或检查失败都不会阻止模拟器启动。源码目录中的 `Run-Managed.cmd` 不进行网络检查。

> Godot 4.3 .NET 渲染场景，C# 管理接线，C++ 与 Unicorn 执行 ARM 固件。适合排查数字信号和程序逻辑。模拟器按固定指令预算推进虚拟时间，仅实现部分外设模式。电气特性和精确时序请用实物板验证。

## 少走三步弯路

- 不想先配交叉编译器？安装后打开内置实验，按 **F5** 运行。
- 串口突然没输出？按 **F12** 看信号有没有走到输入端。
- 想知道中断执行到哪了？用 **F9** 设断点，省去临时加日志再编译。

<a id="demo"></a>

## 30 秒体验：拔掉跳线，定时器还在跑吗？

1. **打开**「实验库」，搜索 `PA6`，选择[输入捕获](godot_project/examples/Capture.simlab)。示例已将 PA0 接到 PA6。
2. **按 F5 运行**。串口显示 `1000 us`。PA0 输出 1 kHz PWM，PA6 上相邻两个上升沿相隔 1 毫秒。
3. **按 Shift+F5 停止**，在接线模式选中跳线，按 Delete 删除。重按 F5，串口不再输出新周期。在 3D 场景按 F12 对比两端。PA0 仍在翻转，PA6 收不到同步边沿，先检查跳线。

| 工作区 | 核心操作 | 适用场景 |
| --- | --- | --- |
| 3D 面包板 | F7 切换接线模式，选中 LED 后打开自动布线 | 少查一次排针图，核对 LED 接到了哪个 GPIO |
| 逻辑分析仪 | F12 比较两端波形，用游标量周期 | 串口没读数时，先分清信号没发出还是没到达 |
| C 编辑器 | F9 设断点，F6 暂停，F11 单步执行一条指令 | 不用反复加串口打印，直接检查[捕获中断](firmware/capture.c) |

<details>
<summary>展开全部 15 个实验</summary>

- **按键与中断**：按键控制 LED、切换闪烁频率、软件消抖、外部中断、[双按键中断](docs/DUAL_DEMO.md)、三路外部中断。
- **定时与采样**：[输入捕获](docs/SIMULATION23.md)、调色与舵机、模拟调光、采样与复制、连续采样。
- **显示与交互**：板载灯与探针、串口数码管、矩阵键盘、温湿度与 OLED。

</details>

## 社区插件：把自己的开发板放进实验

先试试 [Cross 40](examples/cross40.simpack)。在扩展管理器离线安装，重启后从「新建工程 → 开发板」选择它。PC13 从 Blue Pill 的 J2.2 移到了 J2.5，同一份闪灯程序该把 LED 接在哪里？

参照 [Slate 40 示例](examples/model.py) 更换 3D 模型和排针映射，无需重编模拟器。`.simpack` 使用声明式数据，加载时不执行第三方脚本。更换板型不会新增 MCU 仿真能力。[创作指南](docs/CREATOR.md) · [板包规范](docs/SIMPACK.md)

<a id="build"></a>

<details>
<summary><strong>从源码构建（Windows x64）</strong></summary>

准备 PowerShell 7、Python 3.9+、CMake 3.22+、Ninja、C++20 编译器和 Arm GNU Toolchain。确保 PATH 中有 `arm-none-eabi-gcc` 和 `arm-none-eabi-objcopy`。准备匹配的 x64 Unicorn 2、libelf 和兼容 Godot 4.3 的 godot-cpp。[发布页](https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0)提供依赖源码。将示例路径换成实际位置，在仓库根目录运行：

```powershell
python -m pip install -r tools/requirements-debug.txt
$godotCpp = 'C:\deps\godot-cpp'
$unicorn = 'C:\deps\unicorn'
$libelf = 'C:\deps\libelf'
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release "-DGODOT_CPP_DIR=$godotCpp" "-DSIM_UNICORN_ROOT=$unicorn" "-DSIM_LIBELF_ROOT=$libelf" "-DSIM_RUNTIME_DLLS=$unicorn/bin/libunicorn.dll"
cmake --build build --parallel
ctest --test-dir build --output-on-failure
```

检查 `godot_project/bin/` 中的 `simbridge.dll` 及其依赖，以及 `godot_project/firmware/` 下的 ELF、BIN 和调试索引。将 .NET 8 x64 SDK 解压到 `.build-local/dotnet/`，Godot 4.3 .NET 解压到 `.build-local/Godot_v4.3-stable_mono_win64/`，保留 GodotSharp 目录。双击 [Run-Managed.cmd](Run-Managed.cmd) 启动。

</details>

## 许可与贡献

© 2026 suzhiboy。原创代码、文档、图像、示例及 Blue Pill、Cross 40 板包采用 [GPL-2.0-only](LICENSE)。第三方组件保留各自许可。v0.33.2 重建了板包，旧工程若锁定旧摘要，请保留原环境并[备份工程](docs/PROJECT_FORMAT.md)。

[贡献指南](CONTRIBUTING.md) · [报告问题](https://github.com/suzhiboy/Simlab/issues) · [安全反馈](SECURITY.md)

如果 SimLab 帮你找到了接错的那根线，欢迎给[仓库](https://github.com/suzhiboy/Simlab)点一颗 ⭐ Star。
