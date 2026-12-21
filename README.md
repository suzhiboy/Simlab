<p align="center"><img src="docs/SimLab.png" width="640" alt="SimLab"></p>

<p align="center"><strong>在 3D 面包板上接线，运行 STM32F103 固件，沿着波形找到对应的 C 代码。</strong></p>

<p align="center">
  <a href="https://github.com/suzhiboy/STM32-Native-Lab/releases/tag/v0.33.2"><img alt="Installer v0.33.2" src="https://img.shields.io/badge/installer-v0.33.2-287e73?style=flat-square"></a>
  <img alt="Windows x64" src="https://img.shields.io/badge/Windows-x64-316899?style=flat-square">
  <img alt="STM32F103" src="https://img.shields.io/badge/MCU-STM32F103-394653?style=flat-square">
  <img alt="Godot 4.3 .NET" src="https://img.shields.io/badge/Godot-4.3%20.NET-416d91?style=flat-square">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-57616c?style=flat-square"></a>
</p>

<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

[下载完整版](https://github.com/suzhiboy/STM32-Native-Lab/releases) · [构建指南](#从源码启动) · [首次点灯 / First blink](docs/QUICKSTART.md) · [完整手册](HANDBOOK.md) · [参与开发](CONTRIBUTING.md)

![SimLab 的 Blue Pill 3D 开发板和引脚波形](docs/English1600.png)

## 社区自定义插件

**想把自己的开发板搬进 SimLab？** 从 [Slate 40 示例](examples/model.py) 开始，换上自己的 3D 模型，调整排针映射，再打包成 `.simpack`。在扩展管理器中离线安装，重启后就能在「新建工程」中选择它。

你还可以用已有元件模板设计实验，附上接线说明和排障提示。当前插件采用声明式数据包，不执行第三方脚本。[创作指南](docs/CREATOR.md) · [板包规范](docs/SIMPACK.md)

**如果你喜欢 SimLab，欢迎点击仓库右上角的 ⭐ Star，让更多人发现这个项目。**

## 从一个会出错的实验开始

打开实验库中的**输入捕获**，把 PA0 的 1 kHz PWM 接到 PA6。按 **F5** 运行，串口应读到 **1000 µs**。停机后拆掉跳线再运行，读数会消失。你能从波形判断信号在哪里断开吗？

| 接线 · 3D workbench | 观测 · Logic analyzer |
| --- | --- |
| ![面包板和跳线](docs/breadboard.png) | ![四通道数字波形](docs/analyzer.png) |
| 用 **F7** 添加元件，摆放开发板，尝试自动布线。 | 用 **F12** 比较上升沿，用游标测量脉宽。 |

| 想学什么 | 可以试试 |
| --- | --- |
| GPIO 与中断 | [双按键故障排查](docs/DUAL_DEMO.md) · [三路外部中断](docs/SIMULATION23.md) |
| 定时器与采样 | [输入捕获](docs/SIMULATION23.md) · [ADC 固件](firmware/adc_dimmer.c) |
| C 源码调试 | [多文件工程](examples/pc13) · F8 暂停 · F9 断点 · F11 单步 |
| 自制板卡 | [板包规范](docs/SIMPACK.md) · [元器件创作指南](docs/CREATOR.md) |

## 从源码启动

**Windows 10/11 x64** · [下载完整版安装包](https://github.com/suzhiboy/STM32-Native-Lab/releases/download/v0.33.2/SimLab-Setup-x64.exe)。需支持 Vulkan，安装包未签名，请在发布页核对 SHA-256。自行构建请按以下步骤操作。

1. 在 Windows x64 上准备 Vulkan 驱动、PowerShell 7、Python、CMake、Ninja、C++20 编译器、Unicorn 2、libelf、godot-cpp 和 Arm GNU Toolchain。安装调试依赖 `python -m pip install -r tools/requirements-debug.txt`。
2. 按[原生构建步骤](HANDBOOK.md#从源码编译)配置依赖并运行 CMake 和 CTest。确认生成了 `godot_project/bin/simbridge.dll`、所需运行库与 `godot_project/firmware/` 中的 ELF、BIN 和调试索引。
3. 按[桌面环境说明](HANDBOOK.md#c-桌面版)放置 Godot 4.3 .NET 和 .NET 8 SDK，双击 [Run-Managed.cmd](Run-Managed.cmd)。首次启动可以跳过引导，在 F1 帮助中切换中文或英文。

## 使用许可

Copyright © 2026 suzhiboy。SimLab 原创代码、文档、图像、示例及两个内置板包采用 [GPL-2.0-only](LICENSE)，允许商业使用、修改和再分发，须遵守 GPLv2。第三方组件保留各自许可。

公开版的两个板包已按本许可重新打包，摘要与本地试用版不同。请保留旧版环境和原工程，带有旧板包摘要锁定的工程可能无法直接打开。

## 模拟范围

桌面工作台包含 15 个实验。C# 管理会话和接线拓扑，Godot 负责交互，C++ 与 Unicorn 执行固件。CPU 采用固定虚拟指令预算，外设只覆盖已实现的模式。测量真实电气特性或验证硬件时序仍需实物板。

[支持范围](HANDBOOK.md#边界) · [工程格式与恢复](docs/PROJECT_FORMAT.md) · [报告问题](https://github.com/suzhiboy/STM32-Native-Lab/issues) · [安全反馈](SECURITY.md)
